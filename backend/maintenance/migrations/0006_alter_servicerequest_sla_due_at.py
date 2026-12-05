from django.db import migrations, models


class Migration(migrations.Migration):

    dependencies = [
        ("maintenance", "0005_backfill_sla_due_at"),
    ]

    operations = [
        migrations.AlterField(
            model_name="servicerequest",
            name="sla_due_at",
            field=models.DateTimeField(db_index=True),
        ),
    ]
