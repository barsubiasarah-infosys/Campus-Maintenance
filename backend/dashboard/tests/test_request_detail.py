from io import BytesIO

from django.core.cache import cache
from django.core.files.base import ContentFile
from django.db import connection
from django.template.loader import render_to_string
from django.test import RequestFactory, TestCase
from django.test.utils import CaptureQueriesContext
from PIL import Image

from accounts.models import User
from facilities.models import Building, Category, Room
from maintenance.models import RequestAttachment, ServiceRequest, StatusHistory, WorkLog
from maintenance.services import (
    add_attachment,
    add_worklog,
    create_request,
    set_priority,
    transition_request,
)


def _make_photo(name="photo.jpg"):
    img = Image.new("RGB", (32, 32), color=(40, 120, 80))
    buf = BytesIO()
    img.save(buf, format="JPEG")
    return ContentFile(buf.getvalue(), name=name)


class RequestDetailAndActionsTests(TestCase):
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
        self.inactive_tech = User.objects.create_user(
            email="inactive.tech@campusfix.test",
            password=self.password,
            first_name="Inactive",
            last_name="Technician",
            role=User.Role.TECHNICIAN,
            is_active=False,
        )
        self.requester = User.objects.create_user(
            email="req1@campusfix.test",
            password=self.password,
            first_name="Andrea",
            last_name="Cruz",
            role=User.Role.REQUESTER,
            department="College of Science",
        )
        self.building = Building.objects.create(
            name="Science Hall", code="SCI", is_active=True
        )
        self.room = Room.objects.create(
            building=self.building, name="Lab 101", floor="1F", is_active=True
        )
        self.category, _ = Category.objects.get_or_create(
            name="Electrical", defaults={"is_active": True}
        )

    def tearDown(self):
        cache.clear()

    def _create_in_status(self, target_status):
        req = create_request(
            requester=self.requester,
            category=self.category,
            building=self.building,
            room=self.room,
            title=f"Request in {target_status}",
            description="Detailed maintenance issue description.",
            priority=ServiceRequest.Priority.MEDIUM,
        )
        if target_status == ServiceRequest.Status.SUBMITTED:
            return req

        req = transition_request(req, ServiceRequest.Status.UNDER_REVIEW, self.admin)
        if target_status == ServiceRequest.Status.UNDER_REVIEW:
            return req

        req = transition_request(
            req, ServiceRequest.Status.ASSIGNED, self.admin, technician=self.tech1
        )
        if target_status == ServiceRequest.Status.ASSIGNED:
            return req

        req = transition_request(req, ServiceRequest.Status.IN_PROGRESS, self.tech1)
        if target_status == ServiceRequest.Status.IN_PROGRESS:
            return req

        add_attachment(
            req,
            actor=self.tech1,
            uploaded_file=_make_photo("after.jpg"),
            kind=RequestAttachment.Kind.AFTER,
        )
        req = transition_request(
            req,
            ServiceRequest.Status.COMPLETED,
            self.tech1,
            completion_notes="Replaced damaged switch.",
        )
        if target_status == ServiceRequest.Status.COMPLETED:
            return req

        return transition_request(req, ServiceRequest.Status.CLOSED, self.admin)

    def test_permissions_and_unknown_id_404(self):
        req = self._create_in_status(ServiceRequest.Status.SUBMITTED)

        # Anonymous redirects
        self.assertRedirects(
            self.client.get(f"/requests/{req.pk}/"),
            f"/login/?next=/requests/{req.pk}/",
        )
        self.assertRedirects(
            self.client.post(f"/requests/{req.pk}/actions/review/"),
            f"/login/?next=/requests/{req.pk}/actions/review/",
        )

        # Non-admin gets 403
        for user in (self.tech1, self.requester):
            self.client.force_login(user)
            self.assertEqual(self.client.get(f"/requests/{req.pk}/").status_code, 403)
            self.assertEqual(
                self.client.post(f"/requests/{req.pk}/actions/review/").status_code,
                403,
            )

        # Unknown id returns 404 for admin
        self.client.force_login(self.admin)
        self.assertEqual(self.client.get("/requests/999999/").status_code, 404)
        self.assertEqual(
            self.client.post("/requests/999999/actions/review/").status_code, 404
        )

    def test_get_on_action_urls_returns_405(self):
        req = self._create_in_status(ServiceRequest.Status.SUBMITTED)
        self.client.force_login(self.admin)

        for action_slug in ("review", "assign", "set-priority", "close"):
            res = self.client.get(f"/requests/{req.pk}/actions/{action_slug}/")
            self.assertEqual(res.status_code, 405, msg=f"Expected 405 for {action_slug}")

    def test_admin_sees_exact_action_buttons_for_each_status(self):
        self.client.force_login(self.admin)

        expected_actions = {
            ServiceRequest.Status.SUBMITTED: ["review", "reject", "set_priority"],
            ServiceRequest.Status.UNDER_REVIEW: ["assign", "reject", "set_priority"],
            ServiceRequest.Status.ASSIGNED: ["reassign", "set_priority"],
            ServiceRequest.Status.IN_PROGRESS: ["reassign", "set_priority"],
            ServiceRequest.Status.COMPLETED: ["close"],
            ServiceRequest.Status.CLOSED: [],
        }

        action_url_fragments = {
            "review": "/actions/review/",
            "assign": "/actions/assign/",
            "reassign": "/actions/reassign/",
            "reject": "/actions/reject/",
            "set_priority": "/actions/set-priority/",
            "close": "/actions/close/",
        }

        for status_val, expected in expected_actions.items():
            req = self._create_in_status(status_val)
            res = self.client.get(f"/requests/{req.pk}/")
            self.assertEqual(res.status_code, 200)
            self.assertEqual(res.context["web_actions"], expected)
            for token, fragment in action_url_fragments.items():
                if token in expected:
                    self.assertContains(res, fragment)
                else:
                    self.assertNotContains(res, fragment)

            if status_val == ServiceRequest.Status.CLOSED:
                self.assertContains(res, "No actions available")

    def test_each_admin_action_works_and_writes_exactly_one_status_history_row(self):
        self.client.force_login(self.admin)
        req = self._create_in_status(ServiceRequest.Status.SUBMITTED)
        self.assertEqual(StatusHistory.objects.filter(request=req).count(), 1)

        # 1. Start review
        r_review = self.client.post(
            f"/requests/{req.pk}/actions/review/",
            {"note": "Checked facility schedule."},
            follow=True,
        )
        self.assertRedirects(r_review, f"/requests/{req.pk}/")
        req.refresh_from_db()
        self.assertEqual(req.status, ServiceRequest.Status.UNDER_REVIEW)
        self.assertEqual(req.review_note, "Checked facility schedule.")
        self.assertEqual(StatusHistory.objects.filter(request=req).count(), 2)

        # 2. Set priority (writes 1 row with from == to; timeline renders "Priority changed")
        r_prio = self.client.post(
            f"/requests/{req.pk}/actions/set-priority/",
            {"priority": ServiceRequest.Priority.URGENT, "note": "Exam room needed today."},
            follow=True,
        )
        self.assertRedirects(r_prio, f"/requests/{req.pk}/")
        req.refresh_from_db()
        self.assertEqual(req.status, ServiceRequest.Status.UNDER_REVIEW)
        self.assertEqual(req.priority, ServiceRequest.Priority.URGENT)
        self.assertEqual(StatusHistory.objects.filter(request=req).count(), 3)
        self.assertContains(r_prio, "Priority changed")
        self.assertContains(r_prio, "Priority changed from medium to urgent")

        # 3. Assign (with active technician, priority change, note)
        r_assign = self.client.post(
            f"/requests/{req.pk}/actions/assign/",
            {
                "technician": self.tech1.pk,
                "priority": ServiceRequest.Priority.HIGH,
                "note": "Dispatching electrical team.",
            },
            follow=True,
        )
        self.assertRedirects(r_assign, f"/requests/{req.pk}/")
        req.refresh_from_db()
        self.assertEqual(req.status, ServiceRequest.Status.ASSIGNED)
        self.assertEqual(req.technician_id, self.tech1.pk)
        self.assertEqual(req.priority, ServiceRequest.Priority.HIGH)
        self.assertEqual(StatusHistory.objects.filter(request=req).count(), 4)

        # Advance through technician steps to completed
        req = transition_request(req, ServiceRequest.Status.IN_PROGRESS, self.tech1)
        add_attachment(
            req,
            actor=self.tech1,
            uploaded_file=_make_photo("after2.jpg"),
            kind=RequestAttachment.Kind.AFTER,
        )
        req = transition_request(
            req,
            ServiceRequest.Status.COMPLETED,
            self.tech1,
            completion_notes="Replaced fixture.",
        )
        before_close_count = StatusHistory.objects.filter(request=req).count()

        # 4. Close
        r_close = self.client.post(
            f"/requests/{req.pk}/actions/close/",
            {"note": "Verified on site."},
            follow=True,
        )
        self.assertRedirects(r_close, f"/requests/{req.pk}/")
        req.refresh_from_db()
        self.assertEqual(req.status, ServiceRequest.Status.CLOSED)
        self.assertEqual(
            StatusHistory.objects.filter(request=req).count(), before_close_count + 1
        )

    def test_assign_requires_active_technician_and_shows_open_job_counts(self):
        # Give tech1 1 open job so workload label reflects it
        self._create_in_status(ServiceRequest.Status.ASSIGNED)
        req = self._create_in_status(ServiceRequest.Status.UNDER_REVIEW)
        self.client.force_login(self.admin)

        detail_res = self.client.get(f"/requests/{req.pk}/")
        self.assertEqual(detail_res.status_code, 200)
        self.assertContains(detail_res, "Marco Santos (1 open job)")
        self.assertContains(detail_res, "Liza Reyes (0 open jobs)")
        self.assertNotContains(detail_res, self.inactive_tech.get_full_name())
        self.assertNotContains(detail_res, self.inactive_tech.email)

        before_history = StatusHistory.objects.filter(request=req).count()

        # Blank technician rejected
        r_empty = self.client.post(
            f"/requests/{req.pk}/actions/assign/",
            {"technician": "", "priority": ServiceRequest.Priority.HIGH},
            follow=True,
        )
        self.assertRedirects(r_empty, f"/requests/{req.pk}/")
        self.assertContains(r_empty, "An active technician is required")
        req.refresh_from_db()
        self.assertEqual(req.status, ServiceRequest.Status.UNDER_REVIEW)
        self.assertEqual(StatusHistory.objects.filter(request=req).count(), before_history)

        # Inactive technician rejected
        r_inactive = self.client.post(
            f"/requests/{req.pk}/actions/assign/",
            {"technician": self.inactive_tech.pk},
            follow=True,
        )
        self.assertRedirects(r_inactive, f"/requests/{req.pk}/")
        self.assertContains(r_inactive, "An active technician is required")
        req.refresh_from_db()
        self.assertEqual(req.status, ServiceRequest.Status.UNDER_REVIEW)
        self.assertEqual(StatusHistory.objects.filter(request=req).count(), before_history)

        # Non-technician user rejected
        r_non_tech = self.client.post(
            f"/requests/{req.pk}/actions/assign/",
            {"technician": self.requester.pk},
            follow=True,
        )
        self.assertRedirects(r_non_tech, f"/requests/{req.pk}/")
        self.assertContains(r_non_tech, "An active technician is required")
        req.refresh_from_db()
        self.assertEqual(req.status, ServiceRequest.Status.UNDER_REVIEW)

    def test_forged_and_out_of_order_actions_show_error_and_never_crash(self):
        self.client.force_login(self.admin)

        submitted = self._create_in_status(ServiceRequest.Status.SUBMITTED)
        r_skip = self.client.post(
            f"/requests/{submitted.pk}/actions/assign/",
            {"technician": self.tech1.pk},
            follow=True,
        )
        self.assertRedirects(r_skip, f"/requests/{submitted.pk}/")
        self.assertContains(r_skip, "Cannot transition request")
        submitted.refresh_from_db()
        self.assertEqual(submitted.status, ServiceRequest.Status.SUBMITTED)

        r_close_early = self.client.post(
            f"/requests/{submitted.pk}/actions/close/",
            follow=True,
        )
        self.assertRedirects(r_close_early, f"/requests/{submitted.pk}/")
        self.assertContains(r_close_early, "Cannot transition request")

        completed = self._create_in_status(ServiceRequest.Status.COMPLETED)
        r_prio_completed = self.client.post(
            f"/requests/{completed.pk}/actions/set-priority/",
            {"priority": ServiceRequest.Priority.URGENT},
            follow=True,
        )
        self.assertRedirects(r_prio_completed, f"/requests/{completed.pk}/")
        self.assertContains(r_prio_completed, "Cannot change priority")
        completed.refresh_from_db()
        self.assertEqual(completed.priority, ServiceRequest.Priority.MEDIUM)

    def test_detail_page_renders_grouped_photos_timeline_worklogs_within_query_ceiling(self):
        req = self._create_in_status(ServiceRequest.Status.SUBMITTED)
        add_attachment(
            req,
            actor=self.requester,
            uploaded_file=_make_photo("evidence.jpg"),
            kind=RequestAttachment.Kind.EVIDENCE,
        )
        req = transition_request(req, ServiceRequest.Status.UNDER_REVIEW, self.admin)
        req = set_priority(
            req, ServiceRequest.Priority.HIGH, self.admin, note="Safety concern."
        )
        req = transition_request(
            req, ServiceRequest.Status.ASSIGNED, self.admin, technician=self.tech1
        )
        req = transition_request(req, ServiceRequest.Status.IN_PROGRESS, self.tech1)
        add_attachment(
            req,
            actor=self.tech1,
            uploaded_file=_make_photo("before.jpg"),
            kind=RequestAttachment.Kind.BEFORE,
        )
        add_worklog(req, actor=self.tech1, notes="Tested circuit breaker.")

        self.client.force_login(self.admin)

        # Bounded ceiling <= 9 queries: session, user, select_related request,
        # 4 prefetches (attachments, work_logs, status_history, comments) + unread count + workload.
        with CaptureQueriesContext(connection) as ctx:
            res = self.client.get(f"/requests/{req.pk}/")
        self.assertEqual(res.status_code, 200)
        self.assertLessEqual(len(ctx), 9)
        self.assertContains(res, "Priority changed")
        self.assertContains(res, "Safety concern.")
        self.assertContains(res, "Tested circuit breaker.")
        self.assertContains(res, "No after photos uploaded")
        self.assertEqual(len(res.context["evidence_attachments"]), 1)
        self.assertEqual(len(res.context["before_attachments"]), 1)
        self.assertEqual(len(res.context["after_attachments"]), 0)

        # Adding more work logs and attachments must not increase query count (no N+1)
        add_attachment(
            req,
            actor=self.tech1,
            uploaded_file=_make_photo("after.jpg"),
            kind=RequestAttachment.Kind.AFTER,
        )
        add_worklog(req, actor=self.tech1, notes="Replaced faulty switch.")

        with self.assertNumQueries(len(ctx)):
            res2 = self.client.get(f"/requests/{req.pk}/")
        self.assertEqual(res2.status_code, 200)
        self.assertEqual(len(res2.context["after_attachments"]), 1)
        self.assertEqual(WorkLog.objects.filter(request=req).count(), 2)

    def test_confirm_modal_renders_with_and_without_form_id(self):
        request = RequestFactory().get("/")

        with_form_id = render_to_string(
            "partials/confirm_modal.html",
            {
                "modal_id": "test-assign-modal",
                "title": "Confirm assignment",
                "message": "Proceed?",
                "form_id": "assign-request-form",
                "confirm_label": "Assign now",
            },
            request=request,
        )
        self.assertIn('type="submit"', with_form_id)
        self.assertIn('form="assign-request-form"', with_form_id)
        self.assertIn("Assign now", with_form_id)
        self.assertNotIn('<form method="post"', with_form_id)

        without_form_id = render_to_string(
            "partials/confirm_modal.html",
            {
                "modal_id": "test-action-modal",
                "title": "Confirm action",
                "message": "Proceed?",
                "action_url": "/requests/1/actions/close/",
                "confirm_label": "Close now",
                "hidden_fields": [("reason", "verified")],
            },
            request=request,
        )
        self.assertIn('<form method="post" action="/requests/1/actions/close/">', without_form_id)
        self.assertIn('name="reason" value="verified"', without_form_id)
        self.assertIn('type="submit"', without_form_id)
        self.assertIn("Close now", without_form_id)
        self.assertNotIn('form="', without_form_id)

    def test_dashboard_index_links_references_to_request_detail(self):
        req = self._create_in_status(ServiceRequest.Status.SUBMITTED)
        self.client.force_login(self.admin)

        res = self.client.get("/")
        self.assertEqual(res.status_code, 200)
        self.assertContains(res, f'href="/requests/{req.pk}/"')
