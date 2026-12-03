import logging
from datetime import timedelta
from django.utils import timezone

try:
    from celery import shared_task
except ImportError:
    def shared_task(*dargs, **dkwargs):
        def decorator(func):
            def delay(*args, **kwargs):
                return func(None, *args, **kwargs) if dkwargs.get('bind') else func(*args, **kwargs)
            func.delay = delay
            return func
        return decorator

logger = logging.getLogger('apps.notifications')


@shared_task(bind=True, max_retries=5)
def dispatch_notification_push_task(self, notification_id, idempotency_key=''):
    from .models import UserNotification, NotificationDeliveryLog
    from .firebase_push import dispatch_push_sync

    notif = UserNotification.objects.select_related('related_order').filter(pk=notification_id).first()
    if notif is None or notif.is_dismissed:
        return {'skipped': True, 'reason': 'missing_or_dismissed'}

    if notif.expires_at and notif.expires_at <= timezone.now():
        return {'skipped': True, 'reason': 'expired'}

    if idempotency_key and NotificationDeliveryLog.objects.filter(
        notification=notif,
        idempotency_key=idempotency_key[:128],
        status='SENT',
    ).exists():
        return {'skipped': True, 'reason': 'already_sent'}

    attempt = (getattr(getattr(self, 'request', None), 'retries', 0) or 0) + 1
    try:
        log = dispatch_push_sync(notif, attempt=attempt, idempotency_key=idempotency_key)
        if log and log.status == 'FAILED' and self is not None and hasattr(self, 'retry'):
            countdown = min(300, (2 ** (attempt - 1)) * 5)
            raise self.retry(countdown=countdown)
        return {'status': getattr(log, 'status', 'NONE'), 'ok': getattr(log, 'success_count', 0)}
    except Exception as exc:
        if self is not None and hasattr(self, 'retry'):
            retries = getattr(getattr(self, 'request', None), 'retries', 0) or 0
            if retries < getattr(self, 'max_retries', 5):
                countdown = min(300, (2 ** retries) * 5)
                logger.warning("Retrying FCM push notif=%s attempt=%s in %ss: %s", notification_id, attempt, countdown, exc)
                raise self.retry(exc=exc, countdown=countdown)
        logger.error("Exhausted retries for FCM push notif=%s: %s", notification_id, exc)
        return {'status': 'FAILED', 'error': str(exc)[:200]}


@shared_task
def cleanup_notifications_and_tokens_task():
    from .models import UserNotification, DeviceToken

    now = timezone.now()
    expired_deleted, _ = UserNotification.objects.filter(expires_at__isnull=False, expires_at__lt=now).delete()
    dismissed_deleted, _ = UserNotification.objects.filter(
        is_dismissed=True,
        created_at__lt=now - timedelta(days=3),
    ).delete()
    old_deleted, _ = UserNotification.objects.filter(
        created_at__lt=now - timedelta(days=14),
    ).delete()
    stale_tokens_deleted, _ = DeviceToken.objects.filter(
        last_seen_at__lt=now - timedelta(days=60),
    ).delete()

    logger.info(
        "Notification cleanup: expired=%s dismissed=%s old=%s stale_tokens=%s",
        expired_deleted, dismissed_deleted, old_deleted, stale_tokens_deleted,
    )
    return {
        'expired_deleted': expired_deleted,
        'dismissed_deleted': dismissed_deleted,
        'old_deleted': old_deleted,
        'stale_tokens_deleted': stale_tokens_deleted,
    }
