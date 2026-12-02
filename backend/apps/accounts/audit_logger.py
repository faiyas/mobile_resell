def infer_request_source(request) -> str:
    """Infers whether a request originated from MOBILE_APP, WEB, or SYSTEM."""
    if request is None:
        return 'SYSTEM'
    try:
        ua = str(request.META.get('HTTP_USER_AGENT', '') or '').lower()
        origin = str(request.META.get('HTTP_ORIGIN', '') or '').lower()
        if 'dart' in ua or 'flutter' in ua or 'okhttp' in ua:
            return 'MOBILE_APP'
        if origin or 'mozilla' in ua or 'chrome' in ua or 'safari' in ua:
            return 'WEB'
    except Exception:
        pass
    return 'MOBILE_APP'


def snapshot_user_details(user) -> dict:
    """Captures a user's full profile + orders/payouts summary (used before deletion/anonymization)."""
    if not user:
        return {}
    snap = {
        'user_id': getattr(user, 'id', None),
        'full_name': getattr(user, 'full_name', '') or '',
        'phone': getattr(user, 'phone', '') or '',
        'email': '' if '@zuno.internal' in str(getattr(user, 'email', '') or '') else (getattr(user, 'email', '') or ''),
        'role': getattr(user, 'role', '') or '',
        'default_address': getattr(user, 'default_address', '') or '',
        'city': getattr(user, 'city', '') or '',
        'pincode': getattr(user, 'pincode', '') or '',
        'default_upi_id': getattr(user, 'default_upi_id', '') or '',
    }
    try:
        from django.db.models import Q, Sum
        from apps.sales.models import PhoneSale
        q = Q(customer=user)
        if snap['phone']:
            q |= Q(customer_phone=snap['phone'])
        orders = PhoneSale.objects.filter(q)
        snap['orders_count'] = orders.count()
        completed = orders.filter(status__in=['OWNERSHIP_TRANSFERRED', 'PAYMENT_COMPLETED'])
        snap['completed_orders_count'] = completed.count()
        total_val = completed.aggregate(Sum('final_price'))['final_price__sum']
        snap['total_payout_value'] = float(total_val or 0)
        snap['recent_sale_codes'] = list(orders.order_by('-created_at').values_list('sale_code', flat=True)[:5])
    except Exception:
        pass
    return snap


def log_audit_event(
    event_type: str,
    *,
    request=None,
    actor=None,
    target_user=None,
    target_snapshot: dict = None,
    summary: str = '',
    details: dict = None,
    source: str = None,
):
    """Safely writes an AuditLog entry without ever interrupting primary business flows."""
    try:
        from .models import AuditLog

        actor_user = actor or (getattr(request, 'user', None) if request else None)
        if actor_user is not None and not getattr(actor_user, 'is_authenticated', False):
            actor_user = None

        snap = dict(target_snapshot or {})
        if target_user is not None and not snap:
            snap = snapshot_user_details(target_user)

        t_email = snap.get('email') or ('' if '@zuno.internal' in str(getattr(target_user, 'email', '') or '') else (getattr(target_user, 'email', '') or ''))
        t_phone = snap.get('phone') or (getattr(target_user, 'phone', '') if target_user else '')
        t_name = snap.get('full_name') or (getattr(target_user, 'full_name', '') if target_user else '')
        t_role = snap.get('role') or (getattr(target_user, 'role', '') if target_user else '')
        t_id = snap.get('user_id') or (getattr(target_user, 'id', None) if target_user else None)

        merged_details = dict(snap)
        if details:
            merged_details.update(details)

        AuditLog.objects.create(
            event_type=event_type,
            actor_user_id=getattr(actor_user, 'id', None) if actor_user else None,
            actor_phone=getattr(actor_user, 'phone', '') or '' if actor_user else '',
            actor_name=getattr(actor_user, 'full_name', '') or '' if actor_user else '',
            actor_role=getattr(actor_user, 'role', '') or '' if actor_user else '',
            target_user_id=t_id,
            target_phone=str(t_phone or '')[:32],
            target_email=str(t_email or '')[:255],
            target_name=str(t_name or '')[:150],
            target_role=str(t_role or '')[:32],
            source=source or infer_request_source(request),
            summary=str(summary or '')[:255],
            details_json=merged_details,
        )
    except Exception:
        pass
