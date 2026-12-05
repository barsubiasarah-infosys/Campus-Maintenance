from importlib import import_module
from io import BytesIO

from django.apps import apps
from django.contrib.admin.sites import AdminSite
from django.core.cache import cache
from django.core.files.uploadedfile import SimpleUploadedFile
from django.db import IntegrityError, models, transaction
from django.test import RequestFactory
from PIL import Image
from rest_framework.test import APITestCase

from accounts.models import User
from facilities.models import Building, Category, Room
from maintenance.admin import ServiceRequestAdmin
from maintenance.models import (
    RequestAttachment,
    ServiceRequest,
    StatusHistory,
    WorkLog,
)
from maintenance.services import (
    DomainError,
    add_attachment,
    add_worklog,
    create_request,
    delete_attachment,
    transition_request,
)
from notifications.models import Notification
from reports.queries import get_summary_report

backfill_migration = import_module(
    "maintenance.migrations.0003_backfill_submitted_status_history"
)


def _make_upload(filename="photo.jpg", fmt="JPEG"):
    img = Image.new("RGB", (64, 64), color=(35, 110, 150))
    buf = BytesIO()
    img.save(buf, format=fmt)
    return SimpleUploadedFile(filename, buf.getvalue(), content_type=f"image/{fmt.lower()}")


class Phase1AndPhase2BackendAPITests(APITestCase):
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
        self.req1 = User.objects.create_user(
            email="req1@campusfix.test",
            password=self.password,
            first_name="Andrea",
            last_name="Cruz",
            role=User.Role.REQUESTER,
        )
        self.req2 = User.objects.create_user(
            email="req2@campusfix.test",
            password=self.password,
            first_name="Miguel",
            last_name="Garcia",
            role=User.Role.REQUESTER,
        )
        self.building = Building.objects.create(
            name="Main Building", code="MAIN", is_active=True
        )
        self.room = Room.objects.create(
            building=self.building, name="Room 101", floor="1F", is_active=True
        )
        self.category, _ = Category.objects.get_or_create(
            name="Electrical", defaults={"is_active": True}
        )

    def tearDown(self):
        cache.clear()

    def _advance_to_completed(self, req=None):
        req = req or create_request(
            requester=self.req1,
            category=self.category,
            building=self.building,
            room=self.room,
            title="Completed fixture",
            description="Fixture description.",
        )
        transition_request(req, ServiceRequest.Status.UNDER_REVIEW, self.admin)
        transition_request(
            req, ServiceRequest.Status.ASSIGNED, self.admin, technician=self.tech1
        )
        transition_request(req, ServiceRequest.Status.IN_PROGRESS, self.tech1)
        add_attachment(
            req,
            actor=self.tech1,
            uploaded_file=_make_upload("after.jpg"),
            kind=RequestAttachment.Kind.AFTER,
        )
        return transition_request(
            req,
            ServiceRequest.Status.COMPLETED,
            self.tech1,
            completion_notes="Replaced broken breaker.",
        )

    def test_acknowledge_rejects_admin_with_403_and_allows_owning_requester(self):
        req = self._advance_to_completed()

        self.client.force_authenticate(user=self.admin)
        admin_res = self.client.post(
            f"/api/v1/requests/{req.id}/acknowledge/",
            {"note": "Admin should not acknowledge"},
            format="json",
        )
        self.assertEqual(admin_res.status_code, 403)
        self.assertEqual(admin_res.data["error"]["code"], "permission_denied")
        req.refresh_from_db()
        self.assertEqual(req.status, ServiceRequest.Status.COMPLETED)

        self.client.force_authenticate(user=self.req1)
        owner_res = self.client.post(
            f"/api/v1/requests/{req.id}/acknowledge/",
            {"note": "Confirmed working"},
            format="json",
        )
        self.assertEqual(owner_res.status_code, 200)
        self.assertEqual(owner_res.data["status"], "closed")
        self.assertIsNotNone(owner_res.data["acknowledged_at"])

    def test_initial_submitted_history_and_data_migration_backfill(self):
        req = create_request(
            requester=self.req1,
            category=self.category,
            building=self.building,
            room=self.room,
            title="History backfill check",
            description="Testing initial submitted history.",
        )
        self.assertEqual(StatusHistory.objects.filter(request=req).count(), 1)
        first = StatusHistory.objects.get(request=req)
        self.assertEqual(first.from_status, "")
        self.assertEqual(first.to_status, "submitted")

        # Simulate legacy request created before Phase 1.3 without a submitted row
        transition_request(req, ServiceRequest.Status.UNDER_REVIEW, self.admin)
        models.QuerySet.delete(
            StatusHistory.objects.filter(request=req, to_status="submitted")
        )
        self.assertFalse(
            StatusHistory.objects.filter(request=req, to_status="submitted").exists()
        )

        backfill_migration.backfill_submitted_status_history(apps, None)

        entries = list(StatusHistory.objects.filter(request=req))
        self.assertEqual(len(entries), 2)
        self.assertEqual(entries[0].from_status, "")
        self.assertEqual(entries[0].to_status, "submitted")
        self.assertEqual(entries[1].to_status, "under_review")

        # Re-running backfill is idempotent
        backfill_migration.backfill_submitted_status_history(apps, None)
        self.assertEqual(StatusHistory.objects.filter(request=req).count(), 2)

    def test_service_request_admin_save_model_generates_unique_reference_numbers(self):
        site = AdminSite()
        model_admin = ServiceRequestAdmin(ServiceRequest, site)
        http_req = RequestFactory().post("/admin/maintenance/servicerequest/add/")
        http_req.user = self.admin

        obj1 = ServiceRequest(
            requester=self.req1,
            category=self.category,
            building=self.building,
            room=self.room,
            title="Admin ticket 1",
            description="Created via Django admin.",
        )
        obj2 = ServiceRequest(
            requester=self.req1,
            category=self.category,
            building=self.building,
            room=self.room,
            title="Admin ticket 2",
            description="Second Django admin ticket.",
        )
        model_admin.save_model(http_req, obj1, form=None, change=False)
        model_admin.save_model(http_req, obj2, form=None, change=False)

        self.assertTrue(obj1.reference_no.startswith("MR-"))
        self.assertTrue(obj2.reference_no.startswith("MR-"))
        self.assertNotEqual(obj1.reference_no, obj2.reference_no)

    def test_case_insensitive_db_uniqueness_on_building_room_and_category(self):
        with self.assertRaises(IntegrityError):
            with transaction.atomic():
                Building.objects.create(
                    name="main building", code="MB2", is_active=True
                )

        with self.assertRaises(IntegrityError):
            with transaction.atomic():
                Room.objects.create(
                    building=self.building, name="room 101", floor="1F", is_active=True
                )

        with self.assertRaises(IntegrityError):
            with transaction.atomic():
                Category.objects.create(name="electrical", is_active=True)

    def test_multi_status_comma_filter_returns_completed_and_closed_paginated(self):
        r_comp = self._advance_to_completed()
        r_closed = self._advance_to_completed()
        transition_request(r_closed, ServiceRequest.Status.CLOSED, self.req1)
        r_in_prog = create_request(
            requester=self.req1,
            category=self.category,
            building=self.building,
            title="Still open",
            description="In progress job",
        )
        transition_request(r_in_prog, ServiceRequest.Status.UNDER_REVIEW, self.admin)
        transition_request(
            r_in_prog, ServiceRequest.Status.ASSIGNED, self.admin, technician=self.tech1
        )
        transition_request(r_in_prog, ServiceRequest.Status.IN_PROGRESS, self.tech1)

        self.client.force_authenticate(user=self.tech1)
        res = self.client.get("/api/v1/requests/?status=completed,closed")
        self.assertEqual(res.status_code, 200)
        self.assertEqual(res.data["count"], 2)
        returned_ids = {item["id"] for item in res.data["results"]}
        self.assertEqual(returned_ids, {r_comp.id, r_closed.id})

        bad_res = self.client.get("/api/v1/requests/?status=completed,invalid_status")
        self.assertEqual(bad_res.status_code, 400)
        self.assertEqual(bad_res.data["error"]["code"], "validation_error")

    def test_cancel_reject_reassign_and_reopen_lifecycle_and_check_constraint(self):
        # 1. Cancel from submitted by owning requester
        r_cancel = create_request(
            requester=self.req1,
            category=self.category,
            building=self.building,
            title="Cancelable ticket",
            description="Accidental report.",
        )
        self.client.force_authenticate(user=self.admin)
        self.assertEqual(
            self.client.post(
                f"/api/v1/requests/{r_cancel.id}/cancel/",
                {"reason": "Admin try"},
                format="json",
            ).status_code,
            403,
        )

        self.client.force_authenticate(user=self.req1)
        self.assertEqual(
            self.client.post(
                f"/api/v1/requests/{r_cancel.id}/cancel/",
                {"reason": "   "},
                format="json",
            ).status_code,
            400,
        )
        c_res = self.client.post(
            f"/api/v1/requests/{r_cancel.id}/cancel/",
            {"reason": "Resolved locally by lab technician."},
            format="json",
        )
        self.assertEqual(c_res.status_code, 200)
        self.assertEqual(c_res.data["status"], "cancelled")
        self.assertIsNotNone(c_res.data["cancelled_at"])
        self.assertEqual(
            c_res.data["resolution_reason"], "Resolved locally by lab technician."
        )

        # 2. Reject from under_review by admin
        r_reject = create_request(
            requester=self.req1,
            category=self.category,
            building=self.building,
            title="Duplicate ticket",
            description="Same hallway lamp.",
        )
        transition_request(r_reject, ServiceRequest.Status.UNDER_REVIEW, self.admin)
        self.client.force_authenticate(user=self.req1)
        self.assertEqual(
            self.client.post(
                f"/api/v1/requests/{r_reject.id}/reject/",
                {"reason": "Try"},
                format="json",
            ).status_code,
            403,
        )
        self.client.force_authenticate(user=self.admin)
        rej_res = self.client.post(
            f"/api/v1/requests/{r_reject.id}/reject/",
            {"reason": "Duplicate of existing electrical ticket."},
            format="json",
        )
        self.assertEqual(rej_res.status_code, 200)
        self.assertEqual(rej_res.data["status"], "rejected")
        self.assertIsNotNone(rej_res.data["rejected_at"])
        self.assertEqual(
            rej_res.data["resolution_reason"],
            "Duplicate of existing electrical ticket.",
        )

        # Verify reports exclude cancelled and rejected from unresolved counts
        summary = get_summary_report()
        self.assertEqual(summary["current"]["unresolved_count"], 0)
        self.assertEqual(summary["range"]["by_status"]["cancelled"], 1)
        self.assertEqual(summary["range"]["by_status"]["rejected"], 1)

        # 3. Reassign from in_progress resets to assigned and clears started_at
        r_work = create_request(
            requester=self.req1,
            category=self.category,
            building=self.building,
            title="Reassignable ticket",
            description="Needs specialist.",
        )
        transition_request(r_work, ServiceRequest.Status.UNDER_REVIEW, self.admin)
        transition_request(
            r_work, ServiceRequest.Status.ASSIGNED, self.admin, technician=self.tech1
        )
        transition_request(r_work, ServiceRequest.Status.IN_PROGRESS, self.tech1)

        self.client.force_authenticate(user=self.admin)
        # Reassigning to same tech fails with 400
        same_tech = self.client.post(
            f"/api/v1/requests/{r_work.id}/reassign/",
            {"technician_id": self.tech1.id, "reason": "Same tech"},
            format="json",
        )
        self.assertEqual(same_tech.status_code, 400)

        reassign_res = self.client.post(
            f"/api/v1/requests/{r_work.id}/reassign/",
            {"technician_id": self.tech2.id, "reason": "Shifted to afternoon shift."},
            format="json",
        )
        self.assertEqual(reassign_res.status_code, 200)
        self.assertEqual(reassign_res.data["status"], "assigned")
        self.assertEqual(reassign_res.data["technician"]["id"], self.tech2.id)
        self.assertIsNone(reassign_res.data["started_at"])

        # 4. Reopen with active technician -> in_progress
        r_comp_active = self._advance_to_completed()
        self.client.force_authenticate(user=self.req1)
        reopen_active = self.client.post(
            f"/api/v1/requests/{r_comp_active.id}/reopen/",
            {"reason": "Breaker tripped again after 10 minutes."},
            format="json",
        )
        self.assertEqual(reopen_active.status_code, 200)
        self.assertEqual(reopen_active.data["status"], "in_progress")
        self.assertIsNone(reopen_active.data["completed_at"])
        self.assertEqual(reopen_active.data["technician"]["id"], self.tech1.id)

        # 5. Reopen when assigned technician became inactive -> under_review with technician=None
        r_comp_inactive = self._advance_to_completed()
        User.objects.filter(pk=self.tech1.pk).update(is_active=False)
        reopen_inactive = self.client.post(
            f"/api/v1/requests/{r_comp_inactive.id}/reopen/",
            {"reason": "Leak returned overnight."},
            format="json",
        )
        self.assertEqual(reopen_inactive.status_code, 200)
        self.assertEqual(reopen_inactive.data["status"], "under_review")
        self.assertIsNone(reopen_inactive.data["technician"])
        self.assertIsNone(reopen_inactive.data["completed_at"])

        # CheckConstraint still blocks assigned with technician=None
        with self.assertRaises(IntegrityError):
            with transaction.atomic():
                ServiceRequest.objects.create(
                    reference_no="MR-2026-9999",
                    requester=self.req1,
                    category=self.category,
                    building=self.building,
                    title="Invalid assigned without tech",
                    description="Should violate check constraint.",
                    status=ServiceRequest.Status.ASSIGNED,
                    technician=None,
                )

    def test_attachment_delete_permissions_sole_after_guard_and_on_commit_cleanup(self):
        req = create_request(
            requester=self.req1,
            category=self.category,
            building=self.building,
            title="Photo delete test",
            description="Testing attachment deletion.",
        )
        ev = add_attachment(
            req,
            actor=self.req1,
            uploaded_file=_make_upload("ev1.jpg"),
            kind=RequestAttachment.Kind.EVIDENCE,
        )
        ev_path = ev.file.name
        storage = ev.file.storage
        self.assertTrue(storage.exists(ev_path))

        # Rollback inside atomic block must NOT delete underlying file
        try:
            with transaction.atomic():
                delete_attachment(self.req1, ev)
                raise DomainError("Simulated rollback")
        except DomainError:
            pass
        self.assertTrue(RequestAttachment.objects.filter(pk=ev.pk).exists())
        self.assertTrue(storage.exists(ev_path))

        # Owning requester deletes evidence while submitted -> 204 & storage cleaned on commit
        self.client.force_authenticate(user=self.req1)
        with self.captureOnCommitCallbacks(execute=True):
            del_res = self.client.delete(
                f"/api/v1/requests/{req.id}/attachments/{ev.id}/"
            )
        self.assertEqual(del_res.status_code, 204)
        self.assertFalse(RequestAttachment.objects.filter(pk=ev.pk).exists())
        self.assertFalse(storage.exists(ev_path))

        # Advance to completed with 1 after photo; admin cannot delete sole after photo
        ev2 = add_attachment(
            req,
            actor=self.req1,
            uploaded_file=_make_upload("ev2.jpg"),
            kind=RequestAttachment.Kind.EVIDENCE,
        )
        transition_request(req, ServiceRequest.Status.UNDER_REVIEW, self.admin)

        # Requester can no longer delete evidence once under_review
        late_del = self.client.delete(
            f"/api/v1/requests/{req.id}/attachments/{ev2.id}/"
        )
        self.assertEqual(late_del.status_code, 400)
        self.assertEqual(late_del.data["error"]["code"], "invalid_transition")

        transition_request(
            req, ServiceRequest.Status.ASSIGNED, self.admin, technician=self.tech1
        )
        transition_request(req, ServiceRequest.Status.IN_PROGRESS, self.tech1)
        after1 = add_attachment(
            req,
            actor=self.tech1,
            uploaded_file=_make_upload("after1.jpg"),
            kind=RequestAttachment.Kind.AFTER,
        )
        transition_request(
            req,
            ServiceRequest.Status.COMPLETED,
            self.tech1,
            completion_notes="Done repair.",
        )

        self.client.force_authenticate(user=self.admin)
        sole_after_del = self.client.delete(
            f"/api/v1/requests/{req.id}/attachments/{after1.id}/"
        )
        self.assertEqual(sole_after_del.status_code, 400)
        self.assertTrue(RequestAttachment.objects.filter(pk=after1.id).exists())

    def test_worklog_patch_and_delete_permissions_and_status_guards(self):
        req = create_request(
            requester=self.req1,
            category=self.category,
            building=self.building,
            title="Worklog CRUD test",
            description="Testing worklog edit and delete.",
        )
        transition_request(req, ServiceRequest.Status.UNDER_REVIEW, self.admin)
        transition_request(
            req, ServiceRequest.Status.ASSIGNED, self.admin, technician=self.tech1
        )
        transition_request(req, ServiceRequest.Status.IN_PROGRESS, self.tech1)
        wl = add_worklog(req, actor=self.tech1, notes="Initial note")
        url = f"/api/v1/requests/{req.id}/worklogs/{wl.id}/"

        # Requester cannot edit or delete worklog
        self.client.force_authenticate(user=self.req1)
        self.assertEqual(
            self.client.patch(url, {"notes": "Hacked"}, format="json").status_code,
            403,
        )
        self.assertEqual(self.client.delete(url).status_code, 403)

        # Assigned authoring tech can PATCH while in_progress
        self.client.force_authenticate(user=self.tech1)
        patch_res = self.client.patch(
            url, {"notes": "Updated diagnostic note"}, format="json"
        )
        self.assertEqual(patch_res.status_code, 200)
        self.assertEqual(patch_res.data["notes"], "Updated diagnostic note")

        # Once completed, tech cannot edit/delete, but admin CAN moderate while non-closed
        add_attachment(
            req,
            actor=self.tech1,
            uploaded_file=_make_upload("after.jpg"),
            kind=RequestAttachment.Kind.AFTER,
        )
        transition_request(
            req,
            ServiceRequest.Status.COMPLETED,
            self.tech1,
            completion_notes="Finished.",
        )
        self.assertEqual(
            self.client.patch(url, {"notes": "Late edit"}, format="json").status_code,
            400,
        )
        self.assertEqual(self.client.delete(url).status_code, 400)

        self.client.force_authenticate(user=self.admin)
        admin_patch = self.client.patch(
            url, {"notes": "Moderated note"}, format="json"
        )
        self.assertEqual(admin_patch.status_code, 200)
        admin_del = self.client.delete(url)
        self.assertEqual(admin_del.status_code, 204)
        self.assertFalse(WorkLog.objects.filter(pk=wl.id).exists())

    def test_notification_delete_and_clear_read_api(self):
        Notification.objects.all().delete()
        n_unread = Notification.objects.create(
            user=self.req1, title="Unread", message="u", is_read=False
        )
        n_read1 = Notification.objects.create(
            user=self.req1, title="Read 1", message="r1", is_read=True
        )
        n_read2 = Notification.objects.create(
            user=self.req1, title="Read 2", message="r2", is_read=True
        )
        other_notif = Notification.objects.create(
            user=self.req2, title="Other", message="o", is_read=True
        )

        self.client.force_authenticate(user=self.req1)
        # Cannot delete another user's notification -> 404
        self.assertEqual(
            self.client.delete(f"/api/v1/notifications/{other_notif.id}/").status_code,
            404,
        )

        # Clear read deletes only req1's read notifications
        clear_res = self.client.delete("/api/v1/notifications/clear-read/")
        self.assertEqual(clear_res.status_code, 200)
        self.assertEqual(clear_res.data, {"deleted": 2})
        self.assertFalse(Notification.objects.filter(pk=n_read1.id).exists())
        self.assertFalse(Notification.objects.filter(pk=n_read2.id).exists())
        self.assertTrue(Notification.objects.filter(pk=n_unread.id).exists())
        self.assertTrue(Notification.objects.filter(pk=other_notif.id).exists())

        # Single delete on unread notification -> 204
        del_res = self.client.delete(f"/api/v1/notifications/{n_unread.id}/")
        self.assertEqual(del_res.status_code, 204)
        self.assertFalse(Notification.objects.filter(pk=n_unread.id).exists())
