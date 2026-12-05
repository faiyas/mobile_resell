import hashlib
import json
import time
from django.core.cache import cache
from django.db.models.signals import post_delete, post_save

_TTL = 86400
_SIGNALS_REGISTERED = False


def _get_or_init_stamp(key: str) -> int:
    val = cache.get(key)
    if val is None:
        val = int(time.time() * 1000) % 100000000
        cache.set(key, val, _TTL)
    return int(val)


def _bump_key(key: str) -> int:
    try:
        return cache.incr(key)
    except Exception:
        nxt = _get_or_init_stamp(key) + 1
        cache.set(key, nxt, _TTL)
        return nxt


def bump_domain_stamp(domain: str, user_ids=None, include_admin: bool = True):
    """Bumps lightweight RAM sync stamps for targeted users and admins."""
    if include_admin:
        _bump_key(f'ZUNO_stamp_{domain}_admin')
    if user_ids:
        for uid in set(user_ids):
            if uid:
                _bump_key(f'ZUNO_stamp_{domain}_u{int(uid)}')


def get_user_sync_stamps(user) -> dict:
    """Returns O(1) RAM-cached sync stamps scoped to the authenticated user role."""
    is_admin = bool(getattr(user, 'is_superuser', False) or getattr(user, 'role', '') in ('ADMIN', 'SUPER_ADMIN'))
    uid = user.id

    cat_versions = cache.get('ZUNO_catalog_versions')
    if isinstance(cat_versions, dict):
        catalog_v = sum(int(v) for v in cat_versions.values() if isinstance(v, (int, float)))
    else:
        catalog_v = _get_or_init_stamp('ZUNO_stamp_catalog_global')

    scope = 'admin' if is_admin else f'u{uid}'
    return {
        'catalog_v': catalog_v,
        'orders_v': _get_or_init_stamp(f'ZUNO_stamp_orders_{scope}'),
        'inspections_v': _get_or_init_stamp(f'ZUNO_stamp_inspections_{scope}'),
        'payouts_v': _get_or_init_stamp(f'ZUNO_stamp_payouts_{scope}'),
        'profile_v': _get_or_init_stamp(f'ZUNO_stamp_profile_u{uid}'),
        'notif_v': _get_or_init_stamp(f'ZUNO_stamp_notif_u{uid}') + _get_or_init_stamp('ZUNO_stamp_notif_global'),
    }


def compute_stamp_etag(stamps: dict) -> str:
    raw = json.dumps(stamps, sort_keys=True)
    digest = hashlib.md5(raw.encode('utf-8')).hexdigest()[:16]
    return f'W/"{digest}"'


def register_sync_signals():
    global _SIGNALS_REGISTERED
    if _SIGNALS_REGISTERED:
        return
    _SIGNALS_REGISTERED = True

    from apps.accounts.models import User
    from apps.sales.models import PhoneSale, UserNotification, UserNotificationState
    from apps.inspections.models import DeviceInspection
    from apps.payments.models import Payment

    def _on_sale_change(sender, instance, **kwargs):
        bump_domain_stamp('orders', [instance.customer_id, instance.assigned_agent_id])

    def _on_inspection_change(sender, instance, **kwargs):
        sale = getattr(instance, 'sale', None)
        uids = [getattr(sale, 'customer_id', None), getattr(sale, 'assigned_agent_id', None)]
        bump_domain_stamp('inspections', uids)
        bump_domain_stamp('orders', uids)

    def _on_payment_change(sender, instance, **kwargs):
        sale = getattr(instance, 'sale', None)
        uids = [getattr(sale, 'customer_id', None), getattr(sale, 'assigned_agent_id', None)]
        bump_domain_stamp('payouts', uids)
        bump_domain_stamp('orders', uids)

    def _on_user_change(sender, instance, **kwargs):
        bump_domain_stamp('profile', [instance.id], include_admin=False)

    def _on_notif_change(sender, instance, **kwargs):
        target_uid = getattr(instance, 'user_id', None)
        if target_uid:
            bump_domain_stamp('notif', [target_uid], include_admin=False)
        else:
            _bump_key('ZUNO_stamp_notif_global')

    for sig in (post_save, post_delete):
        sig.connect(_on_sale_change, sender=PhoneSale, weak=False)
        sig.connect(_on_inspection_change, sender=DeviceInspection, weak=False)
        sig.connect(_on_payment_change, sender=Payment, weak=False)

    post_save.connect(_on_user_change, sender=User, weak=False)
    post_save.connect(_on_notif_change, sender=UserNotification, weak=False)
    post_save.connect(_on_notif_change, sender=UserNotificationState, weak=False)
