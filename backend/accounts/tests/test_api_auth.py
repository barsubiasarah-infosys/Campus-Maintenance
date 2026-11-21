from datetime import timedelta

from django.core.cache import cache
from django.utils import timezone
from rest_framework.authtoken.models import Token
from rest_framework.test import APITestCase

from accounts.models import User


class AuthAPITests(APITestCase):
    def setUp(self):
        cache.clear()
        self.password = "ValidPassword123!"
        self.requester = User.objects.create_user(
            email="requester1@campusfix.test",
            password=self.password,
            first_name="Andrea",
            last_name="Cruz",
            role=User.Role.REQUESTER,
            phone="09171000004",
            department="College of Science",
        )
        self.technician = User.objects.create_user(
            email="tech1@campusfix.test",
            password=self.password,
            first_name="Marco",
            last_name="Santos",
            role=User.Role.TECHNICIAN,
        )
        self.admin = User.objects.create_user(
            email="admin@campusfix.test",
            password=self.password,
            first_name="Elena",
            last_name="Soriano",
            role=User.Role.ADMIN,
        )
        self.inactive_user = User.objects.create_user(
            email="inactive@campusfix.test",
            password=self.password,
            first_name="Former",
            last_name="Staff",
            role=User.Role.REQUESTER,
            is_active=False,
        )

    def tearDown(self):
        cache.clear()

    def test_login_case_insensitive_works_for_all_roles(self):
        for email, expected_role in [
            ("  REQUESTER1@CampusFix.TEST ", "requester"),
            ("Tech1@campusfix.test", "technician"),
            ("ADMIN@CAMPUSFIX.TEST", "admin"),
        ]:
            res = self.client.post(
                "/api/v1/auth/login/",
                {"email": email, "password": self.password},
                format="json",
            )
            self.assertEqual(res.status_code, 200)
            self.assertIn("token", res.data)
            self.assertIn("expires_at", res.data)
            self.assertEqual(res.data["user"]["role"], expected_role)

    def test_login_token_works_on_me_and_second_login_rotates_token(self):
        res1 = self.client.post(
            "/api/v1/auth/login/",
            {"email": self.requester.email, "password": self.password},
            format="json",
        )
        self.assertEqual(res1.status_code, 200)
        token1 = res1.data["token"]

        self.client.credentials(HTTP_AUTHORIZATION=f"Token {token1}")
        me1 = self.client.get("/api/v1/auth/me/")
        self.assertEqual(me1.status_code, 200)
        self.assertEqual(me1.data["email"], self.requester.email)

        # Second login issues a new token and invalidates the previous token
        self.client.credentials()
        res2 = self.client.post(
            "/api/v1/auth/login/",
            {"email": self.requester.email, "password": self.password},
            format="json",
        )
        self.assertEqual(res2.status_code, 200)
        token2 = res2.data["token"]
        self.assertNotEqual(token1, token2)

        # Old token must now fail with 401 auth_failed
        self.client.credentials(HTTP_AUTHORIZATION=f"Token {token1}")
        old_me = self.client.get("/api/v1/auth/me/")
        self.assertEqual(old_me.status_code, 401)
        self.assertEqual(old_me.data["error"]["code"], "auth_failed")

        # New token works on GET auth/me/
        self.client.credentials(HTTP_AUTHORIZATION=f"Token {token2}")
        new_me = self.client.get("/api/v1/auth/me/")
        self.assertEqual(new_me.status_code, 200)
        self.assertEqual(new_me.data["email"], self.requester.email)

    def test_unknown_email_wrong_password_and_inactive_user_return_identical_401(self):
        r_unknown = self.client.post(
            "/api/v1/auth/login/",
            {"email": "nobody@campusfix.test", "password": self.password},
            format="json",
        )
        r_wrong = self.client.post(
            "/api/v1/auth/login/",
            {"email": self.requester.email, "password": "WrongPassword999!"},
            format="json",
        )
        r_inactive = self.client.post(
            "/api/v1/auth/login/",
            {"email": self.inactive_user.email, "password": self.password},
            format="json",
        )

        for res in (r_unknown, r_wrong, r_inactive):
            self.assertEqual(res.status_code, 401)
            self.assertEqual(res.data["error"]["code"], "auth_failed")
            self.assertEqual(
                res.data["error"]["message"], "Invalid email or password."
            )

    def test_token_expiry_returns_401_token_expired(self):
        login_res = self.client.post(
            "/api/v1/auth/login/",
            {"email": self.requester.email, "password": self.password},
            format="json",
        )
        token_key = login_res.data["token"]
        Token.objects.filter(key=token_key).update(
            created=timezone.now() - timedelta(days=7, seconds=1)
        )

        self.client.credentials(HTTP_AUTHORIZATION=f"Token {token_key}")
        res = self.client.get("/api/v1/auth/me/")
        self.assertEqual(res.status_code, 401)
        self.assertEqual(res.data["error"]["code"], "token_expired")
        self.assertFalse(Token.objects.filter(key=token_key).exists())

    def test_token_invalidated_on_password_change_and_deactivation(self):
        login_res = self.client.post(
            "/api/v1/auth/login/",
            {"email": self.requester.email, "password": self.password},
            format="json",
        )
        old_token = login_res.data["token"]
        self.client.credentials(HTTP_AUTHORIZATION=f"Token {old_token}")

        change_res = self.client.post(
            "/api/v1/auth/change-password/",
            {
                "old_password": self.password,
                "new_password": "UpdatedPassword456!",
            },
            format="json",
        )
        self.assertEqual(change_res.status_code, 200)
        new_token = change_res.data["token"]
        self.assertNotEqual(old_token, new_token)

        # Old token rejected
        self.client.credentials(HTTP_AUTHORIZATION=f"Token {old_token}")
        self.assertEqual(self.client.get("/api/v1/auth/me/").status_code, 401)

        # New token accepted until account is deactivated
        self.client.credentials(HTTP_AUTHORIZATION=f"Token {new_token}")
        self.assertEqual(self.client.get("/api/v1/auth/me/").status_code, 200)

        self.requester.refresh_from_db()
        self.requester.is_active = False
        self.requester.save()

        self.assertFalse(Token.objects.filter(user=self.requester).exists())
        deact_res = self.client.get("/api/v1/auth/me/")
        self.assertEqual(deact_res.status_code, 401)
        self.assertEqual(deact_res.data["error"]["code"], "auth_failed")

    def test_patch_me_updates_allowed_fields_and_ignores_email_and_role(self):
        login_res = self.client.post(
            "/api/v1/auth/login/",
            {"email": self.requester.email, "password": self.password},
            format="json",
        )
        self.client.credentials(
            HTTP_AUTHORIZATION=f"Token {login_res.data['token']}"
        )

        res = self.client.patch(
            "/api/v1/auth/me/",
            {
                "first_name": "Updated",
                "phone": "09189998888",
                "email": "attacker@campusfix.test",
                "role": "admin",
            },
            format="json",
        )
        self.assertEqual(res.status_code, 200)
        self.requester.refresh_from_db()
        self.assertEqual(self.requester.first_name, "Updated")
        self.assertEqual(self.requester.phone, "09189998888")
        self.assertEqual(self.requester.email, "requester1@campusfix.test")
        self.assertEqual(self.requester.role, User.Role.REQUESTER)

    def test_login_throttling_enforces_10_per_minute_per_ip(self):
        for _ in range(10):
            r = self.client.post(
                "/api/v1/auth/login/",
                {"email": "nobody@campusfix.test", "password": "bad"},
                format="json",
            )
            self.assertEqual(r.status_code, 401)

        throttled = self.client.post(
            "/api/v1/auth/login/",
            {"email": "nobody@campusfix.test", "password": "bad"},
            format="json",
        )
        self.assertEqual(throttled.status_code, 429)
        self.assertEqual(throttled.data["error"]["code"], "throttled")
        self.assertNotIn("detail", throttled.data)

    def _assert_error_envelope(
        self, response, expected_status, expected_code, *, expect_www_auth=False
    ):
        self.assertEqual(response.status_code, expected_status)
        self.assertNotIn("detail", response.data)
        self.assertEqual(set(response.data.keys()), {"error"})
        self.assertEqual(
            set(response.data["error"].keys()), {"code", "message", "details"}
        )
        self.assertEqual(response.data["error"]["code"], expected_code)
        self.assertTrue(bool(response.data["error"]["message"]))
        self.assertIsInstance(response.data["error"]["details"], dict)
        if expect_www_auth:
            self.assertEqual(response.headers.get("WWW-Authenticate"), "Token")

    def test_error_envelope_no_authorization_header(self):
        self.client.credentials()
        get_res = self.client.get("/api/v1/requests/")
        self._assert_error_envelope(
            get_res, 401, "auth_failed", expect_www_auth=True
        )
        post_res = self.client.post("/api/v1/requests/", {}, format="json")
        self._assert_error_envelope(
            post_res, 401, "auth_failed", expect_www_auth=True
        )

    def test_error_envelope_malformed_authorization_header(self):
        self.client.credentials(HTTP_AUTHORIZATION="Token")
        res1 = self.client.get("/api/v1/requests/")
        self._assert_error_envelope(
            res1, 401, "auth_failed", expect_www_auth=True
        )

        self.client.credentials(HTTP_AUTHORIZATION="Token part1 part2")
        res2 = self.client.get("/api/v1/requests/")
        self._assert_error_envelope(
            res2, 401, "auth_failed", expect_www_auth=True
        )

    def test_error_envelope_invalid_token(self):
        self.client.credentials(HTTP_AUTHORIZATION="Token invalidtokenkey12345")
        res = self.client.get("/api/v1/requests/")
        self._assert_error_envelope(
            res, 401, "auth_failed", expect_www_auth=True
        )

    def test_error_envelope_expired_token(self):
        token = Token.objects.create(user=self.requester)
        Token.objects.filter(pk=token.pk).update(
            created=timezone.now() - timedelta(days=8)
        )
        self.client.credentials(HTTP_AUTHORIZATION=f"Token {token.key}")
        res = self.client.get("/api/v1/requests/")
        self._assert_error_envelope(
            res, 401, "token_expired", expect_www_auth=True
        )
