from datetime import timedelta
from zoneinfo import ZoneInfo

from django.db.models import Count, Prefetch, Q
from django.utils import timezone
from rest_framework.exceptions import ValidationError as DRFValidationError

from accounts.models import User
from facilities.models import Building, Category, Room
from maintenance.filters import (
    PRIORITY_RANK_EXPRESSION,
    ServiceRequestFilterSet,
    ServiceRequestOrderingFilter,
    parse_date_range,
)
from maintenance.models import (
    RequestAttachment,
    RequestComment,
    ServiceRequest,
    StatusHistory,
    WorkLog,
)

INVALID_DATE_RANGE_MESSAGE = "Please enter a valid date range."
INVALID_FILTERS_MESSAGE = "Please check the filters."
MANILA_TZ = ZoneInfo("Asia/Manila")

FILTER_PARAM_NAMES = (
    "status",
    "priority",
    "category",
    "building",
    "technician",
    "overdue",
    "created_after",
    "created_before",
)
ID_PARAM_NAMES = frozenset({"category", "building", "technician"})
MAX_BIGINT = 9223372036854775807

ALLOWED_ORDERINGS = {
    field: [f"{'priority_rank' if field == 'priority' else field}", "-id"]
    for field in ServiceRequestOrderingFilter.ordering_fields
} | {
    f"-{field}": [f"-{'priority_rank' if field == 'priority' else field}", "-id"]
    for field in ServiceRequestOrderingFilter.ordering_fields
}
DEFAULT_ORDERING = "-created_at"

STATUS_TAB_DEFINITIONS = (
    ("", "All"),
    (ServiceRequest.Status.SUBMITTED, "Submitted"),
    (ServiceRequest.Status.UNDER_REVIEW, "Under review"),
    (ServiceRequest.Status.ASSIGNED, "Assigned"),
    (ServiceRequest.Status.IN_PROGRESS, "In progress"),
    (ServiceRequest.Status.COMPLETED, "Completed"),
    (ServiceRequest.Status.CLOSED, "Closed"),
    (ServiceRequest.Status.CANCELLED, "Cancelled"),
    (ServiceRequest.Status.REJECTED, "Rejected"),
)

OPEN_REQUEST_STATUSES = (
    ServiceRequest.Status.SUBMITTED,
    ServiceRequest.Status.UNDER_REVIEW,
    ServiceRequest.Status.ASSIGNED,
    ServiceRequest.Status.IN_PROGRESS,
)

CSV_FORMULA_PREFIXES = ("=", "+", "-", "@")
CSV_EXPORT_LIMIT = 5000


def sanitize_csv_cell(value) -> str:
    if value is None:
        return ""
    text = str(value)
    if text.startswith(CSV_FORMULA_PREFIXES) or text.lstrip(" \t\r\n").startswith(
        CSV_FORMULA_PREFIXES
    ):
        return f"'{text}"
    return text


def resolve_period(params):
    """Resolve 7d / 30d (default) / this_month / custom Manila date range safely."""
    today = timezone.localtime(timezone.now(), MANILA_TZ).date()
    default_from = (today - timedelta(days=29)).isoformat()
    default_to = today.isoformat()

    period = (params.get("period") or "").strip()
    raw_from = (params.get("date_from") or "").strip()
    raw_to = (params.get("date_to") or "").strip()
    alerts = []

    if period == "custom" or raw_from or raw_to:
        if not raw_from and not raw_to:
            alerts.append({"level": "error", "message": INVALID_DATE_RANGE_MESSAGE})
            return "30d", default_from, default_to, "Last 30 days", alerts
        try:
            start_dt, end_dt = parse_date_range(raw_from or None, raw_to or None)
            if end_dt is None:
                _, end_dt = parse_date_range(None, today.isoformat())
            if start_dt is None:
                end_day = timezone.localtime(end_dt, MANILA_TZ).date()
                start_dt, _ = parse_date_range(
                    (end_day - timedelta(days=29)).isoformat(), None
                )
            resolved_from = timezone.localtime(start_dt, MANILA_TZ).date().isoformat()
            resolved_to = timezone.localtime(end_dt, MANILA_TZ).date().isoformat()
            parse_date_range(resolved_from, resolved_to)
            return (
                "custom",
                resolved_from,
                resolved_to,
                f"{resolved_from} to {resolved_to}",
                alerts,
            )
        except (DRFValidationError, ValueError):
            alerts.append({"level": "error", "message": INVALID_DATE_RANGE_MESSAGE})
            return "30d", default_from, default_to, "Last 30 days", alerts

    if period == "7d":
        return (
            "7d",
            (today - timedelta(days=6)).isoformat(),
            today.isoformat(),
            "Last 7 days",
            alerts,
        )

    if period == "this_month":
        return (
            "this_month",
            today.replace(day=1).isoformat(),
            today.isoformat(),
            "This month",
            alerts,
        )

    return "30d", default_from, default_to, "Last 30 days", alerts


def _validate_single_filter(base_qs, key: str, raw_value: str) -> bool:
    if key in ID_PARAM_NAMES:
        try:
            int_val = int(raw_value)
        except (ValueError, TypeError):
            return False
        if int_val < 1 or int_val > MAX_BIGINT:
            return False

    fs = ServiceRequestFilterSet({key: raw_value}, queryset=base_qs)
    if not fs.is_valid():
        return False
    try:
        _ = fs.qs
    except (DRFValidationError, ValueError, TypeError):
        return False
    return True


def build_filtered_requests(params):
    """Apply shared API filter rules and ordering safely for the admin web list."""
    raw_base = ServiceRequest.objects.all()
    clean_filters = {}
    invalid_fields = []

    for key in FILTER_PARAM_NAMES:
        raw_val = (params.get(key) or "").strip()
        if not raw_val:
            continue
        if _validate_single_filter(raw_base, key, raw_val):
            clean_filters[key] = raw_val
        else:
            invalid_fields.append(key)

    search_query = (params.get("q") or "").strip()

    raw_ordering = (params.get("ordering") or "").strip()
    if not raw_ordering:
        ordering_param = DEFAULT_ORDERING
    elif raw_ordering in ALLOWED_ORDERINGS:
        ordering_param = raw_ordering
    else:
        ordering_param = DEFAULT_ORDERING
        invalid_fields.append("ordering")

    without_status_filters = {
        k: v for k, v in clean_filters.items() if k != "status"
    }
    qs_without_status = ServiceRequestFilterSet(
        without_status_filters, queryset=raw_base
    ).qs

    if search_query:
        qs_without_status = qs_without_status.filter(
            Q(reference_no__icontains=search_query)
            | Q(title__icontains=search_query)
            | Q(description__icontains=search_query)
        )

    active_status = clean_filters.get("status", "")
    if active_status:
        qs_filtered = ServiceRequestFilterSet(
            {"status": active_status}, queryset=qs_without_status
        ).qs
    else:
        qs_filtered = qs_without_status

    qs_final = (
        qs_filtered.annotate(priority_rank=PRIORITY_RANK_EXPRESSION)
        .select_related(
            "requester",
            "technician",
            "category",
            "building",
            "room",
            "room__building",
        )
        .order_by(*ALLOWED_ORDERINGS[ordering_param])
    )

    has_active_filters = bool(clean_filters or search_query)

    return {
        "queryset": qs_final,
        "queryset_without_status": qs_without_status,
        "clean_filters": clean_filters,
        "active_status": active_status,
        "search_query": search_query,
        "ordering": ordering_param,
        "invalid_fields": invalid_fields,
        "has_active_filters": has_active_filters,
    }


def get_status_tab_counts(queryset_without_status):
    grouped = queryset_without_status.values("status").annotate(count=Count("id"))
    counts_by_status = {row["status"]: row["count"] for row in grouped}
    all_count = sum(counts_by_status.values())

    tabs = []
    for value, label in STATUS_TAB_DEFINITIONS:
        tabs.append(
            {
                "value": value,
                "label": label,
                "count": all_count if value == "" else counts_by_status.get(value, 0),
            }
        )
    return tabs, all_count


def get_request_detail_queryset():
    return ServiceRequest.objects.select_related(
        "requester",
        "technician",
        "assigned_by",
        "category",
        "building",
        "room",
        "room__building",
    ).prefetch_related(
        Prefetch(
            "attachments",
            queryset=RequestAttachment.objects.select_related("uploaded_by").order_by(
                "created_at", "id"
            ),
        ),
        Prefetch(
            "work_logs",
            queryset=WorkLog.objects.select_related("technician").order_by(
                "created_at", "id"
            ),
        ),
        Prefetch(
            "status_history",
            queryset=StatusHistory.objects.select_related("changed_by").order_by(
                "created_at", "id"
            ),
        ),
        Prefetch(
            "comments",
            queryset=RequestComment.objects.select_related("author").order_by(
                "created_at", "id"
            ),
        ),
    )


def get_master_data_buildings(search_query: str = ""):
    qs = Building.objects.annotate(
        room_count=Count("rooms", distinct=True),
        request_count=Count("service_requests", distinct=True),
        open_request_count=Count(
            "service_requests",
            filter=Q(service_requests__status__in=OPEN_REQUEST_STATUSES),
            distinct=True,
        ),
    )
    clean_q = (search_query or "").strip()
    if clean_q:
        qs = qs.filter(Q(name__icontains=clean_q) | Q(code__icontains=clean_q))
    return qs.order_by("name")


def get_master_data_rooms(building_param=None, search_query: str = ""):
    qs = (
        Room.objects.select_related("building")
        .annotate(
            request_count=Count("service_requests", distinct=True),
            open_request_count=Count(
                "service_requests",
                filter=Q(service_requests__status__in=OPEN_REQUEST_STATUSES),
                distinct=True,
            ),
        )
        .order_by("building__name", "floor", "name")
    )
    selected_building_id = ""
    invalid_filter = False

    raw = (building_param or "").strip()
    if raw:
        try:
            int_val = int(raw)
        except (ValueError, TypeError):
            int_val = 0
        if 1 <= int_val <= MAX_BIGINT:
            selected_building_id = str(int_val)
            qs = qs.filter(building_id=int_val)
        else:
            invalid_filter = True

    clean_q = (search_query or "").strip()
    if clean_q:
        qs = qs.filter(
            Q(name__icontains=clean_q)
            | Q(floor__icontains=clean_q)
            | Q(building__name__icontains=clean_q)
            | Q(building__code__icontains=clean_q)
        )

    return qs, selected_building_id, invalid_filter


def get_master_data_categories(search_query: str = ""):
    qs = Category.objects.annotate(
        request_count=Count("service_requests", distinct=True),
        open_request_count=Count(
            "service_requests",
            filter=Q(service_requests__status__in=OPEN_REQUEST_STATUSES),
            distinct=True,
        ),
    )
    clean_q = (search_query or "").strip()
    if clean_q:
        qs = qs.filter(Q(name__icontains=clean_q))
    return qs.order_by("name")


def is_last_active_admin(user) -> bool:
    if user is None or user.role != User.Role.ADMIN or not user.is_active:
        return False
    return not (
        User.objects.filter(role=User.Role.ADMIN, is_active=True)
        .exclude(pk=user.pk)
        .exists()
    )


def build_filtered_users(params):
    qs = User.objects.all().order_by("first_name", "last_name", "email")
    invalid_fields = []

    search_query = (params.get("q") or "").strip()
    if search_query:
        for token in search_query.split():
            qs = qs.filter(
                Q(first_name__icontains=token)
                | Q(last_name__icontains=token)
                | Q(email__icontains=token)
            )

    raw_role = (params.get("role") or "").strip()
    role_filter = ""
    if raw_role:
        if raw_role in User.Role.values:
            role_filter = raw_role
            qs = qs.filter(role=role_filter)
        else:
            invalid_fields.append("role")

    raw_active = (params.get("active") or "").strip().lower()
    active_filter = ""
    if raw_active:
        if raw_active == "active":
            active_filter = "active"
            qs = qs.filter(is_active=True)
        elif raw_active == "inactive":
            active_filter = "inactive"
            qs = qs.filter(is_active=False)
        else:
            invalid_fields.append("active")

    has_active_filters = bool(search_query or role_filter or active_filter)

    return {
        "queryset": qs,
        "search_query": search_query,
        "role": role_filter,
        "active": active_filter,
        "invalid_fields": invalid_fields,
        "has_active_filters": has_active_filters,
    }
