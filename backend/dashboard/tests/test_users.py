from django.core.cache import cache
from django.test import TestCase
from rest_framework.authtoken.models import Token

from accounts.models import User
from dashboard.forms import UserEditForm


class UsersManagementViewsTests(TestCase):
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
            department="Electrical Unit",
        )
        self.requester = User.objects.create_user(
            email="req1@campusfix.test",
            password=self.password,
            first_name="Andrea",
            last_name="Cruz",
            role=User.Role.REQUESTER,
            department="College of Science",
        )

    def tearDown(self):
        cache.clear()

    def test_permissions_anonymous_redirect_non_admin_403_and_toggle_get_405(self):
        urls = [
            "/users/",
            "/users/new/",
            f"/users/{self.tech.pk}/edit/",
            f"/users/{self.tech.pk}/password/",
        ]
        for url in urls:
            anon = self.client.get(url)
            self.assertEqual(anon.status_code, 302)
            self.assertTrue(anon["Location"].startswith("/login/?next="))

        for non_admin in (self.tech, self.requester):
            self.client.force_login(non_admin)
            for url in urls:
                self.assertEqual(self.client.get(url).status_code, 403)
            self.assertEqual(
                self.client.post(f"/users/{self.requester.pk}/toggle/").status_code,
                403,
            )

        self.client.force_login(self.admin)
        self.assertEqual(
            self.client.get(f"/users/{self.tech.pk}/toggle/").status_code, 405
        )

    def test_create_user_normalizes_email_validates_password_hides_secret_and_api_login_works(self):
        self.client.force_login(self.admin)
        temp_password = "StrongTempPassword2026!"

        # Weak password rejected by Django password validators
        weak_res = self.client.post(
            "/users/new/",
            {
                "email": "weak@campusfix.test",
                "first_name": "Weak",
                "last_name": "Pass",
                "role": User.Role.TECHNICIAN,
                "temporary_password": "123",
                "confirm_password": "123",
            },
        )
        self.assertEqual(weak_res.status_code, 200)
        self.assertFalse(User.objects.filter(email="weak@campusfix.test").exists())

        # Mismatched confirm_password rejected
        mismatch_res = self.client.post(
            "/users/new/",
            {
                "email": "mismatch@campusfix.test",
                "first_name": "Mismatch",
                "last_name": "Pass",
                "role": User.Role.TECHNICIAN,
                "temporary_password": temp_password,
                "confirm_password": "DifferentPassword2026!",
            },
        )
        self.assertEqual(mismatch_res.status_code, 200)
        self.assertContains(mismatch_res, "Passwords do not match.")
        self.assertFalse(User.objects.filter(email="mismatch@campusfix.test").exists())

        # Forged invalid role rejected
        bad_role_res = self.client.post(
            "/users/new/",
            {
                "email": "badrole@campusfix.test",
                "first_name": "Bad",
                "last_name": "Role",
                "role": "superadmin",
                "temporary_password": temp_password,
                "confirm_password": temp_password,
            },
        )
        self.assertEqual(bad_role_res.status_code, 200)
        self.assertFalse(User.objects.filter(email="badrole@campusfix.test").exists())

        # Valid create with mixed-case email and whitespace
        create_res = self.client.post(
            "/users/new/",
            {
                "email": "  NewTech@CampusFix.TEST  ",
                "first_name": "Carlos",
                "last_name": "Mendoza",
                "role": User.Role.TECHNICIAN,
                "phone": "09175551234",
                "department": "HVAC Unit",
                "temporary_password": temp_password,
                "confirm_password": temp_password,
            },
            follow=True,
        )
        self.assertRedirects(create_res, "/users/")
        self.assertNotContains(create_res, temp_password)

        created = User.objects.get(email="newtech@campusfix.test")
        self.assertEqual(created.role, User.Role.TECHNICIAN)
        self.assertFalse(created.is_staff)
        self.assertFalse(created.is_superuser)
        self.assertTrue(created.check_password(temp_password))

        # Newly created technician can authenticate via the REST API
        api_login = self.client.post(
            "/api/v1/auth/login/",
            {"email": "newtech@campusfix.test", "password": temp_password},
            content_type="application/json",
        )
        self.assertEqual(api_login.status_code, 200)
        self.assertIn("token", api_login.json())

        # Case-insensitive duplicate email rejected
        dup_res = self.client.post(
            "/users/new/",
            {
                "email": "NEWTECH@CAMPUSFIX.TEST",
                "first_name": "Dup",
                "last_name": "User",
                "role": User.Role.REQUESTER,
                "temporary_password": temp_password,
                "confirm_password": temp_password,
            },
        )
        self.assertEqual(dup_res.status_code, 200)
        self.assertContains(dup_res, "A user with this email address already exists.")

    def test_edit_user_role_syncs_staff_superuser_and_rejects_forged_role(self):
        self.client.force_login(self.admin)

        # Forged role rejected on edit
        forged = self.client.post(
            f"/users/{self.tech.pk}/edit/",
            {
                "email": self.tech.email,
                "first_name": self.tech.first_name,
                "last_name": self.tech.last_name,
                "role": "owner",
                "phone": "",
                "department": "",
            },
        )
        self.assertEqual(forged.status_code, 200)
        self.tech.refresh_from_db()
        self.assertEqual(self.tech.role, User.Role.TECHNICIAN)

        # Promote technician to admin -> is_staff & is_superuser become True
        promote = self.client.post(
            f"/users/{self.tech.pk}/edit/",
            {
                "email": self.tech.email,
                "first_name": "Marco",
                "last_name": "Santos",
                "role": User.Role.ADMIN,
                "phone": "09170001111",
                "department": "Facilities Office",
            },
            follow=True,
        )
        self.assertRedirects(promote, "/users/")
        self.tech.refresh_from_db()
        self.assertEqual(self.tech.role, User.Role.ADMIN)
        self.assertTrue(self.tech.is_staff)
        self.assertTrue(self.tech.is_superuser)

        # Demote second admin back to requester -> is_staff & is_superuser become False
        demote = self.client.post(
            f"/users/{self.tech.pk}/edit/",
            {
                "email": self.tech.email,
                "first_name": "Marco",
                "last_name": "Santos",
                "role": User.Role.REQUESTER,
                "phone": "09170001111",
                "department": "Facilities Office",
            },
            follow=True,
        )
        self.assertRedirects(demote, "/users/")
        self.tech.refresh_from_db()
        self.assertEqual(self.tech.role, User.Role.REQUESTER)
        self.assertFalse(self.tech.is_staff)
        self.assertFalse(self.tech.is_superuser)

    def test_self_protection_prevents_self_deactivation_and_self_role_change(self):
        # Create a second active admin so self-protection (not last-admin) triggers
        User.objects.create_user(
            email="admin2@campusfix.test",
            password=self.password,
            first_name="Second",
            last_name="Admin",
            role=User.Role.ADMIN,
        )
        self.client.force_login(self.admin)

        res_deact = self.client.post(
            f"/users/{self.admin.pk}/toggle/",
            {"action": "deactivate"},
            follow=True,
        )
        self.assertRedirects(res_deact, "/users/")
        self.assertContains(res_deact, "You cannot deactivate your own account.")
        self.admin.refresh_from_db()
        self.assertTrue(self.admin.is_active)

        res_role = self.client.post(
            f"/users/{self.admin.pk}/edit/",
            {
                "email": self.admin.email,
                "first_name": self.admin.first_name,
                "last_name": self.admin.last_name,
                "role": User.Role.TECHNICIAN,
                "phone": "",
                "department": "",
            },
        )
        self.assertEqual(res_role.status_code, 200)
        self.assertContains(res_role, "You cannot change your own role.")
        self.admin.refresh_from_db()
        self.assertEqual(self.admin.role, User.Role.ADMIN)

    def test_last_active_admin_cannot_be_deactivated_or_demoted(self):
        # Start with two active admins: admin A (self.admin) and admin B
        admin_a = self.admin
        admin_b = User.objects.create_user(
            email="admin2@campusfix.test",
            password=self.password,
            first_name="Second",
            last_name="Admin",
            role=User.Role.ADMIN,
            is_active=True,
        )
        self.client.force_login(admin_a)

        # 1. With two active admins, A cannot deactivate or demote A (self-protection)
        res_self_deact = self.client.post(
            f"/users/{admin_a.pk}/toggle/",
            {"action": "deactivate"},
            follow=True,
        )
        self.assertRedirects(res_self_deact, "/users/")
        self.assertContains(res_self_deact, "You cannot deactivate your own account.")
        admin_a.refresh_from_db()
        self.assertTrue(admin_a.is_active)
        self.assertEqual(self.client.session.get("_auth_user_id"), str(admin_a.pk))

        res_self_demote = self.client.post(
            f"/users/{admin_a.pk}/edit/",
            {
                "email": admin_a.email,
                "first_name": admin_a.first_name,
                "last_name": admin_a.last_name,
                "role": User.Role.TECHNICIAN,
                "phone": "",
                "department": "",
            },
        )
        self.assertEqual(res_self_demote.status_code, 200)
        self.assertContains(res_self_demote, "You cannot change your own role.")
        admin_a.refresh_from_db()
        self.assertEqual(admin_a.role, User.Role.ADMIN)
        self.assertEqual(self.client.get("/users/").status_code, 200)

        # 2. A CAN deactivate admin B while another active admin (A) remains
        res_deact_b = self.client.post(
            f"/users/{admin_b.pk}/toggle/",
            {"action": "deactivate"},
            follow=True,
        )
        self.assertRedirects(res_deact_b, "/users/")
        admin_b.refresh_from_db()
        self.assertFalse(admin_b.is_active)
        self.assertEqual(
            User.objects.filter(role=User.Role.ADMIN, is_active=True).count(), 1
        )
        self.assertEqual(self.client.get("/users/").status_code, 200)

        # 3. With only A active, A cannot deactivate or demote A (last active admin)
        res_last_deact = self.client.post(
            f"/users/{admin_a.pk}/toggle/",
            {"action": "deactivate"},
            follow=True,
        )
        self.assertRedirects(res_last_deact, "/users/")
        self.assertContains(
            res_last_deact, "Cannot deactivate the last active administrator."
        )
        admin_a.refresh_from_db()
        self.assertTrue(admin_a.is_active)

        res_last_demote = self.client.post(
            f"/users/{admin_a.pk}/edit/",
            {
                "email": admin_a.email,
                "first_name": admin_a.first_name,
                "last_name": admin_a.last_name,
                "role": User.Role.TECHNICIAN,
                "phone": "",
                "department": "",
            },
        )
        self.assertEqual(res_last_demote.status_code, 200)
        self.assertContains(
            res_last_demote, "Cannot change the role of the last active administrator."
        )
        admin_a.refresh_from_db()
        self.assertEqual(admin_a.role, User.Role.ADMIN)

        # 4. Forged POST (missing action -> default toggle) cannot leave zero active admins
        res_forged_toggle = self.client.post(
            f"/users/{admin_a.pk}/toggle/",
            {},
            follow=True,
        )
        self.assertRedirects(res_forged_toggle, "/users/")
        self.assertContains(
            res_forged_toggle, "Cannot deactivate the last active administrator."
        )
        admin_a.refresh_from_db()
        self.assertTrue(admin_a.is_active)

        # Form-level last-active-admin guard also blocks a distinct actor from demoting A
        form_demote_last = UserEditForm(
            {
                "email": admin_a.email,
                "first_name": admin_a.first_name,
                "last_name": admin_a.last_name,
                "role": User.Role.REQUESTER,
                "phone": "",
                "department": "",
            },
            instance=admin_a,
            actor=admin_b,
        )
        self.assertFalse(form_demote_last.is_valid())
        self.assertIn(
            "Cannot change the role of the last active administrator.",
            form_demote_last.errors["role"],
        )

        # Reactivate B, re-login as B, demote A, then confirm B is now protected as sole admin
        res_act_b = self.client.post(
            f"/users/{admin_b.pk}/toggle/",
            {"action": "activate"},
            follow=True,
        )
        self.assertRedirects(res_act_b, "/users/")
        admin_b.refresh_from_db()
        self.assertTrue(admin_b.is_active)

        self.client.force_login(admin_b)
        res_b_demote_a = self.client.post(
            f"/users/{admin_a.pk}/edit/",
            {
                "email": admin_a.email,
                "first_name": admin_a.first_name,
                "last_name": admin_a.last_name,
                "role": User.Role.REQUESTER,
                "phone": "",
                "department": "",
            },
            follow=True,
        )
        self.assertRedirects(res_b_demote_a, "/users/")
        admin_a.refresh_from_db()
        self.assertEqual(admin_a.role, User.Role.REQUESTER)
        self.assertEqual(
            User.objects.filter(role=User.Role.ADMIN, is_active=True).count(), 1
        )

        res_b_last = self.client.post(
            f"/users/{admin_b.pk}/toggle/",
            {"action": "deactivate"},
            follow=True,
        )
        self.assertRedirects(res_b_last, "/users/")
        self.assertContains(
            res_b_last, "Cannot deactivate the last active administrator."
        )
        admin_b.refresh_from_db()
        self.assertTrue(admin_b.is_active)

    def test_token_revoked_on_set_temporary_password_and_on_deactivation(self):
        self.client.force_login(self.admin)

        # Create an API token for self.tech
        token1 = Token.objects.create(user=self.tech)
        self.assertTrue(Token.objects.filter(key=token1.key).exists())

        new_secret = "ResetPassword2026!#"
        # Weak password rejected first
        weak = self.client.post(
            f"/users/{self.tech.pk}/password/",
            {"new_password": "short", "confirm_password": "short"},
        )
        self.assertEqual(weak.status_code, 200)
        self.assertTrue(Token.objects.filter(key=token1.key).exists())

        # Valid temporary password revokes token and is never shown in response
        pw_res = self.client.post(
            f"/users/{self.tech.pk}/password/",
            {"new_password": new_secret, "confirm_password": new_secret},
            follow=True,
        )
        self.assertRedirects(pw_res, "/users/")
        self.assertNotContains(pw_res, new_secret)
        self.assertFalse(Token.objects.filter(user=self.tech).exists())
        self.tech.refresh_from_db()
        self.assertTrue(self.tech.check_password(new_secret))

        # Issue a new token, then deactivate -> token must be deleted
        token2 = Token.objects.create(user=self.tech)
        self.assertTrue(Token.objects.filter(key=token2.key).exists())

        deact_res = self.client.post(
            f"/users/{self.tech.pk}/toggle/",
            {"action": "deactivate"},
            follow=True,
        )
        self.assertRedirects(deact_res, "/users/")
        self.tech.refresh_from_db()
        self.assertFalse(self.tech.is_active)
        self.assertFalse(Token.objects.filter(user=self.tech).exists())

        # Reactivate works
        act_res = self.client.post(
            f"/users/{self.tech.pk}/toggle/",
            {"action": "activate"},
            follow=True,
        )
        self.assertRedirects(act_res, "/users/")
        self.tech.refresh_from_db()
        self.assertTrue(self.tech.is_active)

    def test_users_list_search_role_and_active_filters(self):
        inactive_req = User.objects.create_user(
            email="former@campusfix.test",
            password=self.password,
            first_name="Former",
            last_name="Student",
            role=User.Role.REQUESTER,
            is_active=False,
        )
        self.client.force_login(self.admin)

        r_search_name = self.client.get("/users/?q=Marco+Santos")
        self.assertEqual(r_search_name.status_code, 200)
        self.assertEqual(
            [u.pk for u in r_search_name.context["page_obj"]], [self.tech.pk]
        )

        r_search_email = self.client.get("/users/?q=REQ1@")
        self.assertEqual(
            [u.pk for u in r_search_email.context["page_obj"]], [self.requester.pk]
        )

        r_role = self.client.get("/users/?role=technician")
        self.assertEqual([u.pk for u in r_role.context["page_obj"]], [self.tech.pk])

        r_inactive = self.client.get("/users/?active=inactive")
        self.assertEqual(
            [u.pk for u in r_inactive.context["page_obj"]], [inactive_req.pk]
        )

        r_bad = self.client.get("/users/?role=bogus&active=maybe")
        self.assertEqual(r_bad.status_code, 200)
        self.assertContains(r_bad, "Please check the filters.")

        # Verify confirm_modal IDs and form_id attributes render cleanly for active non-self users
        r_all = self.client.get("/users/")
        self.assertContains(r_all, f'id="confirm-deactivate-user-{self.tech.pk}"')
        self.assertContains(r_all, f'form="deactivate-user-{self.tech.pk}"')
