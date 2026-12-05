import csv
from datetime import datetime
from io import StringIO
from urllib.parse import parse_qs, urlparse
from zoneinfo import ZoneInfo

from django.core.cache import cache
from django.core.management import call_command
from django.db import connection
from django.test import TestCase, override_settings
from django.test.utils import CaptureQueriesContext
from django.utils import timezone

from accounts.models import User
from dashboard.queries import INVALID_FILTERS_MESSAGE
from facilities.models import Building, Category, Room
from maintenance.models import ServiceRequest
from maintenance.services import create_request, transition_request


class RequestsListViewTests(TestCase):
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
        self.tech2 = User.objects.create_user(
            email="tech2@campusfix.test",
            password=self.password,
            first_name="Liza",
            last_name="Reyes",
            role=User.Role.TECHNICIAN,
        )
        self.requester = User.objects.create_user(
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

    def _create_req(
        self,
        *,
        title="Fixture request",
        description="Fixture details",
        priority=ServiceRequest.Priority.MEDIUM,
        category=None,
        building=None,
        room=None,
        at=None,
        assign_to=None,
    ):
        req = create_request(
            requester=self.requester,
            category=category or self.cat_electrical,
            building=building or self.building_sci,
            room=room,
            title=title,
            description=description,
            priority=priority,
            at=at,
        )
        if assign_to is not None:
            transition_request(
                req,
                ServiceRequest.Status.UNDER_REVIEW,
                self.admin,
                at=at,
            )
            req = transition_request(
                req,
                ServiceRequest.Status.ASSIGNED,
                self.admin,
                technician=assign_to,
                at=at,
            )
        return req

    def test_anonymous_redirects_and_technician_gets_403(self):
        anon_res = self.client.get("/requests/")
        self.assertRedirects(anon_res, "/login/?next=/requests/")

        self.client.force_login(self.tech1)
        tech_res = self.client.get("/requests/")
        self.assertEqual(tech_res.status_code, 403)
        self.assertTemplateUsed(tech_res, "dashboard/forbidden.html")

    @override_settings(DEMO_PASSWORD="TestDemoPassword123!")
    def test_admin_seeded_list_renders_20_rows_and_accurate_status_tab_counts(self):
        call_command("seed_demo", force=True, stdout=StringIO())
        seeded_admin = User.objects.get(email="admin@campusfix.test")
        self.client.force_login(seeded_admin)

        res = self.client.get("/requests/")
        self.assertEqual(res.status_code, 200)
        self.assertEqual(res.context["active_nav"], "requests")
        self.assertEqual(len(res.context["page_obj"].object_list), 20)
        self.assertEqual(res.context["page_obj"].paginator.count, 25)

        tabs_by_value = {
            tab["value"]: tab["count"] for tab in res.context["status_tabs"]
        }
        self.assertEqual(tabs_by_value[""], 25)
        for status_val, _label in ServiceRequest.Status.choices:
            expected_count = ServiceRequest.objects.filter(status=status_val).count()
            self.assertEqual(tabs_by_value[status_val], expected_count)

        # Filtering by a status tab keeps all tab counts intact (computed without status)
        submitted_res = self.client.get("/requests/?status=submitted")
        self.assertEqual(submitted_res.status_code, 200)
        submitted_tabs = {
            tab["value"]: tab["count"] for tab in submitted_res.context["status_tabs"]
        }
        self.assertEqual(submitted_tabs[""], 25)
        self.assertEqual(
            len(submitted_res.context["page_obj"].object_list),
            tabs_by_value[ServiceRequest.Status.SUBMITTED],
        )

        # Reference link resolves to temporary detail placeholder
        first_req = res.context["page_obj"].object_list[0]
        self.assertContains(res, f'href="/requests/{first_req.pk}/"')
        detail_res = self.client.get(f"/requests/{first_req.pk}/")
        self.assertEqual(detail_res.status_code, 200)

    def test_each_filter_narrows_results_correctly(self):
        self.client.force_login(self.admin)
        day1 = datetime(2026, 11, 5, 10, 0, tzinfo=self.manila_tz)
        day2 = datetime(2026, 11, 12, 14, 0, tzinfo=self.manila_tz)

        r1 = self._create_req(
            title="Science electrical urgent",
            priority=ServiceRequest.Priority.URGENT,
            category=self.cat_electrical,
            building=self.building_sci,
            room=self.room_sci,
            at=day1,
            assign_to=self.tech1,
        )
        r2 = self._create_req(
            title="Engineering plumbing low",
            priority=ServiceRequest.Priority.LOW,
            category=self.cat_plumbing,
            building=self.building_eng,
            at=day2,
        )

        filter_expectations = [
            ("status=assigned", [r1.pk]),
            ("status=submitted", [r2.pk]),
            ("priority=urgent", [r1.pk]),
            (f"category={self.cat_plumbing.pk}", [r2.pk]),
            (f"building={self.building_sci.pk}", [r1.pk]),
            (f"technician={self.tech1.pk}", [r1.pk]),
            ("created_after=2026-11-10", [r2.pk]),
            ("created_before=2026-11-08", [r1.pk]),
        ]
        for query, expected_pks in filter_expectations:
            res = self.client.get(f"/requests/?{query}")
            self.assertEqual(res.status_code, 200, msg=f"Failed query: {query}")
            got_pks = [r.pk for r in res.context["page_obj"].object_list]
            self.assertEqual(got_pks, expected_pks, msg=f"Mismatch for query: {query}")

    def test_search_matches_reference_title_and_description_case_insensitively(self):
        self.client.force_login(self.admin)
        r1 = self._create_req(
            title="Flickering Ballast",
            description="Loud hum near north exit.",
        )
        r2 = self._create_req(
            title="Broken Chair",
            description="Loose hinge on lecture tablet.",
        )

        res_ref = self.client.get(f"/requests/?q={r1.reference_no.lower()}")
        self.assertEqual([r.pk for r in res_ref.context["page_obj"]], [r1.pk])

        res_title = self.client.get("/requests/?q=BALLAST")
        self.assertEqual([r.pk for r in res_title.context["page_obj"]], [r1.pk])

        res_desc = self.client.get("/requests/?q=LECTURE TABLET")
        self.assertEqual([r.pk for r in res_desc.context["page_obj"]], [r2.pk])

    def test_ordering_by_priority_puts_urgent_first_for_minus_priority(self):
        self.client.force_login(self.admin)
        t0 = datetime(2026, 11, 10, 9, 0, tzinfo=self.manila_tz)

        r_med = self._create_req(title="Medium item", priority=ServiceRequest.Priority.MEDIUM, at=t0)
        r_low = self._create_req(title="Low item", priority=ServiceRequest.Priority.LOW, at=t0)
        r_urg = self._create_req(title="Urgent item", priority=ServiceRequest.Priority.URGENT, at=t0)
        r_high = self._create_req(title="High item", priority=ServiceRequest.Priority.HIGH, at=t0)

        res_desc = self.client.get("/requests/?ordering=-priority")
        self.assertEqual(res_desc.status_code, 200)
        self.assertEqual(
            [r.pk for r in res_desc.context["page_obj"]],
            [r_urg.pk, r_high.pk, r_med.pk, r_low.pk],
        )

        res_asc = self.client.get("/requests/?ordering=priority")
        self.assertEqual(res_asc.status_code, 200)
        self.assertEqual(
            [r.pk for r in res_asc.context["page_obj"]],
            [r_low.pk, r_med.pk, r_high.pk, r_urg.pk],
        )

    def test_invalid_filter_shows_banner_ignores_only_bad_filter_and_returns_200(self):
        self.client.force_login(self.admin)
        r_urgent = self._create_req(
            title="Urgent job", priority=ServiceRequest.Priority.URGENT
        )
        self._create_req(title="Low job", priority=ServiceRequest.Priority.LOW)

        for query in (
            "created_after=not-a-date&priority=urgent",
            "created_before=2026-02-30&priority=urgent",
            "category=abc&priority=urgent",
            "ordering=nonexistent&priority=urgent",
        ):
            res = self.client.get(f"/requests/?{query}")
            self.assertEqual(res.status_code, 200, msg=f"Failed query: {query}")
            self.assertContains(res, INVALID_FILTERS_MESSAGE)
            self.assertEqual(
                [r.pk for r in res.context["page_obj"]],
                [r_urgent.pk],
                msg=f"Valid filter should still apply for: {query}",
            )

    def test_pagination_preserves_filters_in_next_page_link(self):
        self.client.force_login(self.admin)
        for i in range(25):
            self._create_req(
                title=f"High fixture {i}",
                priority=ServiceRequest.Priority.HIGH,
            )
        self._create_req(title="Low unrelated", priority=ServiceRequest.Priority.LOW)

        res = self.client.get("/requests/?priority=high&q=fixture&ordering=-priority")
        self.assertEqual(res.status_code, 200)
        self.assertTrue(res.context["page_obj"].has_next())

        html = res.content.decode("utf-8")
        # Find the Next / page 2 link href and parse query parameters
        marker = 'href="?page=2&amp;'
        idx = html.find(marker)
        self.assertNotEqual(idx, -1, "Expected page=2 link preserving query params")
        end_idx = html.find('"', idx + len('href="'))
        raw_href = html[idx + len('href="'):end_idx].replace("&amp;", "&")
        qs = parse_qs(urlparse(raw_href).query)
        self.assertEqual(qs.get("page"), ["2"])
        self.assertEqual(qs.get("priority"), ["high"])
        self.assertEqual(qs.get("q"), ["fixture"])
        self.assertEqual(qs.get("ordering"), ["-priority"])

    def test_csv_export_has_bom_headers_and_neutralizes_formula_injection(self):
        self.client.force_login(self.admin)
        r_eq = self._create_req(
            title="=SUM(A1:A2)",
            priority=ServiceRequest.Priority.URGENT,
            room=self.room_sci,
        )
        r_plus = self._create_req(
            title="+1+2",
            priority=ServiceRequest.Priority.URGENT,
        )
        r_minus = self._create_req(
            title="-2+3",
            priority=ServiceRequest.Priority.URGENT,
        )
        r_at = self._create_req(
            title="@HYPERLINK(\"http://evil.example\")",
            priority=ServiceRequest.Priority.URGENT,
        )
        # Excluded by priority=urgent filter
        self._create_req(
            title="Excluded low item",
            priority=ServiceRequest.Priority.LOW,
        )

        res = self.client.get("/requests/?priority=urgent&export=csv")
        self.assertEqual(res.status_code, 200)
        self.assertTrue(res["Content-Type"].startswith("text/csv"))

        today_str = timezone.localtime(timezone.now(), self.manila_tz).strftime("%Y%m%d")
        self.assertEqual(
            res["Content-Disposition"],
            f'attachment; filename="requests-{today_str}.csv"',
        )
        self.assertTrue(res.content.startswith(b"\xef\xbb\xbf"))

        decoded = res.content.decode("utf-8-sig")
        rows = list(csv.reader(StringIO(decoded)))
        self.assertEqual(
            rows[0],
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
                "sla_due_at",
                "sla_state",
            ],
        )
        self.assertEqual(len(rows), 5)  # header + 4 urgent rows
        by_ref = {row[0]: row for row in rows[1:]}
        self.assertEqual(by_ref[r_eq.reference_no][1], "'=SUM(A1:A2)")
        self.assertEqual(by_ref[r_plus.reference_no][1], "'+1+2")
        self.assertEqual(by_ref[r_minus.reference_no][1], "'-2+3")
        self.assertEqual(
            by_ref[r_at.reference_no][1], '\'@HYPERLINK("http://evil.example")'
        )
        self.assertEqual(by_ref[r_eq.reference_no][6], "Lab 101")
        self.assertEqual(by_ref[r_eq.reference_no][7], self.requester.email)

    def test_empty_states_for_empty_db_and_no_matching_filters(self):
        self.client.force_login(self.admin)

        empty_res = self.client.get("/requests/")
        self.assertEqual(empty_res.status_code, 200)
        self.assertContains(empty_res, "No maintenance requests yet")
        self.assertNotContains(empty_res, "Clear filters")

        self._create_req(title="Existing item")
        no_match_res = self.client.get("/requests/?q=no-such-request-xyz")
        self.assertEqual(no_match_res.status_code, 200)
        self.assertContains(no_match_res, "No requests match your filters")
        self.assertContains(no_match_res, "Clear filters")

    @override_settings(DEMO_PASSWORD="TestDemoPassword123!")
    def test_list_page_query_count_ceiling_and_constant_scaling(self):
        call_command("seed_demo", force=True, stdout=StringIO())
        seeded_admin = User.objects.get(email="admin@campusfix.test")
        self.client.force_login(seeded_admin)

        # Justified ceiling <= 10 queries: session, user, grouped status counts,
        # paginator count, select_related page rows, plus 3 filter dropdown queries
        # (category, building, active technicians) = 8 expected queries.
        with CaptureQueriesContext(connection) as ctx:
            res = self.client.get("/requests/")
        self.assertEqual(res.status_code, 200)
        self.assertEqual(len(res.context["page_obj"].object_list), 20)
        self.assertLessEqual(len(ctx), 10)

        # Adding more rows must not increase the query count (no N+1)
        for idx in range(5):
            self._create_req(title=f"Extra row {idx}", room=self.room_sci)

        with self.assertNumQueries(len(ctx)):
            res2 = self.client.get("/requests/")
        self.assertEqual(res2.status_code, 200)
