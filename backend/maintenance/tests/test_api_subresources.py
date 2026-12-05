from datetime import datetime, timedelta
from io import BytesIO
import re
from zoneinfo import ZoneInfo

from django.core.cache import cache
from django.core.files.uploadedfile import SimpleUploadedFile
from PIL import Image
from rest_framework.test import APITestCase

from accounts.models import User
from facilities.models import Building, Category, Room
from maintenance.models import ServiceRequest, WorkLog
from maintenance.services import (
    MAX_ATTACHMENT_SIZE_BYTES,
    add_attachment,
    add_worklog,
    create_request,
    set_priority,
    transition_request,
)


def make_image_upload(filename="photo.jpg", fmt="JPEG", size=(80, 80)):
    img = Image.new("RGB", size, color=(30, 100, 160))
    buf = BytesIO()
    img.save(buf, format=fmt)
    content_type = f"image/{fmt.lower()}"
    return SimpleUploadedFile(filename, buf.getvalue(), content_type=content_type)


def make_exact_size_jpeg(target_bytes, filename="exact_5mb.jpg"):
    img = Image.new("RGB", (64, 64), color=(50, 120, 90))
    buf = BytesIO()
    img.save(buf, format="JPEG")
    raw = buf.getvalue()
    if len(raw) > target_bytes:
        raise ValueError("Base JPEG exceeds target_bytes.")
    padded = raw + (b"\x00" * (target_bytes - len(raw)))
    return SimpleUploadedFile(filename, padded, content_type="image/jpeg")


class SubresourceSetupMixin:
    def create_base_fixtures(self):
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
            first_name="Carlos",
            last_name="Mendoza",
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
            name="Science Hall", code="SCI", is_active=True
        )
        self.room = Room.objects.create(
            building=self.building, name="Room 101", floor="1F", is_active=True
        )
        self.category, _ = Category.objects.get_or_create(
            name="Electrical", defaults={"is_active": True}
        )


class AttachmentUploadEdgeCaseAPITests(SubresourceSetupMixin, APITestCase):
    def setUp(self):
        cache.clear()
        self.create_base_fixtures()
        self.req = create_request(
            requester=self.req1,
            category=self.category,
            building=self.building,
            room=self.room,
            title="Outlet repair",
            description="Loose wall outlet.",
        )

    def tearDown(self):
        cache.clear()

    def test_empty_file_and_missing_fields_rejected_with_file_invalid(self):
        self.client.force_authenticate(user=self.req1)
        url = f"/api/v1/requests/{self.req.id}/attachments/"

        empty = SimpleUploadedFile("empty.jpg", b"", content_type="image/jpeg")
        r_empty = self.client.post(
            url, {"file": empty, "kind": "evidence"}, format="multipart"
        )
        self.assertEqual(r_empty.status_code, 400)
        self.assertEqual(r_empty.data["error"]["code"], "file_invalid")

        r_no_file = self.client.post(url, {"kind": "evidence"}, format="multipart")
        self.assertEqual(r_no_file.status_code, 400)
        self.assertEqual(r_no_file.data["error"]["code"], "file_invalid")

        r_no_kind = self.client.post(
            url, {"file": make_image_upload("ok.jpg", "JPEG")}, format="multipart"
        )
        self.assertEqual(r_no_kind.status_code, 400)
        self.assertEqual(r_no_kind.data["error"]["code"], "file_invalid")

        r_bad_kind = self.client.post(
            url,
            {"file": make_image_upload("ok.jpg", "JPEG"), "kind": "invoice"},
            format="multipart",
        )
        self.assertEqual(r_bad_kind.status_code, 400)
        self.assertEqual(r_bad_kind.data["error"]["code"], "file_invalid")

    def test_disallowed_gif_and_disguised_gif_rejected_with_file_invalid(self):
        self.client.force_authenticate(user=self.req1)
        url = f"/api/v1/requests/{self.req.id}/attachments/"

        gif_real = make_image_upload("anim.gif", "GIF")
        r_gif = self.client.post(
            url, {"file": gif_real, "kind": "evidence"}, format="multipart"
        )
        self.assertEqual(r_gif.status_code, 400)
        self.assertEqual(r_gif.data["error"]["code"], "file_invalid")

        # Real GIF bytes renamed to .png -> rejected by Pillow format inspection
        img = Image.new("RGB", (32, 32), color=(10, 20, 30))
        buf = BytesIO()
        img.save(buf, format="GIF")
        disguised = SimpleUploadedFile(
            "fake.png", buf.getvalue(), content_type="image/png"
        )
        r_disguised = self.client.post(
            url, {"file": disguised, "kind": "evidence"}, format="multipart"
        )
        self.assertEqual(r_disguised.status_code, 400)
        self.assertEqual(r_disguised.data["error"]["code"], "file_invalid")

    def test_exact_5mb_valid_image_accepted_and_valid_formats_use_uuid_filename(self):
        self.client.force_authenticate(user=self.req1)
        url = f"/api/v1/requests/{self.req.id}/attachments/"

        exact_5mb = make_exact_size_jpeg(MAX_ATTACHMENT_SIZE_BYTES, "exact.jpg")
        r_5mb = self.client.post(
            url, {"file": exact_5mb, "kind": "evidence"}, format="multipart"
        )
        self.assertEqual(r_5mb.status_code, 201)
        self.assertTrue(
            r_5mb.data["file_url"].startswith("http://testserver/media/requests/")
        )
        self.assertRegex(
            r_5mb.data["file_url"],
            rf"/requests/{self.req.id}/[0-9a-f]{{32}}\.jpg$",
        )

        for fname, fmt, ext in [
            ("photo.jpg", "JPEG", "jpg"),
            ("photo.png", "PNG", "png"),
            ("photo.webp", "WEBP", "webp"),
        ]:
            res = self.client.post(
                url,
                {"file": make_image_upload(fname, fmt), "kind": "evidence"},
                format="multipart",
            )
            self.assertEqual(res.status_code, 201)
            self.assertTrue(
                res.data["file_url"].startswith("http://testserver/media/requests/")
            )
            self.assertRegex(
                res.data["file_url"],
                rf"/requests/{self.req.id}/[0-9a-f]{{32}}\.{ext}$",
            )
            self.assertNotIn(fname, res.data["file_url"])

    def test_role_kind_status_and_scoping_rules_on_attachment_upload(self):
        url = f"/api/v1/requests/{self.req.id}/attachments/"

        # Requester uploading 'after' -> 403 permission_denied
        self.client.force_authenticate(user=self.req1)
        r_wrong_kind = self.client.post(
            url,
            {"file": make_image_upload("a.jpg", "JPEG"), "kind": "after"},
            format="multipart",
        )
        self.assertEqual(r_wrong_kind.status_code, 403)
        self.assertEqual(r_wrong_kind.data["error"]["code"], "permission_denied")

        # Another requester or unassigned technician -> 404 not_found
        for outsider in (self.req2, self.tech2):
            self.client.force_authenticate(user=outsider)
            r_out = self.client.post(
                url,
                {"file": make_image_upload("x.jpg", "JPEG"), "kind": "evidence"},
                format="multipart",
            )
            self.assertEqual(r_out.status_code, 404)
            self.assertEqual(r_out.data["error"]["code"], "not_found")

        # Advance request to in_progress
        transition_request(self.req, ServiceRequest.Status.UNDER_REVIEW, self.admin)

        # Requester uploading after request leaves submitted -> 400 invalid_transition
        self.client.force_authenticate(user=self.req1)
        r_late = self.client.post(
            url,
            {"file": make_image_upload("late.jpg", "JPEG"), "kind": "evidence"},
            format="multipart",
        )
        self.assertEqual(r_late.status_code, 400)
        self.assertEqual(r_late.data["error"]["code"], "invalid_transition")

        transition_request(
            self.req,
            ServiceRequest.Status.ASSIGNED,
            self.admin,
            technician=self.tech1,
        )
        transition_request(self.req, ServiceRequest.Status.IN_PROGRESS, self.tech1)

        # Assigned technician uploading 'evidence' -> 403 permission_denied
        self.client.force_authenticate(user=self.tech1)
        r_tech_ev = self.client.post(
            url,
            {"file": make_image_upload("ev.jpg", "JPEG"), "kind": "evidence"},
            format="multipart",
        )
        self.assertEqual(r_tech_ev.status_code, 403)
        self.assertEqual(r_tech_ev.data["error"]["code"], "permission_denied")

        # Assigned technician uploading 'before' and 'after' -> 201
        for kind in ("before", "after"):
            r_ok = self.client.post(
                url,
                {"file": make_image_upload(f"{kind}.jpg", "JPEG"), "kind": kind},
                format="multipart",
            )
            self.assertEqual(r_ok.status_code, 201)
            self.assertEqual(r_ok.data["kind"], kind)


class SubresourceQueryAPITests(SubresourceSetupMixin, APITestCase):
    def setUp(self):
        cache.clear()
        self.create_base_fixtures()
        tz = ZoneInfo("Asia/Manila")
        self.t0 = datetime(2026, 11, 1, 9, 0, tzinfo=tz)
        self.req = create_request(
            requester=self.req1,
            category=self.category,
            building=self.building,
            room=self.room,
            title="Subresource test request",
            description="Testing pagination, filters, search, and ordering.",
            at=self.t0,
        )

    def tearDown(self):
        cache.clear()

    def test_history_pagination_filters_search_ordering_scoping_and_query_count(self):
        # Create 25 StatusHistory rows: 1 under_review + 24 set_priority across two admins & dates
        transition_request(
            self.req,
            ServiceRequest.Status.UNDER_REVIEW,
            self.admin,
            note="Initial review completed",
            at=self.t0 + timedelta(hours=1),
        )
        priorities = ["high", "medium"]
        for i in range(24):
            actor = self.admin if i % 2 == 0 else self.admin2
            set_priority(
                self.req,
                priorities[i % 2],
                actor,
                note=f"Triage step {i:02d}" + (" urgent-flag" if i == 5 else ""),
                at=self.t0 + timedelta(days=1 + i),
            )

        url = f"/api/v1/requests/{self.req.id}/history/"

        # Scoping: another requester or unassigned technician gets 404
        for outsider in (self.req2, self.tech2):
            self.client.force_authenticate(user=outsider)
            res_out = self.client.get(url)
            self.assertEqual(res_out.status_code, 404)
            self.assertEqual(res_out.data["error"]["code"], "not_found")

        # Pagination + bounded queries (1 parent lookup + 1 count + 1 select_related page)
        # Total rows: 1 initial submitted + 1 under_review + 24 set_priority = 26
        self.client.force_authenticate(user=self.admin)
        with self.assertNumQueries(3):
            p1 = self.client.get(url)
        self.assertEqual(p1.status_code, 200)
        self.assertEqual(p1.data["count"], 26)
        self.assertEqual(len(p1.data["results"]), 20)
        self.assertIsNotNone(p1.data["next"])
        self.assertIsNone(p1.data["previous"])

        p2 = self.client.get(f"{url}?page=2")
        self.assertEqual(p2.status_code, 200)
        self.assertEqual(len(p2.data["results"]), 6)
        self.assertIsNone(p2.data["next"])
        self.assertIsNotNone(p2.data["previous"])

        # Default ordering is oldest first; ordering=-created_at puts newest first
        self.assertIn("Request submitted", p1.data["results"][0]["note"])
        self.assertIn("Initial review completed", p1.data["results"][1]["note"])
        desc = self.client.get(f"{url}?ordering=-created_at")
        self.assertEqual(desc.status_code, 200)
        self.assertIn("Triage step 23", desc.data["results"][0]["note"])

        # Filter by to_status
        by_status = self.client.get(f"{url}?to_status=under_review")
        self.assertEqual(by_status.status_code, 200)
        self.assertEqual(by_status.data["count"], 25)

        by_assigned = self.client.get(f"{url}?to_status=assigned")
        self.assertEqual(by_assigned.status_code, 200)
        self.assertEqual(by_assigned.data["count"], 0)

        # Filter by changed_by
        by_admin2 = self.client.get(f"{url}?changed_by={self.admin2.id}")
        self.assertEqual(by_admin2.status_code, 200)
        self.assertEqual(by_admin2.data["count"], 12)

        # Filter by created_after & created_before
        window = self.client.get(
            f"{url}?created_after=2026-11-10&created_before=2026-11-12"
        )
        self.assertEqual(window.status_code, 200)
        self.assertEqual(window.data["count"], 3)

        # Search in note
        found = self.client.get(f"{url}?search=urgent-flag")
        self.assertEqual(found.status_code, 200)
        self.assertEqual(found.data["count"], 1)
        self.assertIn("Triage step 05", found.data["results"][0]["note"])

        # Invalid filter values return 400 validation_error, never 500
        for query in ("to_status=bogus", "changed_by=not-an-int", "created_after=bad-date"):
            bad = self.client.get(f"{url}?{query}")
            self.assertEqual(bad.status_code, 400)
            self.assertEqual(bad.data["error"]["code"], "validation_error")

    def test_attachments_pagination_filters_ordering_scoping_and_query_count(self):
        # Add 1 evidence (by req1), then move to in_progress and add 1 before + 2 after (by tech1)
        a_ev = add_attachment(
            self.req,
            actor=self.req1,
            uploaded_file=make_image_upload("ev.jpg", "JPEG"),
            kind="evidence",
        )
        transition_request(self.req, ServiceRequest.Status.UNDER_REVIEW, self.admin)
        transition_request(
            self.req,
            ServiceRequest.Status.ASSIGNED,
            self.admin,
            technician=self.tech1,
        )
        transition_request(self.req, ServiceRequest.Status.IN_PROGRESS, self.tech1)
        a_before = add_attachment(
            self.req,
            actor=self.tech1,
            uploaded_file=make_image_upload("b.jpg", "JPEG"),
            kind="before",
        )
        a_after = add_attachment(
            self.req,
            actor=self.tech1,
            uploaded_file=make_image_upload("a.jpg", "JPEG"),
            kind="after",
        )

        url = f"/api/v1/requests/{self.req.id}/attachments/"

        # Scoping: outsider gets 404
        self.client.force_authenticate(user=self.req2)
        self.assertEqual(self.client.get(url).status_code, 404)

        # Paginated envelope + bounded queries (3 queries)
        self.client.force_authenticate(user=self.admin)
        with self.assertNumQueries(3):
            res = self.client.get(url)
        self.assertEqual(res.status_code, 200)
        self.assertEqual(res.data["count"], 3)
        self.assertEqual(
            [item["id"] for item in res.data["results"]],
            [a_ev.id, a_before.id, a_after.id],
        )

        # Ordering descending
        desc = self.client.get(f"{url}?ordering=-created_at")
        self.assertEqual(
            [item["id"] for item in desc.data["results"]],
            [a_after.id, a_before.id, a_ev.id],
        )

        # Filter by kind and uploaded_by
        by_kind = self.client.get(f"{url}?kind=after")
        self.assertEqual(by_kind.status_code, 200)
        self.assertEqual(by_kind.data["count"], 1)
        self.assertEqual(by_kind.data["results"][0]["id"], a_after.id)

        by_uploader = self.client.get(f"{url}?uploaded_by={self.tech1.id}")
        self.assertEqual(by_uploader.status_code, 200)
        self.assertEqual(by_uploader.data["count"], 2)

        # Invalid filter values -> 400 validation_error
        for query in ("kind=invoice", "uploaded_by=abc"):
            bad = self.client.get(f"{url}?{query}")
            self.assertEqual(bad.status_code, 400)
            self.assertEqual(bad.data["error"]["code"], "validation_error")

    def test_worklogs_pagination_filters_search_ordering_scoping_and_query_count(self):
        transition_request(self.req, ServiceRequest.Status.UNDER_REVIEW, self.admin)
        transition_request(
            self.req,
            ServiceRequest.Status.ASSIGNED,
            self.admin,
            technician=self.tech1,
        )
        transition_request(self.req, ServiceRequest.Status.IN_PROGRESS, self.tech1)

        # Create 22 work logs across consecutive days
        for i in range(22):
            wl = add_worklog(
                self.req,
                actor=self.tech1,
                notes=f"Work log entry {i:02d}" + (" breaker-replaced" if i == 11 else ""),
            )
            WorkLog.objects.filter(pk=wl.pk).update(
                created_at=self.t0 + timedelta(days=i)
            )

        url = f"/api/v1/requests/{self.req.id}/worklogs/"

        # Scoping: outsider gets 404
        self.client.force_authenticate(user=self.tech2)
        self.assertEqual(self.client.get(url).status_code, 404)

        # Pagination + bounded queries (3 queries)
        self.client.force_authenticate(user=self.req1)
        with self.assertNumQueries(3):
            p1 = self.client.get(url)
        self.assertEqual(p1.status_code, 200)
        self.assertEqual(p1.data["count"], 22)
        self.assertEqual(len(p1.data["results"]), 20)
        self.assertIn("entry 00", p1.data["results"][0]["notes"])

        p2 = self.client.get(f"{url}?page=2")
        self.assertEqual(p2.status_code, 200)
        self.assertEqual(len(p2.data["results"]), 2)

        # Ordering descending
        desc = self.client.get(f"{url}?ordering=-created_at")
        self.assertEqual(desc.status_code, 200)
        self.assertIn("entry 21", desc.data["results"][0]["notes"])

        # Date range filters
        window = self.client.get(
            f"{url}?created_after=2026-11-05&created_before=2026-11-07"
        )
        self.assertEqual(window.status_code, 200)
        self.assertEqual(window.data["count"], 3)

        # Search in notes
        found = self.client.get(f"{url}?search=breaker-replaced")
        self.assertEqual(found.status_code, 200)
        self.assertEqual(found.data["count"], 1)
        self.assertIn("entry 11", found.data["results"][0]["notes"])

        # Invalid date filter -> 400 validation_error
        bad = self.client.get(f"{url}?created_before=not-a-date")
        self.assertEqual(bad.status_code, 400)
        self.assertEqual(bad.data["error"]["code"], "validation_error")

    def test_created_after_and_before_boundaries_around_manila_midnight(self):
        tz = ZoneInfo("Asia/Manila")
        boundary_times = [
            ("before_midnight_nov9", datetime(2026, 11, 9, 23, 59, 59, tzinfo=tz)),
            ("exact_start_nov10", datetime(2026, 11, 10, 0, 0, 0, tzinfo=tz)),
            ("early_morning_nov10", datetime(2026, 11, 10, 2, 30, 0, tzinfo=tz)),
            ("end_of_nov10", datetime(2026, 11, 10, 23, 59, 59, tzinfo=tz)),
            ("exact_start_nov11", datetime(2026, 11, 11, 0, 0, 0, tzinfo=tz)),
        ]
        priorities = ["low", "medium", "high", "urgent", "low"]
        for (label, dt), prio in zip(boundary_times, priorities):
            set_priority(self.req, prio, self.admin, note=label, at=dt)

        url = f"/api/v1/requests/{self.req.id}/history/"
        self.client.force_authenticate(user=self.admin)

        # Single plain date 2026-11-10 covers 00:00:00 through 23:59:59.999999 Asia/Manila
        day_res = self.client.get(
            f"{url}?created_after=2026-11-10&created_before=2026-11-10"
        )
        self.assertEqual(day_res.status_code, 200)
        notes = [row["note"] for row in day_res.data["results"]]
        self.assertEqual(day_res.data["count"], 3)
        self.assertTrue(any("exact_start_nov10" in n for n in notes))
        self.assertTrue(any("early_morning_nov10" in n for n in notes))
        self.assertTrue(any("end_of_nov10" in n for n in notes))
        self.assertFalse(any("before_midnight_nov9" in n for n in notes))
        self.assertFalse(any("exact_start_nov11" in n for n in notes))

        # Full ISO datetime (aware and naive Asia/Manila) used as given
        iso_res = self.client.get(
            f"{url}?created_after=2026-11-10T02:30:00&created_before=2026-11-10T23:59:59%2B08:00"
        )
        self.assertEqual(iso_res.status_code, 200)
        self.assertEqual(iso_res.data["count"], 2)
