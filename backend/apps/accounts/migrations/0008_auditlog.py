from django.db import migrations, models


class Migration(migrations.Migration):

    dependencies = [
        ('accounts', '0007_otpsession'),
    ]

    operations = [
        migrations.CreateModel(
            name='AuditLog',
            fields=[
                ('id', models.BigAutoField(auto_created=True, primary_key=True, serialize=False, verbose_name='ID')),
                ('event_type', models.CharField(db_index=True, max_length=50)),
                ('actor_user_id', models.IntegerField(blank=True, null=True)),
                ('actor_phone', models.CharField(blank=True, default='', max_length=32)),
                ('actor_name', models.CharField(blank=True, default='', max_length=150)),
                ('actor_role', models.CharField(blank=True, default='', max_length=32)),
                ('target_user_id', models.IntegerField(blank=True, db_index=True, null=True)),
                ('target_phone', models.CharField(blank=True, db_index=True, default='', max_length=32)),
                ('target_email', models.CharField(blank=True, default='', max_length=255)),
                ('target_name', models.CharField(blank=True, default='', max_length=150)),
                ('target_role', models.CharField(blank=True, default='', max_length=32)),
                ('source', models.CharField(default='SYSTEM', max_length=20)),
                ('summary', models.CharField(blank=True, default='', max_length=255)),
                ('details_json', models.JSONField(blank=True, default=dict)),
                ('created_at', models.DateTimeField(auto_now_add=True, db_index=True)),
            ],
            options={
                'ordering': ['-created_at'],
            },
        ),
        migrations.AddIndex(
            model_name='auditlog',
            index=models.Index(fields=['event_type', '-created_at'], name='accounts_au_event_t_c0e5d7_idx'),
        ),
        migrations.AddIndex(
            model_name='auditlog',
            index=models.Index(fields=['target_phone', '-created_at'], name='accounts_au_target__4b1e23_idx'),
        ),
    ]
