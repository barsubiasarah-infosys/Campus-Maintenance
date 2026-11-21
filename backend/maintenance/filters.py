from datetime import datetime, time

from django.utils import timezone
from django.utils.dateparse import parse_date, parse_datetime
import django_filters
from rest_framework.exceptions import ValidationError
from rest_framework.filters import OrderingFilter

from maintenance.models import RequestAttachment, ServiceRequest, StatusHistory, WorkLog


def _parse_bound(value, *, end_of_day=False, field_name="date"):
    if not value:
        return None
    raw = str(value).strip()
    dt = parse_datetime(raw)
    if dt is not None:
        if timezone.is_naive(dt):
            dt = timezone.make_aware(dt, timezone.get_current_timezone())
        return dt
    d = parse_date(raw)
    if d is not None:
        t = time(23, 59, 59, 999999) if end_of_day else time(0, 0, 0)
        return timezone.make_aware(datetime.combine(d, t), timezone.get_current_timezone())
    raise ValidationError({field_name: ["Enter a valid ISO date or datetime."]})


class ServiceRequestFilterSet(django_filters.FilterSet):
    status = django_filters.ChoiceFilter(choices=ServiceRequest.Status.choices)
    priority = django_filters.ChoiceFilter(choices=ServiceRequest.Priority.choices)
    category = django_filters.NumberFilter(field_name="category_id")
    building = django_filters.NumberFilter(field_name="building_id")
    technician = django_filters.NumberFilter(field_name="technician_id")
    created_after = django_filters.CharFilter(method="filter_created_after")
    created_before = django_filters.CharFilter(method="filter_created_before")

    class Meta:
        model = ServiceRequest
        fields = [
            "status",
            "priority",
            "category",
            "building",
            "technician",
            "created_after",
            "created_before",
        ]

    def filter_created_after(self, queryset, name, value):
        dt = _parse_bound(value, end_of_day=False, field_name=name)
        return queryset.filter(created_at__gte=dt) if dt else queryset

    def filter_created_before(self, queryset, name, value):
        dt = _parse_bound(value, end_of_day=True, field_name=name)
        return queryset.filter(created_at__lte=dt) if dt else queryset


class ServiceRequestOrderingFilter(OrderingFilter):
    ordering_fields = ("created_at", "priority", "status")

    def get_ordering(self, request, queryset, view):
        ordering = super().get_ordering(request, queryset, view)
        if not ordering:
            return ["-created_at", "-id"]
        mapped = []
        for field in ordering:
            if field == "priority":
                mapped.append("priority_rank")
            elif field == "-priority":
                mapped.append("-priority_rank")
            else:
                mapped.append(field)
        if "id" not in mapped and "-id" not in mapped:
            mapped.append("-id")
        return mapped


class CreatedAtOrderingFilter(OrderingFilter):
    """Oldest first by default; id breaks ties in the same direction."""

    def get_default_ordering(self, view):
        return ["created_at"]

    def get_ordering(self, request, queryset, view):
        ordering = list(super().get_ordering(request, queryset, view) or ["created_at"])
        if "id" not in ordering and "-id" not in ordering:
            ordering.append("-id" if ordering[0].startswith("-") else "id")
        return ordering


class CreatedRangeFilterSet(django_filters.FilterSet):
    created_after = django_filters.CharFilter(method="filter_created_after")
    created_before = django_filters.CharFilter(method="filter_created_before")

    def filter_created_after(self, queryset, name, value):
        dt = _parse_bound(value, end_of_day=False, field_name=name)
        return queryset.filter(created_at__gte=dt) if dt else queryset

    def filter_created_before(self, queryset, name, value):
        dt = _parse_bound(value, end_of_day=True, field_name=name)
        return queryset.filter(created_at__lte=dt) if dt else queryset


class StatusHistoryFilterSet(CreatedRangeFilterSet):
    to_status = django_filters.ChoiceFilter(choices=ServiceRequest.Status.choices)
    changed_by = django_filters.NumberFilter(field_name="changed_by_id")

    class Meta:
        model = StatusHistory
        fields = ["to_status", "changed_by", "created_after", "created_before"]


class RequestAttachmentFilterSet(django_filters.FilterSet):
    kind = django_filters.ChoiceFilter(choices=RequestAttachment.Kind.choices)
    uploaded_by = django_filters.NumberFilter(field_name="uploaded_by_id")

    class Meta:
        model = RequestAttachment
        fields = ["kind", "uploaded_by"]


class WorkLogFilterSet(CreatedRangeFilterSet):
    class Meta:
        model = WorkLog
        fields = ["created_after", "created_before"]
