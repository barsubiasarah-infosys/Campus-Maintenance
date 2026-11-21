from datetime import date, timedelta
from zoneinfo import ZoneInfo

from django.conf import settings
from django.contrib import messages
from django.contrib.auth import authenticate, login, logout
from django.shortcuts import redirect, render
from django.utils import timezone
from django.views import View
from django.views.generic import TemplateView
from rest_framework.exceptions import ValidationError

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
from dashboard.forms import WebLoginForm
from dashboard.mixins import AdminRequiredMixin
from maintenance.filters import parse_date_range
from maintenance.models import ServiceRequest
from reports.queries import (
    get_by_category_report,
    get_requests_over_time,
    get_summary_report,
    get_turnaround_report,
    get_workload_report,
)

INVALID_DATE_RANGE_MESSAGE = "Please enter a valid date range."
MANILA_TZ = ZoneInfo("Asia/Manila")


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

    def _resolve_period(self, request):
        today = timezone.localtime(timezone.now(), MANILA_TZ).date()
        default_from = (today - timedelta(days=29)).isoformat()
        default_to = today.isoformat()

        period = (request.GET.get("period") or "").strip()
        raw_from = (request.GET.get("date_from") or "").strip()
        raw_to = (request.GET.get("date_to") or "").strip()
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
            except (ValidationError, ValueError):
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

    def get_context_data(self, **kwargs):
        context = super().get_context_data(**kwargs)
        selected_period, date_from, date_to, period_label, alerts = self._resolve_period(
            self.request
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
