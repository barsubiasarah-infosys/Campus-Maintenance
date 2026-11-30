"""Tests for the web notification bell badge and unread-count endpoint."""

from django.test import TestCase
from django.urls import reverse

from accounts.models import User
from maintenance.services import create_request
from notifications.models import Notification


class AdminUnreadBadgeContextTest(TestCase):
    """Context processor injects correct unread count for admin users."""

    def setUp(self):
        self.admin = User.objects.create_user(
            email="admin-notif@test.example",
            password="TestPass#2026!",
            first_name="Admin",
            last_name="User",
            role=User.Role.ADMIN,
            is_active=True,
        )
        self.requester = User.objects.create_user(
            email="req-notif@test.example",
            password="TestPass#2026!",
            first_name="Req",
            last_name="User",
            role=User.Role.REQUESTER,
            is_active=True,
        )

    def _login_admin(self):
        self.client.login(email="admin-notif@test.example", password="TestPass#2026!")

    def test_badge_hidden_when_no_unread(self):
        """Bell badge uses hidden class when there are no unread notifications."""
        self._login_admin()
        response = self.client.get(reverse("dashboard:home"))
        self.assertEqual(response.status_code, 200)
        self.assertContains(response, 'id="notif-badge"')
        self.assertContains(response, "-top-1.5 -right-1.5 hidden items-center")

    def test_badge_present_across_all_authenticated_web_pages(self):
        """Every authenticated admin page receives unread_notifications_count."""
        Notification.objects.create(
            user=self.admin,
            title="Unread alert",
            message="Test",
            is_read=False,
        )
        self._login_admin()
        for url_name in [
            "dashboard:home",
            "dashboard:requests",
            "dashboard:technicians",
            "dashboard:reports",
            "dashboard:master-data",
            "dashboard:users",
        ]:
            response = self.client.get(reverse(url_name))
            self.assertEqual(response.status_code, 200, url_name)
            self.assertEqual(response.context["unread_notifications_count"], 1, url_name)
            self.assertContains(response, "-top-1.5 -right-1.5 inline-flex items-center")

    def test_badge_shown_with_unread_count(self):
        """Bell badge appears with correct count when unread notifications exist."""
        Notification.objects.create(
            user=self.admin,
            title="Test notification",
            message="A new request was submitted.",
            is_read=False,
        )
        self._login_admin()
        response = self.client.get(reverse("dashboard:home"))
        self.assertEqual(response.status_code, 200)
        self.assertContains(response, 'id="notif-badge"')
        self.assertContains(response, "1")

    def test_badge_caps_at_99_plus(self):
        """Badge shows '99+' when unread count exceeds 99."""
        Notification.objects.bulk_create(
            [
                Notification(
                    user=self.admin,
                    title=f"Notification {i}",
                    message="msg",
                    is_read=False,
                )
                for i in range(100)
            ]
        )
        self._login_admin()
        response = self.client.get(reverse("dashboard:home"))
        self.assertContains(response, "99+")

    def test_context_processor_returns_zero_for_anonymous(self):
        """Unauthenticated requests redirect to login; no badge count crash."""
        response = self.client.get(reverse("dashboard:home"))
        # AdminRequiredMixin redirects anonymous users.
        self.assertIn(response.status_code, [302, 403])

    def test_context_processor_zero_for_non_admin(self):
        """Non-admin role never reaches dashboard views but processor is safe."""
        from dashboard.context_processors import admin_unread_notifications

        from django.test import RequestFactory

        factory = RequestFactory()
        req = factory.get("/")
        req.user = self.requester
        result = admin_unread_notifications(req)
        self.assertEqual(result["unread_notifications_count"], 0)


class WebUnreadCountEndpointTest(TestCase):
    """GET /notifications/unread-count/ web endpoint."""

    def setUp(self):
        self.admin = User.objects.create_user(
            email="admin-ep@test.example",
            password="TestPass#2026!",
            first_name="Admin",
            last_name="Ep",
            role=User.Role.ADMIN,
            is_active=True,
        )
        self.url = reverse("dashboard:notifications-unread-count")

    def _login(self):
        self.client.login(email="admin-ep@test.example", password="TestPass#2026!")

    def test_anonymous_redirects(self):
        """Unauthenticated GET is redirected to login."""
        response = self.client.get(self.url)
        self.assertEqual(response.status_code, 302)

    def test_returns_zero_when_no_unread(self):
        """Returns JSON with unread_count=0 when nothing is unread."""
        self._login()
        response = self.client.get(
            self.url, HTTP_X_REQUESTED_WITH="XMLHttpRequest"
        )
        self.assertEqual(response.status_code, 200)
        data = response.json()
        self.assertEqual(data["unread_count"], 0)

    def test_returns_correct_unread_count(self):
        """Returns the actual number of unread notifications."""
        Notification.objects.create(
            user=self.admin, title="N1", message="m", is_read=False
        )
        Notification.objects.create(
            user=self.admin, title="N2", message="m", is_read=False
        )
        Notification.objects.create(
            user=self.admin, title="N3", message="m", is_read=True
        )
        self._login()
        response = self.client.get(
            self.url, HTTP_X_REQUESTED_WITH="XMLHttpRequest"
        )
        self.assertEqual(response.status_code, 200)
        data = response.json()
        self.assertEqual(data["unread_count"], 2)

    def test_count_decrements_after_read(self):
        """Marking all read makes the endpoint return 0."""
        notif = Notification.objects.create(
            user=self.admin, title="N1", message="m", is_read=False
        )
        self._login()
        # Mark as read.
        notif.is_read = True
        notif.save(update_fields=["is_read"])
        response = self.client.get(
            self.url, HTTP_X_REQUESTED_WITH="XMLHttpRequest"
        )
        data = response.json()
        self.assertEqual(data["unread_count"], 0)


class NotificationTriggerTest(TestCase):
    """Backend services create Notification records for admin users."""

    def setUp(self):
        from django.core.files.uploadedfile import SimpleUploadedFile

        from facilities.models import Building, Category, Room
        from maintenance.models import RequestAttachment, ServiceRequest
        from maintenance.services import transition_request

        self.ServiceRequest = ServiceRequest
        self.RequestAttachment = RequestAttachment
        self.transition_request = transition_request
        self.SimpleUploadedFile = SimpleUploadedFile

        self.admin = User.objects.create_user(
            email="admin-trig@test.example",
            password="TestPass#2026!",
            first_name="Admin",
            last_name="Trig",
            role=User.Role.ADMIN,
            is_active=True,
        )
        self.requester = User.objects.create_user(
            email="req-trig@test.example",
            password="TestPass#2026!",
            first_name="Req",
            last_name="Trig",
            role=User.Role.REQUESTER,
            is_active=True,
        )
        self.tech = User.objects.create_user(
            email="tech-trig@test.example",
            password="TestPass#2026!",
            first_name="Tech",
            last_name="Trig",
            role=User.Role.TECHNICIAN,
            is_active=True,
        )
        self.building = Building.objects.create(name="Test Building", is_active=True)
        self.room = Room.objects.create(
            building=self.building, name="Room 101", is_active=True
        )
        self.category, _ = Category.objects.get_or_create(
            name="Electrical", defaults={"is_active": True}
        )

    def test_create_request_notifies_admin(self):
        """Creating a service request via the service layer notifies active admins."""
        initial_count = Notification.objects.filter(
            user=self.admin, is_read=False
        ).count()
        create_request(
            requester=self.requester,
            category=self.category,
            building=self.building,
            room=self.room,
            title="Broken light fixture",
            description="Broken light fixture in Room 101.",
        )
        new_count = Notification.objects.filter(
            user=self.admin, is_read=False
        ).count()
        self.assertEqual(new_count, initial_count + 1)

    def test_completed_and_acknowledged_notify_admin(self):
        """Completing a job and acknowledging completion notify active admins."""
        req = create_request(
            requester=self.requester,
            category=self.category,
            building=self.building,
            room=self.room,
            title="Leaky faucet",
            description="Faucet dripping in Room 101.",
        )
        req = self.transition_request(
            req, self.ServiceRequest.Status.UNDER_REVIEW, self.admin
        )
        req = self.transition_request(
            req,
            self.ServiceRequest.Status.ASSIGNED,
            self.admin,
            technician=self.tech,
        )
        req = self.transition_request(
            req, self.ServiceRequest.Status.IN_PROGRESS, self.tech
        )
        self.RequestAttachment.objects.create(
            request=req,
            uploaded_by=self.tech,
            kind=self.RequestAttachment.Kind.AFTER,
            file=self.SimpleUploadedFile("after.jpg", b"fake-jpeg", content_type="image/jpeg"),
        )

        before_complete = Notification.objects.filter(
            user=self.admin, is_read=False
        ).count()
        req = self.transition_request(
            req,
            self.ServiceRequest.Status.COMPLETED,
            self.tech,
            completion_notes="Replaced washer.",
        )
        after_complete = Notification.objects.filter(
            user=self.admin, is_read=False
        ).count()
        self.assertEqual(after_complete, before_complete + 1)

        req = self.transition_request(
            req, self.ServiceRequest.Status.CLOSED, self.requester
        )
        after_ack = Notification.objects.filter(
            user=self.admin, is_read=False
        ).count()
        self.assertEqual(after_ack, after_complete + 1)


class WebNotificationDropdownEndpointsTest(TestCase):
    """Session-authenticated web notification list and mark-read endpoints."""

    def setUp(self):
        from facilities.models import Building, Category, Room

        self.admin = User.objects.create_user(
            email="admin-dd@test.example",
            password="TestPass#2026!",
            first_name="Admin",
            last_name="Dd",
            role=User.Role.ADMIN,
            is_active=True,
        )
        self.other_admin = User.objects.create_user(
            email="admin-other@test.example",
            password="TestPass#2026!",
            first_name="Other",
            last_name="Admin",
            role=User.Role.ADMIN,
            is_active=True,
        )
        self.requester = User.objects.create_user(
            email="req-dd@test.example",
            password="TestPass#2026!",
            first_name="Req",
            last_name="Dd",
            role=User.Role.REQUESTER,
            is_active=True,
        )
        building = Building.objects.create(name="Dropdown Building", is_active=True)
        room = Room.objects.create(building=building, name="Room 202", is_active=True)
        category, _ = Category.objects.get_or_create(
            name="Plumbing", defaults={"is_active": True}
        )
        self.service_request = create_request(
            requester=self.requester,
            category=category,
            building=building,
            room=room,
            title="Pipe leak",
            description="Pipe leaking under sink.",
        )
        # Clear auto-created notifications so counts are deterministic per test.
        Notification.objects.all().delete()

        self.list_url = reverse("dashboard:notifications-list")
        self.read_all_url = reverse("dashboard:notifications-read-all")

    def test_list_endpoint_rejects_unauthenticated_and_non_admin(self):
        """Anonymous requests redirect to login; non-admins receive 403."""
        anon_res = self.client.get(self.list_url)
        self.assertEqual(anon_res.status_code, 302)

        self.client.login(email="req-dd@test.example", password="TestPass#2026!")
        req_res = self.client.get(self.list_url)
        self.assertEqual(req_res.status_code, 403)

    def test_list_endpoint_returns_latest_10_for_logged_in_user_only(self):
        """Returns up to 10 newest notifications belonging to the logged-in admin."""
        for i in range(12):
            Notification.objects.create(
                user=self.admin,
                request=self.service_request,
                title=f"Admin notif {i}",
                message=f"Body {i}",
                is_read=(i < 2),
            )
        Notification.objects.create(
            user=self.other_admin,
            request=self.service_request,
            title="Other admin notif",
            message="Should not leak",
            is_read=False,
        )

        self.client.login(email="admin-dd@test.example", password="TestPass#2026!")
        res = self.client.get(self.list_url)
        self.assertEqual(res.status_code, 200)
        data = res.json()
        self.assertEqual(data["unread_count"], 10)
        self.assertEqual(len(data["notifications"]), 10)
        self.assertEqual(data["notifications"][0]["title"], "Admin notif 11")
        self.assertEqual(
            data["notifications"][0]["reference_no"], self.service_request.reference_no
        )
        self.assertEqual(
            data["notifications"][0]["request_url"],
            reverse("dashboard:request-detail", args=[self.service_request.pk]),
        )
        titles = [n["title"] for n in data["notifications"]]
        self.assertNotIn("Other admin notif", titles)

    def test_mark_single_read_and_mark_all_read(self):
        """Marking one or all notifications read updates only the logged-in user."""
        n1 = Notification.objects.create(
            user=self.admin,
            request=self.service_request,
            title="First",
            message="m1",
            is_read=False,
        )
        n2 = Notification.objects.create(
            user=self.admin,
            request=self.service_request,
            title="Second",
            message="m2",
            is_read=False,
        )
        other_n = Notification.objects.create(
            user=self.other_admin,
            title="Other",
            message="m3",
            is_read=False,
        )

        mark_one_url = reverse("dashboard:notifications-mark-read", args=[n1.pk])
        self.assertEqual(self.client.post(mark_one_url).status_code, 302)
        self.assertEqual(self.client.post(self.read_all_url).status_code, 302)

        self.client.login(email="admin-dd@test.example", password="TestPass#2026!")

        # Cannot mark another user's notification read.
        other_url = reverse("dashboard:notifications-mark-read", args=[other_n.pk])
        self.assertEqual(self.client.post(other_url).status_code, 404)

        res1 = self.client.post(mark_one_url)
        self.assertEqual(res1.status_code, 200)
        self.assertEqual(res1.json()["unread_count"], 1)
        n1.refresh_from_db()
        self.assertTrue(n1.is_read)

        res_all = self.client.post(self.read_all_url)
        self.assertEqual(res_all.status_code, 200)
        self.assertEqual(res_all.json()["unread_count"], 0)
        n2.refresh_from_db()
        other_n.refresh_from_db()
        self.assertTrue(n2.is_read)
        self.assertFalse(other_n.is_read)

    def test_dropdown_markup_rendered_in_base_template(self):
        """Top bar renders bell dropdown container, mark-all button, and empty-state text."""
        self.client.login(email="admin-dd@test.example", password="TestPass#2026!")
        res = self.client.get(reverse("dashboard:home"))
        self.assertEqual(res.status_code, 200)
        self.assertContains(res, 'id="notif-dropdown"')
        self.assertContains(res, 'id="notif-list"')
        self.assertContains(res, 'id="notif-mark-all-btn"')
        self.assertContains(res, "Mark all as read")
        self.assertContains(res, "No notifications")
