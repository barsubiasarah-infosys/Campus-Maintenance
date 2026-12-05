from datetime import timedelta

from django.conf import settings
from django.db import migrations


def backfill_sla_due_at(apps, schema_editor):
    ServiceRequest = apps.get_model("maintenance", "ServiceRequest")
    target_hours = getattr(
        settings,
        "SLA_TARGET_HOURS",
        {"urgent": 4, "high": 24, "medium": 72, "low": 168},
    )
    to_update = []
    for req in ServiceRequest.objects.filter(sla_due_at__isnull=True).iterator(chunk_size=500):
        hours = target_hours.get(req.priority, 72)
        req.sla_due_at = req.created_at + timedelta(hours=hours)
        to_update.append(req)
        if len(to_update) >= 500:
            ServiceRequest.objects.bulk_update(to_update, ["sla_due_at"])
            to_update.clear()
    if to_update:
        ServiceRequest.objects.bulk_update(to_update, ["sla_due_at"])


def noop_reverse(apps, schema_editor):
    pass


class Migration(migrations.Migration):

    dependencies = [
        ("maintenance", "0004_add_comments_sla_and_rating"),
    ]

    operations = [
        migrations.RunPython(backfill_sla_due_at, noop_reverse),
    ]
