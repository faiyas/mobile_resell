from django.db import migrations, models


class Migration(migrations.Migration):

    dependencies = [
        ('sales', '0008_devicetoken'),
    ]

    operations = [
        migrations.AddField(
            model_name='phonesale',
            name='alternate_phone',
            field=models.CharField(blank=True, default='', max_length=20),
        ),
    ]
