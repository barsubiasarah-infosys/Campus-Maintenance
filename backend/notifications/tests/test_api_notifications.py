from django.core.cache import cache
from rest_framework.test import APITestCase

from accounts.models import User
from notifications.models import Notification


class NotificationAPITests(APITestCase):
    def setUp(self):
        cache.clear()
        self.user1 = User.objects.create_user(
            email="u1@campusfix.test",
            password="ValidPassword123!",
            first_name="User",
            last_name="One",
            role=User.Role.REQUESTER,
        )
        self.user2 = User.objects.create_user(
            email="u2@campusfix.test",
            password="ValidPassword123!",
            first_name="User",
            last_name="Two",
            role=User.Role.REQUESTER,
        )
        self.n1 = Notification.objects.create(
            user=self.user1, title="First", message="Msg 1"
        )
        self.n2 = Notification.objects.create(
            user=self.user1, title="Second", message="Msg 2"
        )
        self.other_notif = Notification.objects.create(
            user=self.user2, title="Other", message="Other msg"
        )
        self.client.force_authenticate(user=self.user1)

    def tearDown(self):
        cache.clear()

    def test_notifications_scoped_and_read_endpoints_work(self):
        list_res = self.client.get("/api/v1/notifications/")
        self.assertEqual(list_res.status_code, 200)
        self.assertEqual(list_res.data["count"], 2)

        unread_res = self.client.get("/api/v1/notifications/unread-count/")
        self.assertEqual(unread_res.status_code, 200)
        self.assertEqual(unread_res.data["unread_count"], 2)

        # Cannot mark another user's notification read -> 404 not_found
        other_res = self.client.post(
            f"/api/v1/notifications/{self.other_notif.id}/read/"
        )
        self.assertEqual(other_res.status_code, 404)
        self.assertEqual(other_res.data["error"]["code"], "not_found")

        # Mark single read
        read_one = self.client.post(f"/api/v1/notifications/{self.n1.id}/read/")
        self.assertEqual(read_one.status_code, 200)
        self.assertTrue(read_one.data["is_read"])

        unread_after_one = self.client.get(
            "/api/v1/notifications/unread-count/"
        )
        self.assertEqual(unread_after_one.data["unread_count"], 1)

        # Mark all read
        read_all = self.client.post("/api/v1/notifications/read-all/")
        self.assertEqual(read_all.status_code, 200)
        self.assertEqual(read_all.data["unread_count"], 0)
