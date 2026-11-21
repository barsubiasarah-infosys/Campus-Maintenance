from django.core.cache import cache
from rest_framework.test import APITestCase

from accounts.models import User
from facilities.models import Building, Category, Room


class LookupAPITests(APITestCase):
    def setUp(self):
        cache.clear()
        self.user = User.objects.create_user(
            email="requester@campusfix.test",
            password="ValidPassword123!",
            first_name="Req",
            last_name="User",
            role=User.Role.REQUESTER,
        )
        self.client.force_authenticate(user=self.user)

        self.active_building = Building.objects.create(
            name="Science Building", code="SCI", is_active=True
        )
        self.inactive_building = Building.objects.create(
            name="Old Annex", code="ANX", is_active=False
        )
        self.active_room = Room.objects.create(
            building=self.active_building,
            name="Lab 101",
            floor="1F",
            is_active=True,
        )
        Room.objects.create(
            building=self.active_building,
            name="Closed Storage",
            floor="1F",
            is_active=False,
        )
        Room.objects.create(
            building=self.inactive_building,
            name="Annex Room 1",
            floor="1F",
            is_active=True,
        )
        self.inactive_cat = Category.objects.create(
            name="Retired Category", is_active=False
        )

    def tearDown(self):
        cache.clear()

    def test_buildings_and_categories_return_active_only(self):
        b_res = self.client.get("/api/v1/buildings/")
        self.assertEqual(b_res.status_code, 200)
        codes = [b["code"] for b in b_res.data]
        self.assertIn("SCI", codes)
        self.assertNotIn("ANX", codes)

        c_res = self.client.get("/api/v1/categories/")
        self.assertEqual(c_res.status_code, 200)
        names = [c["name"] for c in c_res.data]
        self.assertIn("Electrical", names)
        self.assertNotIn("Retired Category", names)

    def test_rooms_filter_and_invalid_building_param_handling(self):
        res_ok = self.client.get(
            f"/api/v1/rooms/?building={self.active_building.id}"
        )
        self.assertEqual(res_ok.status_code, 200)
        self.assertEqual(len(res_ok.data), 1)
        self.assertEqual(res_ok.data[0]["name"], "Lab 101")

        # Empty ?building= returns empty list without 500
        res_empty = self.client.get("/api/v1/rooms/?building=")
        self.assertEqual(res_empty.status_code, 200)
        self.assertEqual(res_empty.data, [])

        # Non-integer ?building=abc returns 400 validation_error, never 500
        res_bad = self.client.get("/api/v1/rooms/?building=abc")
        self.assertEqual(res_bad.status_code, 400)
        self.assertEqual(res_bad.data["error"]["code"], "validation_error")
        self.assertIn("building", res_bad.data["error"]["details"])
