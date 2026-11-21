from datetime import timedelta
from zoneinfo import ZoneInfo

from django.db.models import (
    Aggregate,
    Avg,
    Count,
    DurationField,
    ExpressionWrapper,
    F,
    Q,
)
from django.db.models.functions import TruncDate
from django.utils import timezone

from accounts.models import User
from facilities.models import Building, Category
from maintenance.filters import parse_date_range
from maintenance.models import ServiceRequest

PENDING_STATUSES = (
    ServiceRequest.Status.SUBMITTED,
    ServiceRequest.Status.UNDER_REVIEW,
    ServiceRequest.Status.ASSIGNED,
)

UNRESOLVED_STATUSES = (
    ServiceRequest.Status.SUBMITTED,
    ServiceRequest.Status.UNDER_REVIEW,
    ServiceRequest.Status.ASSIGNED,
    ServiceRequest.Status.IN_PROGRESS,
)

RESOLVED_STATUSES = (
    ServiceRequest.Status.COMPLETED,
    ServiceRequest.Status.CLOSED,
)


class MedianDuration(Aggregate):
    function = "PERCENTILE_CONT"
    template = "%(function)s(0.5) WITHIN GROUP (ORDER BY %(expressions)s)"
    output_field = DurationField()


def _duration_to_hours(duration):
    if duration is None:
        return None
    return round(duration.total_seconds() / 3600.0, 2)


def get_summary_report(*, date_from=None, date_to=None):
    start_dt, end_dt = parse_date_range(date_from, date_to)

    created_q = Q()
    if start_dt is not None:
        created_q &= Q(created_at__gte=start_dt)
    if end_dt is not None:
        created_q &= Q(created_at__lte=end_dt)

    completed_q = Q(status__in=RESOLVED_STATUSES, completed_at__isnull=False)
    if start_dt is not None:
        completed_q &= Q(completed_at__gte=start_dt)
    if end_dt is not None:
        completed_q &= Q(completed_at__lte=end_dt)

    agg = ServiceRequest.objects.aggregate(
        current_pending=Count("id", filter=Q(status__in=PENDING_STATUSES)),
        current_in_progress=Count(
            "id", filter=Q(status=ServiceRequest.Status.IN_PROGRESS)
        ),
        current_unresolved=Count("id", filter=Q(status__in=UNRESOLVED_STATUSES)),
        created_in_range=Count("id", filter=created_q),
        completed_in_range=Count("id", filter=completed_q),
        range_unresolved=Count(
            "id", filter=created_q & Q(status__in=UNRESOLVED_STATUSES)
        ),
        range_completed=Count(
            "id", filter=created_q & Q(status__in=RESOLVED_STATUSES)
        ),
        status_submitted=Count(
            "id",
            filter=created_q & Q(status=ServiceRequest.Status.SUBMITTED),
        ),
        status_under_review=Count(
            "id",
            filter=created_q & Q(status=ServiceRequest.Status.UNDER_REVIEW),
        ),
        status_assigned=Count(
            "id",
            filter=created_q & Q(status=ServiceRequest.Status.ASSIGNED),
        ),
        status_in_progress=Count(
            "id",
            filter=created_q & Q(status=ServiceRequest.Status.IN_PROGRESS),
        ),
        status_completed=Count(
            "id",
            filter=created_q & Q(status=ServiceRequest.Status.COMPLETED),
        ),
        status_closed=Count(
            "id",
            filter=created_q & Q(status=ServiceRequest.Status.CLOSED),
        ),
    )

    oldest_unresolved = (
        ServiceRequest.objects.filter(status__in=UNRESOLVED_STATUSES)
        .select_related(
            "requester",
            "technician",
            "category",
            "building",
            "room",
            "room__building",
        )
        .order_by("created_at", "id")[:10]
    )

    return {
        "current": {
            "pending_count": agg["current_pending"],
            "in_progress_count": agg["current_in_progress"],
            "unresolved_count": agg["current_unresolved"],
            "oldest_unresolved": oldest_unresolved,
        },
        "range": {
            "created_in_range": agg["created_in_range"],
            "completed_in_range": agg["completed_in_range"],
            "unresolved_count": agg["range_unresolved"],
            "completed_count": agg["range_completed"],
            "by_status": {
                ServiceRequest.Status.SUBMITTED: agg["status_submitted"],
                ServiceRequest.Status.UNDER_REVIEW: agg["status_under_review"],
                ServiceRequest.Status.ASSIGNED: agg["status_assigned"],
                ServiceRequest.Status.IN_PROGRESS: agg["status_in_progress"],
                ServiceRequest.Status.COMPLETED: agg["status_completed"],
                ServiceRequest.Status.CLOSED: agg["status_closed"],
            },
        },
    }


def get_turnaround_report(*, date_from=None, date_to=None):
    start_dt, end_dt = parse_date_range(date_from, date_to)

    qs = ServiceRequest.objects.filter(
        status__in=RESOLVED_STATUSES,
        completed_at__isnull=False,
    )
    if start_dt is not None:
        qs = qs.filter(completed_at__gte=start_dt)
    if end_dt is not None:
        qs = qs.filter(completed_at__lte=end_dt)

    created_delta = ExpressionWrapper(
        F("completed_at") - F("created_at"),
        output_field=DurationField(),
    )
    assigned_delta = ExpressionWrapper(
        F("completed_at") - F("assigned_at"),
        output_field=DurationField(),
    )
    has_assigned = Q(assigned_at__isnull=False)

    agg = qs.aggregate(
        created_count=Count("id"),
        created_avg=Avg(created_delta),
        created_median=MedianDuration(created_delta),
        assigned_count=Count("id", filter=has_assigned),
        assigned_avg=Avg(assigned_delta, filter=has_assigned),
        assigned_median=MedianDuration(assigned_delta, filter=has_assigned),
    )

    return {
        "created_to_completed": {
            "count": agg["created_count"],
            "average_hours": _duration_to_hours(agg["created_avg"]),
            "median_hours": _duration_to_hours(agg["created_median"]),
        },
        "assigned_to_completed": {
            "count": agg["assigned_count"],
            "average_hours": _duration_to_hours(agg["assigned_avg"]),
            "median_hours": _duration_to_hours(agg["assigned_median"]),
        },
    }


def get_workload_report(*, date_from=None, date_to=None):
    start_dt, end_dt = parse_date_range(date_from, date_to)

    local_now = timezone.localtime(timezone.now())
    month_start = local_now.replace(
        day=1, hour=0, minute=0, second=0, microsecond=0
    )
    next_month_start = (month_start.replace(day=28) + timedelta(days=4)).replace(
        day=1
    )

    completed_range_q = Q(
        assigned_requests__status__in=RESOLVED_STATUSES,
        assigned_requests__completed_at__isnull=False,
    )
    if start_dt is not None:
        completed_range_q &= Q(assigned_requests__completed_at__gte=start_dt)
    if end_dt is not None:
        completed_range_q &= Q(assigned_requests__completed_at__lte=end_dt)

    return (
        User.objects.filter(role=User.Role.TECHNICIAN, is_active=True)
        .annotate(
            open_jobs=Count(
                "assigned_requests",
                filter=Q(
                    assigned_requests__status__in=[
                        ServiceRequest.Status.ASSIGNED,
                        ServiceRequest.Status.IN_PROGRESS,
                    ]
                ),
            ),
            completed_this_month=Count(
                "assigned_requests",
                filter=Q(
                    assigned_requests__status__in=RESOLVED_STATUSES,
                    assigned_requests__completed_at__gte=month_start,
                    assigned_requests__completed_at__lt=next_month_start,
                ),
            ),
            completed_in_range=Count(
                "assigned_requests",
                filter=completed_range_q,
            ),
        )
        .order_by("first_name", "last_name", "email")
    )


def get_by_category_report(*, date_from=None, date_to=None):
    start_dt, end_dt = parse_date_range(date_from, date_to)

    range_q = Q(service_requests__isnull=False)
    if start_dt is not None:
        range_q &= Q(service_requests__created_at__gte=start_dt)
    if end_dt is not None:
        range_q &= Q(service_requests__created_at__lte=end_dt)

    return (
        Category.objects.all()
        .annotate(
            total=Count("service_requests", filter=range_q),
            pending_count=Count(
                "service_requests",
                filter=range_q & Q(service_requests__status__in=PENDING_STATUSES),
            ),
            in_progress_count=Count(
                "service_requests",
                filter=range_q
                & Q(service_requests__status=ServiceRequest.Status.IN_PROGRESS),
            ),
            unresolved_count=Count(
                "service_requests",
                filter=range_q
                & Q(service_requests__status__in=UNRESOLVED_STATUSES),
            ),
            completed_count=Count(
                "service_requests",
                filter=range_q
                & Q(service_requests__status__in=RESOLVED_STATUSES),
            ),
        )
        .order_by("-total", "name")
    )


def get_by_building_report(*, date_from=None, date_to=None):
    start_dt, end_dt = parse_date_range(date_from, date_to)

    range_q = Q(service_requests__isnull=False)
    if start_dt is not None:
        range_q &= Q(service_requests__created_at__gte=start_dt)
    if end_dt is not None:
        range_q &= Q(service_requests__created_at__lte=end_dt)

    return (
        Building.objects.all()
        .annotate(
            total=Count("service_requests", filter=range_q),
            pending_count=Count(
                "service_requests",
                filter=range_q & Q(service_requests__status__in=PENDING_STATUSES),
            ),
            in_progress_count=Count(
                "service_requests",
                filter=range_q
                & Q(service_requests__status=ServiceRequest.Status.IN_PROGRESS),
            ),
            unresolved_count=Count(
                "service_requests",
                filter=range_q
                & Q(service_requests__status__in=UNRESOLVED_STATUSES),
            ),
            completed_count=Count(
                "service_requests",
                filter=range_q
                & Q(service_requests__status__in=RESOLVED_STATUSES),
            ),
        )
        .order_by("-total", "name")
    )


def get_requests_over_time(date_from=None, date_to=None):
    manila_tz = ZoneInfo("Asia/Manila")
    today_manila = timezone.localtime(timezone.now(), manila_tz).date()

    if date_from is None and date_to is None:
        start_dt, end_dt = parse_date_range(
            (today_manila - timedelta(days=29)).isoformat(),
            today_manila.isoformat(),
        )
    else:
        start_dt, end_dt = parse_date_range(date_from, date_to)
        if end_dt is None:
            _, end_dt = parse_date_range(None, today_manila.isoformat())
        if start_dt is None:
            end_day = timezone.localtime(end_dt, manila_tz).date()
            start_dt, _ = parse_date_range(
                (end_day - timedelta(days=29)).isoformat(),
                None,
            )
        if start_dt > end_dt:
            parse_date_range(
                timezone.localtime(start_dt, manila_tz).date().isoformat(),
                timezone.localtime(end_dt, manila_tz).date().isoformat(),
            )

    rows = (
        ServiceRequest.objects.filter(
            created_at__gte=start_dt,
            created_at__lte=end_dt,
        )
        .annotate(day=TruncDate("created_at", tzinfo=manila_tz))
        .values("day")
        .annotate(count=Count("id"))
        .order_by("day")
    )
    counts_by_day = {row["day"]: row["count"] for row in rows}

    start_day = timezone.localtime(start_dt, manila_tz).date()
    end_day = timezone.localtime(end_dt, manila_tz).date()

    series = []
    current_day = start_day
    while current_day <= end_day:
        series.append(
            {
                "date": current_day.isoformat(),
                "count": counts_by_day.get(current_day, 0),
            }
        )
        current_day += timedelta(days=1)
    return series


def get_technician_summary(technician_id=None, *, date_from=None, date_to=None):
    start_dt, end_dt = parse_date_range(date_from, date_to)

    qs = ServiceRequest.objects.filter(
        status__in=RESOLVED_STATUSES,
        completed_at__isnull=False,
        technician_id__isnull=False,
    )
    if start_dt is not None:
        qs = qs.filter(completed_at__gte=start_dt)
    if end_dt is not None:
        qs = qs.filter(completed_at__lte=end_dt)

    created_delta = ExpressionWrapper(
        F("completed_at") - F("created_at"),
        output_field=DurationField(),
    )
    assigned_delta = ExpressionWrapper(
        F("completed_at") - F("assigned_at"),
        output_field=DurationField(),
    )
    has_assigned = Q(assigned_at__isnull=False)

    if technician_id is not None:
        agg = qs.filter(technician_id=technician_id).aggregate(
            completed_count=Count("id"),
            avg_created=Avg(created_delta),
            avg_assigned=Avg(assigned_delta, filter=has_assigned),
        )
        return {
            "technician_id": technician_id,
            "completed_count": agg["completed_count"],
            "average_hours": _duration_to_hours(agg["avg_created"]),
            "assigned_average_hours": _duration_to_hours(agg["avg_assigned"]),
        }

    grouped = (
        qs.values("technician_id")
        .annotate(
            completed_count=Count("id"),
            avg_created=Avg(created_delta),
            avg_assigned=Avg(assigned_delta, filter=has_assigned),
        )
    )
    return {
        row["technician_id"]: {
            "technician_id": row["technician_id"],
            "completed_count": row["completed_count"],
            "average_hours": _duration_to_hours(row["avg_created"]),
            "assigned_average_hours": _duration_to_hours(row["avg_assigned"]),
        }
        for row in grouped
    }
