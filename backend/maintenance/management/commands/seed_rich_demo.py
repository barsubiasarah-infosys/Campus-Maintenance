from datetime import timedelta
from io import BytesIO

from django.conf import settings
from django.core.files.base import ContentFile
from django.core.management import call_command
from django.core.management.base import BaseCommand, CommandError
from django.db import transaction
from django.utils import timezone
from PIL import Image, ImageDraw

from accounts.models import User
from facilities.models import Building, Category, Room
from maintenance.models import (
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
    reassign_technician,
    reject_request,
    reopen_request,
    transition_request,
)


def _make_demo_photo(ref_no: str, kind: str, caption: str) -> ContentFile:
    palette = {
        RequestAttachment.Kind.EVIDENCE: (37, 99, 235),
        RequestAttachment.Kind.BEFORE: (217, 119, 6),
        RequestAttachment.Kind.AFTER: (22, 163, 74),
    }
    bg = palette.get(kind, (30, 41, 59))
    img = Image.new("RGB", (640, 420), color=bg)
    draw = ImageDraw.Draw(img)
    draw.rectangle([20, 20, 620, 400], outline=(255, 255, 255), width=3)
    draw.text((40, 48), f"CampusFix USM | {ref_no}", fill=(255, 255, 255))
    draw.text((40, 88), f"Attachment: {kind.upper()}", fill=(226, 232, 240))
    draw.text((40, 140), caption[:64], fill=(255, 255, 255))
    buf = BytesIO()
    img.save(buf, format="JPEG", quality=85)
    return ContentFile(buf.getvalue(), name=f"{ref_no.lower()}_{kind}_rich.jpg")


def _attach_photo(req, *, kind, uploaded_by, caption, at):
    att = RequestAttachment.objects.create(
        request=req,
        file=_make_demo_photo(req.reference_no, kind, caption),
        kind=kind,
        uploaded_by=uploaded_by,
    )
    RequestAttachment.objects.filter(pk=att.pk).update(created_at=at)
    att.created_at = at
    return att


def _add_work_log(req, *, technician, notes, at):
    log = WorkLog.objects.create(request=req, technician=technician, notes=notes)
    WorkLog.objects.filter(pk=log.pk).update(created_at=at)
    log.created_at = at
    return log


class Command(BaseCommand):
    help = (
        "Non-destructively enriches PostgreSQL with comprehensive USM campus "
        "maintenance records covering all 8 workflow statuses, 4 priorities, "
        "overdue SLA, reassignments, reopen, cancellations, rejections, "
        "multi-turn comments, attachments, work logs, and 1-5 star ratings."
    )

    def add_arguments(self, parser):
        parser.add_argument(
            "--force",
            action="store_true",
            help="Allow running when DEBUG is False (e.g., on Render).",
        )

    def handle(self, *args, **options):
        if not settings.DEBUG and not options["force"]:
            raise CommandError(
                "seed_rich_demo is disabled when DEBUG is False. Pass --force to override."
            )

        demo_password = getattr(settings, "DEMO_PASSWORD", "") or ""
        if not demo_password:
            raise CommandError(
                "DEMO_PASSWORD is not set. Set DEMO_PASSWORD before running seed_rich_demo."
            )

        # Ensure baseline USM defense data exists first (idempotent)
        if Building.objects.count() < 6 or User.objects.count() < 12:
            call_command("seed_defense_data", force=True)

        now = timezone.now()
        created_tickets = 0
        created_users = 0

        with transaction.atomic():
            # 1. Ensure a second active Maintenance Administrator exists
            admin2_email = User.objects.normalize_email("admin2@campusfix.test")
            admin2, was_created = User.objects.get_or_create(
                email=admin2_email,
                defaults={
                    "first_name": "Roberto",
                    "last_name": "Villanueva",
                    "role": User.Role.ADMIN,
                    "phone": "09178112202",
                    "department": "Physical Plant & Facilities Office",
                    "is_active": True,
                },
            )
            if was_created:
                admin2.set_password(demo_password)
                admin2.save()
                created_users += 1

            admin1 = (
                User.objects.filter(role=User.Role.ADMIN, is_active=True)
                .exclude(pk=admin2.pk)
                .order_by("id")
                .first()
                or admin2
            )
            techs = list(
                User.objects.filter(role=User.Role.TECHNICIAN, is_active=True).order_by("id")
            )
            requesters = list(
                User.objects.filter(role=User.Role.REQUESTER, is_active=True).order_by("id")
            )
            if len(techs) < 2 or not requesters:
                raise CommandError(
                    "Expected at least 2 active technicians and 1 active requester."
                )

            def _cat(name):
                obj, _ = Category.objects.get_or_create(
                    name=name, defaults={"is_active": True}
                )
                return obj

            def _bldg_room(code, fallback_idx=0):
                bldg = (
                    Building.objects.filter(code=code, is_active=True).first()
                    or Building.objects.filter(is_active=True).order_by("id")[fallback_idx]
                )
                room = Room.objects.filter(building=bldg, is_active=True).order_by("id").first()
                return bldg, room

            # 2. Seed 2 Reassigned tickets (with StatusHistory reassignment trail + comments)
            reassigned_specs = [
                (
                    "CEIT Power Panel main breaker tripping under lab load",
                    "Electrical",
                    "CEIT",
                    ServiceRequest.Priority.URGENT,
                    "Initial technician deployed to campus-wide generator emergency; reassigned to senior electrical specialist.",
                    4,
                ),
                (
                    "Administration Building 2F restroom flush valve stuck open",
                    "Plumbing",
                    "ADM",
                    ServiceRequest.Priority.HIGH,
                    "Original plumber on medical leave; reassigned to plumbing backup technician.",
                    3,
                ),
            ]
            for idx, (title, cat_name, b_code, priority, reason, days_ago) in enumerate(
                reassigned_specs
            ):
                if ServiceRequest.objects.filter(title=title).exists():
                    continue
                bldg, room = _bldg_room(b_code, idx)
                t0 = now - timedelta(days=days_ago, hours=3)
                req = create_request(
                    requester=requesters[idx % len(requesters)],
                    category=_cat(cat_name),
                    building=bldg,
                    room=room,
                    title=title,
                    description=f"Reported urgent issue in {bldg.name}: {title.lower()}.",
                    priority=priority,
                    at=t0,
                )
                _attach_photo(
                    req,
                    kind=RequestAttachment.Kind.EVIDENCE,
                    uploaded_by=req.requester,
                    caption=title,
                    at=t0 + timedelta(minutes=10),
                )
                req = transition_request(
                    req,
                    ServiceRequest.Status.UNDER_REVIEW,
                    admin1,
                    note="Verified severity with building custodian.",
                    at=t0 + timedelta(hours=1),
                )
                req = transition_request(
                    req,
                    ServiceRequest.Status.ASSIGNED,
                    admin1,
                    technician=techs[0],
                    note="Initial dispatch.",
                    at=t0 + timedelta(hours=2),
                )
                req = reassign_technician(
                    admin2,
                    req,
                    techs[1],
                    reason,
                    at=t0 + timedelta(hours=4),
                )
                req = transition_request(
                    req,
                    ServiceRequest.Status.IN_PROGRESS,
                    techs[1],
                    note="Took over job and began diagnostic testing.",
                    at=t0 + timedelta(hours=5),
                )
                _attach_photo(
                    req,
                    kind=RequestAttachment.Kind.BEFORE,
                    uploaded_by=techs[1],
                    caption=f"Before repair: {title}",
                    at=t0 + timedelta(hours=5, minutes=15),
                )
                _add_work_log(
                    req,
                    technician=techs[1],
                    notes="Inspected affected assembly and staged replacement components.",
                    at=t0 + timedelta(hours=5, minutes=30),
                )
                create_comment(
                    admin2,
                    req,
                    f"Reassigned to {techs[1].get_full_name()} to avoid service delay.",
                    at=t0 + timedelta(hours=4, minutes=5),
                )
                create_comment(
                    techs[1],
                    req,
                    "On site now; isolating the fault and replacing worn parts.",
                    at=t0 + timedelta(hours=5, minutes=20),
                )
                create_comment(
                    req.requester,
                    req,
                    "Thank you for the fast reassignment. Access key is at the dean's desk.",
                    at=t0 + timedelta(hours=5, minutes=40),
                )
                created_tickets += 1

            # 3. Seed 1 Disputed / Reopened ticket
            reopen_title = "University Library Reading Room split AC still leaking condensate"
            if not ServiceRequest.objects.filter(title=reopen_title).exists():
                bldg, room = _bldg_room("LIB", 2)
                t0 = now - timedelta(days=5, hours=6)
                req = create_request(
                    requester=requesters[2 % len(requesters)],
                    category=_cat("HVAC / Air Conditioning"),
                    building=bldg,
                    room=room,
                    title=reopen_title,
                    description="Water drips from indoor unit drain pan onto study table row 2.",
                    priority=ServiceRequest.Priority.HIGH,
                    at=t0,
                )
                _attach_photo(
                    req,
                    kind=RequestAttachment.Kind.EVIDENCE,
                    uploaded_by=req.requester,
                    caption="Condensate drip onto study desk",
                    at=t0 + timedelta(minutes=10),
                )
                req = transition_request(
                    req, ServiceRequest.Status.UNDER_REVIEW, admin1, at=t0 + timedelta(hours=1)
                )
                req = transition_request(
                    req,
                    ServiceRequest.Status.ASSIGNED,
                    admin1,
                    technician=techs[2 % len(techs)],
                    at=t0 + timedelta(hours=2),
                )
                req = transition_request(
                    req,
                    ServiceRequest.Status.IN_PROGRESS,
                    techs[2 % len(techs)],
                    at=t0 + timedelta(hours=4),
                )
                _attach_photo(
                    req,
                    kind=RequestAttachment.Kind.BEFORE,
                    uploaded_by=techs[2 % len(techs)],
                    caption="Clogged drain pan before flush",
                    at=t0 + timedelta(hours=4, minutes=15),
                )
                _attach_photo(
                    req,
                    kind=RequestAttachment.Kind.AFTER,
                    uploaded_by=techs[2 % len(techs)],
                    caption="After initial condensate line flush",
                    at=t0 + timedelta(hours=7),
                )
                _add_work_log(
                    req,
                    technician=techs[2 % len(techs)],
                    notes="Flushed condensate drain hose and cleaned evaporator filter.",
                    at=t0 + timedelta(hours=6, minutes=45),
                )
                req = transition_request(
                    req,
                    ServiceRequest.Status.COMPLETED,
                    techs[2 % len(techs)],
                    completion_notes="Cleared drain line obstruction and tested for 30 minutes.",
                    at=t0 + timedelta(hours=7, minutes=15),
                )
                req = reopen_request(
                    req.requester,
                    req,
                    "Water started dripping again after 2 hours of continuous afternoon cooling.",
                    at=t0 + timedelta(hours=18),
                )
                create_comment(
                    req.requester,
                    req,
                    "Reopened because condensate resumed dripping during the 2 PM library peak.",
                    at=t0 + timedelta(hours=18, minutes=10),
                )
                create_comment(
                    techs[2 % len(techs)],
                    req,
                    "Returning with a replacement drain pump and foam insulation sleeve.",
                    at=t0 + timedelta(hours=19),
                )
                created_tickets += 1

            # 4. Seed 2 Cancelled tickets with resolution_reason
            cancelled_specs = [
                (
                    "Student Center Room 104 projector HDMI cable loose",
                    "IT Equipment",
                    "STUCEN",
                    ServiceRequest.Priority.LOW,
                    "Requester resolved issue by reseating the podium HDMI coupler before technician visit.",
                    3,
                ),
                (
                    "Science Building Hallway 2F vending corner outlet no power",
                    "Electrical",
                    "SCI",
                    ServiceRequest.Priority.MEDIUM,
                    "Duplicate entry submitted by student assistant; already reported by lab custodian.",
                    2,
                ),
            ]
            for idx, (title, cat_name, b_code, priority, reason, days_ago) in enumerate(
                cancelled_specs
            ):
                if ServiceRequest.objects.filter(title=title).exists():
                    continue
                bldg, room = _bldg_room(b_code, idx)
                t0 = now - timedelta(days=days_ago, hours=4)
                req = create_request(
                    requester=requesters[(idx + 3) % len(requesters)],
                    category=_cat(cat_name),
                    building=bldg,
                    room=room,
                    title=title,
                    description=f"Reported issue in {bldg.name}: {title.lower()}.",
                    priority=priority,
                    at=t0,
                )
                cancel_request(
                    req.requester,
                    req,
                    reason,
                    at=t0 + timedelta(hours=2),
                )
                created_tickets += 1

            # 5. Seed 2 Rejected tickets with resolution_reason
            rejected_specs = [
                (
                    "Personal laptop charger adapter replacement request",
                    "IT Equipment",
                    "ENG",
                    ServiceRequest.Priority.LOW,
                    "Out of scope: CampusFix covers university-owned facility assets only, not personal devices.",
                    4,
                ),
                (
                    "Request to install new sound system for student org concert",
                    "Other",
                    "GYM",
                    ServiceRequest.Priority.MEDIUM,
                    "Non-maintenance event logistics request; referred to Student Affairs & Campus Events Office.",
                    2,
                ),
            ]
            for idx, (title, cat_name, b_code, priority, reason, days_ago) in enumerate(
                rejected_specs
            ):
                if ServiceRequest.objects.filter(title=title).exists():
                    continue
                bldg, room = _bldg_room(b_code, idx)
                t0 = now - timedelta(days=days_ago, hours=5)
                req = create_request(
                    requester=requesters[(idx + 5) % len(requesters)],
                    category=_cat(cat_name),
                    building=bldg,
                    room=room,
                    title=title,
                    description=f"Submitted request for {bldg.name}: {title.lower()}.",
                    priority=priority,
                    at=t0,
                )
                req = transition_request(
                    req,
                    ServiceRequest.Status.UNDER_REVIEW,
                    admin2,
                    note="Reviewing scope eligibility.",
                    at=t0 + timedelta(hours=1),
                )
                reject_request(
                    admin2,
                    req,
                    reason,
                    at=t0 + timedelta(hours=2),
                )
                created_tickets += 1

            # 6. Seed 1 flagship end-to-end closed + 5-star rated ticket (for walkthrough)
            flagship_title = "Science Lab 201 main LED bank flickering during chemistry class"
            if not ServiceRequest.objects.filter(title=flagship_title).exists():
                bldg, room = _bldg_room("SCI", 0)
                t0 = now - timedelta(days=2, hours=10)
                req = create_request(
                    requester=requesters[0],
                    category=_cat("Electrical"),
                    building=bldg,
                    room=room,
                    title=flagship_title,
                    description="Four overhead T8 LED tubes above laboratory benches 3-4 flicker continuously and buzz when switched on.",
                    priority=ServiceRequest.Priority.HIGH,
                    at=t0,
                )
                _attach_photo(
                    req,
                    kind=RequestAttachment.Kind.EVIDENCE,
                    uploaded_by=req.requester,
                    caption="Flickering overhead T8 fixture in Science Lab",
                    at=t0 + timedelta(minutes=5),
                )
                req = transition_request(
                    req,
                    ServiceRequest.Status.UNDER_REVIEW,
                    admin1,
                    note="Verified safety hazard in active chemistry laboratory.",
                    at=t0 + timedelta(hours=1),
                )
                req = transition_request(
                    req,
                    ServiceRequest.Status.ASSIGNED,
                    admin1,
                    technician=techs[0],
                    note="Dispatched electrical technician before afternoon lab session.",
                    at=t0 + timedelta(hours=1, minutes=30),
                )
                req = transition_request(
                    req,
                    ServiceRequest.Status.IN_PROGRESS,
                    techs[0],
                    note="Arrived on site and isolated lighting branch circuit.",
                    at=t0 + timedelta(hours=2),
                )
                _attach_photo(
                    req,
                    kind=RequestAttachment.Kind.BEFORE,
                    uploaded_by=techs[0],
                    caption="Exposed burnt LED driver before replacement",
                    at=t0 + timedelta(hours=2, minutes=15),
                )
                _add_work_log(
                    req,
                    technician=techs[0],
                    notes="Isolated circuit breaker #6, removed failing electronic ballast, and rewired sockets for direct-wire T8 LED tubes.",
                    at=t0 + timedelta(hours=2, minutes=45),
                )
                create_comment(
                    techs[0],
                    req,
                    "Replaced the faulty driver and four T8 tubes; testing voltage stability now.",
                    at=t0 + timedelta(hours=3),
                )
                create_comment(
                    req.requester,
                    req,
                    "Thanks! The lighting is much brighter and completely steady now.",
                    at=t0 + timedelta(hours=3, minutes=10),
                )
                _attach_photo(
                    req,
                    kind=RequestAttachment.Kind.AFTER,
                    uploaded_by=techs[0],
                    caption="Restored steady overhead lighting after repair",
                    at=t0 + timedelta(hours=3, minutes=20),
                )
                req = transition_request(
                    req,
                    ServiceRequest.Status.COMPLETED,
                    techs[0],
                    completion_notes="Replaced failed ballast and installed four 18W T8 LED tubes; verified steady illumination.",
                    at=t0 + timedelta(hours=3, minutes=30),
                )
                req = acknowledge_request(
                    req,
                    req.requester,
                    note="Confirmed steady lighting before afternoon lab class.",
                    rating=5,
                    rating_feedback="Very prompt dispatch and neat electrical repair!",
                    at=t0 + timedelta(hours=4),
                )
                created_tickets += 1

        self.stdout.write(
            self.style.SUCCESS(
                f"Rich demo seed complete: +{created_users} users, +{created_tickets} showcase tickets. "
                f"Totals: {User.objects.count()} users, {Building.objects.count()} buildings, "
                f"{Room.objects.count()} rooms, {Category.objects.count()} categories, "
                f"{ServiceRequest.objects.count()} requests, {RequestComment.objects.count()} comments."
            )
        )
