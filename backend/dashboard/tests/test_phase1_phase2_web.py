from io import BytesIO

from django.core.cache import cache
from django.core.files.uploadedfile import SimpleUploadedFile
from django.db import connection
from django.test import TestCase
from django.test.utils import CaptureQueriesContext
from PIL import Image

from accounts.models import User
from facilities.models import Building, Category, Room
from maintenance.models import RequestAttachment, ServiceRequest, StatusHistory, WorkLog
from maintenance.services import (
    add_attachment,
    add_worklog,
    create_request,
    reassign_technician,
    transition_request,
)
from notifications.models import Notification


def _make_photo(name="photo.jpg"):
    img = Image.new("RGB", (48, 48), color=(40, 120, 80))
    buf = BytesIO()
    img.save(buf, format="JPEG")
    return SimpleUploadedFile(name, buf.getvalue(), content_type="image/jpeg")


class Phase1AndPhase2WebAdminTests(TestCase):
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
        self.requester = User.objects.create_user(
            email="req1@campusfix.test",
            password=self.password,
            first_name="Andrea",
            last_name="Cruz",
            role=User.Role.REQUESTER,
        )
        self.building = Building.objects.create(
            name="Science Hall", code="SCI", is_active=True
        )
        self.building2 = Building.objects.create(
            name="Library Hall", code="LIB", is_active=True
        )
        self.room = Room.objects.create(
            building=self.building, name="Lab 101", floor="1F", is_active=True
        )
        self.room2 = Room.objects.create(
            building=self.building2, name="Reading Room", floor="GF", is_active=True
        )
        self.category, _ = Category.objects.get_or_create(
            name="Electrical", defaults={"is_active": True}
        )
        self.client.force_login(self.admin)

    def tearDown(self):
        cache.clear()

    def test_deactivating_technician_with_open_tickets_blocked_until_reassigned(self):
        req = create_request(
            requester=self.requester,
            category=self.category,
            building=self.building,
            room=self.room,
            title="Open electrical job",
            description="Needs breaker replacement.",
        )
        transition_request(req, ServiceRequest.Status.UNDER_REVIEW, self.admin)
        transition_request(
            req, ServiceRequest.Status.ASSIGNED, self.admin, technician=self.tech1
        )

        blocked_res = self.client.post(
            f"/users/{self.tech1.pk}/toggle/",
            {"action": "deactivate"},
            follow=True,
        )
        self.assertRedirects(blocked_res, "/users/")
        self.assertContains(blocked_res, "1 open ticket")
        self.assertContains(blocked_res, f"/requests/?technician={self.tech1.pk}")
        self.tech1.refresh_from_db()
        self.assertTrue(self.tech1.is_active)

        # Reassign ticket to tech2, then tech1 deactivation succeeds
        reassign_technician(
            self.admin, req, self.tech2, "Reassigning before leave."
        )
        ok_res = self.client.post(
            f"/users/{self.tech1.pk}/toggle/",
            {"action": "deactivate"},
            follow=True,
        )
        self.assertRedirects(ok_res, "/users/")
        self.tech1.refresh_from_db()
        self.assertFalse(self.tech1.is_active)

    def test_web_admin_create_edit_reject_and_reassign_request(self):
        # 1. Admin creates walk-in request on /requests/new/
        get_new = self.client.get("/requests/new/")
        self.assertEqual(get_new.status_code, 200)
        self.assertContains(get_new, "Submit request on behalf of requester")

        post_new = self.client.post(
            "/requests/new/",
            {
                "requester": self.requester.pk,
                "category": self.category.pk,
                "building": self.building.pk,
                "room": self.room.pk,
                "priority": ServiceRequest.Priority.HIGH,
                "title": "Walk-in projector outlet fault",
                "description": "Reported at facilities front desk.",
            },
        )
        req = ServiceRequest.objects.get(title="Walk-in projector outlet fault")
        self.assertRedirects(post_new, f"/requests/{req.pk}/")
        self.assertEqual(StatusHistory.objects.filter(request=req).count(), 1)
        self.assertTrue(
            Notification.objects.filter(user=self.requester, request=req).exists()
        )

        # 2. Admin edits ticket details on /requests/<pk>/edit/
        edit_res = self.client.post(
            f"/requests/{req.pk}/edit/",
            {
                "category": self.category.pk,
                "building": self.building2.pk,
                "room": self.room2.pk,
                "title": "Updated walk-in outlet fault",
                "description": "Updated location after phone confirmation.",
            },
            follow=True,
        )
        self.assertRedirects(edit_res, f"/requests/{req.pk}/")
        req.refresh_from_db()
        self.assertEqual(req.title, "Updated walk-in outlet fault")
        self.assertEqual(req.building_id, self.building2.pk)
        self.assertEqual(req.room_id, self.room2.pk)
        self.assertEqual(StatusHistory.objects.filter(request=req).count(), 2)
        self.assertContains(edit_res, "Request updated")

        # 3. Admin reviews, assigns, and reassigns via Web actions
        self.client.post(f"/requests/{req.pk}/actions/review/", {"note": "Triaged."})
        self.client.post(
            f"/requests/{req.pk}/actions/assign/",
            {"technician": self.tech1.pk, "priority": ServiceRequest.Priority.HIGH},
        )
        reassign_res = self.client.post(
            f"/requests/{req.pk}/actions/reassign/",
            {"technician": self.tech2.pk, "reason": "Balancing morning workload."},
            follow=True,
        )
        self.assertRedirects(reassign_res, f"/requests/{req.pk}/")
        req.refresh_from_db()
        self.assertEqual(req.technician_id, self.tech2.pk)
        self.assertContains(reassign_res, "Technician reassigned")

        # 4. Admin rejects another submitted ticket and cannot edit once terminal
        req2 = create_request(
            requester=self.requester,
            category=self.category,
            building=self.building,
            title="Invalid spam report",
            description="Off-campus private apartment issue.",
        )
        rej_res = self.client.post(
            f"/requests/{req2.pk}/actions/reject/",
            {"reason": "Outside university campus jurisdiction."},
            follow=True,
        )
        self.assertRedirects(rej_res, f"/requests/{req2.pk}/")
        req2.refresh_from_db()
        self.assertEqual(req2.status, ServiceRequest.Status.REJECTED)
        self.assertContains(rej_res, "Rejection reason")
        self.assertContains(rej_res, "Outside university campus jurisdiction.")

        terminal_edit = self.client.get(f"/requests/{req2.pk}/edit/", follow=True)
        self.assertRedirects(terminal_edit, f"/requests/{req2.pk}/")
        self.assertContains(terminal_edit, "Cannot edit request details")

    def test_web_admin_attachment_upload_delete_and_worklog_moderation(self):
        req = create_request(
            requester=self.requester,
            category=self.category,
            building=self.building,
            title="Moderation test",
            description="Testing admin attachment and worklog controls.",
        )
        transition_request(req, ServiceRequest.Status.UNDER_REVIEW, self.admin)
        transition_request(
            req, ServiceRequest.Status.ASSIGNED, self.admin, technician=self.tech1
        )
        transition_request(req, ServiceRequest.Status.IN_PROGRESS, self.tech1)

        # Admin uploads photo via Web UI
        up_res = self.client.post(
            f"/requests/{req.pk}/attachments/upload/",
            {"kind": "evidence", "file": _make_photo("admin_ev.jpg")},
            follow=True,
        )
        self.assertRedirects(up_res, f"/requests/{req.pk}/")
        att = RequestAttachment.objects.get(request=req, kind="evidence")
        file_name = att.file.name

        # Admin deletes photo via Web UI (with on_commit storage cleanup)
        with self.captureOnCommitCallbacks(execute=True):
            del_att_res = self.client.post(
                f"/requests/{req.pk}/attachments/{att.pk}/delete/",
                follow=True,
            )
        self.assertRedirects(del_att_res, f"/requests/{req.pk}/")
        self.assertFalse(RequestAttachment.objects.filter(pk=att.pk).exists())
        self.assertFalse(att.file.storage.exists(file_name))

        # Admin edits and deletes worklog via Web UI
        wl = add_worklog(req, actor=self.tech1, notes="Original tech note")
        edit_wl = self.client.post(
            f"/requests/{req.pk}/worklogs/{wl.pk}/edit/",
            {"notes": "Clarified technician note"},
            follow=True,
        )
        self.assertRedirects(edit_wl, f"/requests/{req.pk}/")
        wl.refresh_from_db()
        self.assertEqual(wl.notes, "Clarified technician note")

        del_wl = self.client.post(
            f"/requests/{req.pk}/worklogs/{wl.pk}/delete/",
            follow=True,
        )
        self.assertRedirects(del_wl, f"/requests/{req.pk}/")
        self.assertFalse(WorkLog.objects.filter(pk=wl.pk).exists())

    def test_web_notifications_page_pagination_filters_delete_and_clear_read(self):
        Notification.objects.all().delete()
        for i in range(23):
            Notification.objects.create(
                user=self.admin,
                title=f"Alert {i:02d}",
                message="Notification body",
                is_read=(i < 15),
            )

        # Page 1 of All notifications (20 per page)
        p1 = self.client.get("/notifications/")
        self.assertEqual(p1.status_code, 200)
        self.assertEqual(len(p1.context["page_obj"].object_list), 20)
        self.assertEqual(p1.context["total_count"], 23)
        self.assertEqual(p1.context["unread_count"], 8)
        self.assertEqual(p1.context["read_count"], 15)

        # Unread filter
        unread_res = self.client.get("/notifications/?filter=unread")
        self.assertEqual(unread_res.status_code, 200)
        self.assertEqual(len(unread_res.context["page_obj"].object_list), 8)

        # Clear read from HTML form redirects and deletes 15 read items
        clear_res = self.client.post(
            "/notifications/clear-read/",
            {"next": "/notifications/"},
            follow=True,
        )
        self.assertRedirects(clear_res, "/notifications/")
        self.assertEqual(Notification.objects.filter(user=self.admin).count(), 8)

        # Delete single notification
        target = Notification.objects.filter(user=self.admin).first()
        del_res = self.client.post(
            f"/notifications/{target.pk}/delete/",
            {"next": "/notifications/"},
            follow=True,
        )
        self.assertRedirects(del_res, "/notifications/")
        self.assertEqual(Notification.objects.filter(user=self.admin).count(), 7)

        # Top-bar bell dropdown still has View all notifications link
        home_res = self.client.get("/")
        self.assertContains(home_res, 'href="/notifications/"')
        self.assertContains(home_res, "View all notifications")

    def test_master_data_search_pagination_and_annotated_counts_without_n_plus_one(self):
        # Create 1 open and 1 closed request in Science Hall / Lab 101 / Electrical
        create_request(
            requester=self.requester,
            category=self.category,
            building=self.building,
            room=self.room,
            title="Open lab request",
            description="Open issue.",
        )
        r_closed = create_request(
            requester=self.requester,
            category=self.category,
            building=self.building,
            room=self.room,
            title="Closed lab request",
            description="Closed issue.",
        )
        transition_request(r_closed, ServiceRequest.Status.UNDER_REVIEW, self.admin)
        transition_request(
            r_closed, ServiceRequest.Status.ASSIGNED, self.admin, technician=self.tech1
        )
        transition_request(r_closed, ServiceRequest.Status.IN_PROGRESS, self.tech1)
        add_attachment(
            r_closed,
            actor=self.tech1,
            uploaded_file=_make_photo("after.jpg"),
            kind=RequestAttachment.Kind.AFTER,
        )
        transition_request(
            r_closed,
            ServiceRequest.Status.COMPLETED,
            self.tech1,
            completion_notes="Done.",
        )
        transition_request(r_closed, ServiceRequest.Status.CLOSED, self.admin)

        # Add 22 more buildings to test 20/page pagination and constant query scaling
        for i in range(22):
            Building.objects.create(
                name=f"Annex Building {i:02d}",
                code=f"ANX{i:02d}",
                is_active=True,
            )

        with CaptureQueriesContext(connection) as ctx1:
            b_res = self.client.get("/master-data/?tab=buildings")
            baseline_queries = len(ctx1)
        self.assertEqual(b_res.status_code, 200)
        self.assertLessEqual(baseline_queries, 10)
        self.assertEqual(len(b_res.context["page_obj"].object_list), 20)
        self.assertTrue(b_res.context["page_obj"].has_next())

        # Search narrows buildings and verifies room_count & open_request_count
        q_res = self.client.get("/master-data/?tab=buildings&q=Science")
        self.assertEqual(len(q_res.context["buildings"]), 1)
        sci_row = q_res.context["buildings"][0]
        self.assertEqual(sci_row.room_count, 1)
        self.assertEqual(sci_row.open_request_count, 1)
        self.assertEqual(sci_row.request_count, 2)

        # Rooms tab open_request_count
        r_res = self.client.get("/master-data/?tab=rooms&q=Lab+101")
        self.assertEqual(len(r_res.context["rooms"]), 1)
        self.assertEqual(r_res.context["rooms"][0].open_request_count, 1)

        # Categories tab open_request_count
        c_res = self.client.get("/master-data/?tab=categories&q=Electrical")
        self.assertEqual(len(c_res.context["categories"]), 1)
        self.assertEqual(c_res.context["categories"][0].open_request_count, 1)

        # Adding more buildings + rooms does not increase query count (zero N+1)
        b_extra = Building.objects.create(name="AAA First Building", code="AAA1")
        Room.objects.create(building=b_extra, name="Room A1")
        with self.assertNumQueries(baseline_queries):
            self.client.get("/master-data/?tab=buildings")
