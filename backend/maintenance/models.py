from datetime import timedelta
from pathlib import Path
import uuid

from django.conf import settings
from django.core.exceptions import ValidationError
from django.db import models
from django.db.models import Q
from django.utils import timezone


def attachment_upload_to(instance, filename):
    ext = Path(filename).suffix.lower() or ".jpg"
    request_part = instance.request_id or "unassigned"
    return f"requests/{request_part}/{uuid.uuid4().hex}{ext}"


class ReferenceCounter(models.Model):
    year = models.PositiveIntegerField(unique=True)
    last_number = models.PositiveIntegerField(default=0)

    class Meta:
        ordering = ["-year"]

    def __str__(self):
        return f"{self.year}: {self.last_number}"


class ServiceRequest(models.Model):
    class Priority(models.TextChoices):
        LOW = "low", "Low"
        MEDIUM = "medium", "Medium"
        HIGH = "high", "High"
        URGENT = "urgent", "Urgent"

    class Status(models.TextChoices):
        SUBMITTED = "submitted", "Submitted"
        UNDER_REVIEW = "under_review", "Under Review"
        ASSIGNED = "assigned", "Assigned"
        IN_PROGRESS = "in_progress", "In Progress"
        COMPLETED = "completed", "Completed"
        CLOSED = "closed", "Closed"
        CANCELLED = "cancelled", "Cancelled"
        REJECTED = "rejected", "Rejected"

    reference_no = models.CharField(max_length=20, unique=True)
    requester = models.ForeignKey(
        settings.AUTH_USER_MODEL,
        on_delete=models.PROTECT,
        related_name="submitted_requests",
    )
    category = models.ForeignKey(
        "facilities.Category",
        on_delete=models.PROTECT,
        related_name="service_requests",
    )
    building = models.ForeignKey(
        "facilities.Building",
        on_delete=models.PROTECT,
        related_name="service_requests",
    )
    room = models.ForeignKey(
        "facilities.Room",
        on_delete=models.PROTECT,
        related_name="service_requests",
        null=True,
        blank=True,
    )
    title = models.CharField(max_length=120)
    description = models.TextField()
    priority = models.CharField(
        max_length=16,
        choices=Priority.choices,
        default=Priority.MEDIUM,
    )
    status = models.CharField(
        max_length=20,
        choices=Status.choices,
        default=Status.SUBMITTED,
    )
    technician = models.ForeignKey(
        settings.AUTH_USER_MODEL,
        on_delete=models.PROTECT,
        related_name="assigned_requests",
        null=True,
        blank=True,
    )
    assigned_by = models.ForeignKey(
        settings.AUTH_USER_MODEL,
        on_delete=models.PROTECT,
        related_name="requests_assigned_by",
        null=True,
        blank=True,
    )
    review_note = models.TextField(blank=True, default="")
    assigned_at = models.DateTimeField(null=True, blank=True)
    started_at = models.DateTimeField(null=True, blank=True)
    completed_at = models.DateTimeField(null=True, blank=True)
    closed_at = models.DateTimeField(null=True, blank=True)
    acknowledged_at = models.DateTimeField(null=True, blank=True)
    cancelled_at = models.DateTimeField(null=True, blank=True)
    rejected_at = models.DateTimeField(null=True, blank=True)
    resolution_reason = models.TextField(blank=True, default="")
    completion_notes = models.TextField(blank=True, default="")
    sla_due_at = models.DateTimeField(db_index=True)
    rating = models.PositiveSmallIntegerField(null=True, blank=True)
    rating_feedback = models.TextField(blank=True, default="")
    rated_at = models.DateTimeField(null=True, blank=True)
    created_at = models.DateTimeField(auto_now_add=True)
    updated_at = models.DateTimeField(auto_now=True)

    class Meta:
        ordering = ["-created_at"]
        indexes = [
            models.Index(fields=["status"], name="idx_sr_status"),
            models.Index(fields=["priority"], name="idx_sr_priority"),
            models.Index(fields=["requester"], name="idx_sr_requester"),
            models.Index(fields=["technician"], name="idx_sr_technician"),
            models.Index(fields=["created_at"], name="idx_sr_created_at"),
        ]
        constraints = [
            models.CheckConstraint(
                condition=~Q(
                    status__in=["assigned", "in_progress", "completed", "closed"]
                )
                | Q(technician__isnull=False),
                name="chk_sr_technician_required_when_assigned",
            ),
            models.CheckConstraint(
                condition=Q(rating__isnull=True) | (Q(rating__gte=1) & Q(rating__lte=5)),
                name="chk_sr_rating_between_1_and_5",
            ),
        ]

    def save(self, *args, **kwargs):
        if self.sla_due_at is None:
            base = self.created_at or timezone.now()
            hours = settings.SLA_TARGET_HOURS.get(self.priority, 72)
            self.sla_due_at = base + timedelta(hours=hours)
        super().save(*args, **kwargs)

    def clean(self):
        super().clean()
        if self.room_id and self.building_id and self.room.building_id != self.building_id:
            raise ValidationError(
                {"room": "Selected room does not belong to the selected building."}
            )

    def __str__(self):
        return f"{self.reference_no} - {self.title}"


class RequestAttachment(models.Model):
    class Kind(models.TextChoices):
        EVIDENCE = "evidence", "Evidence"
        BEFORE = "before", "Before"
        AFTER = "after", "After"

    request = models.ForeignKey(
        ServiceRequest,
        on_delete=models.CASCADE,
        related_name="attachments",
    )
    file = models.ImageField(upload_to=attachment_upload_to)
    kind = models.CharField(max_length=16, choices=Kind.choices)
    uploaded_by = models.ForeignKey(
        settings.AUTH_USER_MODEL,
        on_delete=models.PROTECT,
        related_name="uploaded_attachments",
    )
    created_at = models.DateTimeField(auto_now_add=True)

    class Meta:
        ordering = ["created_at"]
        indexes = [
            models.Index(fields=["request", "kind"], name="idx_attachment_request_kind"),
        ]

    def __str__(self):
        return f"{self.request.reference_no} ({self.kind})"


class WorkLog(models.Model):
    request = models.ForeignKey(
        ServiceRequest,
        on_delete=models.CASCADE,
        related_name="work_logs",
    )
    technician = models.ForeignKey(
        settings.AUTH_USER_MODEL,
        on_delete=models.PROTECT,
        related_name="work_logs",
    )
    notes = models.TextField()
    created_at = models.DateTimeField(auto_now_add=True)

    class Meta:
        ordering = ["created_at"]

    def __str__(self):
        return f"{self.request.reference_no} log by {self.technician}"


class RequestComment(models.Model):
    request = models.ForeignKey(
        ServiceRequest,
        on_delete=models.CASCADE,
        related_name="comments",
    )
    author = models.ForeignKey(
        settings.AUTH_USER_MODEL,
        on_delete=models.PROTECT,
        related_name="request_comments",
    )
    body = models.TextField()
    created_at = models.DateTimeField(auto_now_add=True)
    updated_at = models.DateTimeField(auto_now=True)

    class Meta:
        ordering = ["created_at", "id"]
        indexes = [
            models.Index(fields=["request", "created_at"], name="idx_comment_request_created"),
        ]

    def __str__(self):
        return f"{self.request.reference_no} comment by {self.author}"


class StatusHistoryQuerySet(models.QuerySet):
    def update(self, **kwargs):
        raise PermissionError("StatusHistory is append-only and cannot be updated.")

    def delete(self):
        raise PermissionError("StatusHistory is append-only and cannot be deleted.")


class StatusHistory(models.Model):
    request = models.ForeignKey(
        ServiceRequest,
        on_delete=models.PROTECT,
        related_name="status_history",
    )
    from_status = models.CharField(
        max_length=20,
        choices=ServiceRequest.Status.choices,
        blank=True,
        default="",
    )
    to_status = models.CharField(
        max_length=20,
        choices=ServiceRequest.Status.choices,
    )
    changed_by = models.ForeignKey(
        settings.AUTH_USER_MODEL,
        on_delete=models.PROTECT,
        related_name="status_changes",
    )
    note = models.TextField(blank=True, default="")
    created_at = models.DateTimeField(auto_now_add=True)

    objects = StatusHistoryQuerySet.as_manager()

    class Meta:
        verbose_name_plural = "status histories"
        ordering = ["created_at", "id"]

    def save(self, *args, **kwargs):
        if self.pk is not None and not self._state.adding:
            raise PermissionError("StatusHistory is append-only and cannot be modified.")
        super().save(*args, **kwargs)

    def delete(self, *args, **kwargs):
        raise PermissionError("StatusHistory is append-only and cannot be deleted.")

    def __str__(self):
        return f"{self.request.reference_no}: {self.from_status or 'new'} -> {self.to_status}"
