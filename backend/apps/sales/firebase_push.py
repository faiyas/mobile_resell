import os
import threading
from django.conf import settings
from django.db.models import Q

_firebase_lock = threading.Lock()
_firebase_app = None
_firebase_init_attempted = False


def _resolve_credentials_path():
    env_path = os.environ.get('FIREBASE_SERVICE_ACCOUNT_PATH', '').strip()
    candidates = [
        env_path,
        os.path.join(settings.BASE_DIR, 'firebase-service-account.json'),
        '/etc/zuno/firebase-service-account.json',
    ]
    for path in candidates:
        if path and os.path.isfile(path):
            return path
    return ''


def _get_firebase_app():
    global _firebase_app, _firebase_init_attempted
    if _firebase_app is not None:
        return _firebase_app
    if _firebase_init_attempted:
        return None
    with _firebase_lock:
        if _firebase_app is not None:
            return _firebase_app
        if _firebase_init_attempted:
            return None
        _firebase_init_attempted = True
        cred_path = _resolve_credentials_path()
        if not cred_path:
            return None
        try:
            import firebase_admin
            from firebase_admin import credentials

            if firebase_admin._apps:
                _firebase_app = firebase_admin.get_app()
            else:
                cred = credentials.Certificate(cred_path)
                _firebase_app = firebase_admin.initialize_app(cred)
            return _firebase_app
        except Exception as e:
            print(f"[FCM] Firebase init failed: {e}")
            return None


def _resolve_target_tokens(notif):
    from .models import DeviceToken

    base_qs = DeviceToken.objects.filter(is_enabled=True).exclude(token='')
    if notif.target_audience == 'ALL':
        return list(base_qs.values_list('token', flat=True).distinct())

    q = Q()
    has_condition = False

    if notif.recipient_id:
        q |= Q(user_id=notif.recipient_id)
        has_condition = True

    if notif.related_order_id:
        order = notif.related_order
        if getattr(order, 'customer_id', None):
            q |= Q(user_id=order.customer_id)
            has_condition = True
        order_phone = (getattr(order, 'customer_phone', '') or '').strip()
        if order_phone:
            digits = ''.join(ch for ch in order_phone if ch.isdigit())
            last10 = digits[-10:] if len(digits) >= 10 else digits
            if last10:
                q |= Q(phone__endswith=last10)
            else:
                q |= Q(phone=order_phone)
            has_condition = True

    audience = (notif.target_audience or '').upper()
    if audience == 'ADMINS':
        q |= Q(user__role__in=['ADMIN', 'SUPER_ADMIN'])
        has_condition = True
    elif audience == 'AGENTS' and not notif.recipient_id:
        q |= Q(user__role='COLLECTION_AGENT')
        has_condition = True
    elif audience == 'CUSTOMERS' and not notif.recipient_id:
        q |= Q(user__role='CUSTOMER') | Q(user__isnull=True)
        has_condition = True

    if not has_condition:
        return []

    return list(base_qs.filter(q).values_list('token', flat=True).distinct())


def _dispatch_multicast(tokens, payload_data, title, body):
    app = _get_firebase_app()
    if app is None or not tokens:
        return
    try:
        from firebase_admin import messaging
        from .models import DeviceToken

        # FCM multicast supports up to 500 tokens per batch
        for idx in range(0, len(tokens), 500):
            batch = tokens[idx:idx + 500]
            msg = messaging.MulticastMessage(
                tokens=batch,
                notification=messaging.Notification(
                    title=title,
                    body=body,
                ),
                data=payload_data,
                android=messaging.AndroidConfig(
                    priority='high',
                    notification=messaging.AndroidNotification(
                        channel_id='zuno_high_importance',
                        sound='default',
                    ),
                ),
                apns=messaging.APNSConfig(
                    payload=messaging.APNSPayload(
                        aps=messaging.Aps(sound='default')
                    )
                ),
            )
            response = messaging.send_each_for_multicast(msg, app=app)
            if response.failure_count > 0:
                invalid_tokens = []
                for pos, send_res in enumerate(response.responses):
                    if not send_res.success and send_res.exception is not None:
                        err_name = type(send_res.exception).__name__
                        err_msg = str(send_res.exception)
                        if 'Unregistered' in err_name or 'not found' in err_msg.lower() or 'invalid' in err_msg.lower():
                            invalid_tokens.append(batch[pos])
                if invalid_tokens:
                    DeviceToken.objects.filter(token__in=invalid_tokens).delete()
    except Exception as e:
        print(f"[FCM] Multicast dispatch error: {e}")


def send_push_for_notification(notif):
    """Dispatches an FCM push only when notifications are enabled globally and to matching enabled devices."""
    if notif is None:
        return
    try:
        from apps.catalog.dev_smtp import is_notifications_enabled
        if not is_notifications_enabled():
            return

        tokens = _resolve_target_tokens(notif)
        if not tokens:
            return

        sale_code = ''
        if notif.related_order_id:
            sale_code = getattr(notif.related_order, 'sale_code', '') or ''

        payload_data = {
            'notification_id': str(notif.id),
            'category': str(notif.category or 'ORDERS'),
            'sale_code': str(sale_code),
            'redirect_route': str(notif.redirect_route or ''),
            'action_type': str(notif.action_type or ''),
            'target_audience': str(notif.target_audience or 'ORDER'),
        }

        t = threading.Thread(
            target=_dispatch_multicast,
            args=(tokens, payload_data, str(notif.title or 'ZUNO BuyBack'), str(notif.message or '')),
            daemon=True,
        )
        t.start()
    except Exception as e:
        print(f"[FCM] Failed to queue push: {e}")
