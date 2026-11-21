from datetime import datetime
from zoneinfo import ZoneInfo

from django.test import TestCase
from rest_framework.exceptions import ValidationError

from accounts.models import User
from facilities.models import Building, Category
from maintenance.services import create_request
from reports.queries import get_requests_over_time


class RequestsOverTimeQueryTests(TestCase):
    def setUp(self):
        self.manila_tz = ZoneInfo("Asia/Manila")
        self.requester = User.objects.create_user(
            email="req@campusfix.test",
            password="ValidPassword123!",
            first_name="Andrea",
            last_name="Cruz",
            role=User.Role.REQUESTER,
        )
        self.building = Building.objects.create(
            name="Science Hall", code="SCI", is_active=True
        )
        self.category, _ = Category.objects.get_or_create(
            name="Electrical", defaults={"is_active": True}
        )

    def _make_request(self, at, title="Fixture request"):
        return create_request(
            requester=self.requester,
            category=self.category,
            building=self.building,
            title=title,
            description="Test description.",
            at=at,
        )

    def test_zero_fills_missing_days_and_counts_multiple_requests_same_day(self):
        self._make_request(datetime(2026, 11, 2, 8, 15, tzinfo=self.manila_tz))
        self._make_request(datetime(2026, 11, 2, 13, 30, tzinfo=self.manila_tz))
        self._make_request(datetime(2026, 11, 2, 22, 45, tzinfo=self.manila_tz))
        self._make_request(datetime(2026, 11, 4, 10, 0, tzinfo=self.manila_tz))
        # Outside the queried window
        self._make_request(datetime(2026, 11, 6, 9, 0, tzinfo=self.manila_tz))

        result = get_requests_over_time("2026-11-01", "2026-11-05")
        self.assertEqual(
            result,
            [
                {"date": "2026-11-01", "count": 0},
                {"date": "2026-11-02", "count": 3},
                {"date": "2026-11-03", "count": 0},
                {"date": "2026-11-04", "count": 1},
                {"date": "2026-11-05", "count": 0},
            ],
        )

    def test_manila_midnight_boundary_splits_days_correctly(self):
        # 2026-11-10 23:59:00+08:00 == 2026-11-10 15:59:00 UTC
        before_midnight = datetime(2026, 11, 10, 23, 59, 0, tzinfo=self.manila_tz)
        # 2026-11-11 00:00:00+08:00 == 2026-11-10 16:00:00 UTC (same UTC date, next Manila day)
        at_midnight = datetime(2026, 11, 11, 0, 0, 0, tzinfo=self.manila_tz)

        self._make_request(before_midnight, title="Just before Manila midnight")
        self._make_request(at_midnight, title="At Manila midnight")

        two_day = get_requests_over_time(date_from="2026-11-10", date_to="2026-11-11")
        self.assertEqual(
            two_day,
            [
                {"date": "2026-11-10", "count": 1},
                {"date": "2026-11-11", "count": 1},
            ],
        )

        first_day_only = get_requests_over_time("2026-11-10", "2026-11-10")
        self.assertEqual(first_day_only, [{"date": "2026-11-10", "count": 1}])

        second_day_only = get_requests_over_time("2026-11-11", "2026-11-11")
        self.assertEqual(second_day_only, [{"date": "2026-11-11", "count": 1}])

    def test_invalid_or_inverted_dates_raise_validation_error(self):
        with self.assertRaises(ValidationError):
            get_requests_over_time("abc", "2026-11-10")

        with self.assertRaises(ValidationError):
            get_requests_over_time("2026-02-30", "2026-03-01")

        with self.assertRaises(ValidationError):
            get_requests_over_time("2026-11-15", "2026-11-10")
