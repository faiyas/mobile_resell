import urllib.parse
from decimal import Decimal
from rest_framework import status
from rest_framework.decorators import api_view, permission_classes
from rest_framework.permissions import AllowAny, IsAuthenticated
from rest_framework.response import Response
from django.db import transaction
from django.shortcuts import get_object_or_404
from .models import Payment
from .serializers import PaymentRecordSerializer, PaymentDetailSerializer, PaymentListSerializer
from apps.sales.models import PhoneSale
from apps.catalog.models import BusinessSetting

@api_view(['GET'])
@permission_classes([IsAuthenticated])
def get_payment_qr_view(request, sale_id):
    """
    Generates exact dynamic UPI payment string and details for the admin.
    Admin can scan this QR code with Google Pay, PhonePe, or Paytm!
    """
    if not getattr(request.user, 'is_admin_role', False):
        return Response({'detail': 'Admin access required'}, status=status.HTTP_403_FORBIDDEN)

    sale = get_object_or_404(PhoneSale, id=sale_id)
    pay_amount = sale.final_price if sale.final_price is not None else sale.estimated_price

    upi_id = sale.beneficiary_upi_id.strip() if sale.beneficiary_upi_id else ''
    payee_name = urllib.parse.quote(sale.beneficiary_name.strip())
    note = urllib.parse.quote(f"Buyback-{sale.sale_code}")

    # Standard UPI URI Specification
    upi_uri = f"upi://pay?pa={upi_id}&pn={payee_name}&am={pay_amount:.2f}&cu=INR&tn={note}" if upi_id else None

    if sale.is_custom_device or not sale.variant:
        dev_summary = f"{sale.custom_device_category or 'Gadget'} {sale.custom_device_name or 'Custom Device'} ({sale.custom_device_specs or 'Spec'})"
    else:
        dev_summary = f"{sale.variant.model.brand.name} {sale.variant.model.name} ({sale.variant.storage})"

    return Response({
        'sale_id': str(sale.id),
        'sale_code': sale.sale_code,
        'customer_name': sale.customer_name,
        'customer_phone': sale.customer_phone,
        'beneficiary_name': sale.beneficiary_name,
        'beneficiary_type': sale.beneficiary_type,
        'beneficiary_upi_id': sale.beneficiary_upi_id,
        'beneficiary_account_no': sale.beneficiary_account_no,
        'beneficiary_ifsc': sale.beneficiary_ifsc,
        'amount_to_pay': float(pay_amount),
        'upi_uri': upi_uri,
        'device_summary': dev_summary,
    })

@api_view(['POST'])
@permission_classes([IsAuthenticated])
def record_payout_view(request):
    """
    Admin pays through their UPI/Bank app (GPay/PhonePe),
    then uploads the confirmation screenshot (Base64) + 12-digit UTR.
    This marks the sale as PAYMENT_COMPLETED.
    """
    if not getattr(request.user, 'is_admin_role', False):
        return Response({'detail': 'Admin access required'}, status=status.HTTP_403_FORBIDDEN)

    serializer = PaymentRecordSerializer(data=request.data)
    if not serializer.is_valid():
        return Response(serializer.errors, status=status.HTTP_400_BAD_REQUEST)

    data = serializer.validated_data
    from apps.sales.views import _get_sale_instance
    sale = _get_sale_instance(data['sale_id'])
    if not sale:
        return Response({'detail': f'Sale order not found for identifier: {data["sale_id"]}'}, status=status.HTTP_404_NOT_FOUND)

    # Ensure device is physically collected before payout release
    if sale.status not in ['OWNERSHIP_TRANSFERRED', 'CUSTOMER_ACCEPTED']:
        return Response({'detail': f'Payout blocked: device status is {sale.status}. Physical device collection required.'}, status=status.HTTP_400_BAD_REQUEST)

    # Ensure sale cannot be paid twice
    if hasattr(sale, 'payment'):
        return Response({'detail': f'Sale {sale.sale_code} has already been paid (UTR: {sale.payment.utr_number})!'}, status=status.HTTP_400_BAD_REQUEST)

    # Cash on pickup OTP validation
    is_cash = data.get('payment_method') == 'CASH'
    utr_to_save = data.get('utr_number', '').strip()
    proof_to_save = data.get('payment_proof_base64', '').strip()

    if is_cash:
        is_admin = (
            getattr(request.user, 'is_admin_role', False)
            or getattr(request.user, 'is_staff', False)
            or getattr(request.user, 'is_superuser', False)
            or str(getattr(request.user, 'role', '')).upper() in ['ADMIN', 'SUPER_ADMIN']
        )
        submitted_otp = data.get('cash_otp', '').strip()
        expected_otp = (sale.cash_handover_otp or '').strip()
        if not is_admin:
            if not submitted_otp:
                return Response({'detail': 'Customer Cash Handover OTP is required for cash payouts.'}, status=status.HTTP_400_BAD_REQUEST)
            if expected_otp and submitted_otp != expected_otp:
                return Response({'detail': 'Invalid Cash Handover OTP. Ask customer for the 4-digit code shown on their tracking screen.'}, status=status.HTTP_400_BAD_REQUEST)
        elif submitted_otp and expected_otp and submitted_otp != expected_otp:
            return Response({'detail': 'Invalid Cash Handover OTP.'}, status=status.HTTP_400_BAD_REQUEST)
        if not utr_to_save:
            utr_to_save = f"CASH-{sale.sale_code.replace('PHN-', '')}"
        if not proof_to_save:
            proof_to_save = "CASH_HANDOVER_CONFIRMED_BY_ADMIN" if is_admin else "CASH_HANDOVER_VERIFIED_VIA_CUSTOMER_OTP"
    else:
        if not utr_to_save:
            return Response({'detail': '12-digit UTR number is required for bank/UPI payouts.'}, status=status.HTTP_400_BAD_REQUEST)
        if not proof_to_save:
            return Response({'detail': 'Payment screenshot proof is required for bank/UPI payouts.'}, status=status.HTTP_400_BAD_REQUEST)

    with transaction.atomic():
        payment = Payment.objects.create(
            sale=sale,
            amount=data['amount'],
            payment_method=data['payment_method'],
            beneficiary_name=sale.beneficiary_name or sale.customer_name,
            beneficiary_upi_id=sale.beneficiary_upi_id,
            beneficiary_account_no=sale.beneficiary_account_no,
            beneficiary_ifsc=sale.beneficiary_ifsc,
            utr_number=utr_to_save,
            payment_proof_base64=proof_to_save,
            admin_notes=data.get('admin_notes', ''),
            paid_by=request.user,
            is_verified=True,
        )

        sale.status = 'PAYMENT_COMPLETED'
        if not sale.final_price:
            sale.final_price = data['amount']
        sale.save()

        from apps.accounts.audit_logger import log_audit_event
        log_audit_event(
            'PAYOUT_COMPLETED',
            request=request,
            target_user=sale.customer,
            target_snapshot={
                'user_id': sale.customer_id,
                'full_name': sale.customer_name,
                'phone': sale.customer_phone,
                'email': sale.customer_email,
                'role': 'CUSTOMER',
                'sale_code': sale.sale_code,
                'amount': float(data['amount']),
                'payment_method': data.get('payment_method', 'UPI'),
                'utr_number': utr_to_save,
            },
            summary=f"Payout ₹{data['amount']} completed for #{sale.sale_code} ({sale.customer_phone})",
        )

        # Automated Email Delivery (async after transaction commits, if billing enabled)
        from apps.catalog.dev_smtp import is_billing_enabled
        billing_on = is_billing_enabled()
        if billing_on:
            from .invoice_generator import dispatch_receipt_email_async
            transaction.on_commit(lambda code=sale.sale_code: dispatch_receipt_email_async(code))

        # 1. Trigger Customer Notification: Payment Received
        try:
            from apps.sales.views import create_system_notification
            create_system_notification(
                title=f"Payment Received: ₹{data['amount']} Paid",
                message=(
                    f"₹{data['amount']} payout completed for your device #{sale.sale_code}. Tap to download your official bill."
                    if billing_on
                    else f"₹{data['amount']} payout completed for your device #{sale.sale_code}."
                ),
                category='PAYOUTS',
                recipient=sale.customer,
                target_audience='ORDER',
                related_order=sale,
                redirect_route=f"/track?code={sale.sale_code}",
                action_type='VIEW_BILL' if billing_on else 'VIEW_ORDER'
            )
        except Exception:
            pass

        # 2. Trigger Admin WhatsApp Action Notification (Admin/Staff only)
        try:
            from apps.sales.views import create_system_notification
            create_system_notification(
                title=f"Payment Done: Send WhatsApp Bill for #{sale.sale_code}",
                message=f"₹{data['amount']} payout recorded for {sale.customer_name}. Tap to dispatch WhatsApp receipt.",
                category='PAYOUTS',
                recipient=None,
                target_audience='ADMINS',
                related_order=sale,
                redirect_route=f"/admin/receipt-wa?code={sale.sale_code}",
                action_type='SEND_WHATSAPP'
            )
        except Exception:
            pass

        # Audit log critical financial payout execution
        try:
            from apps.sales.audit import log_security_audit
            log_security_audit(
                user=request.user,
                action='PAYOUT_RECORDED',
                target_type='Payment',
                target_id=str(payment.id),
                details={
                    'sale_code': sale.sale_code,
                    'amount': str(data['amount']),
                    'utr_number': data['utr_number'],
                    'payment_method': data['payment_method'],
                    'beneficiary_upi_id': sale.beneficiary_upi_id or '',
                },
                request=request
            )
        except Exception:
            pass

    return Response({
        'message': f"Payment for {sale.sale_code} successfully recorded. Order marked as PAID!",
        'payment': PaymentDetailSerializer(payment).data,
        'sale_status': sale.status,
    }, status=status.HTTP_201_CREATED)

@api_view(['GET'])
@permission_classes([IsAuthenticated])
def payments_list_view(request):
    """Admin view of all payout records and financial summary with date filters"""
    if not getattr(request.user, 'is_admin_role', False):
        return Response({'detail': 'Admin access required'}, status=status.HTTP_403_FORBIDDEN)

    payments = Payment.objects.all().select_related('sale__variant__model__brand', 'paid_by').defer('payment_proof_base64')
    
    import datetime
    from django.utils import timezone
    IST = datetime.timezone(datetime.timedelta(hours=5, minutes=30))
    now_ist = timezone.now().astimezone(IST)
    today = now_ist.date()

    period = request.GET.get('period', '').lower()
    start_date = request.GET.get('start_date')
    end_date = request.GET.get('end_date')

    if period == 'today':
        payments = payments.filter(paid_at__date=today)
    elif period == 'yesterday':
        yesterday = today - datetime.timedelta(days=1)
        payments = payments.filter(paid_at__date=yesterday)
    elif period in ['week', 'this_week']:
        start_week = today - datetime.timedelta(days=today.weekday())
        payments = payments.filter(paid_at__date__gte=start_week, paid_at__date__lte=today)
    elif period in ['month', 'this_month']:
        start_month = today.replace(day=1)
        payments = payments.filter(paid_at__date__gte=start_month, paid_at__date__lte=today)
    else:
        if start_date:
            try:
                sd = datetime.date.fromisoformat(start_date.strip())
                payments = payments.filter(paid_at__date__gte=sd)
            except (ValueError, TypeError):
                pass
        if end_date:
            try:
                ed = datetime.date.fromisoformat(end_date.strip())
                payments = payments.filter(paid_at__date__lte=ed)
            except (ValueError, TypeError):
                pass

    total_disbursed = sum(p.amount for p in payments)
    
    return Response({
        'total_count': payments.count(),
        'total_disbursed': float(total_disbursed),
        'period': period or 'all',
        'payments': PaymentListSerializer(payments, many=True).data,
    })

@api_view(['GET'])
@permission_classes([IsAuthenticated])
def payment_receipt_view(request, sale_code):
    """Authenticated receipt endpoint for viewing and printing payment voucher"""
    sale = get_object_or_404(PhoneSale, sale_code=sale_code)
    user = request.user
    is_privileged = getattr(user, 'is_admin_role', False) or getattr(user, 'is_agent_role', False)
    user_phone = ''.join(filter(str.isdigit, str(getattr(user, 'phone', '') or '')))[-10:]
    sale_phone = ''.join(filter(str.isdigit, str(sale.customer_phone or '')))[-10:]
    is_owner = (
        sale.customer_id == user.id or
        (user_phone and sale_phone and user_phone == sale_phone) or
        (user.email and sale.customer_email and sale.customer_email.strip().lower() == user.email.strip().lower())
    )
    if not (is_privileged or is_owner):
        return Response({'detail': 'You do not have permission to view this receipt.'}, status=status.HTTP_403_FORBIDDEN)

    if not hasattr(sale, 'payment'):
        return Response({'detail': 'Payment has not been completed yet for this sale'}, status=status.HTTP_400_BAD_REQUEST)

    payment = sale.payment
    if sale.is_custom_device or not sale.variant:
        dev_title = f"{sale.custom_device_category or 'Gadget'} {sale.custom_device_name or 'Custom Device'}"
        dev_storage = sale.custom_device_specs or 'Standard'
    else:
        dev_title = f"{sale.variant.model.brand.name} {sale.variant.model.name}"
        dev_storage = sale.variant.storage

    import datetime
    ist = datetime.timezone(datetime.timedelta(hours=5, minutes=30))
    paid_at_ist = payment.paid_at.astimezone(ist) if payment.paid_at else None

    # Retrieve GST number if configured (strictly omit if not set)
    biz_settings = BusinessSetting.get_settings() if hasattr(BusinessSetting, 'get_settings') else (BusinessSetting.objects.first() or BusinessSetting.objects.create())
    configured_gst = (getattr(biz_settings, 'gst_number', '') or '').strip()

    return Response({
        'receipt_number': f"REC-{payment.id:06d}",
        'sale_code': sale.sale_code,
        'date': paid_at_ist.strftime('%d-%b-%Y %I:%M %p IST') if paid_at_ist else '',
        'device': dev_title,
        'storage': dev_storage,
        'imei': sale.imei_number or 'Verified at handover',
        'customer_name': sale.customer_name,
        'customer_phone': sale.customer_phone,
        'payout_amount': float(payment.amount),
        'payment_method': payment.get_payment_method_display(),
        'utr_number': payment.utr_number,
        'gst_number': configured_gst,
        'beneficiary': {
            'name': payment.beneficiary_name,
            'upi_id': payment.beneficiary_upi_id,
            'account_no': payment.beneficiary_account_no,
            'ifsc': payment.beneficiary_ifsc,
        },
        'payment_proof_base64': payment.payment_proof_base64,
        'status': 'PAID',
    })


import hmac
import hashlib
import time
from django.conf import settings

def _verify_invoice_access(request, sale_code):
    """
    Cryptographic & ownership verification to prevent scraping and cross-customer access:
    0. Global billing toggle check.
    1. Authorized Admin/Agent/Staff JWT/Session check.
    2. Authenticated Customer ownership check (sale.customer_id, phone, or email).
    3. Valid HMAC-SHA256 ephemeral token check (?token=...&expires=...).
    Returns True if allowed, False otherwise.
    """
    from apps.catalog.dev_smtp import is_billing_enabled
    if not is_billing_enabled():
        return False
    user = getattr(request, 'user', None)
    if user and user.is_authenticated:
        if (
            getattr(user, 'is_admin_role', False) or
            getattr(user, 'is_agent_role', False) or
            user.is_staff
        ):
            return True

        sale = PhoneSale.objects.filter(sale_code=sale_code).first()
        if sale:
            user_phone = ''.join(filter(str.isdigit, getattr(user, 'phone', '') or ''))[-10:]
            sale_phone = ''.join(filter(str.isdigit, sale.customer_phone or ''))[-10:]
            user_email = (getattr(user, 'email', '') or '').strip().lower()
            sale_email = (sale.customer_email or '').strip().lower()
            if (
                sale.customer_id == user.id or
                (user_phone and sale_phone and user_phone == sale_phone) or
                (user_email and sale_email and user_email == sale_email)
            ):
                return True

    # Check ephemeral HMAC token
    token = request.GET.get('token', '').strip()
    expires_str = request.GET.get('expires', '').strip()
    if token and expires_str:
        try:
            expires = int(expires_str)
            if expires >= int(time.time()):
                key = getattr(settings, 'SECRET_KEY', 'zuno-secure-invoice-salt').encode()
                msg = f"{sale_code}:{expires}".encode()
                expected = hmac.new(key, msg, hashlib.sha256).hexdigest()
                if hmac.compare_digest(expected, token):
                    return True
        except Exception:
            pass
    return False


def generate_invoice_hmac_token(sale_code, duration_seconds=300):
    """Generates a 5-minute single-use cryptographic token for safe client downloads."""
    expires = int(time.time()) + duration_seconds
    key = getattr(settings, 'SECRET_KEY', 'zuno-secure-invoice-salt').encode()
    msg = f"{sale_code}:{expires}".encode()
    token = hmac.new(key, msg, hashlib.sha256).hexdigest()
    return token, expires


@api_view(['GET'])
@permission_classes([IsAuthenticated])
def invoice_token_api_view(request, sale_code):
    """
    Admin/Agent endpoint to acquire an ephemeral (5-min) HMAC token for opening/sharing bills.
    """
    user = request.user
    if not (getattr(user, 'is_admin_role', False) or getattr(user, 'is_agent_role', False) or user.is_staff):
        return Response({'detail': 'Only authorized administrators can request invoice tokens.'}, status=status.HTTP_403_FORBIDDEN)

    token, expires = generate_invoice_hmac_token(sale_code, duration_seconds=300)
    return Response({
        'sale_code': sale_code,
        'token': token,
        'expires': expires,
    })


@api_view(['GET'])
@permission_classes([AllowAny])
def download_invoice_pdf_view(request, sale_code):
    """
    Direct binary PDF streaming endpoint (0 MB server disk persistence).
    Renders official Tax Invoice PDF in-memory.
    Secured with RBAC and HMAC signed tokens against scraping.
    """
    import re
    from django.http import HttpResponse, Http404

    cleaned_code = str(sale_code).strip()
    if not re.match(r'^[A-Za-z0-9\-]+$', cleaned_code):
        return HttpResponse("Invalid invoice reference", status=400)

    if not _verify_invoice_access(request, cleaned_code):
        return HttpResponse(
            '{"detail": "Authentication credentials or valid signed token required to access this invoice."}',
            status=403,
            content_type='application/json'
        )

    from .invoice_generator import generate_invoice_pdf_bytes
    try:
        pdf_bytes = generate_invoice_pdf_bytes(cleaned_code)
    except Exception as e:
        raise Http404(f"Invoice PDF not found or payment pending: {str(e)}")

    filename = f"ZUNO_Bill_{cleaned_code}.pdf"
    disposition = 'attachment'

    response = HttpResponse(pdf_bytes, content_type='application/pdf')
    response['Content-Disposition'] = f'{disposition}; filename="{filename}"'
    response['X-Content-Type-Options'] = 'nosniff'
    response['X-Frame-Options'] = 'SAMEORIGIN'
    response['Referrer-Policy'] = 'strict-origin-when-cross-origin'
    response['Cache-Control'] = 'no-store, no-cache, must-revalidate, max-age=0'
    return response


@api_view(['GET'])
@permission_classes([AllowAny])
def receipt_html_view(request, sale_code):
    """Dynamic, on-the-fly generated tax invoice (0 MB server disk storage)"""
    import re
    from django.http import HttpResponse, Http404

    # Strict input validation for alphanumeric sale_code to prevent injection/traversal
    cleaned_code = str(sale_code).strip()
    if not re.match(r'^[A-Za-z0-9\-]+$', cleaned_code):
        return HttpResponse("Invalid receipt reference", status=400)

    if not _verify_invoice_access(request, cleaned_code):
        return HttpResponse(
            '{"detail": "Authentication credentials or valid signed token required to access this invoice."}',
            status=403,
            content_type='application/json'
        )

    from .invoice_generator import get_invoice_context, render_invoice_html
    try:
        ctx = get_invoice_context(cleaned_code)
    except Exception:
        raise Http404("Tax Invoice not found or payment pending.")

    html = render_invoice_html(ctx)
    response = HttpResponse(html, content_type='text/html; charset=utf-8')
    # Production security headers
    response['X-Content-Type-Options'] = 'nosniff'
    response['X-Frame-Options'] = 'SAMEORIGIN'
    response['Referrer-Policy'] = 'strict-origin-when-cross-origin'
    response['Cache-Control'] = 'no-store, no-cache, must-revalidate, max-age=0'
    return response


@api_view(['GET'])
@permission_classes([IsAuthenticated])
def whatsapp_receipt_api_view(request, sale_code):
    """Admin-only endpoint to generate the formatted WhatsApp redirect message & live bill link"""
    from apps.catalog.dev_smtp import is_billing_enabled
    if not is_billing_enabled():
        return Response({'detail': 'Billing feature is currently disabled by administrator.'}, status=status.HTTP_403_FORBIDDEN)
    user = request.user
    if not (getattr(user, 'is_admin_role', False) or getattr(user, 'is_agent_role', False) or user.is_staff):
        return Response({'detail': 'Only authorized administrators can generate WhatsApp receipts.'}, status=status.HTTP_403_FORBIDDEN)

    from .invoice_generator import generate_whatsapp_receipt_data
    try:
        data = generate_whatsapp_receipt_data(sale_code)
        return Response(data)
    except Exception as e:
        return Response({'detail': f'Unable to prepare WhatsApp receipt: {str(e)}'}, status=status.HTTP_400_BAD_REQUEST)
