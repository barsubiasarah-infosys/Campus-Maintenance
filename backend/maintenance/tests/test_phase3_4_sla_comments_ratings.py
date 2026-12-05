from datetime import timedelta
from io import BytesIO

from django.conf import settings
from django.core.cache import cache
from django.core.files.uploadedfile import SimpleUploadedFile
from django.db import IntegrityError, transaction
from django.test import TestCase
from django.urls import reverse
from django.utils import timezone
from PIL import Image
from rest_framework.test import APITestCase

from accounts.models import User
from facilities.models import Building, Category, Room
from maintenance.models import RequestAttachment, RequestComment, ServiceRequest
from maintenance.services import (
    InvalidTransition,
    MissingRequirement,
    NotAllowed,
    acknowledge_request,
    add_attachment,
    cancel_request,
    compute_sla_state,
    create_comment,
    create_request,
    create_request_by_admin,
    delete_comment,
    reject_request,
    reopen_request,
    set_priority,
    transition_request,
    update_comment,
)
from notifications.models import Notification
from reports.queries import get_summary_report, get_workload_report


def _make_jpeg(name="after.jpg"):
    img = Image.new("RGB", (60, 60), color=(40, 120, 80))
    buf = BytesIO()
    img.save(buf, format="JPEG")
    return SimpleUploadedFile(name, buf.getvalue(), content_type="image/jpeg")


class Phase34BaseMixin:
    def setUp(self):
        super().setUp()
        cache.clear()
        self.password = "ValidPassword123!"
        self.admin = User.objects.create_user(
            email="admin@campusfix.test",
            password=self.password,
            first_name="Elena",
            last_name="Soriano",
            role=User.Role.ADMIN,
        )
        self.admin2 = User.objects.create_user(
            email="admin2@campusfix.test",
            password=self.password,
            first_name="Marco",
            last_name="Reyes",
            role=User.Role.ADMIN,
        )
        self.requester = User.objects.create_user(
            email="requester@campusfix.test",
            password=self.password,
            first_name="Ana",
            last_name="Cruz",
            role=User.Role.REQUESTER,
        )
        self.other_requester = User.objects.create_user(
            email="other.requester@campusfix.test",
            password=self.password,
            first_name="Luis",
            last_name="Diaz",
            role=User.Role.REQUESTER,
        )
        self.tech = User.objects.create_user(
            email="tech@campusfix.test",
            password=self.password,
            first_name="Ramon",
            last_name="Santos",
            role=User.Role.TECHNICIAN,
        )
        self.other_tech = User.objects.create_user(
            email="other.tech@campusfix.test",
            password=self.password,
            first_name="Jules",
            last_name="Bautista",
            role=User.Role.TECHNICIAN,
        )
        self.category, _ = Category.objects.get_or_create(name="Electrical")
        self.building, _ = Building.objects.get_or_create(
            code="SCI", defaults={"name": "Science Hall"}
        )
        self.room, _ = Room.objects.get_or_create(
            building=self.building, name="Room 101", defaults={"floor": "1F"}
        )

    def _make_completed_request(self, *, priority="high", created_at=None, completed_at=None, tech=None):
        now = timezone.now()
        t_create = created_at or (now - timedelta(hours=10))
        t_complete = completed_at or (now - timedelta(hours=1))
        assigned_tech = tech or self.tech
        req = create_request(
            requester=self.requester,
            category=self.category,
            building=self.building,
            room=self.room,
            title="Flickering lab light",
            description="Ballast buzzing loudly.",
            priority=priority,
            at=t_create,
        )
        req = transition_request(req, ServiceRequest.Status.UNDER_REVIEW, self.admin, at=t_create + timedelta(minutes=10))
        req = transition_request(
            req,
            ServiceRequest.Status.ASSIGNED,
            self.admin,
            technician=assigned_tech,
            at=t_create + timedelta(minutes=20),
        )
        req = transition_request(req, ServiceRequest.Status.IN_PROGRESS, assigned_tech, at=t_create + timedelta(minutes=30))
        add_attachment(req, actor=assigned_tech, uploaded_file=_make_jpeg(), kind=RequestAttachment.Kind.AFTER)
        req = transition_request(
            req,
            ServiceRequest.Status.COMPLETED,
            assigned_tech,
            completion_notes="Replaced ballast.",
            at=t_complete,
        )
        return req


class CommentServiceAndAPITests(Phase34BaseMixin, APITestCase):
    def _create_assigned_request(self):
        req = create_request(
            requester=self.requester,
            category=self.category,
            building=self.building,
            room=self.room,
            title="Loose outlet",
            description="Wall socket sparks slightly.",
            priority=ServiceRequest.Priority.HIGH,
        )
        req = transition_request(req, ServiceRequest.Status.UNDER_REVIEW, self.admin)
        return transition_request(req, ServiceRequest.Status.ASSIGNED, self.admin, technician=self.tech)

    def test_comment_crud_rbac_and_notifications(self):
        req = self._create_assigned_request()
        Notification.objects.all().delete()

        # Requester posts -> notifies assigned tech + active admins, NOT requester
        self.client.force_authenticate(user=self.requester)
        resp = self.client.post(f"/api/v1/requests/{req.pk}/comments/", {"body": "Room is open until 4 PM."}, format="json")
        self.assertEqual(resp.status_code, 201)
        data = resp.json()
        self.assertEqual(data["author"]["id"], self.requester.id)
        self.assertEqual(data["author"]["role"], "requester")
        self.assertFalse(data["is_edited"])
        self.assertTrue(data["can_edit"])
        self.assertTrue(data["can_delete"])

        notified_ids = set(Notification.objects.values_list("user_id", flat=True))
        self.assertEqual(notified_ids, {self.tech.id, self.admin.id, self.admin2.id})
        self.assertNotIn(self.requester.id, notified_ids)

        # Assigned tech posts -> notifies requester + active admins, NOT tech
        Notification.objects.all().delete()
        self.client.force_authenticate(user=self.tech)
        resp_tech = self.client.post(f"/api/v1/requests/{req.pk}/comments/", {"body": "Heading over now."}, format="json")
        self.assertEqual(resp_tech.status_code, 201)
        notified_ids = set(Notification.objects.values_list("user_id", flat=True))
        self.assertEqual(notified_ids, {self.requester.id, self.admin.id, self.admin2.id})
        self.assertNotIn(self.tech.id, notified_ids)

        # Admin posts -> notifies requester + assigned tech, NOT admins
        Notification.objects.all().delete()
        self.client.force_authenticate(user=self.admin)
        resp_admin = self.client.post(f"/api/v1/requests/{req.pk}/comments/", {"body": "Coordinated access."}, format="json")
        self.assertEqual(resp_admin.status_code, 201)
        notified_ids = set(Notification.objects.values_list("user_id", flat=True))
        self.assertEqual(notified_ids, {self.requester.id, self.tech.id})

        # Unrelated requester/tech cannot access comments (scoped 404)
        self.client.force_authenticate(user=self.other_requester)
        self.assertEqual(self.client.get(f"/api/v1/requests/{req.pk}/comments/").status_code, 404)
        self.client.force_authenticate(user=self.other_tech)
        self.assertEqual(self.client.post(f"/api/v1/requests/{req.pk}/comments/", {"body": "Hi"}, format="json").status_code, 404)

        # Edit: only author can edit; admin cannot edit requester's comment
        comment_id = data["id"]
        self.client.force_authenticate(user=self.admin)
        self.assertEqual(
            self.client.patch(f"/api/v1/requests/{req.pk}/comments/{comment_id}/", {"body": "Tamper"}, format="json").status_code,
            403,
        )
        self.client.force_authenticate(user=self.requester)
        patch_resp = self.client.patch(
            f"/api/v1/requests/{req.pk}/comments/{comment_id}/",
            {"body": "Room is open until 5 PM."},
            format="json",
        )
        self.assertEqual(patch_resp.status_code, 200)
        self.assertTrue(patch_resp.json()["is_edited"])
        self.assertEqual(patch_resp.json()["body"], "Room is open until 5 PM.")

        # Delete: tech cannot delete requester's comment; admin CAN delete requester's comment
        self.client.force_authenticate(user=self.tech)
        self.assertEqual(self.client.delete(f"/api/v1/requests/{req.pk}/comments/{comment_id}/").status_code, 403)
        self.client.force_authenticate(user=self.admin)
        self.assertEqual(self.client.delete(f"/api/v1/requests/{req.pk}/comments/{comment_id}/").status_code, 204)
        self.assertFalse(RequestComment.objects.filter(pk=comment_id).exists())

    def test_comment_terminal_rules_and_length_validation(self):
        req = create_request(
            requester=self.requester,
            category=self.category,
            building=self.building,
            room=self.room,
            title="Door hinge",
            description="Squeaky hinge.",
        )
        c1 = create_comment(self.requester, req, "First note.")
        with self.assertRaises(MissingRequirement):
            create_comment(self.requester, req, "   ")
        with self.assertRaises(MissingRequirement):
            create_comment(self.requester, req, "x" * 2001)

        # Cancel ticket -> author cannot add/edit/delete, admin can still delete on cancelled (non-closed)
        req = cancel_request(self.requester, req, "Resolved internally.")
        with self.assertRaises(InvalidTransition):
            create_comment(self.requester, req, "Late comment")
        with self.assertRaises(InvalidTransition):
            update_comment(self.requester, c1, "Edited")
        with self.assertRaises(InvalidTransition):
            delete_comment(self.requester, c1)
        delete_comment(self.admin, c1)
        self.assertFalse(RequestComment.objects.filter(pk=c1.pk).exists())

        # Closed ticket -> even admin cannot delete comment
        completed = self._make_completed_request()
        c2 = create_comment(self.admin, completed, "Final check.")
        closed = acknowledge_request(completed, self.requester, rating=5)
        with self.assertRaises(InvalidTransition):
            delete_comment(self.admin, c2)
        with self.assertRaises(InvalidTransition):
            create_comment(self.admin, closed, "Too late")

    def test_comments_list_pagination_and_o1_query_ceiling(self):
        req = self._create_assigned_request()
        for i in range(25):
            create_comment(self.requester if i % 2 == 0 else self.tech, req, f"Comment #{i}")

        self.client.force_authenticate(user=self.admin)
        with self.assertNumQueries(3):
            resp = self.client.get(f"/api/v1/requests/{req.pk}/comments/")
        self.assertEqual(resp.status_code, 200)
        body = resp.json()
        self.assertEqual(body["count"], 25)
        self.assertEqual(len(body["results"]), 20)
        self.assertIsNotNone(body["next"])


class SLAServiceFilterAndReportsTests(Phase34BaseMixin, APITestCase):
    def test_sla_states_and_priority_recalculation(self):
        now = timezone.now()
        # on_track (high = 24h, created 2h ago -> 22h left > 25%)
        req_on_track = create_request(
            requester=self.requester,
            category=self.category,
            building=self.building,
            title="On track",
            description="Test",
            priority=ServiceRequest.Priority.HIGH,
            at=now - timedelta(hours=2),
        )
        self.assertEqual(req_on_track.sla_due_at, req_on_track.created_at + timedelta(hours=24))
        self.assertEqual(compute_sla_state(req_on_track, now=now), "on_track")

        # at_risk (high = 24h, created 20h ago -> 4h left <= 6h)
        req_at_risk = create_request(
            requester=self.requester,
            category=self.category,
            building=self.building,
            title="At risk",
            description="Test",
            priority=ServiceRequest.Priority.HIGH,
            at=now - timedelta(hours=20),
        )
        self.assertEqual(compute_sla_state(req_at_risk, now=now), "at_risk")

        # overdue (urgent = 4h, created 6h ago)
        req_overdue = create_request(
            requester=self.requester,
            category=self.category,
            building=self.building,
            title="Overdue",
            description="Test",
            priority=ServiceRequest.Priority.URGENT,
            at=now - timedelta(hours=6),
        )
        self.assertEqual(compute_sla_state(req_overdue, now=now), "overdue")

        # set_priority recalculates sla_due_at from created_at (low = 168h -> now on_track)
        updated = set_priority(req_overdue, ServiceRequest.Priority.LOW, self.admin, note="De-escalated")
        self.assertEqual(updated.sla_due_at, updated.created_at + timedelta(hours=168))
        self.assertEqual(compute_sla_state(updated, now=now), "on_track")

        # create_request_by_admin also sets sla_due_at
        admin_req = create_request_by_admin(
            self.admin,
            self.requester,
            category=self.category,
            building=self.building,
            title="Admin walk-in",
            description="Walk-in ticket",
            priority=ServiceRequest.Priority.URGENT,
            at=now,
        )
        self.assertEqual(admin_req.sla_due_at, now + timedelta(hours=settings.SLA_TARGET_HOURS["urgent"]))

        # met vs breached
        req_met = self._make_completed_request(
            priority=ServiceRequest.Priority.HIGH,
            created_at=now - timedelta(hours=10),
            completed_at=now - timedelta(hours=2),
        )
        self.assertEqual(compute_sla_state(req_met, now=now), "met")

        req_breached = self._make_completed_request(
            priority=ServiceRequest.Priority.URGENT,
            created_at=now - timedelta(hours=10),
            completed_at=now - timedelta(hours=1),
        )
        self.assertEqual(compute_sla_state(req_breached, now=now), "breached")

        # cancelled & rejected -> not_applicable
        req_cancelled = cancel_request(self.requester, req_on_track, "No longer needed")
        self.assertEqual(compute_sla_state(req_cancelled, now=now), "not_applicable")
        req_rejected = reject_request(self.admin, req_at_risk, "Duplicate")
        self.assertEqual(compute_sla_state(req_rejected, now=now), "not_applicable")

    def test_overdue_filter_ordering_and_reports_summary(self):
        now = timezone.now()
        req_overdue = create_request(
            requester=self.requester,
            category=self.category,
            building=self.building,
            title="Overdue urgent",
            description="Test",
            priority=ServiceRequest.Priority.URGENT,
            at=now - timedelta(hours=8),
        )
        req_fresh = create_request(
            requester=self.requester,
            category=self.category,
            building=self.building,
            title="Fresh low",
            description="Test",
            priority=ServiceRequest.Priority.LOW,
            at=now - timedelta(hours=1),
        )
        self._make_completed_request(
            priority=ServiceRequest.Priority.HIGH,
            created_at=now - timedelta(hours=10),
            completed_at=now - timedelta(hours=2),
        )
        self._make_completed_request(
            priority=ServiceRequest.Priority.URGENT,
            created_at=now - timedelta(hours=10),
            completed_at=now - timedelta(hours=1),
        )

        self.client.force_authenticate(user=self.admin)
        resp = self.client.get("/api/v1/requests/?overdue=true&ordering=sla_due_at")
        self.assertEqual(resp.status_code, 200)
        ids = [item["id"] for item in resp.json()["results"]]
        self.assertEqual(ids, [req_overdue.id])
        self.assertEqual(resp.json()["results"][0]["sla_state"], "overdue")

        # Ordering by sla_due_at works without 400/500
        ordered = self.client.get("/api/v1/requests/?ordering=-sla_due_at")
        self.assertEqual(ordered.status_code, 200)
        self.assertEqual(ordered.json()["results"][0]["id"], req_fresh.id)

        # Reports summary API
        rep = self.client.get("/api/v1/reports/summary/")
        self.assertEqual(rep.status_code, 200)
        payload = rep.json()
        self.assertEqual(payload["current"]["overdue_open_count"], 1)
        self.assertEqual(payload["range"]["sla_evaluated_count"], 2)
        self.assertEqual(payload["range"]["sla_met_count"], 1)
        self.assertEqual(payload["range"]["sla_compliance_pct"], 50.0)
        self.assertEqual(len(payload["range"]["sla_by_priority"]), 4)


class RatingAndWebAdminTests(Phase34BaseMixin, APITestCase):
    def test_rating_validation_db_constraint_reopen_reset_and_workload_avg(self):
        req1 = self._make_completed_request(tech=self.tech)
        req2 = self._make_completed_request(tech=self.tech)

        # Feedback without rating rejected
        with self.assertRaises(MissingRequirement):
            acknowledge_request(req1, self.requester, rating=None, rating_feedback="Great!")

        # Out of range rating rejected
        with self.assertRaises(MissingRequirement):
            acknowledge_request(req1, self.requester, rating=6)
        with self.assertRaises(MissingRequirement):
            acknowledge_request(req1, self.requester, rating=0)

        # Feedback > 500 chars rejected
        with self.assertRaises(MissingRequirement):
            acknowledge_request(req1, self.requester, rating=5, rating_feedback="a" * 501)

        # DB check constraint rejects invalid rating directly
        with self.assertRaises(IntegrityError):
            with transaction.atomic():
                ServiceRequest.objects.filter(pk=req1.pk).update(rating=6)

        # API acknowledge with valid rating
        self.client.force_authenticate(user=self.requester)
        resp = self.client.post(
            f"/api/v1/requests/{req1.pk}/acknowledge/",
            {"note": "Thanks", "rating": 5, "rating_feedback": "Excellent work!"},
            format="json",
        )
        self.assertEqual(resp.status_code, 200)
        detail = resp.json()
        self.assertEqual(detail["rating"], 5)
        self.assertEqual(detail["rating_feedback"], "Excellent work!")
        self.assertIsNotNone(detail["rated_at"])

        # Second ticket rated 3 -> tech avg_rating = 4.0, rated_count = 2
        acknowledge_request(req2, self.requester, rating=3, rating_feedback="OK")
        summary = get_summary_report()
        self.assertEqual(summary["range"]["rated_count"], 2)
        self.assertEqual(summary["range"]["avg_rating"], 4.0)

        workload = {u.id: u for u in get_workload_report()}
        self.assertEqual(workload[self.tech.id].rated_count, 2)
        self.assertAlmostEqual(float(workload[self.tech.id].avg_rating), 4.0)

        # Reopen clears rating fields
        req3 = self._make_completed_request(tech=self.tech)
        ServiceRequest.objects.filter(pk=req3.pk).update(
            rating=4, rating_feedback="Pre-reopen", rated_at=timezone.now()
        )
        req3.refresh_from_db()
        reopened = reopen_request(self.requester, req3, "Still flickering.")
        self.assertIsNone(reopened.rating)
        self.assertEqual(reopened.rating_feedback, "")
        self.assertIsNone(reopened.rated_at)

    def test_web_admin_sla_comments_rating_and_csv_exports(self):
        now = timezone.now()
        req_open = create_request(
            requester=self.requester,
            category=self.category,
            building=self.building,
            room=self.room,
            title="Web overdue check",
            description="Overdue open ticket",
            priority=ServiceRequest.Priority.URGENT,
            at=now - timedelta(hours=8),
        )
        req_rated = self._make_completed_request(tech=self.tech)
        acknowledge_request(req_rated, self.requester, rating=5, rating_feedback="Super quick!")

        # Non-admin blocked on web comment endpoints
        self.client.force_login(self.requester)
        self.assertEqual(
            self.client.post(reverse("dashboard:request-comment-create", args=[req_open.pk]), {"body": "Hi"}).status_code,
            403,
        )

        # Admin web views render cleanly
        self.client.force_login(self.admin)
        home_resp = self.client.get(reverse("dashboard:home"))
        self.assertEqual(home_resp.status_code, 200)
        self.assertContains(home_resp, "Overdue SLA")
        self.assertContains(home_resp, "/requests/?overdue=true")

        # Requests list + overdue filter + CSV
        list_resp = self.client.get(reverse("dashboard:requests") + "?overdue=true")
        self.assertEqual(list_resp.status_code, 200)
        self.assertContains(list_resp, req_open.reference_no)
        self.assertNotContains(list_resp, req_rated.reference_no)

        csv_resp = self.client.get(reverse("dashboard:requests") + "?export=csv")
        self.assertEqual(csv_resp.status_code, 200)
        csv_text = csv_resp.content.decode("utf-8-sig")
        self.assertIn("sla_due_at,sla_state", csv_text)

        # Detail page: rating card + comment post/edit/delete
        rated_detail = self.client.get(reverse("dashboard:request-detail", args=[req_rated.pk]))
        self.assertEqual(rated_detail.status_code, 200)
        self.assertContains(rated_detail, "Requester satisfaction rating")
        self.assertContains(rated_detail, "5 / 5")
        self.assertContains(rated_detail, "Super quick!")

        post_c = self.client.post(
            reverse("dashboard:request-comment-create", args=[req_open.pk]),
            {"body": "Admin checking in."},
        )
        self.assertEqual(post_c.status_code, 302)
        comment = RequestComment.objects.get(request=req_open)
        edit_c = self.client.post(
            reverse("dashboard:request-comment-edit", args=[req_open.pk, comment.pk]),
            {"body": "Admin updated note."},
        )
        self.assertEqual(edit_c.status_code, 302)
        comment.refresh_from_db()
        self.assertEqual(comment.body, "Admin updated note.")

        del_c = self.client.post(
            reverse("dashboard:request-comment-delete", args=[req_open.pk, comment.pk])
        )
        self.assertEqual(del_c.status_code, 302)
        self.assertFalse(RequestComment.objects.filter(pk=comment.pk).exists())

        # Reports page + CSV + Technicians page
        reports_resp = self.client.get(reverse("dashboard:reports"))
        self.assertEqual(reports_resp.status_code, 200)
        self.assertContains(reports_resp, "SLA compliance by priority")
        self.assertContains(reports_resp, "Average rating")

        reports_csv = self.client.get(reverse("dashboard:reports") + "?export=csv")
        self.assertEqual(reports_csv.status_code, 200)
        reports_csv_text = reports_csv.content.decode("utf-8-sig")
        self.assertIn("sla_compliance_pct", reports_csv_text)
        self.assertIn("SLA By Priority", reports_csv_text)
        self.assertIn("avg_rating", reports_csv_text)

        tech_resp = self.client.get(reverse("dashboard:technicians"))
        self.assertEqual(tech_resp.status_code, 200)
        self.assertContains(tech_resp, "5.0 / 5")
