from datetime import timedelta

from django.db import migrations, models


def backfill_submitted_status_history(apps, schema_editor):
    ServiceRequest = apps.get_model("maintenance", "ServiceRequest")
    StatusHistory = apps.get_model("maintenance", "StatusHistory")

    existing_submitted_request_ids = set(
        StatusHistory.objects.filter(to_status="submitted").values_list(
            "request_id", flat=True
        )
    )

    missing_requests = list(
        ServiceRequest.objects.exclude(pk__in=existing_submitted_request_ids)
    )

    for req in missing_requests:
        earliest = (
            StatusHistory.objects.filter(request_id=req.pk)
            .order_by("created_at", "id")
            .first()
        )
        target_time = req.created_at
        if earliest is not None and earliest.created_at <= target_time:
            target_time = earliest.created_at - timedelta(microseconds=1)

        entry = StatusHistory.objects.create(
            request_id=req.pk,
            from_status="",
            to_status="submitted",
            changed_by_id=req.requester_id,
            note="Request submitted.",
        )
        models.QuerySet.update(
            StatusHistory.objects.filter(pk=entry.pk),
            created_at=target_time,
        )


class Migration(migrations.Migration):
    dependencies = [
        (
            "maintenance",
            "0002_remove_servicerequest_chk_sr_technician_required_when_assigned_and_more",
        ),
    ]

    operations = [
        migrations.RunPython(
            backfill_submitted_status_history,
            migrations.RunPython.noop,
        ),
    ]
