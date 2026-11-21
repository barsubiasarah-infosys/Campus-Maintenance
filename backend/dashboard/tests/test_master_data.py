from django.core.cache import cache
from django.test import TestCase
from rest_framework.authtoken.models import Token

from accounts.models import User
from facilities.models import Building, Category, Room
from maintenance.services import create_request


class MasterDataViewsTests(TestCase):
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
        self.tech = User.objects.create_user(
            email="tech1@campusfix.test",
            password=self.password,
            first_name="Marco",
            last_name="Santos",
            role=User.Role.TECHNICIAN,
        )
        self.requester = User.objects.create_user(
            email="req1@campusfix.test",
            password=self.password,
            first_name="Andrea",
            last_name="Cruz",
            role=User.Role.REQUESTER,
        )

    def tearDown(self):
        cache.clear()

    def test_permissions_anonymous_redirect_and_non_admin_403(self):
        bldg = Building.objects.create(name="Science Hall", code="SCI", is_active=True)
        room = Room.objects.create(building=bldg, name="Lab 101", floor="1F", is_active=True)
        cat = Category.objects.create(name="Test Category A", is_active=True)

        protected_urls = [
            "/master-data/",
            "/master-data/buildings/new/",
            f"/master-data/buildings/{bldg.pk}/edit/",
            "/master-data/rooms/new/",
            f"/master-data/rooms/{room.pk}/edit/",
            "/master-data/categories/new/",
            f"/master-data/categories/{cat.pk}/edit/",
        ]
        for url in protected_urls:
            anon = self.client.get(url)
            self.assertEqual(anon.status_code, 302)
            self.assertTrue(anon["Location"].startswith("/login/?next="))

        for non_admin in (self.tech, self.requester):
            self.client.force_login(non_admin)
            for url in protected_urls:
                res = self.client.get(url)
                self.assertEqual(res.status_code, 403)
            self.assertEqual(
                self.client.post(f"/master-data/buildings/{bldg.pk}/toggle/").status_code,
                403,
            )

    def test_building_crud_duplicate_checks_uppercase_code_and_toggle(self):
        self.client.force_login(self.admin)

        res = self.client.post(
            "/master-data/buildings/new/",
            {"name": "Science Hall", "code": " sci "},
            follow=True,
        )
        self.assertRedirects(res, "/master-data/?tab=buildings")
        bldg = Building.objects.get(code="SCI")
        self.assertEqual(bldg.name, "Science Hall")
        self.assertTrue(bldg.is_active)

        # Case-insensitive duplicate name and code rejected
        dup_name = self.client.post(
            "/master-data/buildings/new/",
            {"name": "science hall", "code": "NEW1"},
        )
        self.assertEqual(dup_name.status_code, 200)
        self.assertContains(dup_name, "A building with this name already exists.")

        dup_code = self.client.post(
            "/master-data/buildings/new/",
            {"name": "Another Hall", "code": "sci"},
        )
        self.assertEqual(dup_code.status_code, 200)
        self.assertContains(dup_code, "A building with this code already exists.")

        # Edit building
        edit_res = self.client.post(
            f"/master-data/buildings/{bldg.pk}/edit/",
            {"name": "Science Building", "code": "scb"},
            follow=True,
        )
        self.assertRedirects(edit_res, "/master-data/?tab=buildings")
        bldg.refresh_from_db()
        self.assertEqual(bldg.name, "Science Building")
        self.assertEqual(bldg.code, "SCB")

        # GET toggle -> 405; POST deactivate -> False; POST activate -> True
        self.assertEqual(
            self.client.get(f"/master-data/buildings/{bldg.pk}/toggle/").status_code,
            405,
        )
        self.client.post(
            f"/master-data/buildings/{bldg.pk}/toggle/", {"action": "deactivate"}
        )
        bldg.refresh_from_db()
        self.assertFalse(bldg.is_active)

        self.client.post(
            f"/master-data/buildings/{bldg.pk}/toggle/", {"action": "activate"}
        )
        bldg.refresh_from_db()
        self.assertTrue(bldg.is_active)

    def test_room_uniqueness_per_building_filter_and_toggle(self):
        self.client.force_login(self.admin)
        b1 = Building.objects.create(name="Science", code="SCI", is_active=True)
        b2 = Building.objects.create(name="Engineering", code="ENG", is_active=True)

        # Create Room 101 in Science
        r1_res = self.client.post(
            "/master-data/rooms/new/",
            {"building": b1.pk, "name": "Room 101", "floor": "1F"},
            follow=True,
        )
        self.assertRedirects(r1_res, f"/master-data/?tab=rooms&building={b1.pk}")
        room1 = Room.objects.get(building=b1, name="Room 101")

        # Duplicate room name (case-insensitive) in SAME building rejected
        dup_same = self.client.post(
            "/master-data/rooms/new/",
            {"building": b1.pk, "name": "room 101", "floor": "1F"},
        )
        self.assertEqual(dup_same.status_code, 200)
        self.assertContains(
            dup_same, "A room with this name already exists in the selected building."
        )

        # Same room name in DIFFERENT building allowed
        r2_res = self.client.post(
            "/master-data/rooms/new/",
            {"building": b2.pk, "name": "Room 101", "floor": "1F"},
            follow=True,
        )
        self.assertRedirects(r2_res, f"/master-data/?tab=rooms&building={b2.pk}")
        self.assertEqual(Room.objects.filter(name="Room 101").count(), 2)

        # Filter rooms by building
        filtered = self.client.get(f"/master-data/?tab=rooms&building={b1.pk}")
        self.assertEqual(filtered.status_code, 200)
        self.assertEqual([r.pk for r in filtered.context["rooms"]], [room1.pk])

        # Invalid building filter shows banner and returns 200
        bad_filter = self.client.get("/master-data/?tab=rooms&building=abc")
        self.assertEqual(bad_filter.status_code, 200)
        self.assertContains(bad_filter, "Please check the filters.")

        # Deactivate & activate room
        self.client.post(
            f"/master-data/rooms/{room1.pk}/toggle/", {"action": "deactivate"}
        )
        room1.refresh_from_db()
        self.assertFalse(room1.is_active)

        self.client.post(
            f"/master-data/rooms/{room1.pk}/toggle/", {"action": "activate"}
        )
        room1.refresh_from_db()
        self.assertTrue(room1.is_active)

        # Deactivating building hides its rooms from API lookup /api/v1/rooms/
        self.client.post(
            f"/master-data/buildings/{b1.pk}/toggle/", {"action": "deactivate"}
        )
        token = Token.objects.create(user=self.requester)
        api_rooms = self.client.get(
            f"/api/v1/rooms/?building={b1.pk}",
            HTTP_AUTHORIZATION=f"Token {token.key}",
        )
        self.assertEqual(api_rooms.status_code, 200)
        self.assertEqual(api_rooms.json(), [])

    def test_category_crud_duplicate_check_request_count_and_no_delete_routes(self):
        self.client.force_login(self.admin)
        bldg = Building.objects.create(name="Library", code="LIB", is_active=True)

        res = self.client.post(
            "/master-data/categories/new/",
            {"name": "HVAC"},
            follow=True,
        )
        self.assertRedirects(res, "/master-data/?tab=categories")
        cat = Category.objects.get(name="HVAC")

        # Duplicate case-insensitive rejected
        dup = self.client.post("/master-data/categories/new/", {"name": "hvac"})
        self.assertEqual(dup.status_code, 200)
        self.assertContains(dup, "A category with this name already exists.")

        # Request usage count reflected on categories tab
        create_request(
            requester=self.requester,
            category=cat,
            building=bldg,
            title="AC issue",
            description="Warm airflow.",
        )
        tab_res = self.client.get("/master-data/?tab=categories")
        cat_row = [c for c in tab_res.context["categories"] if c.pk == cat.pk][0]
        self.assertEqual(cat_row.request_count, 1)

        # Deactivate & activate
        self.client.post(
            f"/master-data/categories/{cat.pk}/toggle/", {"action": "deactivate"}
        )
        cat.refresh_from_db()
        self.assertFalse(cat.is_active)

        self.client.post(
            f"/master-data/categories/{cat.pk}/toggle/", {"action": "activate"}
        )
        cat.refresh_from_db()
        self.assertTrue(cat.is_active)

        # Confirm NO hard-delete routes exist
        room = Room.objects.create(building=bldg, name="Reading Room", is_active=True)
        for delete_url in (
            f"/master-data/buildings/{bldg.pk}/delete/",
            f"/master-data/rooms/{room.pk}/delete/",
            f"/master-data/categories/{cat.pk}/delete/",
        ):
            self.assertEqual(self.client.post(delete_url).status_code, 404)
            self.assertEqual(self.client.get(delete_url).status_code, 404)
