from django.contrib import admin

from .models import (
    ReferenceCounter,
    RequestAttachment,
    ServiceRequest,
    StatusHistory,
    WorkLog,
)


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
