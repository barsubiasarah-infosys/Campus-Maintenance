from django.core.cache import cache
from django.test import TestCase

from accounts.models import User
from dashboard.auth import (
    GENERIC_LOGIN_ERROR,
    LOCKOUT_ERROR,
    NON_ADMIN_ERROR,
    get_lockout_keys,
)


class WebAuthTests(TestCase):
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
        self.requester = User.objects.create_user(
            email="requester1@campusfix.test",
            password=self.password,
            first_name="Andrea",
            last_name="Cruz",
            role=User.Role.REQUESTER,
        )
        self.technician = User.objects.create_user(
            email="tech1@campusfix.test",
            password=self.password,
            first_name="Marco",
            last_name="Santos",
            role=User.Role.TECHNICIAN,
        )
        self.inactive_admin = User.objects.create_user(
            email="inactive.admin@campusfix.test",
            password=self.password,
            first_name="Inactive",
            last_name="Admin",
            role=User.Role.ADMIN,
            is_active=False,
        )
        self.inactive_requester = User.objects.create_user(
            email="inactive.req@campusfix.test",
            password=self.password,
            first_name="Inactive",
            last_name="Requester",
            role=User.Role.REQUESTER,
            is_active=False,
        )

    def tearDown(self):
        cache.clear()

    def test_login_page_renders_expected_fields_and_attributes(self):
        res = self.client.get("/login/")
        self.assertEqual(res.status_code, 200)
        self.assertContains(res, "Email")
        self.assertContains(res, "Password")
        self.assertContains(res, 'autocomplete="email"')
        self.assertContains(res, 'autocomplete="current-password"')
        self.assertContains(res, "Sign in")

    def test_admin_login_case_insensitive_with_spaces_creates_session_and_redirects_home(self):
        res = self.client.post(
            "/login/",
            {
                "email": "  ADMIN@CampusFix.TEST  ",
                "password": self.password,
            },
        )
        self.assertRedirects(res, "/")
        self.assertEqual(self.client.session.get("_auth_user_id"), str(self.admin.pk))
        self.assertEqual(self.client.session.get_expiry_age(), 28800)
        self.assertFalse(self.client.session.get_expire_at_browser_close())

    def test_admin_login_redirects_to_safe_next_url(self):
        res = self.client.post(
            "/login/",
            {
                "email": self.admin.email,
                "password": self.password,
                "next": "/requests/",
            },
        )
        self.assertRedirects(res, "/requests/")
        self.assertEqual(self.client.session.get("_auth_user_id"), str(self.admin.pk))

    def test_wrong_password_unknown_email_and_inactive_user_show_identical_error_and_no_session(self):
        cases = [
            (self.admin.email, "WrongPassword999!"),
            ("nobody@campusfix.test", self.password),
            (self.inactive_admin.email, self.password),
            (self.inactive_requester.email, self.password),
        ]
        errors = []
        for email, password in cases:
            res = self.client.post(
                "/login/",
                {"email": email, "password": password},
            )
            self.assertEqual(res.status_code, 200)
            self.assertContains(res, GENERIC_LOGIN_ERROR)
            self.assertContains(res, f'value="{email}"')
            self.assertNotIn("_auth_user_id", self.client.session)
            errors.append(res.context["login_error"])

        self.assertEqual(set(errors), {GENERIC_LOGIN_ERROR})

    def test_non_admin_roles_with_valid_password_get_403_notice_and_no_session(self):
        for user in (self.requester, self.technician):
            res = self.client.post(
                "/login/",
                {"email": user.email, "password": self.password},
            )
            self.assertEqual(res.status_code, 403)
            self.assertContains(res, NON_ADMIN_ERROR, status_code=403)
            self.assertContains(res, f'value="{user.email}"', status_code=403)
            self.assertNotIn("_auth_user_id", self.client.session)

        home_res = self.client.get("/")
        self.assertRedirects(home_res, "/login/?next=/")

    def test_five_failures_lock_sixth_attempt_even_with_valid_password(self):
        for attempt_email in (
            "admin@campusfix.test",
            " ADMIN@CAMPUSFIX.TEST ",
            "Admin@CampusFix.test",
            "admin@campusfix.test",
            "admin@campusfix.test",
        ):
            res = self.client.post(
                "/login/",
                {"email": attempt_email, "password": "WrongPassword!"},
            )
            self.assertEqual(res.status_code, 200)
            self.assertContains(res, GENERIC_LOGIN_ERROR)
            self.assertNotIn("_auth_user_id", self.client.session)

        fail_key, lock_key = get_lockout_keys("127.0.0.1", "admin@campusfix.test")
        self.assertIsNone(cache.get(fail_key))
        self.assertIsNotNone(cache.get(lock_key))

        locked_res = self.client.post(
            "/login/",
            {"email": self.admin.email, "password": self.password},
        )
        self.assertEqual(locked_res.status_code, 429)
        self.assertContains(locked_res, LOCKOUT_ERROR, status_code=429)
        self.assertContains(locked_res, f'value="{self.admin.email}"', status_code=429)
        self.assertNotIn("_auth_user_id", self.client.session)

    def test_unknown_email_also_locks_after_five_failures(self):
        unknown_email = "doesnotexist@campusfix.test"
        for _ in range(5):
            res = self.client.post(
                "/login/",
                {"email": unknown_email, "password": "WrongPassword!"},
            )
            self.assertEqual(res.status_code, 200)
            self.assertContains(res, GENERIC_LOGIN_ERROR)

        locked_res = self.client.post(
            "/login/",
            {"email": unknown_email, "password": "WrongPassword!"},
        )
        self.assertEqual(locked_res.status_code, 429)
        self.assertContains(locked_res, LOCKOUT_ERROR, status_code=429)

    def test_different_email_and_different_ip_are_not_locked(self):
        ip_a = "203.0.113.10"
        ip_b = "203.0.113.20"

        for _ in range(5):
            self.client.post(
                "/login/",
                {"email": self.admin.email, "password": "WrongPassword!"},
                REMOTE_ADDR=ip_a,
            )

        locked_same_pair = self.client.post(
            "/login/",
            {"email": self.admin.email, "password": self.password},
            REMOTE_ADDR=ip_a,
        )
        self.assertEqual(locked_same_pair.status_code, 429)

        # Different email from same IP is not locked
        diff_email_res = self.client.post(
            "/login/",
            {"email": self.technician.email, "password": self.password},
            REMOTE_ADDR=ip_a,
        )
        self.assertEqual(diff_email_res.status_code, 403)
        self.assertContains(diff_email_res, NON_ADMIN_ERROR, status_code=403)

        # Same email from different IP is not locked
        diff_ip_res = self.client.post(
            "/login/",
            {"email": self.admin.email, "password": self.password},
            REMOTE_ADDR=ip_b,
        )
        self.assertRedirects(diff_ip_res, "/")
        self.assertEqual(self.client.session.get("_auth_user_id"), str(self.admin.pk))

    def test_clearing_lock_key_unlocks_pair_and_success_clears_failure_counter(self):
        ip = "198.51.100.5"
        for _ in range(5):
            self.client.post(
                "/login/",
                {"email": self.admin.email, "password": "WrongPassword!"},
                REMOTE_ADDR=ip,
            )

        self.assertEqual(
            self.client.post(
                "/login/",
                {"email": self.admin.email, "password": self.password},
                REMOTE_ADDR=ip,
            ).status_code,
            429,
        )

        # Clearing lock key unlocks the pair immediately
        fail_key, lock_key = get_lockout_keys(ip, self.admin.email)
        cache.delete(lock_key)

        unlocked_res = self.client.post(
            "/login/",
            {"email": self.admin.email, "password": self.password},
            REMOTE_ADDR=ip,
        )
        self.assertRedirects(unlocked_res, "/")

        # Logout and verify a successful login clears prior failure counts
        self.client.post("/logout/")
        for _ in range(4):
            res = self.client.post(
                "/login/",
                {"email": self.admin.email, "password": "WrongPassword!"},
                REMOTE_ADDR=ip,
            )
            self.assertEqual(res.status_code, 200)

        self.assertEqual(cache.get(fail_key), 4)

        ok_res = self.client.post(
            "/login/",
            {"email": self.admin.email, "password": self.password},
            REMOTE_ADDR=ip,
        )
        self.assertRedirects(ok_res, "/")
        self.assertIsNone(cache.get(fail_key))
        self.assertIsNone(cache.get(lock_key))

        # 4 more failures after clearing must not trigger a lockout
        self.client.post("/logout/")
        for _ in range(4):
            res = self.client.post(
                "/login/",
                {"email": self.admin.email, "password": "WrongPassword!"},
                REMOTE_ADDR=ip,
            )
            self.assertEqual(res.status_code, 200)
            self.assertContains(res, GENERIC_LOGIN_ERROR)

    def test_unsafe_next_urls_are_ignored(self):
        unsafe_urls = [
            "https://evil.example/x",
            "//evil.example/x",
            "///evil.example/x",
            "/\\evil.example/x",
            "http://testserver/requests/",
        ]
        for bad_next in unsafe_urls:
            res = self.client.post(
                "/login/",
                {
                    "email": self.admin.email,
                    "password": self.password,
                    "next": bad_next,
                },
            )
            self.assertRedirects(res, "/")
            self.client.post("/logout/")

    def test_logout_get_returns_405_and_post_clears_session(self):
        self.client.post(
            "/login/",
            {"email": self.admin.email, "password": self.password},
        )
        self.assertEqual(self.client.session.get("_auth_user_id"), str(self.admin.pk))

        get_res = self.client.get("/logout/")
        self.assertEqual(get_res.status_code, 405)
        self.assertEqual(self.client.session.get("_auth_user_id"), str(self.admin.pk))

        post_res = self.client.post("/logout/")
        self.assertRedirects(post_res, "/login/")
        self.assertNotIn("_auth_user_id", self.client.session)
        self.assertRedirects(self.client.get("/"), "/login/?next=/")
