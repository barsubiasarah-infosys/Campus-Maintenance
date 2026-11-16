from django.conf import settings
from django.core.management.base import BaseCommand, CommandError
from django.db import transaction

from accounts.models import User
from facilities.models import Building, Category, Room

DEMO_CATEGORIES = [
    "Electrical",
    "Plumbing",
    "Furniture",
    "Classroom",
    "Building/Structure",
    "IT Equipment",
    "Other",
]

DEMO_BUILDINGS = [
    {
        "name": "Administration",
        "code": "ADM",
        "rooms": [
            {"name": "Room 101 - Registrar", "floor": "1F"},
            {"name": "Room 102 - Cashier", "floor": "1F"},
            {"name": "Room 201 - Conference Room", "floor": "2F"},
            {"name": "Room 202 - Facilities Office", "floor": "2F"},
        ],
    },
    {
        "name": "Science",
        "code": "SCI",
        "rooms": [
            {"name": "Room 101 - Lecture Hall A", "floor": "1F"},
            {"name": "Room 102 - Chemistry Lab", "floor": "1F"},
            {"name": "Room 201 - Physics Lab", "floor": "2F"},
            {"name": "Room 301 - Biology Lab", "floor": "3F"},
        ],
    },
    {
        "name": "Engineering",
        "code": "ENG",
        "rooms": [
            {"name": "Room 101 - Drafting Studio", "floor": "1F"},
            {"name": "Room 102 - Electronics Lab", "floor": "1F"},
            {"name": "Room 201 - Computer Lab 1", "floor": "2F"},
            {"name": "Room 202 - Computer Lab 2", "floor": "2F"},
        ],
    },
    {
        "name": "Library",
        "code": "LIB",
        "rooms": [
            {"name": "Ground Floor Reading Area", "floor": "GF"},
            {"name": "Periodicals Section", "floor": "1F"},
            {"name": "Discussion Room A", "floor": "2F"},
            {"name": "Multimedia Center", "floor": "3F"},
        ],
    },
]

DEMO_USERS = [
    {
        "email": "admin@campusfix.test",
        "first_name": "Elena",
        "last_name": "Soriano",
        "role": User.Role.ADMIN,
        "phone": "09171000001",
        "department": "Facilities Management Office",
    },
    {
        "email": "tech1@campusfix.test",
        "first_name": "Marco",
        "last_name": "Santos",
        "role": User.Role.TECHNICIAN,
        "phone": "09171000002",
        "department": "Electrical and Plumbing Unit",
    },
    {
        "email": "tech2@campusfix.test",
        "first_name": "Liza",
        "last_name": "Reyes",
        "role": User.Role.TECHNICIAN,
        "phone": "09171000003",
        "department": "Carpentry and IT Support Unit",
    },
    {
        "email": "requester1@campusfix.test",
        "first_name": "Andrea",
        "last_name": "Cruz",
        "role": User.Role.REQUESTER,
        "phone": "09171000004",
        "department": "College of Science",
    },
    {
        "email": "requester2@campusfix.test",
        "first_name": "Miguel",
        "last_name": "Garcia",
        "role": User.Role.REQUESTER,
        "phone": "09171000005",
        "department": "College of Engineering",
    },
    {
        "email": "requester3@campusfix.test",
        "first_name": "Patricia",
        "last_name": "Lim",
        "role": User.Role.REQUESTER,
        "phone": "09171000006",
        "department": "University Library",
    },
]


class Command(BaseCommand):
    help = "Seed demo users and master facility data for local development."

    def add_arguments(self, parser):
        parser.add_argument(
            "--reset",
            action="store_true",
            help="Reset seeded demo requests before seeding.",
        )
        parser.add_argument(
            "--force",
            action="store_true",
            help="Allow running even when DEBUG is False.",
        )

    def handle(self, *args, **options):
        if not settings.DEBUG and not options["force"]:
            raise CommandError(
                "seed_demo is disabled when DEBUG is False. Pass --force to override."
            )

        demo_password = getattr(settings, "DEMO_PASSWORD", "") or ""
        if not demo_password:
            raise CommandError(
                "DEMO_PASSWORD is not set. Set DEMO_PASSWORD in backend/.env before running seed_demo."
            )

        with transaction.atomic():
            if options["reset"]:
                self._reset_demo_requests()

            categories = self._seed_categories()
            buildings, rooms = self._seed_buildings_and_rooms()
            users = self._seed_users(demo_password)
            requests_count = self._seed_requests(users, categories, buildings, rooms)

        self.stdout.write(
            self.style.SUCCESS(
                f"Seed complete: {len(users)} users, {len(categories)} categories, "
                f"{len(buildings)} buildings, {len(rooms)} rooms, {requests_count} requests."
            )
        )

    def _reset_demo_requests(self):
        # Extended in Phase 1B once demo requests are seeded.
        return

    def _seed_categories(self):
        categories = {}
        for name in DEMO_CATEGORIES:
            category, _ = Category.objects.update_or_create(
                name=name,
                defaults={"is_active": True},
            )
            categories[name] = category
        return categories

    def _seed_buildings_and_rooms(self):
        buildings = {}
        rooms = []
        for b_spec in DEMO_BUILDINGS:
            building, _ = Building.objects.update_or_create(
                code=b_spec["code"],
                defaults={
                    "name": b_spec["name"],
                    "is_active": True,
                },
            )
            buildings[building.code] = building
            for r_spec in b_spec["rooms"]:
                room, _ = Room.objects.update_or_create(
                    building=building,
                    name=r_spec["name"],
                    defaults={
                        "floor": r_spec["floor"],
                        "is_active": True,
                    },
                )
                rooms.append(room)
        return buildings, rooms

    def _seed_users(self, password):
        users = {}
        for u_spec in DEMO_USERS:
            email = User.objects.normalize_email(u_spec["email"])
            user, _ = User.objects.get_or_create(
                email=email,
                defaults={
                    "first_name": u_spec["first_name"],
                    "last_name": u_spec["last_name"],
                    "role": u_spec["role"],
                    "phone": u_spec["phone"],
                    "department": u_spec["department"],
                    "is_active": True,
                },
            )
            user.first_name = u_spec["first_name"]
            user.last_name = u_spec["last_name"]
            user.role = u_spec["role"]
            user.phone = u_spec["phone"]
            user.department = u_spec["department"]
            user.is_active = True
            user.set_password(password)
            user.save()
            users[email] = user
        return users

    def _seed_requests(self, users, categories, buildings, rooms):
        # Extended in Phase 1B via maintenance.services.transition_request.
        return 0
