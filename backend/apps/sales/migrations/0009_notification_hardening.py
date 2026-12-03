from django.conf import settings
from django.db import migrations, models
import django.db.models.deletion


class Migration(migrations.Migration):

    dependencies = [
        migrations.swappable_dependency(settings.AUTH_USER_MODEL),
        ('sales', '0008_devicetoken'),
    ]

    operations = [
        migrations.AddField(
            model_name='usernotification',
            name='expires_at',
            field=models.DateTimeField(blank=True, db_index=True, null=True),
        ),
        migrations.AddField(
            model_name='usernotification',
            name='idempotency_key',
            field=models.CharField(blank=True, max_length=128, null=True, unique=True),
        ),
        migrations.AddField(
            model_name='usernotification',
            name='priority',
            field=models.CharField(choices=[('NORMAL', 'Normal'), ('HIGH', 'High')], default='NORMAL', max_length=10),
        ),
        migrations.AddField(
            model_name='usernotification',
            name='updated_at',
            field=models.DateTimeField(auto_now=True, db_index=True),
        ),
        migrations.AddField(
            model_name='devicetoken',
            name='app_version',
            field=models.CharField(blank=True, default='', max_length=32),
        ),
        migrations.AddField(
            model_name='devicetoken',
            name='enabled_categories',
            field=models.JSONField(blank=True, default=list),
        ),
        migrations.AddField(
            model_name='devicetoken',
            name='installation_id',
            field=models.CharField(blank=True, db_index=True, default='', max_length=64),
        ),
        migrations.AddField(
            model_name='devicetoken',
            name='last_seen_at',
            field=models.DateTimeField(auto_now=True, db_index=True),
        ),
        migrations.CreateModel(
            name='UserNotificationState',
            fields=[
                ('id', models.BigAutoField(auto_created=True, primary_key=True, serialize=False, verbose_name='ID')),
                ('is_read', models.BooleanField(default=False)),
                ('read_at', models.DateTimeField(blank=True, null=True)),
                ('is_dismissed', models.BooleanField(db_index=True, default=False)),
                ('dismissed_at', models.DateTimeField(blank=True, null=True)),
                ('notification', models.ForeignKey(on_delete=django.db.models.deletion.CASCADE, related_name='user_states', to='sales.usernotification')),
                ('user', models.ForeignKey(on_delete=django.db.models.deletion.CASCADE, related_name='notification_states', to=settings.AUTH_USER_MODEL)),
            ],
        ),
        migrations.CreateModel(
            name='NotificationDeliveryLog',
            fields=[
                ('id', models.BigAutoField(auto_created=True, primary_key=True, serialize=False, verbose_name='ID')),
                ('idempotency_key', models.CharField(blank=True, db_index=True, default='', max_length=128)),
                ('status', models.CharField(choices=[('QUEUED', 'Queued'), ('SENT', 'Sent'), ('PARTIAL', 'Partial'), ('FAILED', 'Failed'), ('SKIPPED', 'Skipped')], db_index=True, default='QUEUED', max_length=16)),
                ('target_count', models.PositiveIntegerField(default=0)),
                ('success_count', models.PositiveIntegerField(default=0)),
                ('failure_count', models.PositiveIntegerField(default=0)),
                ('attempt', models.PositiveSmallIntegerField(default=1)),
                ('error_summary', models.CharField(blank=True, default='', max_length=255)),
                ('duration_ms', models.PositiveIntegerField(default=0)),
                ('created_at', models.DateTimeField(auto_now_add=True, db_index=True)),
                ('notification', models.ForeignKey(on_delete=django.db.models.deletion.CASCADE, related_name='delivery_logs', to='sales.usernotification')),
            ],
            options={
                'ordering': ['-created_at'],
            },
        ),
        migrations.AddIndex(
            model_name='usernotification',
            index=models.Index(fields=['recipient', 'is_dismissed', '-created_at'], name='sales_usern_recipie_f5b3a7_idx'),
        ),
        migrations.AddIndex(
            model_name='usernotification',
            index=models.Index(fields=['target_audience', 'is_dismissed', '-created_at'], name='sales_usern_target__3d5f81_idx'),
        ),
        migrations.AddIndex(
            model_name='devicetoken',
            index=models.Index(fields=['user', 'installation_id'], name='sales_devic_user_id_80c79e_idx'),
        ),
        migrations.AddIndex(
            model_name='usernotificationstate',
            index=models.Index(fields=['user', 'is_dismissed'], name='sales_usern_user_id_0a8c57_idx'),
        ),
        migrations.AddIndex(
            model_name='usernotificationstate',
            index=models.Index(fields=['notification', 'is_read'], name='sales_usern_notific_71f8dc_idx'),
        ),
        migrations.AddConstraint(
            model_name='usernotificationstate',
            constraint=models.UniqueConstraint(fields=('user', 'notification'), name='uniq_user_notification_state'),
        ),
    ]
