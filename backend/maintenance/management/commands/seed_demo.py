from datetime import timedelta
from io import BytesIO
import random

from django.conf import settings
from django.core.files.base import ContentFile
from django.core.management.base import BaseCommand, CommandError
from django.db import models, transaction
from django.utils import timezone
from PIL import Image, ImageDraw

from accounts.models import User
from facilities.models import Building, Category, Room
from maintenance.models import (
    ReferenceCounter,
    RequestAttachment,
    RequestComment,
    ServiceRequest,
    StatusHistory,
    WorkLog,
)
from maintenance.services import (
    acknowledge_request,
    cancel_request,
    create_comment,
    create_request,
    reject_request,
    set_priority,
    transition_request,
)
from notifications.models import Notification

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

DEMO_REQUEST_SPECS = [
    ("Flickering fluorescent tubes over front podium", "Electrical", "SCI", 0, "medium", "closed", True),
    ("Leaking under-sink trap in prep area", "Plumbing", "SCI", 1, "high", "closed", True),
    ("Broken armrest on student drafting stool", "Furniture", "ENG", 0, "low", "closed", False),
    ("Projector HDMI wall plate has loose connector", "IT Equipment", "ADM", 2, "medium", "closed", True),
    ("Sliding whiteboard track jammed on left side", "Classroom", "ENG", 1, "low", "closed", False),
    ("Cracked floor tile near main service counter", "Building/Structure", "ADM", 0, "medium", "completed", False),
    ("Network switch uplink port dropping packets", "IT Equipment", "ENG", 2, "urgent", "completed", False),
    ("Low water pressure at laboratory eyewash station", "Plumbing", "SCI", 3, "urgent", "completed", False),
    ("Study carrel power strip tripping breaker", "Electrical", "LIB", 0, "high", "completed", False),
    ("Loose door closer on second-floor hallway door", "Building/Structure", "ADM", 3, "medium", "in_progress", False),
    ("Ceiling fan making grinding noise during class", "Electrical", "SCI", 2, "high", "in_progress", False),
    ("Workstation monitor power brick overheating", "IT Equipment", "ENG", 3, "medium", "in_progress", False),
    ("Wobbly reading table leg needs reinforcement", "Furniture", "LIB", 1, "low", "in_progress", False),
    ("Wall outlet cover plate cracked near window row", "Electrical", "ADM", 1, "medium", "assigned", False),
    ("Air conditioning condensate drain dripping indoors", "Plumbing", "LIB", 3, "high", "assigned", False),
    ("Instructor podium cabinet lock stuck shut", "Furniture", "SCI", 0, "medium", "assigned", False),
    ("Ceiling acoustic panel stained and sagging", "Building/Structure", "ENG", 0, "high", "assigned", False),
    ("Wall-mounted speaker static during playback", "IT Equipment", "LIB", 3, "low", "under_review", False),
    ("Classroom window latch fails to lock securely", "Classroom", "SCI", 2, "medium", "under_review", False),
    ("Loose handrail bracket on stairwell landing", "Building/Structure", "ENG", 1, "high", "under_review", False),
    ("Signage directory frame glass has hairline crack", "Other", "ADM", 0, "low", "rejected", False),
    ("Emergency exit sign lamp stays dim on battery check", "Electrical", "LIB", 2, "urgent", "submitted", False),
    ("Floor drain cover missing in chemistry wash bay", "Plumbing", "SCI", 1, "high", "submitted", False),
    ("Three lecture chairs have detached writing tablets", "Classroom", "ENG", 2, "medium", "submitted", False),
    ("Bulletin board cork surface peeling near entrance", "Other", "LIB", 0, "low", "cancelled", False),
]

KIND_BG_COLORS = {
    RequestAttachment.Kind.EVIDENCE: (51, 65, 85),
    RequestAttachment.Kind.BEFORE: (146, 64, 14),
    RequestAttachment.Kind.AFTER: (22, 101, 52),
}


def _make_placeholder_photo(reference_no, kind, caption):
    bg = KIND_BG_COLORS.get(kind, (71, 85, 105))
    image = Image.new("RGB", (640, 400), color=bg)
    draw = ImageDraw.Draw(image)
    draw.rectangle([(16, 16), (624, 384)], outline=(255, 255, 255), width=2)
    draw.text((36, 44), f"CampusFix {reference_no}", fill=(255, 255, 255))
    draw.text((36, 84), f"Attachment kind: {kind.upper()}", fill=(226, 232, 240))
    draw.text((36, 132), caption[:64], fill=(241, 245, 249))
    buf = BytesIO()
    image.save(buf, format="JPEG", quality=82)
    return ContentFile(buf.getvalue(), name=f"{reference_no.lower()}_{kind}.jpg")


def _attach_photo(request_obj, *, kind, uploaded_by, caption, at):
    content = _make_placeholder_photo(request_obj.reference_no, kind, caption)
    attachment = RequestAttachment.objects.create(
        request=request_obj,
        file=content,
        kind=kind,
        uploaded_by=uploaded_by,
    )
    RequestAttachment.objects.filter(pk=attachment.pk).update(created_at=at)
    attachment.created_at = at
    return attachment


def _add_work_log(request_obj, *, technician, notes, at):
    log = WorkLog.objects.create(
        request=request_obj,
        technician=technician,
        notes=notes,
    )
    WorkLog.objects.filter(pk=log.pk).update(created_at=at)
    log.created_at = at
    return log


class Command(BaseCommand):
    help = "Seed demo users, master facility data, and sample maintenance requests."

    def add_arguments(self, parser):
        parser.add_argument(
            "--reset",
            action="store_true",
            help="Reset seeded demo requests and related records before seeding.",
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
            buildings, rooms_by_building = self._seed_buildings_and_rooms()
            users = self._seed_users(demo_password)
            requests_count = self._seed_requests(
                users, categories, buildings, rooms_by_building
            )

        total_rooms = sum(len(r) for r in rooms_by_building.values())
        self.stdout.write(
            self.style.SUCCESS(
                f"Seed complete: {len(users)} users, {len(categories)} categories, "
                f"{len(buildings)} buildings, {total_rooms} rooms, {requests_count} requests."
            )
        )

    def _reset_demo_requests(self):
        for attachment in RequestAttachment.objects.all():
            if attachment.file:
                attachment.file.delete(save=False)
        Notification.objects.all().delete()
        RequestComment.objects.all().delete()
        WorkLog.objects.all().delete()
        RequestAttachment.objects.all().delete()
        models.QuerySet.delete(StatusHistory.objects.all())
        ServiceRequest.objects.all().delete()
        ReferenceCounter.objects.all().delete()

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
        rooms_by_building = {}
        for b_spec in DEMO_BUILDINGS:
            building, _ = Building.objects.update_or_create(
                code=b_spec["code"],
                defaults={
                    "name": b_spec["name"],
                    "is_active": True,
                },
            )
            buildings[building.code] = building
            rooms_by_building[building.code] = []
            for r_spec in b_spec["rooms"]:
                room, _ = Room.objects.update_or_create(
                    building=building,
                    name=r_spec["name"],
                    defaults={
                        "floor": r_spec["floor"],
                        "is_active": True,
                    },
                )
                rooms_by_building[building.code].append(room)
        return buildings, rooms_by_building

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

    def _seed_requests(self, users, categories, buildings, rooms_by_building):
        if ServiceRequest.objects.exists():
            self._backfill_phase34_demo_data(users)
            return ServiceRequest.objects.count()

        rng = random.Random(20261116)
        admin = users["admin@campusfix.test"]
        techs = [users["tech1@campusfix.test"], users["tech2@campusfix.test"]]
        requesters = [
            users["requester1@campusfix.test"],
            users["requester2@campusfix.test"],
            users["requester3@campusfix.test"],
        ]

        now = timezone.now()
        total = len(DEMO_REQUEST_SPECS)

        status_rank = {
            ServiceRequest.Status.SUBMITTED: 0,
            ServiceRequest.Status.CANCELLED: 0,
            ServiceRequest.Status.REJECTED: 1,
            ServiceRequest.Status.UNDER_REVIEW: 1,
            ServiceRequest.Status.ASSIGNED: 2,
            ServiceRequest.Status.IN_PROGRESS: 3,
            ServiceRequest.Status.COMPLETED: 4,
            ServiceRequest.Status.CLOSED: 5,
        }

        created_count = 0
        for idx, spec in enumerate(DEMO_REQUEST_SPECS):
            title, cat_name, b_code, room_idx, priority, target_status, ack_by_requester = spec
            days_ago = 58 - int((idx / max(total - 1, 1)) * 56)
            hours_offset = rng.randint(1, 8)
            created_at = now - timedelta(days=days_ago, hours=hours_offset)

            requester = requesters[idx % len(requesters)]
            tech = techs[idx % len(techs)]
            building = buildings[b_code]
            room = rooms_by_building[b_code][room_idx]
            category = categories[cat_name]

            req = create_request(
                requester=requester,
                category=category,
                building=building,
                room=room,
                title=title,
                description=(
                    f"Reported issue in {building.name} ({room.name}): {title.lower()}. "
                    "Please inspect and repair at the earliest convenient schedule."
                ),
                priority=priority,
                at=created_at,
            )

            if idx % 2 == 0:
                _attach_photo(
                    req,
                    kind=RequestAttachment.Kind.EVIDENCE,
                    uploaded_by=requester,
                    caption=f"Initial evidence for {title}",
                    at=created_at + timedelta(minutes=5),
                )

            target_level = status_rank[target_status]
            step_time = created_at

            if target_status == ServiceRequest.Status.CANCELLED:
                step_time = step_time + timedelta(hours=rng.randint(1, 3))
                req = cancel_request(
                    requester,
                    req,
                    "Issue was resolved by department staff before inspection.",
                    at=step_time,
                )
                created_count += 1
                continue

            if target_level >= 1:
                step_time = step_time + timedelta(hours=rng.randint(2, 6))
                req = transition_request(
                    req,
                    ServiceRequest.Status.UNDER_REVIEW,
                    admin,
                    note="Verified location and scope with department.",
                    at=step_time,
                )

            if target_status == ServiceRequest.Status.REJECTED:
                step_time = step_time + timedelta(hours=rng.randint(1, 3))
                req = reject_request(
                    admin,
                    req,
                    "Duplicate submission already covered under an active building ticket.",
                    at=step_time,
                )
                created_count += 1
                continue

            if idx in (2, 10) and target_level >= 1:
                step_time = step_time + timedelta(minutes=30)
                req = set_priority(
                    req,
                    ServiceRequest.Priority.HIGH,
                    admin,
                    note="Elevated priority due to scheduled laboratory usage.",
                    at=step_time,
                )

            if target_level >= 2:
                step_time = step_time + timedelta(hours=rng.randint(2, 6))
                req = transition_request(
                    req,
                    ServiceRequest.Status.ASSIGNED,
                    admin,
                    technician=tech,
                    note=f"Dispatched to {tech.get_full_name()}.",
                    at=step_time,
                )

            if target_level >= 3:
                step_time = step_time + timedelta(hours=rng.randint(3, 10))
                req = transition_request(
                    req,
                    ServiceRequest.Status.IN_PROGRESS,
                    tech,
                    note="Arrived on site and started inspection.",
                    at=step_time,
                )
                if idx % 3 == 0:
                    create_comment(
                        tech,
                        req,
                        "On site now — inspecting the reported component and confirming spare parts.",
                        at=step_time + timedelta(minutes=15),
                    )
                    create_comment(
                        requester,
                        req,
                        "Thank you for the quick response. The room is unlocked until 5 PM.",
                        at=step_time + timedelta(minutes=20),
                    )
                _attach_photo(
                    req,
                    kind=RequestAttachment.Kind.BEFORE,
                    uploaded_by=tech,
                    caption=f"Condition before repair: {title}",
                    at=step_time + timedelta(minutes=10),
                )
                _add_work_log(
                    req,
                    technician=tech,
                    notes="Isolated affected fixture and prepared replacement parts.",
                    at=step_time + timedelta(minutes=25),
                )

            if target_level >= 4:
                step_time = step_time + timedelta(hours=rng.randint(4, 14))
                _attach_photo(
                    req,
                    kind=RequestAttachment.Kind.AFTER,
                    uploaded_by=tech,
                    caption=f"Completed repair verification: {title}",
                    at=step_time - timedelta(minutes=15),
                )
                _add_work_log(
                    req,
                    technician=tech,
                    notes="Completed repair, tested operation, and cleaned work area.",
                    at=step_time - timedelta(minutes=10),
                )
                req = transition_request(
                    req,
                    ServiceRequest.Status.COMPLETED,
                    tech,
                    completion_notes="Replaced worn component and verified normal operation.",
                    at=step_time,
                )

            if target_level >= 5:
                step_time = step_time + timedelta(hours=rng.randint(2, 12))
                close_note = (
                    "Confirmed issue is resolved. Thank you."
                    if ack_by_requester
                    else "Verified completion during routine facility walk-through."
                )
                if ack_by_requester:
                    rating_choices = [5, 4, 5, 3, 4, 5, 2, 1]
                    feedback_by_rating = {
                        5: "Fast, thorough repair — everything works cleanly.",
                        4: "Good repair overall and courteous technician.",
                        3: "Issue resolved satisfactorily.",
                        2: "Resolved, though turnaround took longer than expected.",
                        1: "Repair took too long and required follow-up.",
                    }
                    rating_val = rating_choices[idx % len(rating_choices)]
                    req = acknowledge_request(
                        req,
                        requester,
                        note=close_note,
                        rating=rating_val,
                        rating_feedback=feedback_by_rating[rating_val],
                        at=step_time,
                    )
                else:
                    req = transition_request(
                        req,
                        ServiceRequest.Status.CLOSED,
                        admin,
                        note=close_note,
                        at=step_time,
                    )

            created_count += 1

        return created_count

    def _backfill_phase34_demo_data(self, users):
        admin = users["admin@campusfix.test"]
        if not RequestComment.objects.exists():
            open_reqs = list(
                ServiceRequest.objects.filter(
                    status__in=[
                        ServiceRequest.Status.ASSIGNED,
                        ServiceRequest.Status.IN_PROGRESS,
                        ServiceRequest.Status.UNDER_REVIEW,
                    ]
                )
                .select_related("requester", "technician")
                .order_by("id")[:6]
            )
            for req in open_reqs:
                create_comment(
                    admin,
                    req,
                    "Coordinating schedule with the building custodian for access.",
                )
                if req.technician is not None:
                    create_comment(
                        req.technician,
                        req,
                        "Parts are ready; heading over shortly to complete the inspection.",
                    )

        if not ServiceRequest.objects.filter(rating__isnull=False).exists():
            closed_acked = list(
                ServiceRequest.objects.filter(
                    status=ServiceRequest.Status.CLOSED,
                    acknowledged_at__isnull=False,
                ).order_by("id")[:10]
            )
            rating_choices = [5, 4, 5, 3, 4, 5, 2, 5, 4, 1]
            for idx, req in enumerate(closed_acked):
                rating_val = rating_choices[idx % len(rating_choices)]
                ServiceRequest.objects.filter(pk=req.pk).update(
                    rating=rating_val,
                    rating_feedback="Verified resolution and rated service quality.",
                    rated_at=req.acknowledged_at or req.closed_at or timezone.now(),
                )
