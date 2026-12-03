import json
import logging
import os
import threading
import time
from django.conf import settings
from django.db.models import Q

logger = logging.getLogger('apps.notifications')

_firebase_lock = threading.Lock()
_firebase_app = None
_firebase_init_attempted = False


def _resolve_credentials():
    """Resolves Firebase credentials from env JSON, env path, /etc/zuno, or local dev file."""
    raw_json = os.environ.get('FIREBASE_SERVICE_ACCOUNT_JSON', '').strip()
    if raw_json:
        try:
            return ('json', json.loads(raw_json))
        except Exception as e:
            logger.error("Invalid FIREBASE_SERVICE_ACCOUNT_JSON: %s", e)

    env_path = os.environ.get('FIREBASE_SERVICE_ACCOUNT_PATH', '').strip()
    candidates = [
        env_path,
        '/etc/zuno/firebase-service-account.json',
    ]
    if getattr(settings, 'DEBUG', False) or getattr(settings, 'ENVIRONMENT', '') == 'development':
        candidates.append(os.path.join(settings.BASE_DIR, 'firebase-service-account.json'))
    else:
        # Backward-compatible fallback if not yet moved to /etc/zuno, with warning
        candidates.append(os.path.join(settings.BASE_DIR, 'firebase-service-account.json'))

    for path in candidates:
        if path and os.path.isfile(path):
            if path.startswith(str(settings.BASE_DIR)) and not getattr(settings, 'DEBUG', False):
                logger.warning("Using in-repo firebase-service-account.json; move to /etc/zuno/ or FIREBASE_SERVICE_ACCOUNT_JSON.")
            return ('path', path)
    return (None, None)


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
        kind, value = _resolve_credentials()
        if not kind:
            return None
        try:
            import firebase_admin
            from firebase_admin import credentials

            if firebase_admin._apps:
                _firebase_app = firebase_admin.get_app()
            else:
                cred = credentials.Certificate(value)
                _firebase_app = firebase_admin.initialize_app(cred)
            return _firebase_app
        except Exception as e:
            logger.error("Firebase init failed: %s", e)
            return None


def _resolve_target_tokens(notif):
    from .models import DeviceToken

    base_qs = DeviceToken.objects.filter(is_enabled=True).exclude(token='')
    category = str(notif.category or 'ORDERS').upper()

    if notif.target_audience == 'ALL':
        tokens_qs = base_qs
    else:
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
        tokens_qs = base_qs.filter(q)

    # Respect per-device category opt-outs (empty list = all categories enabled)
    selected = []
    seen = set()
    for row in tokens_qs.values('token', 'enabled_categories'):
        tok = row['token']
        if tok in seen:
            continue
        cats = row.get('enabled_categories') or []
        if cats and category not in [str(c).upper() for c in cats]:
            continue
        seen.add(tok)
        selected.append(tok)
    return selected


def build_fcm_data_payload(notif):
    """Versioned v2 payload contract with backward-compatible v1 camelCase aliases (zero PII)."""
    sale_code = ''
    if notif.related_order_id:
        sale_code = getattr(notif.related_order, 'sale_code', '') or ''
    action_url = str(notif.redirect_route or sale_code or '')
    return {
        'schema_version': '2',
        # Canonical v2 snake_case keys
        'notification_id': str(notif.id),
        'category': str(notif.category or 'ORDERS'),
        'sale_code': str(sale_code),
        'redirect_route': str(notif.redirect_route or ''),
        'action_type': str(notif.action_type or ''),
        'target_audience': str(notif.target_audience or 'ORDER'),
        'priority': str(getattr(notif, 'priority', 'NORMAL') or 'NORMAL'),
        'recipient_id': str(notif.recipient_id or ''),
        'expires_at': notif.expires_at.isoformat() if getattr(notif, 'expires_at', None) else '',
        # Backward-compatible v1 aliases for older installed apps
        'id': f'remote_{notif.id}',
        'actionType': str(notif.action_type or ''),
        'actionUrl': action_url,
    }


def dispatch_push_sync(notif, attempt=1, idempotency_key=''):
    """Synchronously dispatches FCM multicast, records NotificationDeliveryLog, and cleans invalid tokens."""
    from .models import DeviceToken, NotificationDeliveryLog
    from apps.catalog.dev_smtp import is_notifications_enabled

    started = time.monotonic()
    if notif is None or notif.is_dismissed:
        return None

    if not is_notifications_enabled():
        return NotificationDeliveryLog.objects.create(
            notification=notif,
            idempotency_key=idempotency_key[:128],
            status='SKIPPED',
            attempt=attempt,
            error_summary='Notifications globally disabled',
        )

    tokens = _resolve_target_tokens(notif)
    if not tokens:
        return NotificationDeliveryLog.objects.create(
            notification=notif,
            idempotency_key=idempotency_key[:128],
            status='SKIPPED',
            attempt=attempt,
            error_summary='No matching enabled device tokens',
        )

    app = _get_firebase_app()
    if app is None:
        return NotificationDeliveryLog.objects.create(
            notification=notif,
            idempotency_key=idempotency_key[:128],
            status='FAILED',
            target_count=len(tokens),
            failure_count=len(tokens),
            attempt=attempt,
            error_summary='Firebase app not initialized',
        )

    from firebase_admin import messaging

    payload_data = build_fcm_data_payload(notif)
    title = str(notif.title or 'ZUNO BuyBack')
    body = str(notif.message or '')
    success_count = 0
    failure_count = 0
    invalid_tokens = []
    errors = []

    for idx in range(0, len(tokens), 500):
        batch = tokens[idx:idx + 500]
        msg = messaging.MulticastMessage(
            tokens=batch,
            notification=messaging.Notification(title=title, body=body),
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
        success_count += response.success_count
        failure_count += response.failure_count
        if response.failure_count > 0:
            for pos, send_res in enumerate(response.responses):
                if not send_res.success and send_res.exception is not None:
                    err_name = type(send_res.exception).__name__
                    err_msg = str(send_res.exception)
                    if len(errors) < 3:
                        errors.append(err_name)
                    if 'Unregistered' in err_name or 'not found' in err_msg.lower() or 'invalid' in err_msg.lower():
                        invalid_tokens.append(batch[pos])

    if invalid_tokens:
        DeviceToken.objects.filter(token__in=invalid_tokens).delete()

    duration_ms = int((time.monotonic() - started) * 1000)
    if success_count > 0 and failure_count == 0:
        log_status = 'SENT'
    elif success_count > 0:
        log_status = 'PARTIAL'
    else:
        log_status = 'FAILED'

    log_entry = NotificationDeliveryLog.objects.create(
        notification=notif,
        idempotency_key=idempotency_key[:128],
        status=log_status,
        target_count=len(tokens),
        success_count=success_count,
        failure_count=failure_count,
        attempt=attempt,
        error_summary=', '.join(errors)[:255],
        duration_ms=duration_ms,
    )
    logger.info(
        "FCM dispatch notif=%s status=%s targets=%s ok=%s fail=%s duration_ms=%s",
        notif.id, log_status, len(tokens), success_count, failure_count, duration_ms,
    )
    return log_entry


def enqueue_push_for_notification(notif, idempotency_key=''):
    """Schedules durable Celery push dispatch (or eager fallback when no broker is configured)."""
    if notif is None:
        return
    try:
        from .tasks import dispatch_notification_push_task
        key = str(idempotency_key or notif.idempotency_key or f'notif-{notif.id}')
        dispatch_notification_push_task.delay(notif.id, key)
    except Exception as e:
        logger.warning("Celery enqueue fallback to sync for notif=%s: %s", notif.id, e)
        try:
            dispatch_push_sync(notif, attempt=1, idempotency_key=str(idempotency_key or ''))
        except Exception as sync_err:
            logger.error("Fallback push dispatch failed for notif=%s: %s", notif.id, sync_err)


def send_push_for_notification(notif):
    """Backward-compatible entry point."""
    enqueue_push_for_notification(notif)
