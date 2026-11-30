import csv
from datetime import date

from django.conf import settings
from django.contrib import messages
from django.contrib.auth import (
    authenticate,
    login,
    logout,
    update_session_auth_hash,
)
from django.core.paginator import Paginator
from django.db import transaction
from django.http import HttpResponse, JsonResponse
from django.shortcuts import get_object_or_404, redirect, render
from django.urls import reverse
from django.utils import timezone
from django.views import View
from django.views.generic import TemplateView

from accounts.models import User
from dashboard.auth import (
    GENERIC_LOGIN_ERROR,
    LOCKOUT_ERROR,
    NON_ADMIN_ERROR,
    clear_login_failures,
    get_client_ip,
    get_safe_next_url,
    is_locked_out,
    normalize_email,
    record_login_failure,
)
from dashboard.forms import (
    AssignForm,
    BuildingForm,
    CategoryForm,
    NoteForm,
    RequestFilterForm,
    RoomForm,
    SetPriorityForm,
    SetTemporaryPasswordForm,
    UserCreateForm,
    UserEditForm,
    UserFilterForm,
    WebLoginForm,
)
from dashboard.mixins import AdminRequiredMixin
from dashboard.queries import (
    CSV_EXPORT_LIMIT,
    INVALID_DATE_RANGE_MESSAGE,
    INVALID_FILTERS_MESSAGE,
    MANILA_TZ,
    build_filtered_requests,
    build_filtered_users,
    get_master_data_buildings,
    get_master_data_categories,
    get_master_data_rooms,
    get_request_detail_queryset,
    get_status_tab_counts,
    resolve_period,
    sanitize_csv_cell,
)
from facilities.models import Building, Category, Room
from maintenance.models import RequestAttachment, ServiceRequest
from notifications.models import Notification
from maintenance.services import (
    InvalidTransition,
    MissingRequirement,
    NotAllowed,
    available_actions,
    set_priority,
    transition_request,
)
from reports.queries import (
    get_by_building_report,
    get_by_category_report,
    get_requests_over_time,
    get_summary_report,
    get_technician_summary,
    get_turnaround_report,
    get_workload_report,
)

REQUESTS_PER_PAGE = 20
USERS_PER_PAGE = 20
WEB_ADMIN_ACTION_TOKENS = frozenset({"review", "assign", "set_priority", "close"})
MASTER_DATA_TABS = ("buildings", "rooms", "categories")


class WebLoginView(View):
    template_name = "dashboard/login.html"

    def _safe_form_next(self, request, candidate: str | None) -> str:
        raw = (candidate or "").strip()
        if not raw:
            return ""
        safe = get_safe_next_url(request, raw)
        return raw if safe == raw else ""

    def _render_login(self, request, form, *, next_url="", login_error=None, status=200):
        return render(
            request,
            self.template_name,
            {
                "page_title": "Sign in",
                "form": form,
                "next": next_url,
                "login_error": login_error,
            },
            status=status,
        )

    def get(self, request):
        if request.user.is_authenticated and getattr(request.user, "role", None) == User.Role.ADMIN:
            return redirect(get_safe_next_url(request, request.GET.get("next")))
        next_url = self._safe_form_next(request, request.GET.get("next"))
        return self._render_login(request, WebLoginForm(), next_url=next_url)

    def post(self, request):
        raw_next = request.POST.get("next") or request.GET.get("next") or ""
        safe_next = get_safe_next_url(request, raw_next)
        form_next = self._safe_form_next(request, raw_next)
        form = WebLoginForm(request.POST)

        if not form.is_valid():
            return self._render_login(request, form, next_url=form_next, status=200)

        normalized_email = normalize_email(form.cleaned_data["email"])
        password = form.cleaned_data["password"]
        client_ip = get_client_ip(request)

        if is_locked_out(client_ip, normalized_email):
            return self._render_login(
                request,
                form,
                next_url=form_next,
                login_error=LOCKOUT_ERROR,
                status=429,
            )

        user = authenticate(request, email=normalized_email, password=password)
        if user is None:
            record_login_failure(client_ip, normalized_email)
            return self._render_login(
                request,
                form,
                next_url=form_next,
                login_error=GENERIC_LOGIN_ERROR,
                status=200,
            )

        clear_login_failures(client_ip, normalized_email)
        if user.role != User.Role.ADMIN:
            if request.user.is_authenticated:
                logout(request)
            return self._render_login(
                request,
                form,
                next_url=form_next,
                login_error=NON_ADMIN_ERROR,
                status=403,
            )

        login(request, user)
        return redirect(safe_next)


class WebLogoutView(View):
    http_method_names = ["post"]

    def post(self, request):
        logout(request)
        messages.info(request, "You have been signed out.")
        return redirect(settings.LOGOUT_REDIRECT_URL)


class DashboardView(AdminRequiredMixin, TemplateView):
    template_name = "dashboard/index.html"

    def get_context_data(self, **kwargs):
        context = super().get_context_data(**kwargs)
        selected_period, date_from, date_to, period_label, alerts = resolve_period(
            self.request.GET
        )

        summary = get_summary_report(date_from=date_from, date_to=date_to) or {}
        turnaround = get_turnaround_report(date_from=date_from, date_to=date_to) or {}
        by_category_qs = get_by_category_report(date_from=date_from, date_to=date_to)
        workload_qs = get_workload_report(date_from=date_from, date_to=date_to)
        over_time_series = get_requests_over_time(date_from=date_from, date_to=date_to) or []

        recent_requests = list(
            ServiceRequest.objects.select_related(
                "category", "building", "room", "requester", "technician"
            ).order_by("-created_at", "-id")[:5]
        )

        current_summary = summary.get("current") or {}
        range_summary = summary.get("range") or {}
        created_turnaround = turnaround.get("created_to_completed") or {}

        kpi_pending = current_summary.get("pending_count")
        kpi_in_progress = current_summary.get("in_progress_count")
        kpi_completed = range_summary.get("completed_in_range")
        kpi_avg_turnaround = created_turnaround.get("average_hours")
        kpi_median_turnaround = created_turnaround.get("median_hours")

        if kpi_median_turnaround is not None:
            turnaround_subtitle = f"Median {kpi_median_turnaround} h (created to completed)"
        else:
            turnaround_subtitle = "Created to completed"

        oldest_raw = current_summary.get("oldest_unresolved")
        oldest_unresolved = list(oldest_raw[:5]) if oldest_raw is not None else []
        by_category = list(by_category_qs) if by_category_qs is not None else []
        workload = list(workload_qs) if workload_qs is not None else []

        has_over_time_data = any(item.get("count", 0) > 0 for item in over_time_series)
        has_category_data = any(getattr(cat, "total", 0) > 0 for cat in by_category)

        requests_over_time_chart = {
            "labels": [
                date.fromisoformat(item["date"]).strftime("%b %d")
                for item in over_time_series
            ],
            "dates": [item["date"] for item in over_time_series],
            "counts": [item["count"] for item in over_time_series],
        }
        by_category_chart = {
            "labels": [cat.name for cat in by_category],
            "counts": [cat.total for cat in by_category],
        }

        context.update(
            {
                "page_title": "Dashboard",
                "active_nav": "home",
                "alerts": alerts,
                "selected_period": selected_period,
                "date_from": date_from,
                "date_to": date_to,
                "period_label": period_label,
                "kpi_pending": kpi_pending,
                "kpi_in_progress": kpi_in_progress,
                "kpi_completed": kpi_completed,
                "kpi_avg_turnaround": kpi_avg_turnaround,
                "turnaround_subtitle": turnaround_subtitle,
                "over_time_series": over_time_series,
                "has_over_time_data": has_over_time_data,
                "requests_over_time_chart": requests_over_time_chart,
                "by_category": by_category,
                "has_category_data": has_category_data,
                "by_category_chart": by_category_chart,
                "recent_requests": recent_requests,
                "workload": workload,
                "oldest_unresolved": oldest_unresolved,
            }
        )
        return context


class RequestListView(AdminRequiredMixin, View):
    template_name = "dashboard/requests/list.html"

    def _export_csv(self, queryset):
        today_str = timezone.localtime(timezone.now(), MANILA_TZ).strftime("%Y%m%d")
        response = HttpResponse(content_type="text/csv; charset=utf-8")
        response["Content-Disposition"] = (
            f'attachment; filename="requests-{today_str}.csv"'
        )
        response.write("\ufeff")

        writer = csv.writer(response)
        writer.writerow(
            [
                "reference_no",
                "title",
                "status",
                "priority",
                "category",
                "building",
                "room",
                "requester_email",
                "technician_email",
                "created_at",
                "completed_at",
            ]
        )
        for req in queryset[:CSV_EXPORT_LIMIT]:
            created_str = timezone.localtime(req.created_at, MANILA_TZ).isoformat(
                timespec="seconds"
            )
            completed_str = (
                timezone.localtime(req.completed_at, MANILA_TZ).isoformat(
                    timespec="seconds"
                )
                if req.completed_at
                else ""
            )
            writer.writerow(
                [
                    sanitize_csv_cell(req.reference_no),
                    sanitize_csv_cell(req.title),
                    sanitize_csv_cell(req.status),
                    sanitize_csv_cell(req.priority),
                    sanitize_csv_cell(req.category.name),
                    sanitize_csv_cell(req.building.name),
                    sanitize_csv_cell(req.room.name if req.room else ""),
                    sanitize_csv_cell(req.requester.email),
                    sanitize_csv_cell(req.technician.email if req.technician else ""),
                    sanitize_csv_cell(created_str),
                    sanitize_csv_cell(completed_str),
                ]
            )
        return response

    def get(self, request):
        result = build_filtered_requests(request.GET)

        if (request.GET.get("export") or "").strip().lower() == "csv":
            return self._export_csv(result["queryset"])

        alerts = []
        if result["invalid_fields"]:
            alerts.append({"level": "error", "message": INVALID_FILTERS_MESSAGE})

        status_tabs, all_count = get_status_tab_counts(
            result["queryset_without_status"]
        )

        paginator = Paginator(result["queryset"], REQUESTS_PER_PAGE)
        page_obj = paginator.get_page(request.GET.get("page"))

        if page_obj.paginator.count == 0 and result["has_active_filters"]:
            has_any_requests = ServiceRequest.objects.exists()
        else:
            has_any_requests = all_count > 0 or page_obj.paginator.count > 0

        form_data = {
            **result["clean_filters"],
            "q": result["search_query"],
            "ordering": result["ordering"],
        }
        filter_form = RequestFilterForm(data=form_data)

        return render(
            request,
            self.template_name,
            {
                "page_title": "Requests",
                "active_nav": "requests",
                "alerts": alerts,
                "status_tabs": status_tabs,
                "active_status": result["active_status"],
                "filter_form": filter_form,
                "page_obj": page_obj,
                "has_active_filters": result["has_active_filters"],
                "has_any_requests": has_any_requests,
            },
        )


class RequestDetailView(AdminRequiredMixin, View):
    template_name = "dashboard/requests/detail.html"

    def get(self, request, pk):
        req = get_object_or_404(get_request_detail_queryset(), pk=pk)

        all_actions = available_actions(req, request.user)
        web_actions = [a for a in all_actions if a in WEB_ADMIN_ACTION_TOKENS]

        all_attachments = list(req.attachments.all())
        evidence_attachments = [
            a for a in all_attachments if a.kind == RequestAttachment.Kind.EVIDENCE
        ]
        before_attachments = [
            a for a in all_attachments if a.kind == RequestAttachment.Kind.BEFORE
        ]
        after_attachments = [
            a for a in all_attachments if a.kind == RequestAttachment.Kind.AFTER
        ]

        review_form = (
            NoteForm(auto_id="id_review_%s") if "review" in web_actions else None
        )
        assign_form = (
            AssignForm(initial={"priority": req.priority}, auto_id="id_assign_%s")
            if "assign" in web_actions
            else None
        )
        priority_form = (
            SetPriorityForm(
                initial={"priority": req.priority}, auto_id="id_priority_%s"
            )
            if "set_priority" in web_actions
            else None
        )
        close_form = (
            NoteForm(auto_id="id_close_%s") if "close" in web_actions else None
        )

        return render(
            request,
            self.template_name,
            {
                "page_title": req.reference_no,
                "active_nav": "requests",
                "req": req,
                "web_actions": web_actions,
                "evidence_attachments": evidence_attachments,
                "before_attachments": before_attachments,
                "after_attachments": after_attachments,
                "status_history": list(req.status_history.all()),
                "work_logs": list(req.work_logs.all()),
                "review_form": review_form,
                "assign_form": assign_form,
                "priority_form": priority_form,
                "close_form": close_form,
            },
        )


class _BaseRequestActionView(AdminRequiredMixin, View):
    http_method_names = ["post"]

    def _get_request_obj(self, pk):
        return get_object_or_404(ServiceRequest, pk=pk)

    def _redirect_detail(self, pk):
        return redirect("dashboard:request-detail", pk=pk)


class RequestReviewActionView(_BaseRequestActionView):
    def post(self, request, pk):
        req = self._get_request_obj(pk)
        form = NoteForm(request.POST)
        note = form.cleaned_data.get("note", "") if form.is_valid() else ""
        try:
            transition_request(
                req,
                ServiceRequest.Status.UNDER_REVIEW,
                request.user,
                note=note,
            )
        except (InvalidTransition, NotAllowed, MissingRequirement) as exc:
            messages.error(request, exc.message)
        else:
            messages.success(
                request, f"Request {req.reference_no} is now under review."
            )
        return self._redirect_detail(pk)


class RequestAssignActionView(_BaseRequestActionView):
    def post(self, request, pk):
        req = self._get_request_obj(pk)
        form = AssignForm(request.POST)
        if form.is_valid():
            technician = form.cleaned_data["technician"]
            priority = form.cleaned_data.get("priority") or None
            note = form.cleaned_data.get("note", "")
        else:
            technician = (request.POST.get("technician") or "").strip() or None
            priority = (request.POST.get("priority") or "").strip() or None
            note = request.POST.get("note", "")

        try:
            updated = transition_request(
                req,
                ServiceRequest.Status.ASSIGNED,
                request.user,
                note=note,
                technician=technician,
                priority=priority,
            )
        except (InvalidTransition, NotAllowed, MissingRequirement) as exc:
            messages.error(request, exc.message)
        else:
            tech_name = (
                updated.technician.get_full_name() or updated.technician.email
            )
            messages.success(
                request,
                f"Request {updated.reference_no} has been assigned to {tech_name}.",
            )
        return self._redirect_detail(pk)


class RequestSetPriorityActionView(_BaseRequestActionView):
    def post(self, request, pk):
        req = self._get_request_obj(pk)
        form = SetPriorityForm(request.POST)
        if form.is_valid():
            priority = form.cleaned_data["priority"]
            note = form.cleaned_data.get("note", "")
        else:
            priority = (request.POST.get("priority") or "").strip()
            note = request.POST.get("note", "")

        try:
            updated = set_priority(req, priority, request.user, note=note)
        except (InvalidTransition, NotAllowed, MissingRequirement) as exc:
            messages.error(request, exc.message)
        else:
            messages.success(
                request,
                f"Priority updated to {updated.get_priority_display()}.",
            )
        return self._redirect_detail(pk)


class RequestCloseActionView(_BaseRequestActionView):
    def post(self, request, pk):
        req = self._get_request_obj(pk)
        form = NoteForm(request.POST)
        note = form.cleaned_data.get("note", "") if form.is_valid() else ""
        try:
            transition_request(
                req,
                ServiceRequest.Status.CLOSED,
                request.user,
                note=note,
            )
        except (InvalidTransition, NotAllowed, MissingRequirement) as exc:
            messages.error(request, exc.message)
        else:
            messages.success(request, f"Request {req.reference_no} has been closed.")
        return self._redirect_detail(pk)


class TechniciansView(AdminRequiredMixin, View):
    template_name = "dashboard/technicians.html"

    def get(self, request):
        selected_period, date_from, date_to, period_label, alerts = resolve_period(
            request.GET
        )

        workload_qs = get_workload_report(date_from=date_from, date_to=date_to)
        workload = list(workload_qs) if workload_qs is not None else []
        turnaround_by_tech = (
            get_technician_summary(date_from=date_from, date_to=date_to) or {}
        )

        technician_rows = []
        for tech in workload:
            tech_summary = turnaround_by_tech.get(tech.pk) or {}
            technician_rows.append(
                {
                    "user": tech,
                    "open_jobs": tech.open_jobs,
                    "completed_this_month": tech.completed_this_month,
                    "completed_in_range": tech.completed_in_range,
                    "average_turnaround_hours": tech_summary.get("average_hours"),
                }
            )

        return render(
            request,
            self.template_name,
            {
                "page_title": "Technicians",
                "active_nav": "technicians",
                "alerts": alerts,
                "selected_period": selected_period,
                "date_from": date_from,
                "date_to": date_to,
                "period_label": period_label,
                "technician_rows": technician_rows,
            },
        )


class ReportsView(AdminRequiredMixin, View):
    template_name = "dashboard/reports.html"

    def _export_csv(
        self,
        *,
        date_from,
        date_to,
        current_summary,
        range_summary,
        created_turnaround,
        assigned_turnaround,
        by_category,
        by_building,
        workload,
    ):
        response = HttpResponse(content_type="text/csv; charset=utf-8")
        response["Content-Disposition"] = (
            f'attachment; filename="reports-{date_from}-to-{date_to}.csv"'
        )
        response.write("\ufeff")

        writer = csv.writer(response)

        writer.writerow(["Summary"])
        writer.writerow(["metric", "value"])
        summary_rows = [
            ("date_from", date_from),
            ("date_to", date_to),
            ("current_pending", current_summary.get("pending_count")),
            ("current_in_progress", current_summary.get("in_progress_count")),
            ("current_unresolved", current_summary.get("unresolved_count")),
            ("created_in_range", range_summary.get("created_in_range")),
            ("completed_in_range", range_summary.get("completed_in_range")),
            (
                "created_to_completed_average_hours",
                created_turnaround.get("average_hours"),
            ),
            (
                "created_to_completed_median_hours",
                created_turnaround.get("median_hours"),
            ),
            (
                "assigned_to_completed_average_hours",
                assigned_turnaround.get("average_hours"),
            ),
            (
                "assigned_to_completed_median_hours",
                assigned_turnaround.get("median_hours"),
            ),
        ]
        by_status = range_summary.get("by_status") or {}
        for status_val, _label in ServiceRequest.Status.choices:
            summary_rows.append((f"status_{status_val}", by_status.get(status_val, 0)))

        for metric, val in summary_rows:
            writer.writerow([sanitize_csv_cell(metric), sanitize_csv_cell(val)])

        writer.writerow([])
        writer.writerow(["By Category"])
        writer.writerow(
            ["category", "total", "pending", "in_progress", "unresolved", "completed"]
        )
        for cat in by_category:
            writer.writerow(
                [
                    sanitize_csv_cell(cat.name),
                    sanitize_csv_cell(cat.total),
                    sanitize_csv_cell(cat.pending_count),
                    sanitize_csv_cell(cat.in_progress_count),
                    sanitize_csv_cell(cat.unresolved_count),
                    sanitize_csv_cell(cat.completed_count),
                ]
            )

        writer.writerow([])
        writer.writerow(["By Building"])
        writer.writerow(
            [
                "building",
                "code",
                "total",
                "pending",
                "in_progress",
                "unresolved",
                "completed",
            ]
        )
        for bldg in by_building:
            writer.writerow(
                [
                    sanitize_csv_cell(bldg.name),
                    sanitize_csv_cell(bldg.code),
                    sanitize_csv_cell(bldg.total),
                    sanitize_csv_cell(bldg.pending_count),
                    sanitize_csv_cell(bldg.in_progress_count),
                    sanitize_csv_cell(bldg.unresolved_count),
                    sanitize_csv_cell(bldg.completed_count),
                ]
            )

        writer.writerow([])
        writer.writerow(["Technician Workload"])
        writer.writerow(
            [
                "technician",
                "email",
                "open_jobs",
                "completed_this_month",
                "completed_in_range",
            ]
        )
        for tech in workload:
            writer.writerow(
                [
                    sanitize_csv_cell(tech.get_full_name() or tech.email),
                    sanitize_csv_cell(tech.email),
                    sanitize_csv_cell(tech.open_jobs),
                    sanitize_csv_cell(tech.completed_this_month),
                    sanitize_csv_cell(tech.completed_in_range),
                ]
            )

        return response

    def get(self, request):
        selected_period, date_from, date_to, period_label, alerts = resolve_period(
            request.GET
        )

        summary = get_summary_report(date_from=date_from, date_to=date_to) or {}
        turnaround = get_turnaround_report(date_from=date_from, date_to=date_to) or {}
        workload_qs = get_workload_report(date_from=date_from, date_to=date_to)
        by_category_qs = get_by_category_report(date_from=date_from, date_to=date_to)
        by_building_qs = get_by_building_report(date_from=date_from, date_to=date_to)

        current_summary = summary.get("current") or {}
        range_summary = summary.get("range") or {}
        created_turnaround = turnaround.get("created_to_completed") or {}
        assigned_turnaround = turnaround.get("assigned_to_completed") or {}

        workload = list(workload_qs) if workload_qs is not None else []
        by_category = list(by_category_qs) if by_category_qs is not None else []
        by_building = list(by_building_qs) if by_building_qs is not None else []
        oldest_raw = current_summary.get("oldest_unresolved")
        oldest_unresolved = list(oldest_raw) if oldest_raw is not None else []

        if (request.GET.get("export") or "").strip().lower() == "csv":
            return self._export_csv(
                date_from=date_from,
                date_to=date_to,
                current_summary=current_summary,
                range_summary=range_summary,
                created_turnaround=created_turnaround,
                assigned_turnaround=assigned_turnaround,
                by_category=by_category,
                by_building=by_building,
                workload=workload,
            )

        by_status_map = range_summary.get("by_status") or {}
        status_breakdown = [
            {
                "status": status_val,
                "label": status_label,
                "count": by_status_map.get(status_val, 0),
            }
            for status_val, status_label in ServiceRequest.Status.choices
        ]

        assigned_avg = assigned_turnaround.get("average_hours")
        assigned_median = assigned_turnaround.get("median_hours")
        avg_subtitle = (
            f"Assigned to completed: {assigned_avg} h"
            if assigned_avg is not None
            else "Created to completed"
        )
        median_subtitle = (
            f"Assigned to completed: {assigned_median} h"
            if assigned_median is not None
            else "Created to completed"
        )

        has_category_data = any(getattr(cat, "total", 0) > 0 for cat in by_category)
        has_building_data = any(getattr(bldg, "total", 0) > 0 for bldg in by_building)

        by_category_chart = {
            "labels": [cat.name for cat in by_category],
            "counts": [cat.total for cat in by_category],
        }
        by_building_chart = {
            "labels": [bldg.name for bldg in by_building],
            "counts": [bldg.total for bldg in by_building],
        }

        return render(
            request,
            self.template_name,
            {
                "page_title": "Reports",
                "active_nav": "reports",
                "alerts": alerts,
                "selected_period": selected_period,
                "date_from": date_from,
                "date_to": date_to,
                "period_label": period_label,
                "kpi_pending": current_summary.get("pending_count"),
                "kpi_unresolved": current_summary.get("unresolved_count"),
                "kpi_created_in_range": range_summary.get("created_in_range"),
                "kpi_completed_in_range": range_summary.get("completed_in_range"),
                "kpi_avg_turnaround": created_turnaround.get("average_hours"),
                "kpi_median_turnaround": created_turnaround.get("median_hours"),
                "avg_turnaround_subtitle": avg_subtitle,
                "median_turnaround_subtitle": median_subtitle,
                "status_breakdown": status_breakdown,
                "workload": workload,
                "by_category": by_category,
                "has_category_data": has_category_data,
                "by_category_chart": by_category_chart,
                "by_building": by_building,
                "has_building_data": has_building_data,
                "by_building_chart": by_building_chart,
                "oldest_unresolved": oldest_unresolved,
            },
        )


def _master_data_url(tab: str, building_id: str = "") -> str:
    base = reverse("dashboard:master-data")
    if tab == "rooms" and building_id:
        return f"{base}?tab=rooms&building={building_id}"
    return f"{base}?tab={tab}"


class MasterDataIndexView(AdminRequiredMixin, View):
    template_name = "dashboard/master_data/index.html"

    def get(self, request):
        raw_tab = (request.GET.get("tab") or "buildings").strip().lower()
        active_tab = raw_tab if raw_tab in MASTER_DATA_TABS else "buildings"

        alerts = []
        buildings = list(get_master_data_buildings())
        categories = list(get_master_data_categories())
        rooms_qs, selected_building_id, invalid_building = get_master_data_rooms(
            request.GET.get("building") if active_tab == "rooms" else None
        )
        if invalid_building:
            alerts.append({"level": "error", "message": INVALID_FILTERS_MESSAGE})
        rooms = list(rooms_qs)
        total_rooms_count = Room.objects.count() if selected_building_id else len(rooms)

        return render(
            request,
            self.template_name,
            {
                "page_title": "Master data",
                "active_nav": "master-data",
                "alerts": alerts,
                "active_tab": active_tab,
                "buildings": buildings,
                "rooms": rooms,
                "categories": categories,
                "selected_building_id": selected_building_id,
                "buildings_count": len(buildings),
                "rooms_count": total_rooms_count,
                "categories_count": len(categories),
            },
        )


class BuildingCreateView(AdminRequiredMixin, View):
    template_name = "dashboard/master_data/building_form.html"

    def get(self, request):
        return render(
            request,
            self.template_name,
            {
                "page_title": "Add building",
                "active_nav": "master-data",
                "form": BuildingForm(),
                "is_edit": False,
            },
        )

    def post(self, request):
        form = BuildingForm(request.POST)
        if form.is_valid():
            building = form.save()
            messages.success(request, f'Building "{building.name}" ({building.code}) created.')
            return redirect(_master_data_url("buildings"))
        return render(
            request,
            self.template_name,
            {
                "page_title": "Add building",
                "active_nav": "master-data",
                "form": form,
                "is_edit": False,
            },
        )


class BuildingEditView(AdminRequiredMixin, View):
    template_name = "dashboard/master_data/building_form.html"

    def get(self, request, pk):
        building = get_object_or_404(Building, pk=pk)
        return render(
            request,
            self.template_name,
            {
                "page_title": f"Edit {building.name}",
                "active_nav": "master-data",
                "form": BuildingForm(instance=building),
                "building": building,
                "is_edit": True,
            },
        )

    def post(self, request, pk):
        building = get_object_or_404(Building, pk=pk)
        form = BuildingForm(request.POST, instance=building)
        if form.is_valid():
            updated = form.save()
            messages.success(request, f'Building "{updated.name}" ({updated.code}) updated.')
            return redirect(_master_data_url("buildings"))
        return render(
            request,
            self.template_name,
            {
                "page_title": f"Edit {building.name}",
                "active_nav": "master-data",
                "form": form,
                "building": building,
                "is_edit": True,
            },
        )


class BuildingToggleActiveView(AdminRequiredMixin, View):
    http_method_names = ["post"]

    def post(self, request, pk):
        building = get_object_or_404(Building, pk=pk)
        action = (request.POST.get("action") or "").strip().lower()
        if action == "deactivate":
            building.is_active = False
        elif action == "activate":
            building.is_active = True
        else:
            building.is_active = not building.is_active
        building.save(update_fields=["is_active"])
        state_word = "activated" if building.is_active else "deactivated"
        messages.success(request, f'Building "{building.name}" {state_word}.')
        return redirect(_master_data_url("buildings"))


class RoomCreateView(AdminRequiredMixin, View):
    template_name = "dashboard/master_data/room_form.html"

    def get(self, request):
        initial = {}
        raw_building = (request.GET.get("building") or "").strip()
        if raw_building.isdigit():
            initial["building"] = int(raw_building)
        return render(
            request,
            self.template_name,
            {
                "page_title": "Add room",
                "active_nav": "master-data",
                "form": RoomForm(initial=initial),
                "is_edit": False,
            },
        )

    def post(self, request):
        form = RoomForm(request.POST)
        if form.is_valid():
            room = form.save()
            messages.success(
                request, f'Room "{room.name}" in {room.building.name} created.'
            )
            return redirect(_master_data_url("rooms", str(room.building_id)))
        return render(
            request,
            self.template_name,
            {
                "page_title": "Add room",
                "active_nav": "master-data",
                "form": form,
                "is_edit": False,
            },
        )


class RoomEditView(AdminRequiredMixin, View):
    template_name = "dashboard/master_data/room_form.html"

    def get(self, request, pk):
        room = get_object_or_404(Room.objects.select_related("building"), pk=pk)
        return render(
            request,
            self.template_name,
            {
                "page_title": f"Edit {room.name}",
                "active_nav": "master-data",
                "form": RoomForm(instance=room),
                "room": room,
                "is_edit": True,
            },
        )

    def post(self, request, pk):
        room = get_object_or_404(Room.objects.select_related("building"), pk=pk)
        form = RoomForm(request.POST, instance=room)
        if form.is_valid():
            updated = form.save()
            messages.success(request, f'Room "{updated.name}" updated.')
            return redirect(_master_data_url("rooms", str(updated.building_id)))
        return render(
            request,
            self.template_name,
            {
                "page_title": f"Edit {room.name}",
                "active_nav": "master-data",
                "form": form,
                "room": room,
                "is_edit": True,
            },
        )


class RoomToggleActiveView(AdminRequiredMixin, View):
    http_method_names = ["post"]

    def post(self, request, pk):
        room = get_object_or_404(Room.objects.select_related("building"), pk=pk)
        action = (request.POST.get("action") or "").strip().lower()
        if action == "deactivate":
            room.is_active = False
        elif action == "activate":
            room.is_active = True
        else:
            room.is_active = not room.is_active
        room.save(update_fields=["is_active"])
        state_word = "activated" if room.is_active else "deactivated"
        messages.success(request, f'Room "{room.name}" {state_word}.')
        building_filter = (request.POST.get("building") or "").strip()
        return redirect(
            _master_data_url("rooms", building_filter if building_filter.isdigit() else "")
        )


class CategoryCreateView(AdminRequiredMixin, View):
    template_name = "dashboard/master_data/category_form.html"

    def get(self, request):
        return render(
            request,
            self.template_name,
            {
                "page_title": "Add category",
                "active_nav": "master-data",
                "form": CategoryForm(),
                "is_edit": False,
            },
        )

    def post(self, request):
        form = CategoryForm(request.POST)
        if form.is_valid():
            category = form.save()
            messages.success(request, f'Category "{category.name}" created.')
            return redirect(_master_data_url("categories"))
        return render(
            request,
            self.template_name,
            {
                "page_title": "Add category",
                "active_nav": "master-data",
                "form": form,
                "is_edit": False,
            },
        )


class CategoryEditView(AdminRequiredMixin, View):
    template_name = "dashboard/master_data/category_form.html"

    def get(self, request, pk):
        category = get_object_or_404(Category, pk=pk)
        return render(
            request,
            self.template_name,
            {
                "page_title": f"Edit {category.name}",
                "active_nav": "master-data",
                "form": CategoryForm(instance=category),
                "category": category,
                "is_edit": True,
            },
        )

    def post(self, request, pk):
        category = get_object_or_404(Category, pk=pk)
        form = CategoryForm(request.POST, instance=category)
        if form.is_valid():
            updated = form.save()
            messages.success(request, f'Category "{updated.name}" updated.')
            return redirect(_master_data_url("categories"))
        return render(
            request,
            self.template_name,
            {
                "page_title": f"Edit {category.name}",
                "active_nav": "master-data",
                "form": form,
                "category": category,
                "is_edit": True,
            },
        )


class CategoryToggleActiveView(AdminRequiredMixin, View):
    http_method_names = ["post"]

    def post(self, request, pk):
        category = get_object_or_404(Category, pk=pk)
        action = (request.POST.get("action") or "").strip().lower()
        if action == "deactivate":
            category.is_active = False
        elif action == "activate":
            category.is_active = True
        else:
            category.is_active = not category.is_active
        category.save(update_fields=["is_active"])
        state_word = "activated" if category.is_active else "deactivated"
        messages.success(request, f'Category "{category.name}" {state_word}.')
        return redirect(_master_data_url("categories"))


class UserListView(AdminRequiredMixin, View):
    template_name = "dashboard/users/list.html"

    def get(self, request):
        result = build_filtered_users(request.GET)
        alerts = []
        if result["invalid_fields"]:
            alerts.append({"level": "error", "message": INVALID_FILTERS_MESSAGE})

        paginator = Paginator(result["queryset"], USERS_PER_PAGE)
        page_obj = paginator.get_page(request.GET.get("page"))

        filter_form = UserFilterForm(
            data={
                "q": result["search_query"],
                "role": result["role"],
                "active": result["active"],
            }
        )

        return render(
            request,
            self.template_name,
            {
                "page_title": "Users",
                "active_nav": "users",
                "alerts": alerts,
                "filter_form": filter_form,
                "page_obj": page_obj,
                "has_active_filters": result["has_active_filters"],
            },
        )


class UserCreateView(AdminRequiredMixin, View):
    template_name = "dashboard/users/form.html"

    def get(self, request):
        return render(
            request,
            self.template_name,
            {
                "page_title": "Add user",
                "active_nav": "users",
                "form": UserCreateForm(),
                "is_edit": False,
            },
        )

    def post(self, request):
        form = UserCreateForm(request.POST)
        if form.is_valid():
            data = form.cleaned_data
            user = User.objects.create_user(
                email=data["email"],
                password=data["temporary_password"],
                first_name=data["first_name"],
                last_name=data["last_name"],
                role=data["role"],
                phone=data["phone"],
                department=data["department"],
            )
            messages.success(request, f"User {user.email} created.")
            return redirect("dashboard:users")
        return render(
            request,
            self.template_name,
            {
                "page_title": "Add user",
                "active_nav": "users",
                "form": form,
                "is_edit": False,
            },
        )


class UserEditView(AdminRequiredMixin, View):
    template_name = "dashboard/users/form.html"

    def get(self, request, pk):
        target_user = get_object_or_404(User, pk=pk)
        return render(
            request,
            self.template_name,
            {
                "page_title": f"Edit {target_user.email}",
                "active_nav": "users",
                "form": UserEditForm(instance=target_user, actor=request.user),
                "target_user": target_user,
                "is_edit": True,
                "is_self": target_user.pk == request.user.pk,
            },
        )

    def post(self, request, pk):
        target_user = get_object_or_404(User, pk=pk)
        original_role = target_user.role
        form = UserEditForm(request.POST, instance=target_user, actor=request.user)

        if form.is_valid():
            new_role = form.cleaned_data["role"]
            with transaction.atomic():
                locked_target = User.objects.select_for_update().get(pk=pk)
                if new_role != original_role:
                    if locked_target.role == User.Role.ADMIN and locked_target.is_active:
                        other_active_admin_ids = list(
                            User.objects.select_for_update()
                            .filter(role=User.Role.ADMIN, is_active=True)
                            .exclude(pk=locked_target.pk)
                            .values_list("pk", flat=True)
                        )
                        if not other_active_admin_ids:
                            form.add_error(
                                "role",
                                "Cannot change the role of the last active administrator.",
                            )
                            return render(
                                request,
                                self.template_name,
                                {
                                    "page_title": f"Edit {target_user.email}",
                                    "active_nav": "users",
                                    "form": form,
                                    "target_user": target_user,
                                    "is_edit": True,
                                    "is_self": target_user.pk == request.user.pk,
                                },
                            )
                    if locked_target.pk == request.user.pk:
                        form.add_error("role", "You cannot change your own role.")
                        return render(
                            request,
                            self.template_name,
                            {
                                "page_title": f"Edit {target_user.email}",
                                "active_nav": "users",
                                "form": form,
                                "target_user": target_user,
                                "is_edit": True,
                                "is_self": True,
                            },
                        )

                locked_target.email = form.cleaned_data["email"]
                locked_target.first_name = form.cleaned_data["first_name"]
                locked_target.last_name = form.cleaned_data["last_name"]
                locked_target.role = new_role
                locked_target.phone = form.cleaned_data["phone"]
                locked_target.department = form.cleaned_data["department"]
                locked_target.save()

            messages.success(request, f"User {locked_target.email} updated.")
            return redirect("dashboard:users")

        return render(
            request,
            self.template_name,
            {
                "page_title": f"Edit {target_user.email}",
                "active_nav": "users",
                "form": form,
                "target_user": target_user,
                "is_edit": True,
                "is_self": target_user.pk == request.user.pk,
            },
        )


class UserToggleActiveView(AdminRequiredMixin, View):
    http_method_names = ["post"]

    def post(self, request, pk):
        action = (request.POST.get("action") or "").strip().lower()

        with transaction.atomic():
            target_user = get_object_or_404(
                User.objects.select_for_update(), pk=pk
            )
            if action == "deactivate":
                desired_active = False
            elif action == "activate":
                desired_active = True
            else:
                desired_active = not target_user.is_active

            if not desired_active:
                if target_user.role == User.Role.ADMIN and target_user.is_active:
                    other_active_admin_ids = list(
                        User.objects.select_for_update()
                        .filter(role=User.Role.ADMIN, is_active=True)
                        .exclude(pk=target_user.pk)
                        .values_list("pk", flat=True)
                    )
                    if not other_active_admin_ids:
                        messages.error(
                            request,
                            "Cannot deactivate the last active administrator.",
                        )
                        return redirect("dashboard:users")

                if target_user.pk == request.user.pk:
                    messages.error(
                        request, "You cannot deactivate your own account."
                    )
                    return redirect("dashboard:users")

            target_user.is_active = desired_active
            target_user.save(update_fields=["is_active"])

        state_word = "activated" if target_user.is_active else "deactivated"
        messages.success(request, f"User {target_user.email} {state_word}.")
        return redirect("dashboard:users")


class UserSetPasswordView(AdminRequiredMixin, View):
    template_name = "dashboard/users/password_form.html"

    def get(self, request, pk):
        target_user = get_object_or_404(User, pk=pk)
        return render(
            request,
            self.template_name,
            {
                "page_title": f"Set temporary password",
                "active_nav": "users",
                "target_user": target_user,
                "form": SetTemporaryPasswordForm(target_user=target_user),
            },
        )

    def post(self, request, pk):
        target_user = get_object_or_404(User, pk=pk)
        form = SetTemporaryPasswordForm(request.POST, target_user=target_user)
        if form.is_valid():
            target_user.set_password(form.cleaned_data["new_password"])
            target_user.save(update_fields=["password"])
            if target_user.pk == request.user.pk:
                update_session_auth_hash(request, target_user)
            messages.success(
                request,
                f"Temporary password updated for {target_user.email}. Existing mobile sessions have been signed out.",
            )
            return redirect("dashboard:users")

        return render(
            request,
            self.template_name,
            {
                "page_title": "Set temporary password",
                "active_nav": "users",
                "target_user": target_user,
                "form": form,
            },
        )


def _format_notification_time(dt, now):
    """Format a compact relative or short-date timestamp for the web dropdown."""
    diff_seconds = max(0, int((now - dt).total_seconds()))
    if diff_seconds < 60:
        return "Just now"
    if diff_seconds < 3600:
        return f"{diff_seconds // 60}m ago"
    if diff_seconds < 86400:
        return f"{diff_seconds // 3600}h ago"
    if diff_seconds < 604800:
        return f"{diff_seconds // 86400}d ago"
    return timezone.localtime(dt, MANILA_TZ).strftime("%b %d")


class WebNotificationUnreadCountView(AdminRequiredMixin, View):
    """Return the current admin's unread notification count as JSON."""

    def get(self, request):
        count = Notification.objects.filter(
            user=request.user, is_read=False
        ).count()
        return JsonResponse({"unread_count": count})


class WebNotificationListView(AdminRequiredMixin, View):
    """Return the current admin's 10 most recent notifications and unread count."""

    def get(self, request):
        now = timezone.now()
        notifications = (
            Notification.objects.filter(user=request.user)
            .select_related("request")
            .order_by("-created_at", "-id")[:10]
        )
        unread_count = Notification.objects.filter(
            user=request.user, is_read=False
        ).count()
        items = [
            {
                "id": notif.id,
                "title": notif.title,
                "message": notif.message,
                "reference_no": notif.request.reference_no if notif.request else None,
                "request_url": (
                    reverse("dashboard:request-detail", args=[notif.request_id])
                    if notif.request_id
                    else None
                ),
                "mark_read_url": reverse(
                    "dashboard:notifications-mark-read", args=[notif.id]
                ),
                "is_read": notif.is_read,
                "created_at": notif.created_at.isoformat(),
                "time_display": _format_notification_time(notif.created_at, now),
            }
            for notif in notifications
        ]
        return JsonResponse({"unread_count": unread_count, "notifications": items})


class WebNotificationMarkReadView(AdminRequiredMixin, View):
    """Mark a single notification owned by the current admin as read."""

    def post(self, request, pk):
        notif = get_object_or_404(Notification, pk=pk, user=request.user)
        if not notif.is_read:
            notif.is_read = True
            notif.save(update_fields=["is_read"])
        unread_count = Notification.objects.filter(
            user=request.user, is_read=False
        ).count()
        return JsonResponse(
            {"id": notif.id, "is_read": True, "unread_count": unread_count}
        )


class WebNotificationReadAllView(AdminRequiredMixin, View):
    """Mark all unread notifications for the current admin as read."""

    def post(self, request):
        Notification.objects.filter(user=request.user, is_read=False).update(
            is_read=True
        )
        return JsonResponse({"unread_count": 0})


class ComingSoonView(AdminRequiredMixin, TemplateView):
    template_name = "dashboard/coming_soon.html"
    page_title = "Coming soon"
    nav_key = ""
    section_description = "This section is coming in the next step."

    def get_context_data(self, **kwargs):
        context = super().get_context_data(**kwargs)
        context.update(
            {
                "page_title": self.page_title,
                "active_nav": self.nav_key,
                "section_description": self.section_description,
            }
        )
        return context
