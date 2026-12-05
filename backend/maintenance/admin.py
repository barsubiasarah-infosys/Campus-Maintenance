from datetime import timedelta

from django.conf import settings
from django.contrib import admin
from django.db import transaction
from django.utils import timezone

from .models import (
    ReferenceCounter,
    RequestAttachment,
    RequestComment,
    ServiceRequest,
    StatusHistory,
    WorkLog,
)
from .services import next_reference_no


class RequestAttachmentInline(admin.TabularInline):
    model = RequestAttachment
    extra = 0
    readonly_fields = ("created_at",)


class WorkLogInline(admin.TabularInline):
    model = WorkLog
    extra = 0
    readonly_fields = ("technician", "notes", "created_at")
    can_delete = False


class StatusHistoryInline(admin.TabularInline):
    model = StatusHistory
    extra = 0
    readonly_fields = ("from_status", "to_status", "changed_by", "note", "created_at")
    can_delete = False

    def has_add_permission(self, request, obj=None):
        return False

    def has_change_permission(self, request, obj=None):
        return False


@admin.register(ServiceRequest)
class ServiceRequestAdmin(admin.ModelAdmin):
    list_display = (
        "reference_no",
        "title",
        "status",
        "priority",
        "category",
        "building",
        "requester",
        "technician",
        "created_at",
    )
    list_filter = ("status", "priority", "category", "building")
    search_fields = ("reference_no", "title", "description", "requester__email")
    readonly_fields = ("reference_no", "created_at", "updated_at")
    inlines = [RequestAttachmentInline, WorkLogInline, StatusHistoryInline]

    def save_model(self, request, obj, form, change):
        with transaction.atomic():
            if not obj.reference_no:
                obj.reference_no = next_reference_no()
            if not obj.sla_due_at:
                base = obj.created_at or timezone.now()
                hours = settings.SLA_TARGET_HOURS.get(obj.priority, 72)
                obj.sla_due_at = base + timedelta(hours=hours)
            super().save_model(request, obj, form, change)


@admin.register(ReferenceCounter)
class ReferenceCounterAdmin(admin.ModelAdmin):
    list_display = ("year", "last_number")
    readonly_fields = ("year", "last_number")


@admin.register(RequestAttachment)
class RequestAttachmentAdmin(admin.ModelAdmin):
    list_display = ("request", "kind", "uploaded_by", "created_at")
    list_filter = ("kind",)
    search_fields = ("request__reference_no", "uploaded_by__email")


@admin.register(WorkLog)
class WorkLogAdmin(admin.ModelAdmin):
    list_display = ("request", "technician", "created_at")
    search_fields = ("request__reference_no", "technician__email", "notes")


@admin.register(RequestComment)
class RequestCommentAdmin(admin.ModelAdmin):
    list_display = ("request", "author", "created_at", "updated_at")
    search_fields = ("request__reference_no", "author__email", "body")


@admin.register(StatusHistory)
class StatusHistoryAdmin(admin.ModelAdmin):
    list_display = ("request", "from_status", "to_status", "changed_by", "created_at")
    list_filter = ("to_status",)
    search_fields = ("request__reference_no", "changed_by__email", "note")
    readonly_fields = (
        "request",
        "from_status",
        "to_status",
        "changed_by",
        "note",
        "created_at",
    )

    def has_add_permission(self, request):
        return False

    def has_change_permission(self, request, obj=None):
        return False

    def has_delete_permission(self, request, obj=None):
        return False
