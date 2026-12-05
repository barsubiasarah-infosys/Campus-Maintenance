from datetime import datetime, timedelta
from io import BytesIO
from unittest.mock import patch
from zoneinfo import ZoneInfo

from django.core.cache import cache
from django.core.files.base import ContentFile
from django.db import OperationalError
from PIL import Image
from rest_framework.test import APITestCase

from accounts.models import User
from facilities.models import Building, Category, Room
from maintenance.models import RequestAttachment, ServiceRequest
from maintenance.services import create_request, transition_request


def make_after_file(name="after.jpg"):
    img = Image.new("RGB", (48, 48), color=(30, 130, 70))
    buf = BytesIO()
    img.save(buf, format="JPEG")
    return ContentFile(buf.getvalue(), name=name)


class ReportsAndHealthAPITests(APITestCase):
    REPORT_URLS = [
        "/api/v1/reports/summary/",
        "/api/v1/reports/turnaround/",
        "/api/v1/reports/workload/",
        "/api/v1/reports/by-category/",
        "/api/v1/reports/by-building/",
    ]

    def setUp(self):
        cache.clear()
        self.tz = ZoneInfo("Asia/Manila")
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
        self.tech2 = User.objects.create_user(
            email="tech2@campusfix.test",
            password=self.password,
            first_name="Liza",
            last_name="Reyes",
            role=User.Role.TECHNICIAN,
        )
        self.req1 = User.objects.create_user(
            email="req1@campusfix.test",
            password=self.password,
            first_name="Andrea",
            last_name="Cruz",
            role=User.Role.REQUESTER,
        )
        self.building_sci = Building.objects.create(
            name="Science Hall", code="SCI", is_active=True
        )
        self.building_eng = Building.objects.create(
            name="Engineering Hall", code="ENG", is_active=True
        )
        self.room_sci = Room.objects.create(
            building=self.building_sci, name="Lab 101", floor="1F", is_active=True
        )
        self.cat_electrical, _ = Category.objects.get_or_create(
            name="Electrical", defaults={"is_active": True}
        )
        self.cat_plumbing, _ = Category.objects.get_or_create(
            name="Plumbing", defaults={"is_active": True}
        )

    def tearDown(self):
        cache.clear()

    def _create_completed_request(
        self,
        *,
        created_at,
        assigned_at,
        completed_at,
        technician=None,
        category=None,
        building=None,
        close_after=False,
    ):
        tech = technician or self.tech1
        cat = category or self.cat_electrical
        bldg = building or self.building_sci
        req = create_request(
            requester=self.req1,
            category=cat,
            building=bldg,
            title="Report fixture request",
            description="Hand-checkable turnaround fixture.",
            at=created_at,
        )
        review_at = created_at + timedelta(minutes=15)
        transition_request(
            req,
            ServiceRequest.Status.UNDER_REVIEW,
            self.admin,
            at=review_at,
        )
        transition_request(
            req,
            ServiceRequest.Status.ASSIGNED,
            self.admin,
            technician=tech,
            at=assigned_at,
        )
        start_at = assigned_at + timedelta(minutes=15)
        transition_request(
            req,
            ServiceRequest.Status.IN_PROGRESS,
            tech,
            at=start_at,
        )
        RequestAttachment.objects.create(
            request=req,
            file=make_after_file(),
            kind=RequestAttachment.Kind.AFTER,
            uploaded_by=tech,
        )
        req = transition_request(
            req,
            ServiceRequest.Status.COMPLETED,
            tech,
            completion_notes="Completed for report verification.",
            at=completed_at,
        )
        if close_after:
            req = transition_request(
                req,
                ServiceRequest.Status.CLOSED,
                self.req1,
                at=completed_at + timedelta(minutes=30),
            )
        return req

    def test_permissions_401_unauthenticated_and_403_non_admin_on_all_reports(self):
        self.client.credentials()
        for url in self.REPORT_URLS:
            r_unauth = self.client.get(url)
            self.assertEqual(r_unauth.status_code, 401)
            self.assertEqual(r_unauth.data["error"]["code"], "auth_failed")

        for non_admin in (self.req1, self.tech1):
            self.client.force_authenticate(user=non_admin)
            for url in self.REPORT_URLS:
                r_forbidden = self.client.get(url)
                self.assertEqual(r_forbidden.status_code, 403)
                self.assertEqual(
                    r_forbidden.data["error"]["code"], "permission_denied"
                )

    def test_invalid_dates_and_inverted_date_range_return_400_validation_error(self):
        self.client.force_authenticate(user=self.admin)
        for url in self.REPORT_URLS:
            r_bad_from = self.client.get(f"{url}?date_from=not-a-date")
            self.assertEqual(r_bad_from.status_code, 400)
            self.assertEqual(r_bad_from.data["error"]["code"], "validation_error")

            r_bad_to = self.client.get(f"{url}?date_to=2026-99-99")
            self.assertEqual(r_bad_to.status_code, 400)
            self.assertEqual(r_bad_to.data["error"]["code"], "validation_error")

            r_inverted = self.client.get(
                f"{url}?date_from=2026-11-15&date_to=2026-11-10"
            )
            self.assertEqual(r_inverted.status_code, 400)
            self.assertEqual(r_inverted.data["error"]["code"], "validation_error")

        invalid_inputs = [
            "2026-99-99",
            "2026-02-30",
            "2026-13-01",
            "abc",
            "2026-11-12T25:61:00",
        ]
        for bad_val in invalid_inputs:
            r_req = self.client.get(f"/api/v1/requests/?created_after={bad_val}")
            self.assertEqual(r_req.status_code, 400)
            self.assertEqual(r_req.data["error"]["code"], "validation_error")
            self.assertIn("created_after", r_req.data["error"]["details"])

            r_rep = self.client.get(
                f"/api/v1/reports/summary/?date_from={bad_val}"
            )
            self.assertEqual(r_rep.status_code, 400)
            self.assertEqual(r_rep.data["error"]["code"], "validation_error")
            self.assertIn("date_from", r_rep.data["error"]["details"])

    def test_reports_with_no_data(self):
        self.client.force_authenticate(user=self.admin)

        summary = self.client.get("/api/v1/reports/summary/").data
        self.assertEqual(summary["current"]["pending_count"], 0)
        self.assertEqual(summary["current"]["in_progress_count"], 0)
        self.assertEqual(summary["current"]["unresolved_count"], 0)
        self.assertEqual(summary["current"]["oldest_unresolved"], [])
        self.assertEqual(summary["range"]["created_in_range"], 0)
        self.assertEqual(summary["range"]["completed_in_range"], 0)
        self.assertEqual(summary["range"]["unresolved_count"], 0)
        self.assertEqual(summary["range"]["completed_count"], 0)
        self.assertEqual(
            summary["range"]["by_status"],
            {
                "submitted": 0,
                "under_review": 0,
                "assigned": 0,
                "in_progress": 0,
                "completed": 0,
                "closed": 0,
                "cancelled": 0,
                "rejected": 0,
            },
        )

        turnaround = self.client.get("/api/v1/reports/turnaround/").data
        self.assertEqual(
            turnaround["created_to_completed"],
            {"count": 0, "average_hours": None, "median_hours": None},
        )
        self.assertEqual(
            turnaround["assigned_to_completed"],
            {"count": 0, "average_hours": None, "median_hours": None},
        )

        workload = self.client.get("/api/v1/reports/workload/").data
        self.assertEqual(len(workload), 2)
        for tech_row in workload:
            self.assertEqual(tech_row["open_jobs"], 0)
            self.assertEqual(tech_row["completed_this_month"], 0)
            self.assertEqual(tech_row["completed_in_range"], 0)

    def test_turnaround_single_request_odd_and_even_medians_and_missing_assigned_at(self):
        self.client.force_authenticate(user=self.admin)
        t0 = datetime(2026, 11, 5, 8, 0, tzinfo=self.tz)

        # 1) Single request: created -> completed = 4.0h, assigned -> completed = 2.0h
        r1 = self._create_completed_request(
            created_at=t0,
            assigned_at=t0 + timedelta(hours=2),
            completed_at=t0 + timedelta(hours=4),
        )
        res_single = self.client.get("/api/v1/reports/turnaround/").data
        self.assertEqual(
            res_single["created_to_completed"],
            {"count": 1, "average_hours": 4.0, "median_hours": 4.0},
        )
        self.assertEqual(
            res_single["assigned_to_completed"],
            {"count": 1, "average_hours": 2.0, "median_hours": 2.0},
        )

        # 2) Odd count (3 requests):
        # created -> completed durations: 4.0h, 6.0h, 14.0h -> avg = 8.0h, median = 6.0h
        # assigned -> completed durations: 2.0h, 3.0h, 10.0h -> avg = 5.0h, median = 3.0h
        self._create_completed_request(
            created_at=t0,
            assigned_at=t0 + timedelta(hours=3),
            completed_at=t0 + timedelta(hours=6),
        )
        self._create_completed_request(
            created_at=t0,
            assigned_at=t0 + timedelta(hours=4),
            completed_at=t0 + timedelta(hours=14),
            close_after=True,
        )
        res_odd = self.client.get("/api/v1/reports/turnaround/").data
        self.assertEqual(
            res_odd["created_to_completed"],
            {"count": 3, "average_hours": 8.0, "median_hours": 6.0},
        )
        self.assertEqual(
            res_odd["assigned_to_completed"],
            {"count": 3, "average_hours": 5.0, "median_hours": 3.0},
        )

        # 3) Even count (4 requests):
        # Add created -> completed = 16.0h (4, 6, 14, 16) -> avg = 10.0h, median = (6 + 14) / 2 = 10.0h
        # Add assigned -> completed = 9.0h (2, 3, 9, 10) -> avg = 6.0h, median = (3 + 9) / 2 = 6.0h
        self._create_completed_request(
            created_at=t0,
            assigned_at=t0 + timedelta(hours=7),
            completed_at=t0 + timedelta(hours=16),
        )
        res_even = self.client.get("/api/v1/reports/turnaround/").data
        self.assertEqual(
            res_even["created_to_completed"],
            {"count": 4, "average_hours": 10.0, "median_hours": 10.0},
        )
        self.assertEqual(
            res_even["assigned_to_completed"],
            {"count": 4, "average_hours": 6.0, "median_hours": 6.0},
        )

        # 4) Missing assigned_at on r1:
        # created_to_completed still has all 4 (4, 6, 14, 16 -> avg 10.0, median 10.0)
        # assigned_to_completed now has 3 (3, 9, 10 -> avg = 22/3 = 7.33h, median = 9.0h)
        ServiceRequest.objects.filter(pk=r1.pk).update(assigned_at=None)
        res_missing = self.client.get("/api/v1/reports/turnaround/").data
        self.assertEqual(res_missing["created_to_completed"]["count"], 4)
        self.assertEqual(
            res_missing["assigned_to_completed"],
            {"count": 3, "average_hours": 7.33, "median_hours": 9.0},
        )

    def test_summary_backlog_ignores_date_range_and_category_building_totals_match(self):
        self.client.force_authenticate(user=self.admin)
        nov1 = datetime(2026, 11, 1, 9, 0, tzinfo=self.tz)
        nov10_start = datetime(2026, 11, 10, 0, 0, 0, tzinfo=self.tz)
        nov10_end = datetime(2026, 11, 10, 23, 59, 59, tzinfo=self.tz)
        nov11_start = datetime(2026, 11, 11, 0, 0, 0, tzinfo=self.tz)

        # Unresolved request created Nov 1 (submitted)
        create_request(
            requester=self.req1,
            category=self.cat_electrical,
            building=self.building_sci,
            title="Nov 1 submitted",
            description="Backlog item 1",
            at=nov1,
        )
        # Unresolved request created Nov 10 00:00:00 Manila (in_progress with tech1)
        r_in_prog = create_request(
            requester=self.req1,
            category=self.cat_plumbing,
            building=self.building_eng,
            title="Nov 10 start of day",
            description="Backlog item 2",
            at=nov10_start,
        )
        transition_request(
            r_in_prog, ServiceRequest.Status.UNDER_REVIEW, self.admin, at=nov10_start
        )
        transition_request(
            r_in_prog,
            ServiceRequest.Status.ASSIGNED,
            self.admin,
            technician=self.tech1,
            at=nov10_start,
        )
        transition_request(
            r_in_prog,
            ServiceRequest.Status.IN_PROGRESS,
            self.tech1,
            at=nov10_start,
        )

        # Request created Nov 1, completed Nov 10 23:59:59 Manila
        self._create_completed_request(
            created_at=nov1,
            assigned_at=nov1 + timedelta(hours=1),
            completed_at=nov10_end,
            technician=self.tech1,
            category=self.cat_electrical,
            building=self.building_sci,
        )

        # Request created & completed Nov 11 00:00:00 Manila (outside Nov 10 Manila)
        self._create_completed_request(
            created_at=nov11_start,
            assigned_at=nov11_start,
            completed_at=nov11_start,
            technician=self.tech2,
            category=self.cat_plumbing,
            building=self.building_eng,
        )

        # Query summary for single day 2026-11-10 Asia/Manila
        summary = self.client.get(
            "/api/v1/reports/summary/?date_from=2026-11-10&date_to=2026-11-10"
        ).data

        # Current backlog ignores date range: 1 submitted + 1 in_progress = 2 unresolved
        self.assertEqual(summary["current"]["pending_count"], 1)
        self.assertEqual(summary["current"]["in_progress_count"], 1)
        self.assertEqual(summary["current"]["unresolved_count"], 2)
        self.assertEqual(len(summary["current"]["oldest_unresolved"]), 2)

        # Range block for 2026-11-10: 1 created on Nov 10 (in_progress), 1 completed on Nov 10
        self.assertEqual(summary["range"]["created_in_range"], 1)
        self.assertEqual(summary["range"]["completed_in_range"], 1)
        self.assertEqual(summary["range"]["unresolved_count"], 1)
        self.assertEqual(summary["range"]["completed_count"], 0)
        self.assertEqual(summary["range"]["by_status"]["in_progress"], 1)

        # Workload for 2026-11-10: tech1 has 1 open_job (current snapshot) and 1 completed_in_range
        workload = self.client.get(
            "/api/v1/reports/workload/?date_from=2026-11-10&date_to=2026-11-10"
        ).data
        by_email = {row["email"]: row for row in workload}
        self.assertEqual(by_email["tech1@campusfix.test"]["open_jobs"], 1)
        self.assertEqual(by_email["tech1@campusfix.test"]["completed_in_range"], 1)
        self.assertEqual(by_email["tech2@campusfix.test"]["open_jobs"], 0)
        self.assertEqual(by_email["tech2@campusfix.test"]["completed_in_range"], 0)

        # By-category and by-building across all dates: unresolved_count + completed_count == total
        for endpoint in ("/api/v1/reports/by-category/", "/api/v1/reports/by-building/"):
            rows = self.client.get(endpoint).data
            for row in rows:
                self.assertEqual(
                    row["unresolved_count"] + row["completed_count"],
                    row["total"],
                )

    def test_health_check_200_ok_and_503_when_database_unavailable(self):
        self.client.credentials()
        ok_res = self.client.get("/health/")
        self.assertEqual(ok_res.status_code, 200)
        self.assertEqual(ok_res.data, {"status": "ok", "database": "ok"})

        with patch("config.views._ping_database") as mock_ping:
            mock_ping.side_effect = OperationalError(
                "FATAL: password authentication failed for internal host"
            )
            err_res = self.client.get("/health/")

        self.assertEqual(err_res.status_code, 503)
        self.assertEqual(
            err_res.data, {"status": "error", "database": "unavailable"}
        )
        self.assertNotIn("FATAL", str(err_res.content))
