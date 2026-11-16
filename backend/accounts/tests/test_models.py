from django.db import IntegrityError
from django.test import TestCase

from accounts.models import User


class UserModelTests(TestCase):
    def test_manager_normalizes_and_lowercases_email(self):
        user = User.objects.create_user(
            email="  Student.User@CampusFix.TEST  ",
            password="ValidPassword123!",
            first_name="Student",
            last_name="User",
        )
        self.assertEqual(user.email, "student.user@campusfix.test")
        self.assertEqual(user.role, User.Role.REQUESTER)
        self.assertFalse(user.is_staff)
        self.assertFalse(user.is_superuser)

    def test_duplicate_email_rejected_case_insensitively(self):
        User.objects.create_user(
            email="person@campusfix.test",
            password="ValidPassword123!",
            first_name="First",
            last_name="Person",
        )
        with self.assertRaises(IntegrityError):
            User.objects.create_user(
                email="PERSON@CAMPUSFIX.TEST",
                password="ValidPassword123!",
                first_name="Second",
                last_name="Person",
            )

    def test_role_admin_syncs_staff_and_superuser_both_ways(self):
        user = User.objects.create_user(
            email="staffcheck@campusfix.test",
            password="ValidPassword123!",
            first_name="Admin",
            last_name="Candidate",
            role=User.Role.ADMIN,
        )
        self.assertTrue(user.is_staff)
        self.assertTrue(user.is_superuser)

        user.role = User.Role.TECHNICIAN
        user.save()
        user.refresh_from_db()
        self.assertFalse(user.is_staff)
        self.assertFalse(user.is_superuser)
