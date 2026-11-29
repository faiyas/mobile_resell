from django.db import migrations, models


class Migration(migrations.Migration):

    dependencies = [
        ('sales', '0006_usernotification'),
    ]

    operations = [
        migrations.AlterField(
            model_name='usernotification',
            name='target_audience',
            field=models.CharField(
                choices=[
                    ('ALL', 'All Users'),
                    ('CUSTOMERS', 'Customers Only'),
                    ('AGENTS', 'Field Agents Only'),
                    ('ADMINS', 'Admins & Staff Only'),
                    ('ORDER', 'Specific Order/User'),
                ],
                db_index=True,
                default='ORDER',
                max_length=20,
            ),
        ),
    ]
