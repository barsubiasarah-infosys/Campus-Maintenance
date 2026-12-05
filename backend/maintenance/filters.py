from datetime import datetime, time

from django.db.models import Case, IntegerField, Q, Value, When
from django.utils import timezone
from django.utils.dateparse import parse_date, parse_datetime
import django_filters
from rest_framework.exceptions import ValidationError
from rest_framework.filters import OrderingFilter

from maintenance.models import RequestAttachment, ServiceRequest, StatusHistory, WorkLog
from maintenance.services import OPEN_SLA_STATUSES

PRIORITY_RANK_EXPRESSION = Case(
    When(priority=ServiceRequest.Priority.LOW, then=Value(1)),
    When(priority=ServiceRequest.Priority.MEDIUM, then=Value(2)),
    When(priority=ServiceRequest.Priority.HIGH, then=Value(3)),
    When(priority=ServiceRequest.Priority.URGENT, then=Value(4)),
    default=Value(0),
    output_field=IntegerField(),
)


def _parse_bound(value, *, end_of_day=False, field_name="date"):
    if not value:
        return None
    raw = str(value).strip()
    manila_tz = timezone.get_current_timezone()
    try:
        d = parse_date(raw)
    except ValueError:
        d = None
    if d is not None:
        t = time(23, 59, 59, 999999) if end_of_day else time(0, 0, 0)
        return timezone.make_aware(datetime.combine(d, t), manila_tz)
    try:
        dt = parse_datetime(raw)
    except ValueError:
        dt = None
    if dt is not None:
        if timezone.is_naive(dt):
            dt = timezone.make_aware(dt, manila_tz)
        return dt
    raise ValidationError({field_name: ["Enter a valid ISO date or datetime."]})


def parse_date_range(date_from=None, date_to=None):
    start_dt = _parse_bound(date_from, end_of_day=False, field_name="date_from")
    end_dt = _parse_bound(date_to, end_of_day=True, field_name="date_to")
    if start_dt is not None and end_dt is not None and start_dt > end_dt:
        raise ValidationError(
            {"date_from": ["date_from must not be after date_to."]}
        )
    return start_dt, end_dt


class CreatedRangeFilterSet(django_filters.FilterSet):
    created_after = django_filters.CharFilter(method="filter_created_after")
    created_before = django_filters.CharFilter(method="filter_created_before")

    def filter_created_after(self, queryset, name, value):
        dt = _parse_bound(value, end_of_day=False, field_name=name)
        return queryset.filter(created_at__gte=dt) if dt else queryset

    def filter_created_before(self, queryset, name, value):
        dt = _parse_bound(value, end_of_day=True, field_name=name)
        return queryset.filter(created_at__lte=dt) if dt else queryset


class ServiceRequestFilterSet(CreatedRangeFilterSet):
    status = django_filters.CharFilter(method="filter_status")
    priority = django_filters.ChoiceFilter(choices=ServiceRequest.Priority.choices)
    category = django_filters.NumberFilter(field_name="category_id")
    building = django_filters.NumberFilter(field_name="building_id")
    technician = django_filters.NumberFilter(field_name="technician_id")
    overdue = django_filters.BooleanFilter(method="filter_overdue")

    def filter_overdue(self, queryset, name, value):
        if value is None:
            return queryset
        overdue_q = Q(status__in=OPEN_SLA_STATUSES, sla_due_at__lt=timezone.now())
        return queryset.filter(overdue_q) if value else queryset.exclude(overdue_q)

    def filter_status(self, queryset, name, value):
        if not value:
            return queryset
        raw_parts = [part.strip() for part in str(value).split(",")]
        statuses = [part for part in raw_parts if part]
        if not statuses or len(statuses) != len(raw_parts):
            raise ValidationError({"status": ["Select a valid status choice."]})
        valid_values = set(ServiceRequest.Status.values)
        invalid = [s for s in statuses if s not in valid_values]
        if invalid:
            raise ValidationError(
                {"status": [f"Select a valid choice. '{invalid[0]}' is not one of the available choices."]}
            )
        if len(statuses) == 1:
            return queryset.filter(status=statuses[0])
        return queryset.filter(status__in=statuses)

    class Meta:
        model = ServiceRequest
        fields = [
            "status",
            "priority",
            "category",
            "building",
            "technician",
            "overdue",
            "created_after",
            "created_before",
        ]


class ServiceRequestOrderingFilter(OrderingFilter):
    ordering_fields = ("created_at", "priority", "status", "sla_due_at")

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
