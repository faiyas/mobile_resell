from django.db import migrations
from django.utils import timezone


def backfill_states(apps, schema_editor):
    UserNotification = apps.get_model('sales', 'UserNotification')
    UserNotificationState = apps.get_model('sales', 'UserNotificationState')
    User = apps.get_model('accounts', 'User')

    valid_user_ids = set(User.objects.values_list('id', flat=True))
    now = timezone.now()
    to_create = []

    for notif in UserNotification.objects.all().iterator(chunk_size=200):
        read_ids = set(notif.read_by_user_ids or [])
        dismissed_ids = set(notif.dismissed_by_user_ids or [])
        for uid in (read_ids | dismissed_ids):
            if uid not in valid_user_ids:
                continue
            is_read = uid in read_ids
            is_dismissed = uid in dismissed_ids
            to_create.append(
                UserNotificationState(
                    user_id=uid,
                    notification_id=notif.id,
                    is_read=is_read,
                    read_at=now if is_read else None,
                    is_dismissed=is_dismissed,
                    dismissed_at=now if is_dismissed else None,
                )
            )
            if len(to_create) >= 500:
                UserNotificationState.objects.bulk_create(to_create, ignore_conflicts=True)
                to_create.clear()

    if to_create:
        UserNotificationState.objects.bulk_create(to_create, ignore_conflicts=True)


def reverse_noop(apps, schema_editor):
    # Legacy JSON fields remain intact, so rolling back the code requires no data deletion.
    pass


class Migration(migrations.Migration):

    dependencies = [
        ('sales', '0009_notification_hardening'),
    ]

    operations = [
        migrations.RunPython(backfill_states, reverse_noop),
    ]
