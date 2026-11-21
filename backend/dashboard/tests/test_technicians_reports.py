import csv
from datetime import datetime, timedelta
from io import BytesIO, StringIO
import json
import re
from zoneinfo import ZoneInfo

from django.core.cache import cache
from django.core.files.base import ContentFile
from django.core.management import call_command
from django.test import TestCase, override_settings
from django.utils import timezone
from PIL import Image
from rest_framework.authtoken.models import Token

from accounts.models import User
from dashboard.queries import INVALID_DATE_RANGE_MESSAGE
from facilities.models import Building, Category
from maintenance.models import RequestAttachment, ServiceRequest
from maintenance.services import create_request, transition_request
from reports.queries import get_technician_summary, get_workload_report


def _make_after_photo(name="after.jpg"):
    img = Image.new("RGB", (32, 32), color=(22, 101, 52))
    buf = BytesIO()
    img.save(buf, format="JPEG")
    return ContentFile(buf.getvalue(), name=name)


class TechniciansAndReportsTests(TestCase):
    def setUp(self):
        cache.clear()
        self.manila_tz = ZoneInfo("Asia/Manila")
        self.password = "ValidPassword123!"
        self.admin = User.objects.create_user(
            email="admin@campusfix.test",
            password=self.password,
            first_name="Elena",
            last_name="Soriano",
            role=User.Role.ADMIN,
        )
        self.tech1 = User.objects.create_user(
            email="tech1@campusfix.test",
            password=self.password,
            first_name="Marco",
            last_name="Santos",
            role=User.Role.TECHNICIAN,
        )
        self.requester = User.objects.create_user(
            email="req1@campusfix.test",
            password=self.password,
            first_name="Andrea",
            last_name="Cruz",
            role=User.Role.REQUESTER,
        )

    def tearDown(self):
        cache.clear()

    def test_permissions_anonymous_redirect_and_technician_403(self):
        for url in ("/technicians/", "/reports/", "/reports/?export=csv"):
            res = self.client.get(url)
            self.assertEqual(res.status_code, 302)
            self.assertTrue(res["Location"].startswith("/login/?next="))

        self.client.force_login(self.tech1)
        for url in ("/technicians/", "/reports/", "/reports/?export=csv"):
            res = self.client.get(url)
            self.assertEqual(res.status_code, 403)
            self.assertTemplateUsed(res, "dashboard/forbidden.html")

    def test_pages_render_200_on_empty_database(self):
        User.objects.filter(role=User.Role.TECHNICIAN).delete()
        self.client.force_login(self.admin)

        tech_res = self.client.get("/technicians/")
        self.assertEqual(tech_res.status_code, 200)
        self.assertContains(tech_res, "No active technicians")
        self.assertNotContains(tech_res, "chart.umd")

        rep_res = self.client.get("/reports/")
        self.assertEqual(rep_res.status_code, 200)
        self.assertEqual(rep_res.context["kpi_pending"], 0)
        self.assertEqual(rep_res.context["kpi_unresolved"], 0)
        self.assertIsNone(rep_res.context["kpi_avg_turnaround"])
        self.assertIsNone(rep_res.context["kpi_median_turnaround"])
        self.assertContains(rep_res, "—")
        self.assertContains(rep_res, "No requests created in this period")
        self.assertContains(rep_res, "No category data yet")
        self.assertContains(rep_res, "No building data yet")
        self.assertContains(rep_res, "No active technicians")
        self.assertContains(rep_res, "No unresolved requests")

    @override_settings(DEMO_PASSWORD="TestDemoPassword123!")
    def test_technicians_page_matches_get_workload_report_and_turnaround_summary(self):
        call_command("seed_demo", force=True, stdout=StringIO())
        seeded_admin = User.objects.get(email="admin@campusfix.test")
        self.client.force_login(seeded_admin)

        res = self.client.get("/technicians/")
        self.assertEqual(res.status_code, 200)
        self.assertEqual(res.context["active_nav"], "technicians")
        self.assertNotContains(res, "chart.umd")

        date_from = res.context["date_from"]
        date_to = res.context["date_to"]
        expected_workload = list(
            get_workload_report(date_from=date_from, date_to=date_to)
        )
        rows_by_id = {row["user"].pk: row for row in res.context["technician_rows"]}
        self.assertEqual(len(rows_by_id), len(expected_workload))

        for tech in expected_workload:
            row = rows_by_id[tech.pk]
            self.assertEqual(row["open_jobs"], tech.open_jobs)
            self.assertEqual(row["completed_this_month"], tech.completed_this_month)
            self.assertEqual(row["completed_in_range"], tech.completed_in_range)
            expected_summary = get_technician_summary(
                tech.pk, date_from=date_from, date_to=date_to
            )
            self.assertEqual(
                row["average_turnaround_hours"], expected_summary["average_hours"]
            )
            self.assertContains(res, f'href="/requests/?technician={tech.pk}"')

    def test_get_technician_summary_computes_exact_average_hours(self):
        building = Building.objects.create(name="Science", code="SCI", is_active=True)
        category, _ = Category.objects.get_or_create(
            name="Electrical", defaults={"is_active": True}
        )
        t0 = datetime(2026, 11, 5, 8, 0, tzinfo=self.manila_tz)

        for duration_hours in (4, 10):
            req = create_request(
                requester=self.requester,
                category=category,
                building=building,
                title=f"Job {duration_hours}h",
                description="Turnaround check.",
                at=t0,
            )
            transition_request(req, ServiceRequest.Status.UNDER_REVIEW, self.admin, at=t0)
            transition_request(
                req,
                ServiceRequest.Status.ASSIGNED,
                self.admin,
                technician=self.tech1,
                at=t0 + timedelta(hours=1),
            )
            transition_request(
                req,
                ServiceRequest.Status.IN_PROGRESS,
                self.tech1,
                at=t0 + timedelta(hours=2),
            )
            RequestAttachment.objects.create(
                request=req,
                file=_make_after_photo(),
                kind=RequestAttachment.Kind.AFTER,
                uploaded_by=self.tech1,
            )
            transition_request(
                req,
                ServiceRequest.Status.COMPLETED,
                self.tech1,
                completion_notes="Done.",
                at=t0 + timedelta(hours=duration_hours),
            )

        single = get_technician_summary(
            self.tech1.pk, date_from="2026-11-05", date_to="2026-11-06"
        )
        self.assertEqual(single["completed_count"], 2)
        self.assertEqual(single["average_hours"], 7.0)
        self.assertEqual(single["assigned_average_hours"], 6.0)

        bulk = get_technician_summary(date_from="2026-11-05", date_to="2026-11-06")
        self.assertEqual(bulk[self.tech1.pk]["average_hours"], 7.0)

    def test_invalid_dates_show_banner_and_fall_back_to_default_30d(self):
        self.client.force_login(self.admin)
        today = timezone.localtime(timezone.now(), self.manila_tz).date()
        expected_from = (today - timedelta(days=29)).isoformat()
        expected_to = today.isoformat()

        for base_url in ("/technicians/", "/reports/"):
            for query in (
                "?date_from=abc",
                "?period=custom&date_from=2026-02-30&date_to=2026-03-01",
                "?period=custom&date_from=2026-11-20&date_to=2026-11-10",
            ):
                res = self.client.get(f"{base_url}{query}")
                self.assertEqual(res.status_code, 200)
                self.assertContains(res, INVALID_DATE_RANGE_MESSAGE)
                self.assertEqual(res.context["selected_period"], "30d")
                self.assertEqual(res.context["date_from"], expected_from)
                self.assertEqual(res.context["date_to"], expected_to)

    @override_settings(DEMO_PASSWORD="TestDemoPassword123!")
    def test_reports_page_numbers_match_api_endpoints_for_same_dates(self):
        call_command("seed_demo", force=True, stdout=StringIO())
        seeded_admin = User.objects.get(email="admin@campusfix.test")
        self.client.force_login(seeded_admin)

        today = timezone.localtime(timezone.now(), self.manila_tz).date()
        date_from = (today - timedelta(days=45)).isoformat()
        date_to = today.isoformat()

        page_res = self.client.get(
            f"/reports/?period=custom&date_from={date_from}&date_to={date_to}"
        )
        self.assertEqual(page_res.status_code, 200)
        self.assertContains(page_res, "chart.umd")
        self.assertContains(page_res, "dashboard_charts.js")

        token = Token.objects.create(user=seeded_admin)
        auth_header = {"HTTP_AUTHORIZATION": f"Token {token.key}"}
        qs = f"?date_from={date_from}&date_to={date_to}"

        api_summary = self.client.get(f"/api/v1/reports/summary/{qs}", **auth_header).json()
        api_turnaround = self.client.get(
            f"/api/v1/reports/turnaround/{qs}", **auth_header
        ).json()
        api_workload = self.client.get(
            f"/api/v1/reports/workload/{qs}", **auth_header
        ).json()
        api_by_cat = self.client.get(
            f"/api/v1/reports/by-category/{qs}", **auth_header
        ).json()
        api_by_bldg = self.client.get(
            f"/api/v1/reports/by-building/{qs}", **auth_header
        ).json()

        self.assertEqual(
            page_res.context["kpi_pending"], api_summary["current"]["pending_count"]
        )
        self.assertEqual(
            page_res.context["kpi_unresolved"],
            api_summary["current"]["unresolved_count"],
        )
        self.assertEqual(
            page_res.context["kpi_created_in_range"],
            api_summary["range"]["created_in_range"],
        )
        self.assertEqual(
            page_res.context["kpi_completed_in_range"],
            api_summary["range"]["completed_in_range"],
        )
        self.assertEqual(
            page_res.context["kpi_avg_turnaround"],
            api_turnaround["created_to_completed"]["average_hours"],
        )
        self.assertEqual(
            page_res.context["kpi_median_turnaround"],
            api_turnaround["created_to_completed"]["median_hours"],
        )

        # By-status counts match API summary
        page_by_status = {
            item["status"]: item["count"]
            for item in page_res.context["status_breakdown"]
        }
        self.assertEqual(page_by_status, api_summary["range"]["by_status"])

        # Workload matches API
        page_workload = {
            tech.email: (tech.open_jobs, tech.completed_this_month, tech.completed_in_range)
            for tech in page_res.context["workload"]
        }
        api_workload_map = {
            row["email"]: (
                row["open_jobs"],
                row["completed_this_month"],
                row["completed_in_range"],
            )
            for row in api_workload
        }
        self.assertEqual(page_workload, api_workload_map)

        # Category & building json_script payloads match API
        html = page_res.content.decode("utf-8")
        cat_json = json.loads(
            re.search(
                r'<script id="by-category-data" type="application/json">(.*?)</script>',
                html,
                re.DOTALL,
            ).group(1)
        )
        self.assertEqual(cat_json["labels"], [row["name"] for row in api_by_cat])
        self.assertEqual(cat_json["counts"], [row["total"] for row in api_by_cat])

        bldg_json = json.loads(
            re.search(
                r'<script id="by-building-data" type="application/json">(.*?)</script>',
                html,
                re.DOTALL,
            ).group(1)
        )
        self.assertEqual(bldg_json["labels"], [row["name"] for row in api_by_bldg])
        self.assertEqual(bldg_json["counts"], [row["total"] for row in api_by_bldg])

        # Oldest 10 unresolved match API and link to detail page
        self.assertEqual(
            [r.id for r in page_res.context["oldest_unresolved"]],
            [row["id"] for row in api_summary["current"]["oldest_unresolved"]],
        )
        for req in page_res.context["oldest_unresolved"]:
            self.assertContains(page_res, f'href="/requests/{req.pk}/"')

    def test_reports_csv_export_has_bom_sections_and_neutralizes_formulas(self):
        cat = Category.objects.create(name="=DangerCategory", is_active=True)
        bldg = Building.objects.create(
            name="+DangerBuilding", code="DNG", is_active=True
        )
        User.objects.create_user(
            email="formula.tech@campusfix.test",
            password=self.password,
            first_name="@DangerTech",
            last_name="User",
            role=User.Role.TECHNICIAN,
        )
        create_request(
            requester=self.requester,
            category=cat,
            building=bldg,
            title="-Formula title",
            description="Test CSV safety.",
        )

        self.client.force_login(self.admin)
        res = self.client.get("/reports/?export=csv")
        self.assertEqual(res.status_code, 200)
        self.assertTrue(res["Content-Type"].startswith("text/csv"))
        self.assertIn("attachment; filename=\"reports-", res["Content-Disposition"])
        self.assertTrue(res.content.startswith(b"\xef\xbb\xbf"))

        rows = list(csv.reader(StringIO(res.content.decode("utf-8-sig"))))
        flat_first_cols = [row[0] for row in rows if row]
        for section in ("Summary", "By Category", "By Building", "Technician Workload"):
            self.assertIn(section, flat_first_cols)

        all_cells = [cell for row in rows for cell in row]
        self.assertIn("'=DangerCategory", all_cells)
        self.assertIn("'+DangerBuilding", all_cells)
        self.assertIn("'@DangerTech User", all_cells)
