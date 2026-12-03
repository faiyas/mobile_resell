import os
from celery import Celery
from celery.schedules import crontab

os.environ.setdefault('DJANGO_SETTINGS_MODULE', 'config.settings')

app = Celery('config')
app.config_from_object('django.conf:settings', namespace='CELERY')
app.autodiscover_tasks()

app.conf.beat_schedule = {
    'cleanup-notifications-and-stale-tokens': {
        'task': 'apps.sales.tasks.cleanup_notifications_and_tokens_task',
        'schedule': crontab(minute=15, hour='*/6'),
    },
}
