import datetime
from decimal import Decimal
from django.utils import timezone
from rest_framework import status
from rest_framework.decorators import api_view, permission_classes, throttle_classes
from rest_framework.permissions import AllowAny, IsAuthenticated
from rest_framework.response import Response
from rest_framework.throttling import ScopedRateThrottle
from django.db import transaction
from django.shortcuts import get_object_or_404
from .models import PhoneSale, PhoneSaleConditionAnswer, UserNotification
from .serializers import PhoneSaleDetailSerializer, PhoneSaleListSerializer, PhoneSaleCreateSerializer, UserNotificationSerializer
from .pincode_helper import resolve_pincode
from apps.catalog.models import StorageVariant
from apps.valuation.models import ConditionOption, ModelPricingOverride
from apps.accounts.models import User

IST = datetime.timezone(datetime.timedelta(hours=5, minutes=30))

def _auto_shift_overdue_pickups():
    """Automatically shifts uncollected/missed pickups from past dates to tomorrow morning queue."""
    try:
        now_ist = timezone.now().astimezone(IST)
        today_ist = now_ist.date()
        tomorrow_ist = today_ist + datetime.timedelta(days=1)

        overdue_orders = PhoneSale.objects.filter(
            status__in=['SUBMITTED', 'PICKUP_SCHEDULED'],
            pickup_date__lt=today_ist
        )
        for s in overdue_orders:
            orig = s.pickup_date.strftime('%d %b %Y') if s.pickup_date else 'Past Date'
            s.pickup_date = tomorrow_ist
            s.pickup_slot = 'Morning (10:00 AM - 1:00 PM)'
            note = f"[Auto-Shift] Missed pickup on {orig}. Shifted to {tomorrow_ist.strftime('%d %b %Y')} (Morning Slot)."
            if note not in (s.admin_notes or ''):
                s.admin_notes = (s.admin_notes + '\n' + note).strip() if s.admin_notes else note
            s.save(update_fields=['pickup_date', 'pickup_slot', 'admin_notes'])
    except Exception:
        pass

@api_view(['GET', 'POST'])
@permission_classes([AllowAny])
def sales_list_create_view(request):
    if request.method == 'GET':
        from django.core.cache import cache
        if not cache.get('auto_shift_overdue_ran'):
            _auto_shift_overdue_pickups()
            cache.set('auto_shift_overdue_ran', True, 300)
        user = request.user
        is_full = request.GET.get('full', 'false').lower() == 'true'
        queryset = PhoneSale.objects.all().select_related(
            'variant__model__brand', 'assigned_agent', 'payment'
        )
        if is_full:
            queryset = queryset.prefetch_related('inspection__photos')

        # Role-based filtering
        if not user.is_authenticated:
            # Guest lookup requires BOTH sale_code and matching customer phone to prevent phone enumeration
            phone = (request.GET.get('phone') or '').strip()
            sale_code = (request.GET.get('sale_code') or '').strip()
            if not sale_code or not phone:
                return Response({'detail': 'Authentication or both sale_code and phone are required'}, status=status.HTTP_401_UNAUTHORIZED)
            clean_phone = ''.join(filter(str.isdigit, phone))[-10:]
            if len(clean_phone) < 10:
                return Response({'detail': 'Valid 10-digit phone number required'}, status=status.HTTP_400_BAD_REQUEST)
            queryset = queryset.filter(sale_code=sale_code, customer_phone__endswith=clean_phone)
        elif getattr(user, 'is_admin_role', False):
            view_as = (request.GET.get('view_as') or '').strip().lower()
            if view_as == 'customer':
                q = queryset.filter(customer=user)
                if user.phone:
                    q = q | queryset.filter(customer_phone=user.phone)
                if user.email and '@zuno.internal' not in user.email.lower():
                    q = q | queryset.filter(customer_email__iexact=user.email)
                queryset = q.distinct()
            elif view_as == 'agent':
                if request.GET.get('pool', 'false').lower() == 'true':
                    queryset = queryset.filter(assigned_agent__isnull=True, status__in=['SUBMITTED', 'PICKUP_SCHEDULED'])
                else:
                    queryset = queryset.filter(assigned_agent__isnull=False)
            # else: full Admin overview
        elif getattr(user, 'is_agent_role', False):
            # Collection agent view: default is their own assigned queue & history.
            # If agent specifically queries unassigned pool: ?pool=true
            if request.GET.get('pool', 'false').lower() == 'true':
                queryset = queryset.filter(assigned_agent__isnull=True, status__in=['SUBMITTED', 'PICKUP_SCHEDULED'])
            else:
                queryset = queryset.filter(assigned_agent=user)
        elif str(getattr(user, 'role', '')).upper() == 'CUSTOMER':
            q = queryset.filter(customer=user)
            if user.phone:
                q = q | queryset.filter(customer_phone=user.phone)
            if user.email:
                q = q | queryset.filter(customer_email__iexact=user.email)
            queryset = q.distinct()
        else:
            queryset = queryset.none()

        status_filter = request.GET.get('status')
        if status_filter:
            queryset = queryset.filter(status=status_filter)

        search_query = request.GET.get('search')
        if search_query:
            from django.db.models import Q
            queryset = queryset.filter(
                Q(sale_code__icontains=search_query) |
                Q(customer_name__icontains=search_query) |
                Q(customer_phone__icontains=search_query) |
                Q(variant__model__name__icontains=search_query)
            )

        queryset = queryset.order_by('-created_at')

        # Pagination support (10 per page default)
        from django.core.paginator import Paginator, EmptyPage
        page = request.GET.get('page')
        page_size = int(request.GET.get('page_size', 10))
        show_all = request.GET.get('all', 'false').lower() == 'true'

        SerializerClass = PhoneSaleDetailSerializer if is_full else PhoneSaleListSerializer

        if not show_all and (page or getattr(user, 'is_staff_role', False)):
            page_num = int(page) if page and str(page).isdigit() else 1
            paginator = Paginator(queryset, page_size)
            try:
                page_obj = paginator.page(page_num)
            except EmptyPage:
                page_obj = []

            serializer = SerializerClass(page_obj, many=True, context={'request': request})
            return Response({
                'count': paginator.count,
                'total_pages': paginator.num_pages,
                'current_page': page_num,
                'page_size': page_size,
                'has_next': page_obj.has_next() if hasattr(page_obj, 'has_next') else False,
                'has_previous': page_obj.has_previous() if hasattr(page_obj, 'has_previous') else False,
                'results': serializer.data
            })

        serializer = SerializerClass(queryset, many=True, context={'request': request})
        return Response(serializer.data)

    elif request.method == 'POST':
        serializer = PhoneSaleCreateSerializer(data=request.data)
        if not serializer.is_valid():
            return Response(serializer.errors, status=status.HTTP_400_BAD_REQUEST)

        data = serializer.validated_data
        variant_id = data.get('variant_id')
        is_custom = data.get('is_custom_device', False) or (variant_id is None or variant_id == 0)
        selected_codes = data.get('selected_option_codes', [])
        custom_notes = data.get('other_defects_notes', '')
        custom_step_notes = data.get('custom_step_notes', {})

        variant = None
        if variant_id:
            try:
                variant = StorageVariant.objects.select_related('model__brand').get(id=variant_id, is_active=True)
            except StorageVariant.DoesNotExist:
                if not is_custom:
                    return Response({'detail': 'Variant not found'}, status=status.HTTP_404_NOT_FOUND)

        from apps.valuation.views import evaluate_device_quote
        if variant:
            base_price = variant.base_price
            min_price = variant.min_price
            overrides = {
                mo.option_id: mo.override_deduction_value
                for mo in ModelPricingOverride.objects.filter(phone_model=variant.model)
            }
        else:
            is_custom = True
            base_price = data.get('custom_expected_price') or Decimal('8000.00')
            min_price = Decimal('500.00')
            overrides = {}

        triage_answers = data.get('triage_answers', {})
        quote = evaluate_device_quote(base_price, min_price, selected_codes, triage_answers, overrides)
        if quote['is_rejected']:
            return Response(
                {'detail': 'Device cannot be accepted for buyback due to safety hazards or ownership lock.'},
                status=status.HTTP_400_BAD_REQUEST
            )
        answers_to_create = quote['answer_records']
        estimated_price = quote['estimated_price']

        # Pickup lead-time & cutoff enforcement:
        # Same-day pickup is never permitted.
        # If booking after 8:00 PM (20:00 IST), next-day morning slots cannot be dispatched, so earliest is +2 days.
        # If booking before 8:00 PM, earliest is tomorrow (+1 day).
        now_ist = timezone.now().astimezone(IST)
        lead_days = 2 if now_ist.hour >= 20 else 1
        earliest_pickup_date = (now_ist + datetime.timedelta(days=lead_days)).date()

        req_pickup_date = data.get('pickup_date')
        if not req_pickup_date or req_pickup_date < earliest_pickup_date:
            final_pickup_date = earliest_pickup_date
        else:
            final_pickup_date = req_pickup_date

        pin_check = resolve_pincode(data.get('pickup_pincode', ''))
        if not pin_check.get('valid') or not pin_check.get('serviceable', True):
            return Response(
                {'detail': pin_check.get('message', 'Not deliverable: Doorstep pickup is not available in this pincode.')},
                status=status.HTTP_400_BAD_REQUEST
            )

        with transaction.atomic():
            customer_user = request.user if request.user.is_authenticated and request.user.role == 'CUSTOMER' else None
            if not customer_user:
                # Auto-associate to registered customer account if matching phone or email exists
                customer_user = User.objects.filter(phone=data['customer_phone'], role='CUSTOMER').first()
                if not customer_user and data.get('customer_email'):
                    customer_user = User.objects.filter(email__iexact=data['customer_email'].strip(), role='CUSTOMER').first()

            sale = PhoneSale.objects.create(
                customer=customer_user,
                customer_name=data['customer_name'],
                customer_phone=data['customer_phone'],
                alternate_phone=data.get('alternate_phone', ''),
                customer_email=data.get('customer_email', ''),
                variant=variant,
                is_custom_device=is_custom,
                custom_device_name=data.get('custom_device_name', '') or ('Custom Device' if is_custom else ''),
                custom_device_category=data.get('custom_device_category', 'Others') if is_custom else '',
                custom_device_specs=data.get('custom_device_specs', '') if is_custom else '',
                other_defects_notes=custom_notes,
                base_price=base_price,
                estimated_price=estimated_price,
                status='SUBMITTED',
                pickup_address=data['pickup_address'],
                pickup_city=data.get('pickup_city', 'City'),
                pickup_pincode=data['pickup_pincode'],
                pickup_date=final_pickup_date,
                pickup_slot=data.get('pickup_slot', 'Morning (10:00 AM - 1:00 PM)'),
                beneficiary_type=data.get('beneficiary_type', 'UPI'),
                beneficiary_name=data['beneficiary_name'],
                beneficiary_upi_id=data.get('beneficiary_upi_id', ''),
                beneficiary_account_no=data.get('beneficiary_account_no', ''),
                beneficiary_ifsc=data.get('beneficiary_ifsc', ''),
            )
            from apps.accounts.audit_logger import log_audit_event
            log_audit_event(
                'ORDER_CREATED',
                request=request,
                target_user=customer_user,
                target_snapshot={
                    'user_id': getattr(customer_user, 'id', None),
                    'full_name': sale.customer_name,
                    'phone': sale.customer_phone,
                    'email': sale.customer_email,
                    'role': 'CUSTOMER',
                    'sale_code': sale.sale_code,
                    'city': sale.pickup_city,
                    'pincode': sale.pickup_pincode,
                    'estimated_price': float(sale.estimated_price or 0),
                },
                summary=f"Order #{sale.sale_code} booked ({sale.customer_name} · {sale.customer_phone})",
            )

            for opt, amt, custom_t in answers_to_create:
                cat_name = opt.category.name if (opt and opt.category) else 'Initial Health Check'
                PhoneSaleConditionAnswer.objects.create(
                    sale=sale,
                    option=opt,
                    step_name=cat_name,
                    custom_text=custom_t or '',
                    deduction_applied=amt
                )

            # Record per-step custom free-text notes
            if isinstance(custom_step_notes, dict):
                for step_name, note in custom_step_notes.items():
                    if note and str(note).strip():
                        PhoneSaleConditionAnswer.objects.create(
                            sale=sale,
                            option=None,
                            step_name=str(step_name).strip(),
                            custom_text=str(note).strip(),
                            deduction_applied=Decimal('0.00')
                        )

            # Trigger Milestone Notification: Order Submitted
            dev_name = sale.custom_device_name if sale.is_custom_device else (sale.variant.model.name if sale.variant else "Device")
            create_system_notification(
                title=f"Pickup Booked: {dev_name}",
                message=f"Your buyback request for {dev_name} (#{sale.sale_code}) has been confirmed! Scheduled for {sale.pickup_date.strftime('%d %b %Y')}.",
                category='ORDERS',
                recipient=customer_user,
                target_audience='ORDER',
                related_order=sale,
                redirect_route=f"/track?code={sale.sale_code}",
                action_type='VIEW_ORDER'
            )

        return Response(PhoneSaleDetailSerializer(sale).data, status=status.HTTP_201_CREATED)

def _get_sale_instance(pk):
    """Safely retrieves a PhoneSale by UUID or by sale_code without throwing ValidationError"""
    if not pk:
        return None
    pk_str = str(pk).strip()
    try:
        import uuid
        u = uuid.UUID(pk_str)
        sale = PhoneSale.objects.filter(id=u).first()
        if sale:
            return sale
    except (ValueError, TypeError):
        pass

    sale = PhoneSale.objects.filter(sale_code__iexact=pk_str).first()
    if sale:
        return sale
    return None

@api_view(['GET', 'DELETE'])
@permission_classes([AllowAny])
def sale_detail_view(request, pk):
    sale = _get_sale_instance(pk)
    if not sale:
        return Response({'detail': f'Sale order not found for identifier: {pk}'}, status=status.HTTP_404_NOT_FOUND)

    if request.method == 'DELETE':
        user = request.user
        if not (user and user.is_authenticated and getattr(user, 'is_admin_role', False)):
            return Response({'detail': 'Admin access required to delete orders.'}, status=status.HTTP_403_FORBIDDEN)

        sale_code = sale.sale_code
        device_label = (
            sale.custom_device_name
            if (sale.is_custom_device or not sale.variant)
            else f"{sale.variant.model.brand.name} {sale.variant.model.name} ({sale.variant.storage})"
        )
        from apps.accounts.audit_logger import log_audit_event
        log_audit_event(
            'ORDER_DELETED',
            request=request,
            target_user=sale.customer,
            target_snapshot={
                'user_id': sale.customer_id,
                'full_name': sale.customer_name,
                'phone': sale.customer_phone,
                'email': sale.customer_email,
                'role': 'CUSTOMER',
                'sale_code': sale_code,
                'device': device_label,
                'status': sale.status,
                'estimated_price': float(sale.estimated_price or 0),
                'final_price': float(sale.final_price) if sale.final_price is not None else None,
            },
            summary=f"Order #{sale_code} permanently deleted by Admin ({sale.customer_name} · {sale.customer_phone})",
        )
        sale.delete()
        return Response({'success': True, 'deleted': True, 'sale_code': sale_code}, status=status.HTTP_200_OK)

    # Strict Role-based access validation
    user = request.user
    if user.is_authenticated:
        if user.role == 'CUSTOMER':
            is_owner = (
                sale.customer == user or
                (user.phone and sale.customer_phone == user.phone) or
                (user.email and sale.customer_email and sale.customer_email.strip().lower() == user.email.strip().lower())
            )
            if not is_owner:
                return Response({'detail': 'You do not have permission to view this order'}, status=status.HTTP_403_FORBIDDEN)
        elif user.role == 'COLLECTION_AGENT':
            if sale.assigned_agent and sale.assigned_agent != user:
                return Response({'detail': 'This order is assigned to another field agent'}, status=status.HTTP_403_FORBIDDEN)
    else:
        # Unauthenticated guest lookup: verify phone query param if provided
        phone = request.GET.get('phone')
        if phone:
            clean_phone = phone.strip()[-10:]
            clean_sale_phone = (sale.customer_phone or '').strip()[-10:]
            if clean_phone and clean_sale_phone and clean_phone != clean_sale_phone:
                return Response({'detail': 'Phone number does not match this order'}, status=status.HTTP_403_FORBIDDEN)

    serializer = PhoneSaleDetailSerializer(sale, context={'request': request})
    return Response(serializer.data)

@api_view(['POST'])
@permission_classes([AllowAny])
def accept_final_offer_view(request, pk):
    """Customer accepts the revised final offer after inspection"""
    sale = _get_sale_instance(pk)
    if not sale:
        return Response({'detail': f'Sale order not found for identifier: {pk}'}, status=status.HTTP_404_NOT_FOUND)
    if not _verify_sale_actor(request, sale, allow_staff=False):
        return Response({'detail': 'Only the order customer can accept this offer.'}, status=status.HTTP_403_FORBIDDEN)

    if sale.status != 'FINAL_OFFER_SENT':
        return Response({'detail': f'Cannot accept offer in state: {sale.status}'}, status=status.HTTP_400_BAD_REQUEST)

    sale.status = 'CUSTOMER_ACCEPTED'
    now_ist = timezone.now().astimezone(IST)
    audit = f"[{now_ist.strftime('%d %b, %I:%M %p')}] Customer confirmed & accepted final buyback price of ₹{sale.final_price}. Awaiting agent physical device collection."
    sale.admin_notes = (sale.admin_notes + '\n' + audit).strip() if sale.admin_notes else audit
    sale.save()
    return Response({'message': 'Offer accepted successfully', 'status': sale.status, 'sale': PhoneSaleDetailSerializer(sale).data})

@api_view(['POST'])
@permission_classes([IsAuthenticated])
def mark_device_collected_view(request, pk):
    """
    Agent records physical device collection after customer confirmed offer.
    If payment method is CASH:
      - Validates customer cash handover OTP.
      - Automatically marks payment completed on doorstep (NO payout needed to send to Admin).
      - Creates Payment record under CASH with verified OTP reference.
    """
    if not getattr(request.user, 'is_staff_role', False):
        return Response({'detail': 'Staff access required'}, status=status.HTTP_403_FORBIDDEN)

    sale = _get_sale_instance(pk)
    if not sale:
        return Response({'detail': f'Sale order not found for identifier: {pk}'}, status=status.HTTP_404_NOT_FOUND)

    if sale.status not in ['CUSTOMER_ACCEPTED', 'FINAL_OFFER_SENT']:
        return Response({'detail': f'Device cannot be marked collected in status: {sale.status}'}, status=status.HTTP_400_BAD_REQUEST)

    now_ist = timezone.now().astimezone(IST)
    agent_name = getattr(request.user, 'full_name', '') or request.user.username
    is_cash = sale.beneficiary_type == 'CASH'

    if is_cash:
        submitted_otp = (request.data.get('cash_otp') or '').strip()
        expected_otp = (sale.cash_handover_otp or '').strip()
        if not submitted_otp:
            return Response({'detail': 'Customer Cash Handover OTP is required to verify doorstep cash handover.'}, status=status.HTTP_400_BAD_REQUEST)
        if expected_otp and submitted_otp != expected_otp:
            return Response({'detail': 'Invalid OTP. Ask customer for the 4-digit code shown on their tracking screen.'}, status=status.HTTP_400_BAD_REQUEST)

        # Mark cash payment completed and order closed on doorstep
        from apps.payments.models import Payment
        final_amt = sale.final_price or sale.estimated_price

        with transaction.atomic():
            payment, _ = Payment.objects.get_or_create(
                sale=sale,
                defaults={
                    'amount': final_amt,
                    'payment_method': 'CASH',
                    'beneficiary_name': sale.beneficiary_name or sale.customer_name,
                    'utr_number': f"CASH-AGENT-OTP-{sale.sale_code.replace('PHN-', '')}",
                    'payment_proof_base64': 'DOORSTEP_CASH_PAID_VERIFIED_VIA_CUSTOMER_OTP',
                    'admin_notes': f"Cash handed over at doorstep by field agent {agent_name} with customer OTP verification.",
                    'paid_by': request.user,
                    'is_verified': True,
                }
            )

            sale.status = 'PAYMENT_COMPLETED'
            sale.customer_handover_signed = True
            if not sale.final_price:
                sale.final_price = final_amt
            audit = f"[{now_ist.strftime('%d %b, %I:%M %p')}] Physical device collected & cash paid ₹{final_amt} at doorstep by agent {agent_name} (OTP Verified: {submitted_otp}). Bypassed Super Admin payout desk."
            sale.admin_notes = (sale.admin_notes + '\n' + audit).strip() if sale.admin_notes else audit
            sale.save()

            # Trigger Automated Email Receipt (async after transaction commits, if billing enabled)
            from apps.catalog.dev_smtp import is_billing_enabled
            billing_on = is_billing_enabled()
            if billing_on:
                from apps.payments.invoice_generator import dispatch_receipt_email_async
                transaction.on_commit(lambda code=sale.sale_code: dispatch_receipt_email_async(code))

            # Trigger Cash Payout Milestone Notification
            if billing_on:
                create_system_notification(
                    title=f"Cash Handover Done: Send WhatsApp Bill for #{sale.sale_code}",
                    message=f"Cash payment of ₹{final_amt} completed for {sale.customer_name}. Tap to download bill.",
                    category='PAYOUTS',
                    recipient=None,
                    target_audience='ADMINS',
                    related_order=sale,
                    redirect_route=f"/admin/receipt-wa?code={sale.sale_code}",
                    action_type='SEND_WHATSAPP'
                )
            create_system_notification(
                title=f"Cash Handover Verified: ₹{final_amt} Paid",
                message=(
                    f"Cash payment of ₹{final_amt} verified & paid by field agent {agent_name} for order #{sale.sale_code}. Tap to download your bill."
                    if billing_on
                    else f"Cash payment of ₹{final_amt} verified & paid by field agent {agent_name} for order #{sale.sale_code}."
                ),
                category='PAYOUTS',
                recipient=sale.customer,
                target_audience='ORDER',
                related_order=sale,
                redirect_route=f"/track?code={sale.sale_code}",
                action_type='VIEW_BILL' if billing_on else 'VIEW_ORDER'
            )

        return Response({
            'message': 'Cash handover verified! Order marked as PAID and COMPLETED.',
            'status': sale.status,
            'is_cash_settled': True,
            'sale': PhoneSaleDetailSerializer(sale).data
        })
    else:
        # Standard UPI / Bank Transfer handover -> Goes to Super Admin Payout Desk
        sale.status = 'OWNERSHIP_TRANSFERRED'
        sale.customer_handover_signed = True
        audit = f"[{now_ist.strftime('%d %b, %I:%M %p')}] Physical device collected by agent {agent_name}. Device in company custody. Unlocked for Super Admin payout release."
        sale.admin_notes = (sale.admin_notes + '\n' + audit).strip() if sale.admin_notes else audit
        sale.save()

        # 1. Notify Agent (Final notification for the agent on this order)
        try:
            create_system_notification(
                title=f"Pickup Complete: #{sale.sale_code}",
                message=f"Device #{sale.sale_code} collected from {sale.customer_name}. Handover successfully completed.",
                category='ORDERS',
                recipient=request.user if getattr(request.user, 'is_agent_role', False) else sale.assigned_agent,
                target_audience='ORDER',
                related_order=sale,
                redirect_route=f"/orders/{sale.sale_code}",
                action_type='VIEW_ORDER'
            )
        except Exception:
            pass

        # 2. Notify Admin to release payout
        try:
            create_system_notification(
                title=f"Device Collected: #{sale.sale_code} (Release Payout)",
                message=f"{sale.customer_name}'s device collected by {agent_name}. Ready for Super Admin payout release.",
                category='PAYOUTS',
                recipient=None,
                target_audience='ADMINS',
                related_order=sale,
                redirect_route=f"/admin/payouts?code={sale.sale_code}",
                action_type='VIEW_ORDER'
            )
        except Exception:
            pass

        # 3. Notify Customer of device handover
        try:
            create_system_notification(
                title=f"Device Handover Complete: #{sale.sale_code}",
                message=f"Your device #{sale.sale_code} has been received by {agent_name}. Payout is being processed.",
                category='ORDERS',
                recipient=sale.customer,
                target_audience='ORDER',
                related_order=sale,
                redirect_route=f"/track?code={sale.sale_code}",
                action_type='VIEW_ORDER'
            )
        except Exception:
            pass

        return Response({
            'message': 'Device successfully collected! Unlocked for Super Admin online payout release.',
            'status': sale.status,
            'is_cash_settled': False,
            'sale': PhoneSaleDetailSerializer(sale).data
        })

def _verify_sale_actor(request, sale, allow_staff=True):
    """Ensure only an Admin/Agent (when allowed), the order owner, or a caller with matching phone can mutate an order."""
    user = request.user
    if user and user.is_authenticated:
        if allow_staff:
            role = str(getattr(user, 'role', '') or '').upper()
            if role in ['ADMIN', 'SUPER_ADMIN', 'COLLECTION_AGENT', 'AGENT', 'FIELD_AGENT'] or getattr(user, 'is_staff', False):
                return True
        if sale.customer_id == user.id:
            return True
        if user.phone and sale.customer_phone and user.phone.strip() == sale.customer_phone.strip():
            return True
        if user.email and sale.customer_email and user.email.strip().lower() == sale.customer_email.strip().lower():
            return True
        return False
    req_phone = str(request.data.get('customer_phone', '') or '').strip()
    if req_phone and sale.customer_phone and req_phone == sale.customer_phone.strip():
        return True
    return False

@api_view(['POST'])
@permission_classes([AllowAny])
def reject_final_offer_view(request, pk):
    """Customer rejects revised offer (phone returned)"""
    sale = _get_sale_instance(pk)
    if not sale:
        return Response({'detail': f'Sale order not found for identifier: {pk}'}, status=status.HTTP_404_NOT_FOUND)
    if not _verify_sale_actor(request, sale, allow_staff=False):
        return Response({'detail': 'Only the order customer can reject this offer.'}, status=status.HTTP_403_FORBIDDEN)

    sale.status = 'CUSTOMER_REJECTED'
    sale.save()
    return Response({'message': 'Offer rejected. Device return will be initiated.', 'status': sale.status})

@api_view(['POST'])
@permission_classes([AllowAny])
def cancel_order_view(request, pk):
    """Allow customer or admin to cancel a sale order prior to physical collection/payment"""
    sale = _get_sale_instance(pk)
    if not sale:
        return Response({'detail': f'Sale order not found for identifier: {pk}'}, status=status.HTTP_404_NOT_FOUND)
    if not _verify_sale_actor(request, sale):
        return Response({'detail': 'You do not have permission to cancel this order.'}, status=status.HTTP_403_FORBIDDEN)

    non_cancellable = ['CANCELLED', 'PICKED_UP', 'OWNERSHIP_TRANSFERRED', 'PAYMENT_PENDING', 'PAYMENT_COMPLETED']
    if sale.status in non_cancellable:
        if sale.status == 'CANCELLED':
            return Response({'detail': 'This order has already been cancelled.'}, status=status.HTTP_400_BAD_REQUEST)
        return Response({
            'detail': f'Order cannot be cancelled in status: {sale.get_status_display()}. Please contact ZUNO BuyBack support.'
        }, status=status.HTTP_400_BAD_REQUEST)

    if request.user.is_authenticated and request.user.role == 'CUSTOMER':
        is_owner = (
            sale.customer == request.user or
            (request.user.phone and sale.customer_phone == request.user.phone) or
            (request.user.email and sale.customer_email and sale.customer_email.strip().lower() == request.user.email.strip().lower())
        )
        if not is_owner:
            return Response({'detail': 'You do not have permission to cancel this order.'}, status=status.HTTP_403_FORBIDDEN)

    reason = request.data.get('reason', '').strip()
    sale.status = 'CANCELLED'
    now_ist = timezone.now().astimezone(IST)
    audit = f"[{now_ist.strftime('%d %b, %I:%M %p')}] Order cancelled by customer. Reason: {reason or 'No reason specified'}."
    sale.admin_notes = (sale.admin_notes + '\n' + audit).strip() if sale.admin_notes else audit
    sale.save()

    return Response({
        'message': 'Order cancelled successfully.',
        'status': sale.status,
        'sale': PhoneSaleDetailSerializer(sale).data
    }, status=status.HTTP_200_OK)

@api_view(['POST'])
@permission_classes([IsAuthenticated])
def assign_pickup_view(request, pk):
    """Admin or Collection Agent schedules pickup and assigns agent"""
    if not getattr(request.user, 'is_staff_role', False):
        return Response({'detail': 'Staff access required'}, status=status.HTTP_403_FORBIDDEN)

    sale = _get_sale_instance(pk)
    if not sale:
        return Response({'detail': f'Sale order not found for identifier: {pk}'}, status=status.HTTP_404_NOT_FOUND)

    agent_id = request.data.get('agent_id')
    pickup_date = request.data.get('pickup_date')
    pickup_slot = request.data.get('pickup_slot')

    if getattr(request.user, 'is_agent_role', False) and not getattr(request.user, 'is_admin_role', False):
        sale.assigned_agent = request.user
    elif agent_id:
        try:
            agent = User.objects.filter(id=int(agent_id)).first()
            if agent:
                sale.assigned_agent = agent
        except (ValueError, TypeError):
            pass

    # Tomorrow is earliest booking date
    tomorrow = (timezone.now().astimezone(IST) + datetime.timedelta(days=1)).date()

    if pickup_date:
        try:
            if '-' in str(pickup_date):
                parts = str(pickup_date).split('-')
                if len(parts[0]) == 4: # YYYY-MM-DD
                    parsed_d = datetime.date(int(parts[0]), int(parts[1]), int(parts[2]))
                elif len(parts[2]) == 4: # DD-MM-YYYY
                    parsed_d = datetime.date(int(parts[2]), int(parts[1]), int(parts[0]))
                else:
                    parsed_d = datetime.date.fromisoformat(str(pickup_date))
            else:
                parsed_d = datetime.date.fromisoformat(str(pickup_date))
            sale.pickup_date = parsed_d
        except Exception:
            sale.pickup_date = tomorrow
    else:
        if not sale.pickup_date:
            sale.pickup_date = tomorrow

    if pickup_slot:
        sale.pickup_slot = pickup_slot

    sale.status = 'PICKUP_SCHEDULED'
    sale.save()

    # Notify Field Agent of their pickup assignment
    if sale.assigned_agent:
        try:
            create_system_notification(
                title=f"New Pickup Assigned: #{sale.sale_code}",
                message=f"Pickup assigned for {sale.customer_name} at {sale.pickup_address}, {sale.pickup_city} on {sale.pickup_date.strftime('%d %b %Y')} ({sale.pickup_slot}).",
                category='ORDERS',
                recipient=sale.assigned_agent,
                target_audience='ORDER',
                related_order=sale,
                redirect_route=f"/orders/{sale.sale_code}",
                action_type='VIEW_ORDER'
            )
        except Exception:
            pass

    # Notify Customer that pickup is scheduled
    try:
        agent_name = (sale.assigned_agent.get_full_name() or sale.assigned_agent.phone) if sale.assigned_agent else 'Field Executive'
        create_system_notification(
            title=f"Pickup Scheduled: #{sale.sale_code}",
            message=f"Your doorstep collection is confirmed for {sale.pickup_date.strftime('%d %b %Y')} ({sale.pickup_slot}). Agent {agent_name} assigned.",
            category='ORDERS',
            recipient=sale.customer,
            target_audience='ORDER',
            related_order=sale,
            redirect_route=f"/track?code={sale.sale_code}",
            action_type='VIEW_ORDER'
        )
    except Exception:
        pass

    return Response({'message': 'Pickup scheduled successfully', 'sale': PhoneSaleDetailSerializer(sale).data})

@api_view(['POST'])
@permission_classes([IsAuthenticated])
def transfer_ownership_view(request, pk):
    """Agent/Admin records IMEI and physical device handover"""
    if not getattr(request.user, 'is_staff_role', False):
        return Response({'detail': 'Staff access required'}, status=status.HTTP_403_FORBIDDEN)

    sale = _get_sale_instance(pk)
    if not sale:
        return Response({'detail': f'Sale order not found for identifier: {pk}'}, status=status.HTTP_404_NOT_FOUND)

    imei = request.data.get('imei')
    if not imei:
        return Response({'detail': 'Valid IMEI is required'}, status=status.HTTP_400_BAD_REQUEST)

    sale.imei_number = imei
    sale.customer_handover_signed = True
    sale.status = 'OWNERSHIP_TRANSFERRED'
    sale.save()
    return Response({'message': 'Ownership successfully transferred to company', 'sale': PhoneSaleDetailSerializer(sale).data})

@api_view(['POST'])
@permission_classes([IsAuthenticated])
def admin_approve_final_offer_view(request, pk):
    """Admin reviews inspection or order and sets/overrides approved final price"""
    if not getattr(request.user, 'is_admin_role', False):
        return Response({'detail': 'Admin access required'}, status=status.HTTP_403_FORBIDDEN)

    sale = _get_sale_instance(pk)
    if not sale:
        return Response({'detail': f'Sale order not found for identifier: {pk}'}, status=status.HTTP_404_NOT_FOUND)

    if sale.status in ('DEVICE_COLLECTED', 'OWNERSHIP_TRANSFERRED', 'PAYMENT_PENDING', 'PAYMENT_COMPLETED', 'CANCELLED'):
        return Response(
            {'detail': f'Cannot change price when order is {sale.status.replace("_", " ").lower()}'},
            status=status.HTTP_400_BAD_REQUEST,
        )

    approved_price = request.data.get('approved_price')
    if approved_price is None or str(approved_price).strip() == '':
        return Response({'detail': 'Approved price is required'}, status=status.HTTP_400_BAD_REQUEST)

    try:
        new_price = Decimal(str(approved_price))
    except Exception:
        return Response({'detail': 'Invalid approved price format'}, status=status.HTTP_400_BAD_REQUEST)

    if new_price <= 0:
        return Response({'detail': 'Approved price must be greater than zero'}, status=status.HTTP_400_BAD_REQUEST)

    old_price = sale.final_price if sale.final_price is not None else sale.estimated_price
    reason = str(request.data.get('reason') or '').strip()

    sale.final_price = new_price
    sale.status = 'FINAL_OFFER_SENT'

    ist_now = timezone.now().astimezone(datetime.timezone(datetime.timedelta(hours=5, minutes=30)))
    note_line = f"[{ist_now.strftime('%d %b %Y %I:%M %p')}] Admin updated final price: ₹{old_price} -> ₹{new_price}"
    if reason:
        note_line += f" ({reason})"
    sale.admin_notes = f"{sale.admin_notes}\n{note_line}".strip() if sale.admin_notes else note_line
    sale.save()

    # Keep inspection suggested_final_price in sync so Admin & Agent views show the updated price
    inspection = getattr(sale, 'inspection', None)
    if inspection is not None:
        inspection.suggested_final_price = new_price
        inspection.save(update_fields=['suggested_final_price'])

    return Response({'message': 'Final offer updated', 'sale': PhoneSaleDetailSerializer(sale).data})

@api_view(['POST'])
@permission_classes([IsAuthenticated])
def shift_pickup_to_next_day_view(request, pk):
    """Admin or Collection Agent manually shifts an order to tomorrow (or next available day)"""
    if not getattr(request.user, 'is_staff_role', False):
        return Response({'detail': 'Staff access required'}, status=status.HTTP_403_FORBIDDEN)

    sale = _get_sale_instance(pk)
    if not sale:
        return Response({'detail': f'Sale order not found for identifier: {pk}'}, status=status.HTTP_404_NOT_FOUND)

    now_ist = timezone.now().astimezone(IST)
    tomorrow_ist = (now_ist + datetime.timedelta(days=1)).date()

    cur_date = sale.pickup_date or now_ist.date()
    # Shift either to tomorrow or cur_date + 1 day
    new_date = max(tomorrow_ist, cur_date + datetime.timedelta(days=1))
    orig_str = sale.pickup_date.strftime('%d %b %Y') if sale.pickup_date else 'Unscheduled'

    sale.pickup_date = new_date
    sale.pickup_slot = request.data.get('pickup_slot') or 'Morning (10:00 AM - 1:00 PM)'
    if sale.status in ['SUBMITTED', 'INSPECTION_PENDING']:
        sale.status = 'PICKUP_SCHEDULED'

    actor = getattr(request.user, 'full_name', '') or request.user.username
    audit = f"[{now_ist.strftime('%d %b, %I:%M %p')}] Rescheduled from {orig_str} to {new_date.strftime('%d %b %Y')} by {actor}."
    sale.admin_notes = (sale.admin_notes + '\n' + audit).strip() if sale.admin_notes else audit
    sale.save()

    return Response({
        'message': f'Pickup successfully shifted to {new_date.strftime("%d %b %Y")}',
        'sale': PhoneSaleDetailSerializer(sale).data
    })

@api_view(['GET'])
@permission_classes([AllowAny])
def pincode_lookup_view(request):
    """Validates 6-digit PIN code and resolves city/state/serviceability"""
    pincode = request.GET.get('pincode', '')
    res = resolve_pincode(pincode)
    return Response(res, status=status.HTTP_200_OK if res.get('valid') else status.HTTP_400_BAD_REQUEST)

# ================= NOTIFICATIONS ENGINE =================
def create_system_notification(
    title,
    message,
    category='ORDERS',
    recipient=None,
    target_audience='ORDER',
    related_order=None,
    redirect_route='',
    action_type='',
    priority='NORMAL',
    expires_at=None,
    idempotency_key=None,
):
    import logging
    from django.db import transaction
    notif_logger = logging.getLogger('apps.notifications')
    try:
        from apps.catalog.dev_smtp import is_notifications_enabled
        if not is_notifications_enabled():
            return None

        from django.utils import timezone
        from datetime import timedelta

        clean_key = str(idempotency_key).strip()[:128] if idempotency_key else None
        if clean_key:
            existing_keyed = UserNotification.objects.filter(idempotency_key=clean_key).first()
            if existing_keyed:
                return existing_keyed

        # Prevent duplicate/redundant notifications for the same order milestone or recent repeat
        dedup_qs = UserNotification.objects.filter(
            title=title,
            category=category,
            recipient=recipient,
            target_audience=target_audience,
            related_order=related_order,
            action_type=action_type,
        )
        if related_order is not None:
            existing = dedup_qs.order_by('-created_at').first()
            if existing:
                return existing
        else:
            cutoff = timezone.now() - timedelta(minutes=10)
            existing = dedup_qs.filter(is_dismissed=False, created_at__gte=cutoff).order_by('-created_at').first()
            if existing:
                return existing

        with transaction.atomic():
            notif = UserNotification.objects.create(
                title=title,
                message=message,
                category=category,
                recipient=recipient,
                target_audience=target_audience,
                related_order=related_order,
                redirect_route=redirect_route,
                action_type=action_type,
                priority=priority if priority in ('NORMAL', 'HIGH') else 'NORMAL',
                expires_at=expires_at,
                idempotency_key=clean_key,
            )
            from .firebase_push import enqueue_push_for_notification
            transaction.on_commit(lambda n=notif, k=clean_key: enqueue_push_for_notification(n, idempotency_key=k or ''))
        return notif
    except Exception as e:
        notif_logger.error("Failed to create notification: %s", e)
        return None

def _is_admin_user_obj(user):
    if not user or not getattr(user, 'is_authenticated', False):
        return False
    return bool(
        getattr(user, 'is_admin_role', False)
        or getattr(user, 'is_staff', False)
        or getattr(user, 'is_superuser', False)
        or str(getattr(user, 'role', '')).upper() in ['ADMIN', 'SUPER_ADMIN']
    )


def _get_visible_notifications_queryset(user, phone='', category='', target_audience='', search='', date_from='', date_to='', since=None):
    from django.db.models import Q
    from apps.catalog.dev_smtp import is_notifications_enabled
    if not is_notifications_enabled():
        return UserNotification.objects.none()

    role = str(getattr(user, 'role', '') or '').upper() if user else ''
    is_admin = _is_admin_user_obj(user)
    now = timezone.now()

    if user and getattr(user, 'is_authenticated', False):
        q_filter = Q(target_audience='ALL') | Q(recipient=user)
        user_phone = ''.join(filter(str.isdigit, str(getattr(user, 'phone', '') or '')))[-10:]
        if user_phone:
            q_filter |= Q(related_order__customer_phone__endswith=user_phone)
        if is_admin:
            q_filter |= Q(target_audience__in=['CUSTOMERS', 'AGENTS', 'ADMINS'])
        elif role == 'COLLECTION_AGENT':
            q_filter |= Q(target_audience='AGENTS', recipient__isnull=True)
        else:
            q_filter |= Q(target_audience='CUSTOMERS', recipient__isnull=True, related_order__isnull=True)
    else:
        # Guest customers browsing mobile app or web only see public customer-facing alerts (zero order/personal leakage)
        q_filter = Q(target_audience__in=['ALL', 'CUSTOMERS'], recipient__isnull=True, related_order__isnull=True)

    if phone and is_admin:
        norm_phone = ''.join(filter(str.isdigit, str(phone)))[-10:]
        if norm_phone:
            q_filter |= Q(related_order__customer_phone__endswith=norm_phone)

    qs = UserNotification.objects.select_related('related_order').filter(
        q_filter,
        is_dismissed=False,
    ).filter(
        Q(expires_at__isnull=True) | Q(expires_at__gt=now)
    )

    if user and getattr(user, 'is_authenticated', False):
        qs = qs.exclude(user_states__user=user, user_states__is_dismissed=True)
        if not is_admin:
            joined_at = getattr(user, 'date_joined', None)
            if joined_at is not None:
                qs = qs.filter(
                    Q(recipient__isnull=False) | Q(related_order__isnull=False) | Q(created_at__gte=joined_at)
                )

    if category and category.upper() != 'ALL':
        qs = qs.filter(category=category.upper())
    if target_audience and target_audience.upper() != 'ALL_FILTER':
        qs = qs.filter(target_audience=target_audience.upper())
    if search:
        qs = qs.filter(Q(title__icontains=search) | Q(message__icontains=search))
    if date_from:
        qs = qs.filter(created_at__date__gte=date_from)
    if date_to:
        qs = qs.filter(created_at__date__lte=date_to)
    if since is not None:
        qs = qs.filter(updated_at__gte=since)

    return qs.order_by('-created_at').distinct()


def _get_visible_notifications(user, phone='', category='', target_audience='', search='', date_from='', date_to='', since=None, limit=100, offset=0):
    qs = _get_visible_notifications_queryset(
        user,
        phone=phone,
        category=category,
        target_audience=target_audience,
        search=search,
        date_from=date_from,
        date_to=date_to,
        since=since,
    )
    items = list(qs[offset:offset + limit])
    if user and getattr(user, 'is_authenticated', False):
        uid = user.id
        items = [n for n in items if uid not in (n.dismissed_by_user_ids or [])]
    return items


def _is_personal_notification(notif):
    return bool(notif.recipient_id or notif.related_order_id)


def _get_user_states_map(user, notif_ids):
    if not user or not getattr(user, 'is_authenticated', False) or not notif_ids:
        return {}
    from .models import UserNotificationState
    return {
        st.notification_id: st
        for st in UserNotificationState.objects.filter(user=user, notification_id__in=notif_ids)
    }


def _is_notif_read_for_user(notif, user, states_map=None):
    if notif.is_read:
        return True
    if states_map and notif.id in states_map and states_map[notif.id].is_read:
        return True
    if user and getattr(user, 'is_authenticated', False):
        return user.id in (notif.read_by_user_ids or [])
    return False


@api_view(['GET', 'POST'])
@permission_classes([AllowAny])
def notifications_list_view(request):
    """Get active notifications (paginated + incremental sync) or send a broadcast (Admin)."""
    import logging
    from django.utils.dateparse import parse_datetime
    from datetime import timedelta

    if request.method == 'GET':
        from apps.catalog.dev_smtp import is_notifications_enabled, is_billing_enabled
        user = request.user if request.user.is_authenticated else None
        phone = request.GET.get('phone', '').strip()
        category = request.GET.get('category', '').strip()
        target_audience = request.GET.get('target_audience', '').strip()
        search = request.GET.get('search', '').strip()
        date_from = request.GET.get('date_from', '').strip()
        date_to = request.GET.get('date_to', '').strip()
        since_raw = request.GET.get('since', '').strip()
        since_dt = parse_datetime(since_raw) if since_raw else None
        try:
            limit = max(1, min(100, int(request.GET.get('limit', 50))))
        except (TypeError, ValueError):
            limit = 50
        try:
            offset = max(0, int(request.GET.get('offset', 0)))
        except (TypeError, ValueError):
            offset = 0

        enabled = is_notifications_enabled()
        billing_enabled = is_billing_enabled()

        if enabled:
            batch = _get_visible_notifications(
                user,
                phone=phone,
                category=category,
                target_audience=target_audience,
                search=search,
                date_from=date_from,
                date_to=date_to,
                since=since_dt,
                limit=limit + 1,
                offset=offset,
            )
            has_more = len(batch) > limit
            notifs = batch[:limit]
            states_map = _get_user_states_map(user, [n.id for n in notifs])
            unread_count = sum(1 for n in notifs if not _is_notif_read_for_user(n, user, states_map))
        else:
            has_more = False
            notifs = []
            states_map = {}
            unread_count = 0

        return Response({
            'notifications_enabled': enabled,
            'billing_enabled': billing_enabled,
            'unread_count': unread_count,
            'has_more': has_more,
            'next_offset': (offset + limit) if has_more else None,
            'server_time': timezone.now().isoformat(),
            'results': UserNotificationSerializer(
                notifs,
                many=True,
                context={'request': request, 'user_states_map': states_map},
            ).data,
        })

    elif request.method == 'POST':
        if not _is_admin_user_obj(request.user):
            return Response({'detail': 'Admin access required to broadcast notifications'}, status=status.HTTP_403_FORBIDDEN)

        title = request.data.get('title')
        message = request.data.get('message')
        if not title or not message:
            return Response({'detail': 'title and message are required'}, status=status.HTTP_400_BAD_REQUEST)

        target_audience = request.data.get('target_audience', 'ALL')
        category = request.data.get('category', 'SYSTEM')
        redirect_route = request.data.get('redirect_route', '')
        priority = str(request.data.get('priority', 'NORMAL')).upper()
        expires_at = None
        if request.data.get('expires_in_hours'):
            try:
                hrs = max(1, min(720, int(request.data.get('expires_in_hours'))))
                expires_at = timezone.now() + timedelta(hours=hrs)
            except (TypeError, ValueError):
                pass

        notif = create_system_notification(
            title=title,
            message=message,
            category=category,
            target_audience=target_audience,
            redirect_route=redirect_route,
            priority=priority,
            expires_at=expires_at,
        )
        if not notif:
            return Response({'detail': 'Failed to create notification. Please ensure database migrations are applied.'}, status=status.HTTP_500_INTERNAL_SERVER_ERROR)

        logging.getLogger('apps.audit').info(
            "ADMIN_BROADCAST_NOTIFICATION admin_id=%s notif_id=%s audience=%s category=%s",
            request.user.id, notif.id, target_audience, category,
        )
        return Response(UserNotificationSerializer(notif, context={'request': request}).data, status=status.HTTP_201_CREATED)

@api_view(['POST'])
@permission_classes([IsAuthenticated])
def notification_mark_read_view(request, pk):
    from .models import UserNotificationState
    try:
        notif = UserNotification.objects.select_related('related_order').get(pk=pk)
        user = request.user
        if _is_personal_notification(notif):
            is_admin = _is_admin_user_obj(user)
            user_phone = ''.join(filter(str.isdigit, str(getattr(user, 'phone', '') or '')))[-10:]
            order_phone = ''.join(filter(str.isdigit, str(getattr(notif.related_order, 'customer_phone', '') or '')))[-10:] if notif.related_order_id else ''
            is_owner = (notif.recipient_id == user.id) or (user_phone and order_phone and user_phone == order_phone)
            if not (is_admin or is_owner):
                return Response({'detail': 'Not authorized to modify this notification'}, status=status.HTTP_403_FORBIDDEN)
            if not notif.is_read:
                notif.is_read = True
                notif.save(update_fields=['is_read', 'updated_at'])
        else:
            UserNotificationState.objects.update_or_create(
                user=user,
                notification=notif,
                defaults={'is_read': True, 'read_at': timezone.now()},
            )
        return Response({'success': True, 'id': notif.id})
    except UserNotification.DoesNotExist:
        return Response({'detail': 'Notification not found'}, status=status.HTTP_404_NOT_FOUND)


@api_view(['POST'])
@permission_classes([IsAuthenticated])
def notification_dismiss_view(request, pk):
    import logging
    from .models import UserNotificationState
    try:
        notif = UserNotification.objects.select_related('related_order').get(pk=pk)
        user = request.user
        notif_id = notif.id
        is_admin = _is_admin_user_obj(user)
        if is_admin:
            logging.getLogger('apps.audit').info(
                "ADMIN_DELETE_NOTIFICATION admin_id=%s notif_id=%s", user.id, notif_id,
            )
            notif.delete()
        elif _is_personal_notification(notif):
            user_phone = ''.join(filter(str.isdigit, str(getattr(user, 'phone', '') or '')))[-10:]
            order_phone = ''.join(filter(str.isdigit, str(getattr(notif.related_order, 'customer_phone', '') or '')))[-10:] if notif.related_order_id else ''
            is_owner = (notif.recipient_id == user.id) or (user_phone and order_phone and user_phone == order_phone)
            if not is_owner:
                return Response({'detail': 'Not authorized to delete this notification'}, status=status.HTTP_403_FORBIDDEN)
            notif.delete()
        else:
            UserNotificationState.objects.update_or_create(
                user=user,
                notification=notif,
                defaults={'is_dismissed': True, 'dismissed_at': timezone.now()},
            )
        return Response({'success': True, 'id': notif_id})
    except UserNotification.DoesNotExist:
        return Response({'detail': 'Notification not found'}, status=status.HTTP_404_NOT_FOUND)


@api_view(['POST'])
@permission_classes([IsAuthenticated])
def notification_mark_all_read_view(request):
    from .models import UserNotificationState
    user = request.user
    phone = (request.data.get('phone') or request.GET.get('phone') or '').strip() if isinstance(request.data, dict) else ''

    active_notifs = _get_visible_notifications(user, phone, limit=200)
    personal_ids = [n.id for n in active_notifs if _is_personal_notification(n) and not n.is_read]
    if personal_ids:
        UserNotification.objects.filter(id__in=personal_ids).update(is_read=True, updated_at=timezone.now())

    shared_ids = [n.id for n in active_notifs if not _is_personal_notification(n)]
    if shared_ids:
        now = timezone.now()
        existing = set(
            UserNotificationState.objects.filter(user=user, notification_id__in=shared_ids).values_list('notification_id', flat=True)
        )
        missing = [nid for nid in shared_ids if nid not in existing]
        if missing:
            UserNotificationState.objects.bulk_create(
                [UserNotificationState(user=user, notification_id=nid, is_read=True, read_at=now) for nid in missing],
                ignore_conflicts=True,
            )
        if existing:
            UserNotificationState.objects.filter(user=user, notification_id__in=existing, is_read=False).update(
                is_read=True, read_at=now
            )

    return Response({'success': True, 'message': 'All notifications marked as read'})


@api_view(['POST'])
@permission_classes([IsAuthenticated])
def notification_clear_all_view(request):
    import logging
    from .models import UserNotificationState
    user = request.user
    phone = (request.data.get('phone') or request.GET.get('phone') or '').strip() if isinstance(request.data, dict) else ''

    active_notifs = _get_visible_notifications(user, phone, limit=200)
    if _is_admin_user_obj(user):
        all_ids = [n.id for n in active_notifs]
        if all_ids:
            logging.getLogger('apps.audit').info(
                "ADMIN_CLEAR_ALL_NOTIFICATIONS admin_id=%s count=%s", user.id, len(all_ids),
            )
            UserNotification.objects.filter(id__in=all_ids).delete()
    else:
        personal_ids = [n.id for n in active_notifs if _is_personal_notification(n)]
        if personal_ids:
            UserNotification.objects.filter(id__in=personal_ids).delete()
        shared_ids = [n.id for n in active_notifs if not _is_personal_notification(n)]
        if shared_ids:
            now = timezone.now()
            existing = set(
                UserNotificationState.objects.filter(user=user, notification_id__in=shared_ids).values_list('notification_id', flat=True)
            )
            missing = [nid for nid in shared_ids if nid not in existing]
            if missing:
                UserNotificationState.objects.bulk_create(
                    [UserNotificationState(user=user, notification_id=nid, is_dismissed=True, dismissed_at=now) for nid in missing],
                    ignore_conflicts=True,
                )
            if existing:
                UserNotificationState.objects.filter(user=user, notification_id__in=existing, is_dismissed=False).update(
                    is_dismissed=True, dismissed_at=now
                )

    return Response({'success': True, 'message': 'Notifications cleared'})


@api_view(['POST'])
@permission_classes([IsAuthenticated])
def notification_ack_view(request):
    """Marks a batch of notification IDs as read for the authenticated user (cleanup runs in scheduled Celery Beat)."""
    from .models import UserNotificationState
    ids = request.data.get('ids') if isinstance(request.data, dict) else []
    if not isinstance(ids, list):
        ids = []
    clean_ids = [int(i) for i in ids if str(i).isdigit()][:100]
    if clean_ids:
        now = timezone.now()
        visible_ids = {n.id for n in _get_visible_notifications(request.user, limit=200) if n.id in clean_ids}
        for nid in visible_ids:
            UserNotificationState.objects.update_or_create(
                user=request.user,
                notification_id=nid,
                defaults={'is_read': True, 'read_at': now},
            )
    return Response({'success': True, 'acked': len(clean_ids)})


@api_view(['POST', 'DELETE'])
@permission_classes([AllowAny])
@throttle_classes([ScopedRateThrottle])
def fcm_token_view(request):
    """Registers, rotates, toggles, or removes an installation-scoped device FCM push token."""
    from .models import DeviceToken

    token = (request.data.get('token') or request.GET.get('token') or '').strip() if hasattr(request, 'data') else ''
    installation_id = str(
        (request.data.get('installation_id') if isinstance(getattr(request, 'data', None), dict) else '')
        or request.GET.get('installation_id')
        or ''
    ).strip()[:64]
    user = request.user if getattr(request.user, 'is_authenticated', False) else None

    if request.method == 'DELETE':
        if not token and not installation_id:
            return Response({'detail': 'token or installation_id is required'}, status=status.HTTP_400_BAD_REQUEST)
        qs = DeviceToken.objects.all()
        if user is not None:
            qs = qs.filter(user=user)
            if installation_id:
                qs = qs.filter(installation_id=installation_id)
            elif token:
                qs = qs.filter(token=token)
        else:
            if not token:
                return Response({'detail': 'token is required for guest unregister'}, status=status.HTTP_400_BAD_REQUEST)
            qs = qs.filter(user__isnull=True, token=token)
        deleted, _ = qs.delete()
        return Response({'success': True, 'deleted': deleted})

    if not token:
        return Response({'detail': 'token is required'}, status=status.HTTP_400_BAD_REQUEST)

    # Security: NEVER trust unauthenticated phone numbers from request body
    phone = (getattr(user, 'phone', '') or '') if user is not None else ''
    platform = str(request.data.get('platform') or 'android').strip()[:20]
    app_version = str(request.data.get('app_version') or '').strip()[:32]
    raw_enabled = request.data.get('is_enabled', True)
    is_enabled = raw_enabled if isinstance(raw_enabled, bool) else str(raw_enabled).lower() not in ('false', '0', 'no')
    raw_cats = request.data.get('enabled_categories', None)
    enabled_categories = None
    if isinstance(raw_cats, list):
        valid_cats = {'ORDERS', 'PAYOUTS', 'SYSTEM'}
        enabled_categories = [str(c).upper() for c in raw_cats if str(c).upper() in valid_cats]

    # Multi-device safe rotation: only replace older tokens for the SAME installation_id
    if user is not None and installation_id:
        DeviceToken.objects.filter(user=user, installation_id=installation_id).exclude(token=token).delete()

    defaults = {
        'user': user,
        'phone': phone[:20],
        'installation_id': installation_id,
        'platform': platform,
        'app_version': app_version,
        'is_enabled': is_enabled,
    }
    if enabled_categories is not None:
        defaults['enabled_categories'] = enabled_categories

    obj, _ = DeviceToken.objects.update_or_create(token=token, defaults=defaults)
    return Response({
        'success': True,
        'is_enabled': obj.is_enabled,
        'platform': obj.platform,
        'installation_id': obj.installation_id,
        'enabled_categories': obj.enabled_categories,
    })
fcm_token_view.throttle_scope = 'fcm_token'


@api_view(['GET', 'POST'])
@permission_classes([IsAuthenticated])
def notification_preferences_view(request):
    """Get or update per-category notification preferences for the authenticated user's devices."""
    from .models import DeviceToken
    tokens_qs = DeviceToken.objects.filter(user=request.user)
    if request.method == 'GET':
        first = tokens_qs.order_by('-last_seen_at').first()
        cats = (first.enabled_categories if first and first.enabled_categories else ['ORDERS', 'PAYOUTS', 'SYSTEM'])
        return Response({
            'is_enabled': bool(first.is_enabled) if first else True,
            'enabled_categories': cats,
            'active_devices': tokens_qs.filter(is_enabled=True).count(),
        })

    raw_cats = request.data.get('enabled_categories', ['ORDERS', 'PAYOUTS', 'SYSTEM'])
    valid_cats = {'ORDERS', 'PAYOUTS', 'SYSTEM'}
    cats = [str(c).upper() for c in raw_cats if str(c).upper() in valid_cats] if isinstance(raw_cats, list) else ['ORDERS', 'PAYOUTS', 'SYSTEM']
    is_enabled = bool(request.data.get('is_enabled', True))
    tokens_qs.update(enabled_categories=cats, is_enabled=is_enabled)
    return Response({'success': True, 'is_enabled': is_enabled, 'enabled_categories': cats})


@api_view(['GET'])
@permission_classes([IsAuthenticated])
def notification_metrics_view(request):
    """Admin delivery metrics and recent delivery logs (zero PII)."""
    if not _is_admin_user_obj(request.user):
        return Response({'detail': 'Admin access required'}, status=status.HTTP_403_FORBIDDEN)
    from django.db.models import Sum
    from .models import DeviceToken, NotificationDeliveryLog
    from datetime import timedelta

    since = timezone.now() - timedelta(days=7)
    logs_qs = NotificationDeliveryLog.objects.filter(created_at__gte=since)
    agg = logs_qs.aggregate(
        total_targets=Sum('target_count'),
        total_success=Sum('success_count'),
        total_failure=Sum('failure_count'),
    )
    recent_logs = list(
        logs_qs.select_related('notification').order_by('-created_at')[:20].values(
            'id', 'notification_id', 'notification__title', 'status',
            'target_count', 'success_count', 'failure_count', 'attempt',
            'error_summary', 'duration_ms', 'created_at',
        )
    )
    return Response({
        'window_days': 7,
        'active_device_tokens': DeviceToken.objects.filter(is_enabled=True).count(),
        'total_targets': agg['total_targets'] or 0,
        'total_success': agg['total_success'] or 0,
        'total_failure': agg['total_failure'] or 0,
        'recent_logs': recent_logs,
    })


@api_view(['GET'])
@permission_classes([IsAuthenticated])
def admin_global_search_view(request):
    """Fast, lightweight global search across Orders, Customers, Field Agents, and Catalogue Models."""
    if not _is_admin_user_obj(request.user):
        return Response({'detail': 'Admin access required'}, status=status.HTTP_403_FORBIDDEN)

    q_text = (request.GET.get('q') or '').strip()
    if len(q_text) < 2:
        return Response({'sales': [], 'customers': [], 'agents': [], 'models': []})

    from django.db.models import Q
    from django.contrib.auth import get_user_model
    from apps.catalog.models import PhoneModel
    User = get_user_model()

    sales_qs = (
        PhoneSale.objects.select_related('variant__model__brand')
        .filter(
            Q(sale_code__icontains=q_text)
            | Q(customer_name__icontains=q_text)
            | Q(customer_phone__icontains=q_text)
            | Q(imei_number__icontains=q_text)
            | Q(variant__model__name__icontains=q_text)
            | Q(variant__model__brand__name__icontains=q_text)
            | Q(custom_device_name__icontains=q_text)
        )
        .order_by('-created_at')[:6]
    )
    sales_data = []
    for s in sales_qs:
        if s.is_custom_device or not s.variant_id:
            model_name = s.custom_device_name or s.custom_device_category or 'Custom Device'
        else:
            m = getattr(s.variant, 'model', None)
            b = getattr(m, 'brand', None) if m else None
            model_name = f"{getattr(b, 'name', '')} {getattr(m, 'name', '')}".strip() or 'Device'
        sales_data.append({
            'id': s.id,
            'sale_code': s.sale_code,
            'phone_model_name': model_name,
            'customer_name': s.customer_name or 'Customer',
            'customer_phone': s.customer_phone or '',
            'final_price': float(s.final_price) if s.final_price is not None else None,
            'estimated_price': float(s.quoted_price or 0),
            'status': s.status,
        })

    customers_qs = (
        User.objects.filter(role='CUSTOMER')
        .filter(
            Q(full_name__icontains=q_text)
            | Q(phone__icontains=q_text)
            | Q(email__icontains=q_text)
            | Q(city__icontains=q_text)
        )
        .only('id', 'full_name', 'phone', 'email')
        .order_by('-date_joined')[:6]
    )
    customers_data = [
        {'id': c.id, 'full_name': c.full_name or '', 'phone': c.phone or '', 'email': c.email or ''}
        for c in customers_qs
    ]

    agents_qs = (
        User.objects.filter(role='COLLECTION_AGENT')
        .filter(
            Q(full_name__icontains=q_text)
            | Q(phone__icontains=q_text)
            | Q(email__icontains=q_text)
        )
        .only('id', 'full_name', 'phone', 'email')
        .order_by('-date_joined')[:6]
    )
    agents_data = [
        {'id': a.id, 'full_name': a.full_name or '', 'phone': a.phone or '', 'email': a.email or ''}
        for a in agents_qs
    ]

    models_qs = (
        PhoneModel.objects.select_related('brand')
        .filter(Q(name__icontains=q_text) | Q(brand__name__icontains=q_text))
        .only('id', 'name', 'release_year', 'brand__name')
        .order_by('-release_year', 'name')[:6]
    )
    models_data = [
        {
            'id': m.id,
            'name': m.name,
            'brand_name': getattr(m.brand, 'name', '') if m.brand_id else '',
            'release_year': m.release_year,
        }
        for m in models_qs
    ]

    return Response({
        'sales': sales_data,
        'customers': customers_data,
        'agents': agents_data,
        'models': models_data,
    })



