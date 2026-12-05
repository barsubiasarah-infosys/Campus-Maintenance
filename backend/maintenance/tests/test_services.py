from concurrent.futures import ThreadPoolExecutor
from datetime import datetime, timedelta
from io import BytesIO
import threading
from zoneinfo import ZoneInfo

from django.core.files.base import ContentFile
from django.core.management import call_command
from django.db import connections
from django.test import TestCase, TransactionTestCase, override_settings
from PIL import Image

from accounts.models import User
from facilities.models import Building, Category, Room
from maintenance.models import (
    RequestAttachment,
    ServiceRequest,
    StatusHistory,
    WorkLog,
)
from maintenance.services import (
    InvalidTransition,
    MissingRequirement,
    NotAllowed,
    available_actions,
    create_request,
    next_reference_no,
    set_priority,
    transition_request,
)
from notifications.models import Notification


def make_test_image_file(name="after.jpg"):
    img = Image.new("RGB", (64, 64), color=(20, 120, 60))
    buf = BytesIO()
    img.save(buf, format="JPEG")
    return ContentFile(buf.getvalue(), name=name)


class WorkflowSetupMixin:
    def create_fixtures(self):
        self.admin = User.objects.create_user(
            email="admin@campusfix.test",
            password="ValidPassword123!",
            first_name="Admin",
            last_name="One",
            role=User.Role.ADMIN,
        )
        self.admin2 = User.objects.create_user(
            email="admin2@campusfix.test",
            password="ValidPassword123!",
            first_name="Admin",
            last_name="Two",
            role=User.Role.ADMIN,
        )
        self.tech1 = User.objects.create_user(
            email="tech1@campusfix.test",
            password="ValidPassword123!",
            first_name="Tech",
            last_name="One",
            role=User.Role.TECHNICIAN,
        )
        self.tech2 = User.objects.create_user(
            email="tech2@campusfix.test",
            password="ValidPassword123!",
            first_name="Tech",
            last_name="Two",
            role=User.Role.TECHNICIAN,
        )
        self.requester1 = User.objects.create_user(
            email="requester1@campusfix.test",
            password="ValidPassword123!",
            first_name="Req",
            last_name="One",
            role=User.Role.REQUESTER,
        )
        self.requester2 = User.objects.create_user(
            email="requester2@campusfix.test",
            password="ValidPassword123!",
            first_name="Req",
            last_name="Two",
            role=User.Role.REQUESTER,
        )
        self.building = Building.objects.create(
            name="Science Complex",
            code="SCI",
            is_active=True,
        )
        self.room = Room.objects.create(
            building=self.building,
            name="Lab 101",
            floor="1F",
            is_active=True,
        )
        self.category, _ = Category.objects.get_or_create(
            name="Electrical",
            defaults={"is_active": True},
        )

    def create_submitted_request(self, requester=None, priority=ServiceRequest.Priority.MEDIUM):
        return create_request(
            requester=requester or self.requester1,
            category=self.category,
            building=self.building,
            room=self.room,
            title="Broken outlet in Lab 101",
            description="Wall socket sparks when plugging in microscope.",
            priority=priority,
        )

    def add_after_photo(self, req, uploader=None):
        return RequestAttachment.objects.create(
            request=req,
            file=make_test_image_file(),
            kind=RequestAttachment.Kind.AFTER,
            uploaded_by=uploader or self.tech1,
        )


class WorkflowTransitionTests(WorkflowSetupMixin, TestCase):
    def setUp(self):
        self.create_fixtures()

    def test_full_happy_path_closed_by_requester_acknowledgment(self):
        req = self.create_submitted_request()
        self.assertEqual(req.status, ServiceRequest.Status.SUBMITTED)
        self.assertEqual(StatusHistory.objects.filter(request=req).count(), 1)
        initial_history = StatusHistory.objects.get(request=req)
        self.assertEqual(initial_history.from_status, "")
        self.assertEqual(initial_history.to_status, ServiceRequest.Status.SUBMITTED)
        # New request notifies all active admins (admin + admin2)
        self.assertEqual(
            set(Notification.objects.filter(request=req).values_list("user_id", flat=True)),
            {self.admin.id, self.admin2.id},
        )

        req = transition_request(
            req,
            ServiceRequest.Status.UNDER_REVIEW,
            self.admin,
            note="Checking scope.",
        )
        self.assertEqual(req.status, ServiceRequest.Status.UNDER_REVIEW)
        self.assertEqual(req.review_note, "Checking scope.")
        self.assertEqual(StatusHistory.objects.filter(request=req).count(), 2)

        req = transition_request(
            req,
            ServiceRequest.Status.ASSIGNED,
            self.admin,
            technician=self.tech1,
            priority=ServiceRequest.Priority.HIGH,
            note="Assigned to Tech One.",
        )
        self.assertEqual(req.status, ServiceRequest.Status.ASSIGNED)
        self.assertEqual(req.technician, self.tech1)
        self.assertEqual(req.assigned_by, self.admin)
        self.assertEqual(req.priority, ServiceRequest.Priority.HIGH)
        self.assertIsNotNone(req.assigned_at)
        self.assertEqual(StatusHistory.objects.filter(request=req).count(), 3)

        req = transition_request(
            req,
            ServiceRequest.Status.IN_PROGRESS,
            self.tech1,
            note="Started repair.",
        )
        self.assertEqual(req.status, ServiceRequest.Status.IN_PROGRESS)
        self.assertIsNotNone(req.started_at)
        self.assertEqual(StatusHistory.objects.filter(request=req).count(), 4)

        self.add_after_photo(req, uploader=self.tech1)
        req = transition_request(
            req,
            ServiceRequest.Status.COMPLETED,
            self.tech1,
            completion_notes="Replaced damaged receptacle and tested voltage.",
        )
        self.assertEqual(req.status, ServiceRequest.Status.COMPLETED)
        self.assertEqual(
            req.completion_notes,
            "Replaced damaged receptacle and tested voltage.",
        )
        self.assertIsNotNone(req.completed_at)
        self.assertEqual(StatusHistory.objects.filter(request=req).count(), 5)

        completed_notif = (
            Notification.objects.filter(request=req, user=self.requester1)
            .order_by("-id")
            .first()
        )
        self.assertIsNotNone(completed_notif)
        self.assertIn("acknowledge", completed_notif.message.lower())

        req = transition_request(
            req,
            ServiceRequest.Status.CLOSED,
            self.requester1,
            note="Thank you, works properly now.",
        )
        self.assertEqual(req.status, ServiceRequest.Status.CLOSED)
        self.assertIsNotNone(req.closed_at)
        self.assertIsNotNone(req.acknowledged_at)
        self.assertEqual(StatusHistory.objects.filter(request=req).count(), 6)

        transitions = list(
            StatusHistory.objects.filter(request=req).values_list("from_status", "to_status")
        )
        self.assertEqual(
            transitions,
            [
                ("", "submitted"),
                ("submitted", "under_review"),
                ("under_review", "assigned"),
                ("assigned", "in_progress"),
                ("in_progress", "completed"),
                ("completed", "closed"),
            ],
        )

    def test_completed_request_can_be_closed_by_admin_without_acknowledged_at(self):
        req = self.create_submitted_request()
        transition_request(req, ServiceRequest.Status.UNDER_REVIEW, self.admin)
        transition_request(
            req, ServiceRequest.Status.ASSIGNED, self.admin, technician=self.tech1
        )
        transition_request(req, ServiceRequest.Status.IN_PROGRESS, self.tech1)
        self.add_after_photo(req)
        transition_request(
            req,
            ServiceRequest.Status.COMPLETED,
            self.tech1,
            completion_notes="Fixed wiring.",
        )

        req = transition_request(
            req,
            ServiceRequest.Status.CLOSED,
            self.admin,
            note="Admin verified completion.",
        )
        self.assertEqual(req.status, ServiceRequest.Status.CLOSED)
        self.assertIsNotNone(req.closed_at)
        self.assertIsNone(req.acknowledged_at)

    def test_forbidden_status_jumps_and_backward_transitions_rejected(self):
        req = self.create_submitted_request()
        # No shortcut submitted -> assigned
        for bad_target in [
            ServiceRequest.Status.SUBMITTED,
            ServiceRequest.Status.ASSIGNED,
            ServiceRequest.Status.IN_PROGRESS,
            ServiceRequest.Status.COMPLETED,
            ServiceRequest.Status.CLOSED,
        ]:
            with self.assertRaises(InvalidTransition) as ctx:
                transition_request(
                    req, bad_target, self.admin, technician=self.tech1
                )
            self.assertEqual(ctx.exception.code, "invalid_transition")

        transition_request(req, ServiceRequest.Status.UNDER_REVIEW, self.admin)
        for bad_target in [
            ServiceRequest.Status.SUBMITTED,
            ServiceRequest.Status.UNDER_REVIEW,
            ServiceRequest.Status.IN_PROGRESS,
            ServiceRequest.Status.COMPLETED,
            ServiceRequest.Status.CLOSED,
        ]:
            with self.assertRaises(InvalidTransition):
                transition_request(req, bad_target, self.admin)

    def test_wrong_actor_rejected_at_every_stage(self):
        req = self.create_submitted_request()

        # submitted -> under_review: requester and technician forbidden
        for bad_actor in [self.requester1, self.tech1]:
            with self.assertRaises(NotAllowed) as ctx:
                transition_request(
                    req, ServiceRequest.Status.UNDER_REVIEW, bad_actor
                )
            self.assertEqual(ctx.exception.code, "permission_denied")

        transition_request(req, ServiceRequest.Status.UNDER_REVIEW, self.admin)

        # under_review -> assigned: requester and technician forbidden
        for bad_actor in [self.requester1, self.tech1]:
            with self.assertRaises(NotAllowed):
                transition_request(
                    req,
                    ServiceRequest.Status.ASSIGNED,
                    bad_actor,
                    technician=self.tech1,
                )

        transition_request(
            req, ServiceRequest.Status.ASSIGNED, self.admin, technician=self.tech1
        )

        # assigned -> in_progress: admin, requester, and unassigned tech2 forbidden
        for bad_actor in [self.admin, self.requester1, self.tech2]:
            with self.assertRaises(NotAllowed):
                transition_request(
                    req, ServiceRequest.Status.IN_PROGRESS, bad_actor
                )

        transition_request(req, ServiceRequest.Status.IN_PROGRESS, self.tech1)
        self.add_after_photo(req)

        # in_progress -> completed: admin, requester, and unassigned tech2 forbidden
        for bad_actor in [self.admin, self.requester1, self.tech2]:
            with self.assertRaises(NotAllowed):
                transition_request(
                    req,
                    ServiceRequest.Status.COMPLETED,
                    bad_actor,
                    completion_notes="Done",
                )

        transition_request(
            req,
            ServiceRequest.Status.COMPLETED,
            self.tech1,
            completion_notes="Done",
        )

        # completed -> closed: technician and non-owning requester2 forbidden
        for bad_actor in [self.tech1, self.tech2, self.requester2]:
            with self.assertRaises(NotAllowed):
                transition_request(req, ServiceRequest.Status.CLOSED, bad_actor)

    def test_missing_requirements_on_assign_and_complete(self):
        req = self.create_submitted_request()
        transition_request(req, ServiceRequest.Status.UNDER_REVIEW, self.admin)

        # Missing technician
        with self.assertRaises(MissingRequirement):
            transition_request(req, ServiceRequest.Status.ASSIGNED, self.admin)

        # Non-technician user passed as technician
        with self.assertRaises(MissingRequirement):
            transition_request(
                req,
                ServiceRequest.Status.ASSIGNED,
                self.admin,
                technician=self.requester1,
            )

        # Inactive technician passed
        self.tech2.is_active = False
        self.tech2.save()
        with self.assertRaises(MissingRequirement):
            transition_request(
                req,
                ServiceRequest.Status.ASSIGNED,
                self.admin,
                technician=self.tech2,
            )

        transition_request(
            req, ServiceRequest.Status.ASSIGNED, self.admin, technician=self.tech1
        )
        transition_request(req, ServiceRequest.Status.IN_PROGRESS, self.tech1)

        # Missing both completion_notes and after photo
        with self.assertRaises(MissingRequirement):
            transition_request(req, ServiceRequest.Status.COMPLETED, self.tech1)

        # Has completion_notes, but only 'before' photo (no 'after' photo)
        RequestAttachment.objects.create(
            request=req,
            file=make_test_image_file("before.jpg"),
            kind=RequestAttachment.Kind.BEFORE,
            uploaded_by=self.tech1,
        )
        with self.assertRaises(MissingRequirement):
            transition_request(
                req,
                ServiceRequest.Status.COMPLETED,
                self.tech1,
                completion_notes="Finished repair.",
            )

        # Has 'after' photo, but missing completion_notes
        self.add_after_photo(req)
        with self.assertRaises(MissingRequirement):
            transition_request(
                req,
                ServiceRequest.Status.COMPLETED,
                self.tech1,
                completion_notes="   ",
            )

        self.assertEqual(StatusHistory.objects.filter(request=req).count(), 4)

    def test_set_priority_audits_in_status_history_and_notifies_assigned_technician(self):
        req = self.create_submitted_request(priority=ServiceRequest.Priority.LOW)

        # Unassigned request: writes history with from_status == to_status, no tech notification
        req = set_priority(
            req,
            ServiceRequest.Priority.MEDIUM,
            self.admin,
            note="Initial triage.",
        )
        self.assertEqual(req.priority, ServiceRequest.Priority.MEDIUM)
        history = StatusHistory.objects.filter(request=req).last()
        self.assertEqual(history.from_status, ServiceRequest.Status.SUBMITTED)
        self.assertEqual(history.to_status, ServiceRequest.Status.SUBMITTED)
        self.assertIn("Priority changed from low to medium", history.note)
        self.assertEqual(
            Notification.objects.filter(request=req, user=self.tech1).count(), 0
        )

        # Non-admin rejected
        with self.assertRaises(NotAllowed):
            set_priority(req, ServiceRequest.Priority.HIGH, self.requester1)

        # Move to assigned, then change priority -> technician is notified
        transition_request(req, ServiceRequest.Status.UNDER_REVIEW, self.admin)
        transition_request(
            req, ServiceRequest.Status.ASSIGNED, self.admin, technician=self.tech1
        )
        before_count = Notification.objects.filter(request=req, user=self.tech1).count()

        set_priority(
            req,
            ServiceRequest.Priority.URGENT,
            self.admin,
            note="Class scheduled in 1 hour.",
        )
        after_count = Notification.objects.filter(request=req, user=self.tech1).count()
        self.assertEqual(after_count, before_count + 1)

        latest_history = StatusHistory.objects.filter(request=req).last()
        self.assertEqual(latest_history.from_status, ServiceRequest.Status.ASSIGNED)
        self.assertEqual(latest_history.to_status, ServiceRequest.Status.ASSIGNED)
        self.assertIn("Priority changed from medium to urgent", latest_history.note)

        # Once completed or closed, set_priority is rejected with InvalidTransition
        transition_request(req, ServiceRequest.Status.IN_PROGRESS, self.tech1)
        self.add_after_photo(req)
        transition_request(
            req,
            ServiceRequest.Status.COMPLETED,
            self.tech1,
            completion_notes="Resolved.",
        )
        with self.assertRaises(InvalidTransition):
            set_priority(req, ServiceRequest.Priority.LOW, self.admin)

    def test_status_history_is_strictly_append_only(self):
        req = self.create_submitted_request()
        transition_request(req, ServiceRequest.Status.UNDER_REVIEW, self.admin)
        entry = StatusHistory.objects.filter(request=req).last()

        entry.note = "Tampered"
        with self.assertRaises(PermissionError):
            entry.save()

        with self.assertRaises(PermissionError):
            entry.delete()

        with self.assertRaises(PermissionError):
            StatusHistory.objects.filter(pk=entry.pk).update(note="Tampered")

        with self.assertRaises(PermissionError):
            StatusHistory.objects.filter(pk=entry.pk).delete()

    def test_available_actions_per_role_and_status(self):
        req = self.create_submitted_request()

        # submitted
        self.assertEqual(
            available_actions(req, self.admin),
            ["review", "reject", "set_priority"],
        )
        self.assertEqual(
            available_actions(req, self.requester1),
            ["edit", "add_photo", "cancel"],
        )
        self.assertEqual(available_actions(req, self.requester2), [])
        self.assertEqual(available_actions(req, self.tech1), [])

        # under_review
        req = transition_request(req, ServiceRequest.Status.UNDER_REVIEW, self.admin)
        self.assertEqual(
            available_actions(req, self.admin),
            ["assign", "reject", "set_priority"],
        )
        self.assertEqual(available_actions(req, self.requester1), ["cancel"])
        self.assertEqual(available_actions(req, self.tech1), [])

        # assigned
        req = transition_request(
            req, ServiceRequest.Status.ASSIGNED, self.admin, technician=self.tech1
        )
        self.assertEqual(
            available_actions(req, self.admin), ["reassign", "set_priority"]
        )
        self.assertEqual(available_actions(req, self.tech1), ["start"])
        self.assertEqual(available_actions(req, self.tech2), [])
        self.assertEqual(available_actions(req, self.requester1), [])

        # in_progress
        req = transition_request(req, ServiceRequest.Status.IN_PROGRESS, self.tech1)
        self.assertEqual(
            available_actions(req, self.admin), ["reassign", "set_priority"]
        )
        self.assertEqual(
            available_actions(req, self.tech1),
            ["complete", "add_note", "add_photo"],
        )
        self.assertEqual(available_actions(req, self.tech2), [])
        self.assertEqual(available_actions(req, self.requester1), [])

        # completed
        self.add_after_photo(req)
        req = transition_request(
            req,
            ServiceRequest.Status.COMPLETED,
            self.tech1,
            completion_notes="Done",
        )
        self.assertEqual(available_actions(req, self.admin), ["close"])
        self.assertEqual(
            available_actions(req, self.requester1), ["acknowledge", "reopen"]
        )
        self.assertEqual(available_actions(req, self.requester2), [])
        self.assertEqual(available_actions(req, self.tech1), [])

        # closed
        req = transition_request(req, ServiceRequest.Status.CLOSED, self.requester1)
        self.assertEqual(available_actions(req, self.admin), [])
        self.assertEqual(available_actions(req, self.requester1), [])
        self.assertEqual(available_actions(req, self.tech1), [])

    def test_edit_action_returned_only_to_owner_while_submitted(self):
        req = self.create_submitted_request(requester=self.requester1)
        self.assertIn("edit", available_actions(req, self.requester1))
        self.assertNotIn("edit", available_actions(req, self.requester2))
        self.assertNotIn("edit", available_actions(req, self.admin))
        self.assertNotIn("edit", available_actions(req, self.tech1))

        req = transition_request(req, ServiceRequest.Status.UNDER_REVIEW, self.admin)
        self.assertNotIn("edit", available_actions(req, self.requester1))
        self.assertEqual(available_actions(req, self.requester1), ["cancel"])

    @override_settings(DEMO_PASSWORD="ValidPassword123!", DEBUG=True)
    def test_seed_demo_creates_25_requests_is_idempotent_and_resets(self):
        call_command("seed_demo", "--reset")
        self.assertEqual(ServiceRequest.objects.count(), 25)

        statuses = set(ServiceRequest.objects.values_list("status", flat=True))
        self.assertEqual(statuses, set(ServiceRequest.Status.values))

        for req in ServiceRequest.objects.filter(
            status__in=[ServiceRequest.Status.COMPLETED, ServiceRequest.Status.CLOSED]
        ):
            self.assertTrue(
                req.attachments.filter(kind=RequestAttachment.Kind.AFTER).exists()
            )
            self.assertTrue(bool(req.completion_notes))

        for req in ServiceRequest.objects.filter(
            status__in=[
                ServiceRequest.Status.IN_PROGRESS,
                ServiceRequest.Status.COMPLETED,
                ServiceRequest.Status.CLOSED,
            ]
        ):
            self.assertTrue(WorkLog.objects.filter(request=req).exists())

        history_count = StatusHistory.objects.count()
        call_command("seed_demo")
        self.assertEqual(ServiceRequest.objects.count(), 25)
        self.assertEqual(StatusHistory.objects.count(), history_count)

        call_command("seed_demo", "--reset")
        self.assertEqual(ServiceRequest.objects.count(), 25)

    @override_settings(DEMO_PASSWORD="DefenseSeedPassword2026!", DEBUG=False)
    def test_seed_defense_data_populates_and_is_idempotent_without_overwriting_passwords(self):
        from django.core.management.base import CommandError
        from django.utils import timezone
        from facilities.models import Building, Category, Room

        with self.assertRaises(CommandError):
            call_command("seed_defense_data")

        # Give existing accounts distinct custom passwords to confirm they are preserved.
        for account in (self.admin, self.requester1, self.tech1):
            account.set_password("KeepExistingPass#1!")
            account.save()

        call_command("seed_defense_data", "--force")

        self.assertGreaterEqual(Building.objects.filter(is_active=True).count(), 10)
        self.assertGreaterEqual(Room.objects.filter(is_active=True).count(), 40)
        for required_cat in (
            "Electrical",
            "Plumbing",
            "HVAC / Air Conditioning",
            "Carpentry & Furniture",
            "IT & Network",
            "Grounds & Janitorial",
        ):
            self.assertTrue(Category.objects.filter(name=required_cat, is_active=True).exists())

        self.assertGreaterEqual(User.objects.filter(role=User.Role.REQUESTER, is_active=True).count(), 12)
        self.assertGreaterEqual(User.objects.filter(role=User.Role.TECHNICIAN, is_active=True).count(), 5)

        for account in (self.admin, self.requester1, self.tech1):
            account.refresh_from_db()
            self.assertTrue(account.check_password("KeepExistingPass#1!"))

        self.assertGreaterEqual(ServiceRequest.objects.count(), 80)
        statuses = set(ServiceRequest.objects.values_list("status", flat=True))
        self.assertEqual(statuses, set(ServiceRequest.Status.values))

        now = timezone.now()
        self.assertGreaterEqual(
            ServiceRequest.objects.filter(created_at__gte=now - timedelta(days=7)).count(),
            15,
        )
        self.assertGreaterEqual(
            ServiceRequest.objects.filter(created_at__lte=now - timedelta(days=30)).count(),
            15,
        )

        tickets_with_photos = (
            RequestAttachment.objects.values_list("request_id", flat=True).distinct().count()
        )
        self.assertGreaterEqual(tickets_with_photos, 25)

        for attachment in RequestAttachment.objects.all()[:15]:
            self.assertTrue(attachment.file.storage.exists(attachment.file.name))

        for req in ServiceRequest.objects.filter(
            status__in=[ServiceRequest.Status.COMPLETED, ServiceRequest.Status.CLOSED]
        ):
            self.assertTrue(req.attachments.filter(kind=RequestAttachment.Kind.AFTER).exists())
            self.assertTrue(bool(req.completion_notes))

        snapshot = (
            User.objects.count(),
            Building.objects.count(),
            Category.objects.count(),
            ServiceRequest.objects.count(),
            RequestAttachment.objects.count(),
            WorkLog.objects.count(),
            StatusHistory.objects.count(),
        )
        call_command("seed_defense_data", "--force")
        self.assertEqual(
            (
                User.objects.count(),
                Building.objects.count(),
                Category.objects.count(),
                ServiceRequest.objects.count(),
                RequestAttachment.objects.count(),
                WorkLog.objects.count(),
                StatusHistory.objects.count(),
            ),
            snapshot,
        )


class ConcurrencyWorkflowTests(WorkflowSetupMixin, TransactionTestCase):
    def setUp(self):
        self.create_fixtures()

    def test_concurrent_reference_no_generation_yields_unique_numbers(self):
        worker_count = 8
        barrier = threading.Barrier(worker_count)
        fixed_time = datetime(2026, 11, 16, 10, 0, tzinfo=ZoneInfo("Asia/Manila"))

        def worker():
            try:
                barrier.wait(timeout=5)
                return next_reference_no(at=fixed_time)
            finally:
                connections.close_all()

        with ThreadPoolExecutor(max_workers=worker_count) as pool:
            results = list(pool.map(lambda _: worker(), range(worker_count)))

        self.assertEqual(len(results), worker_count)
        self.assertEqual(len(set(results)), worker_count)
        expected = {f"MR-2026-{i:04d}" for i in range(1, worker_count + 1)}
        self.assertEqual(set(results), expected)

    def test_concurrent_transitions_on_same_request_second_fails_cleanly(self):
        req = self.create_submitted_request()
        barrier = threading.Barrier(2)

        def worker(actor):
            try:
                barrier.wait(timeout=5)
                transition_request(
                    req,
                    ServiceRequest.Status.UNDER_REVIEW,
                    actor,
                    note=f"Reviewed by {actor.email}",
                )
                return "ok"
            except InvalidTransition as exc:
                return exc.code
            finally:
                connections.close_all()

        with ThreadPoolExecutor(max_workers=2) as pool:
            f1 = pool.submit(worker, self.admin)
            f2 = pool.submit(worker, self.admin2)
            outcomes = sorted([f1.result(), f2.result()])

        self.assertEqual(outcomes, ["invalid_transition", "ok"])
        req.refresh_from_db()
        self.assertEqual(req.status, ServiceRequest.Status.UNDER_REVIEW)
        self.assertEqual(StatusHistory.objects.filter(request=req).count(), 2)
