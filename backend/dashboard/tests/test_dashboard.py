from datetime import timedelta
from io import StringIO
import json
import re
from unittest.mock import patch
from zoneinfo import ZoneInfo

from django.core.cache import cache
from django.core.management import call_command
from django.test import TestCase, override_settings
from django.utils import timezone

from accounts.models import User
from dashboard.views import INVALID_DATE_RANGE_MESSAGE
from maintenance.models import ServiceRequest
from reports.queries import (
    get_by_category_report,
    get_requests_over_time,
    get_summary_report,
    get_turnaround_report,
    get_workload_report,
)


class DashboardViewTests(TestCase):
    def setUp(self):
        cache.clear()
        self.password = "ValidPassword123!"
        self.admin = User.objects.create_user(
            email="admin@campusfix.test",
            password=self.password,
            first_name="Elena",
            last_name="Soriano",
            role=User.Role.ADMIN,
        )
        self.technician = User.objects.create_user(
            email="tech1@campusfix.test",
            password=self.password,
            first_name="Marco",
            last_name="Santos",
            role=User.Role.TECHNICIAN,
        )

    def tearDown(self):
        cache.clear()

    def test_anonymous_get_root_redirects_to_login_with_next(self):
        res = self.client.get("/")
        self.assertRedirects(res, "/login/?next=/")

    def test_technician_session_gets_403_forbidden_without_chart_js(self):
        self.client.force_login(self.technician)
        res = self.client.get("/")
        self.assertEqual(res.status_code, 403)
        self.assertTemplateUsed(res, "dashboard/forbidden.html")
        self.assertContains(res, "Administrator access only", status_code=403)
        self.assertNotContains(res, "chart.umd", status_code=403)

    def test_chart_js_loaded_only_on_dashboard_page(self):
        login_res = self.client.get("/login/")
        self.assertEqual(login_res.status_code, 200)
        self.assertNotContains(login_res, "chart.umd")

        self.client.force_login(self.admin)
        coming_soon_res = self.client.get("/requests/")
        self.assertEqual(coming_soon_res.status_code, 200)
        self.assertNotContains(coming_soon_res, "chart.umd")

        dashboard_res = self.client.get("/")
        self.assertEqual(dashboard_res.status_code, 200)
        self.assertContains(dashboard_res, "chart.umd")
        self.assertContains(dashboard_res, "dashboard_charts.js")
        body = dashboard_res.content.decode("utf-8")
        self.assertLess(body.index("chart.umd"), body.index("dashboard_charts.js"))

    @override_settings(DEMO_PASSWORD="TestDemoPassword123!")
    def test_admin_dashboard_with_seeded_data_shows_kpis_charts_and_recent_five(self):
        call_command("seed_demo", force=True, stdout=StringIO())
        seeded_admin = User.objects.get(email="admin@campusfix.test")
        self.client.force_login(seeded_admin)

        res = self.client.get("/")
        self.assertEqual(res.status_code, 200)

        date_from = res.context["date_from"]
        date_to = res.context["date_to"]
        expected_summary = get_summary_report(date_from=date_from, date_to=date_to)
        expected_turnaround = get_turnaround_report(date_from=date_from, date_to=date_to)
        expected_workload = list(get_workload_report(date_from=date_from, date_to=date_to))
        expected_categories = list(get_by_category_report(date_from=date_from, date_to=date_to))
        expected_over_time = get_requests_over_time(date_from=date_from, date_to=date_to)

        self.assertEqual(
            res.context["kpi_pending"], expected_summary["current"]["pending_count"]
        )
        self.assertEqual(
            res.context["kpi_in_progress"],
            expected_summary["current"]["in_progress_count"],
        )
        self.assertEqual(
            res.context["kpi_completed"],
            expected_summary["range"]["completed_in_range"],
        )
        self.assertEqual(
            res.context["kpi_avg_turnaround"],
            expected_turnaround["created_to_completed"]["average_hours"],
        )

        # Recent 5 overall
        expected_recent = list(
            ServiceRequest.objects.order_by("-created_at", "-id")[:5]
        )
        self.assertEqual(len(res.context["recent_requests"]), 5)
        self.assertEqual(
            [r.pk for r in res.context["recent_requests"]],
            [r.pk for r in expected_recent],
        )
        for req in expected_recent:
            self.assertContains(res, req.reference_no)

        # Top 5 oldest unresolved & technician workload
        self.assertEqual(len(res.context["oldest_unresolved"]), 5)
        self.assertEqual(len(res.context["workload"]), len(expected_workload))
        for tech in expected_workload:
            self.assertContains(res, tech.get_full_name())

        # Chart data passed via json_script
        self.assertContains(res, 'id="requests-over-time-data"')
        self.assertContains(res, 'id="by-category-data"')
        self.assertEqual(
            res.context["requests_over_time_chart"]["counts"],
            [row["count"] for row in expected_over_time],
        )
        self.assertEqual(
            res.context["by_category_chart"]["counts"],
            [cat.total for cat in expected_categories],
        )
        # Ensure json_script payloads parse cleanly and match query results
        html = res.content.decode("utf-8")
        cat_match = re.search(
            r'<script id="by-category-data" type="application/json">(.*?)</script>',
            html,
            re.DOTALL,
        )
        self.assertIsNotNone(cat_match)
        parsed_cat = json.loads(cat_match.group(1))
        self.assertEqual(parsed_cat["labels"], [cat.name for cat in expected_categories])
        self.assertEqual(parsed_cat["counts"], [cat.total for cat in expected_categories])

        over_time_match = re.search(
            r'<script id="requests-over-time-data" type="application/json">(.*?)</script>',
            html,
            re.DOTALL,
        )
        self.assertIsNotNone(over_time_match)
        parsed_over_time = json.loads(over_time_match.group(1))
        self.assertEqual(
            parsed_over_time["dates"], [row["date"] for row in expected_over_time]
        )
        self.assertEqual(
            parsed_over_time["counts"], [row["count"] for row in expected_over_time]
        )

        # Presets and custom period respond cleanly
        for query in (
            "?period=7d",
            "?period=this_month",
            f"?period=custom&date_from={date_from}&date_to={date_to}",
        ):
            r = self.client.get(f"/{query}")
            self.assertEqual(r.status_code, 200)

    def test_admin_dashboard_renders_empty_states_on_empty_database(self):
        User.objects.filter(role=User.Role.TECHNICIAN).delete()
        self.client.force_login(self.admin)

        res = self.client.get("/")
        self.assertEqual(res.status_code, 200)
        self.assertEqual(res.context["kpi_pending"], 0)
        self.assertEqual(res.context["kpi_in_progress"], 0)
        self.assertEqual(res.context["kpi_completed"], 0)
        self.assertIsNone(res.context["kpi_avg_turnaround"])

        self.assertContains(res, "—")
        self.assertContains(res, "No requests in this period")
        self.assertContains(res, "No category data yet")
        self.assertContains(res, "No requests yet")
        self.assertContains(res, "No active technicians")
        self.assertContains(res, "No unresolved requests")
        self.assertNotContains(res, 'id="requests-over-time-chart"')
        self.assertNotContains(res, 'id="by-category-chart"')

    def test_dashboard_renders_safely_when_turnaround_returns_none(self):
        self.client.force_login(self.admin)

        with patch("dashboard.views.get_turnaround_report", return_value=None):
            res = self.client.get("/")
        self.assertEqual(res.status_code, 200)
        self.assertIsNone(res.context["kpi_avg_turnaround"])
        self.assertContains(res, "—")

        with patch(
            "dashboard.views.get_turnaround_report",
            return_value={
                "created_to_completed": {
                    "count": 0,
                    "average_hours": None,
                    "median_hours": None,
                },
                "assigned_to_completed": {
                    "count": 0,
                    "average_hours": None,
                    "median_hours": None,
                },
            },
        ):
            res2 = self.client.get("/")
        self.assertEqual(res2.status_code, 200)
        self.assertIsNone(res2.context["kpi_avg_turnaround"])
        self.assertContains(res2, "—")

        with patch("dashboard.views.get_summary_report", return_value=None):
            res3 = self.client.get("/")
        self.assertEqual(res3.status_code, 200)
        self.assertIsNone(res3.context["kpi_pending"])
        self.assertContains(res3, "—")

    def test_invalid_and_inverted_dates_show_banner_and_fall_back_to_default_30d(self):
        self.client.force_login(self.admin)
        manila_tz = ZoneInfo("Asia/Manila")
        today = timezone.localtime(timezone.now(), manila_tz).date()
        expected_from = (today - timedelta(days=29)).isoformat()
        expected_to = today.isoformat()

        bad_queries = [
            "?date_from=abc",
            "?period=custom&date_from=abc&date_to=2026-11-10",
            "?period=custom&date_from=2026-02-30&date_to=2026-03-01",
            "?period=custom&date_from=2026-11-20&date_to=2026-11-10",
            "?date_from=2026-11-20&date_to=2026-11-10",
            "?period=custom&date_from=&date_to=",
        ]
        for query in bad_queries:
            res = self.client.get(f"/{query}")
            self.assertEqual(res.status_code, 200, msg=f"Failed for query: {query}")
            self.assertContains(res, INVALID_DATE_RANGE_MESSAGE)
            self.assertEqual(res.context["selected_period"], "30d")
            self.assertEqual(res.context["date_from"], expected_from)
            self.assertEqual(res.context["date_to"], expected_to)
