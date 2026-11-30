from django.db import migrations, models


class Migration(migrations.Migration):

    dependencies = [
        ('accounts', '0006_delete_phoneotp'),
    ]

    operations = [
        migrations.CreateModel(
            name='OtpSession',
            fields=[
                ('id', models.BigAutoField(auto_created=True, primary_key=True, serialize=False, verbose_name='ID')),
                ('storage_key', models.CharField(db_index=True, max_length=255, unique=True)),
                ('otp', models.CharField(max_length=12)),
                ('channel', models.CharField(default='SMS', max_length=16)),
                ('purpose', models.CharField(default='AUTH', max_length=32)),
                ('phone', models.CharField(blank=True, default='', max_length=32)),
                ('email', models.CharField(blank=True, default='', max_length=255)),
                ('attempts', models.IntegerField(default=0)),
                ('expires_at', models.DateTimeField()),
                ('created_at', models.DateTimeField(auto_now_add=True)),
            ],
        ),
    ]
