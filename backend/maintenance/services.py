from datetime import timedelta
from pathlib import Path

from django.conf import settings
from django.contrib.auth import get_user_model
from django.db import IntegrityError, models, transaction
from django.utils import timezone
from PIL import Image, UnidentifiedImageError

from maintenance.models import (
    ReferenceCounter,
    RequestAttachment,
    RequestComment,
    ServiceRequest,
    StatusHistory,
    WorkLog,
)
from notifications.models import Notification

User = get_user_model()

MAX_ATTACHMENT_SIZE_BYTES = 5 * 1024 * 1024
MAX_ATTACHMENTS_PER_KIND = 5
ALLOWED_IMAGE_EXTENSIONS = {".jpg", ".jpeg", ".png", ".webp"}
ALLOWED_PIL_FORMATS = {"JPEG", "PNG", "WEBP"}
Image.MAX_IMAGE_PIXELS = 25_000_000


class DomainError(Exception):
    default_code = "validation_error"
    http_status = 400

    def __init__(self, message, *, code=None, details=None):
        super().__init__(message)
        self.message = message
        self.code = code or self.default_code
        self.details = details or {}


class InvalidTransition(DomainError):
    default_code = "invalid_transition"
    http_status = 400


class NotAllowed(DomainError):
    default_code = "permission_denied"
    http_status = 403


class MissingRequirement(DomainError):
    default_code = "validation_error"
    http_status = 400


class FileInvalidError(DomainError):
    default_code = "file_invalid"
    http_status = 400


ALLOWED_TRANSITIONS = {
    ServiceRequest.Status.SUBMITTED: ServiceRequest.Status.UNDER_REVIEW,
    ServiceRequest.Status.UNDER_REVIEW: ServiceRequest.Status.ASSIGNED,
    ServiceRequest.Status.ASSIGNED: ServiceRequest.Status.IN_PROGRESS,
    ServiceRequest.Status.IN_PROGRESS: ServiceRequest.Status.COMPLETED,
    ServiceRequest.Status.COMPLETED: ServiceRequest.Status.CLOSED,
}

PRIORITY_ALLOWED_STATUSES = {
    ServiceRequest.Status.SUBMITTED,
    ServiceRequest.Status.UNDER_REVIEW,
    ServiceRequest.Status.ASSIGNED,
    ServiceRequest.Status.IN_PROGRESS,
}

TERMINAL_STATUSES = {
    ServiceRequest.Status.CLOSED,
    ServiceRequest.Status.CANCELLED,
    ServiceRequest.Status.REJECTED,
}

NON_TERMINAL_EDIT_STATUSES = {
    ServiceRequest.Status.SUBMITTED,
    ServiceRequest.Status.UNDER_REVIEW,
    ServiceRequest.Status.ASSIGNED,
    ServiceRequest.Status.IN_PROGRESS,
}

OPEN_SLA_STATUSES = {
    ServiceRequest.Status.SUBMITTED,
    ServiceRequest.Status.UNDER_REVIEW,
    ServiceRequest.Status.ASSIGNED,
    ServiceRequest.Status.IN_PROGRESS,
}

MAX_COMMENT_LENGTH = 2000
MAX_RATING_FEEDBACK_LENGTH = 500


def compute_sla_due_at(priority, created_at):
    target_hours = getattr(
        settings,
        "SLA_TARGET_HOURS",
        {"urgent": 4, "high": 24, "medium": 72, "low": 168},
    )
    hours = target_hours.get(priority, 72)
    return created_at + timedelta(hours=hours)


def compute_sla_state(req, now=None):
    status = req.status
    if status in (
        ServiceRequest.Status.CANCELLED,
        ServiceRequest.Status.REJECTED,
    ):
        return "not_applicable"
    if status in (
        ServiceRequest.Status.COMPLETED,
        ServiceRequest.Status.CLOSED,
    ):
        if req.completed_at and req.sla_due_at and req.completed_at <= req.sla_due_at:
            return "met"
        return "breached"

    ref_now = now if now is not None else timezone.now()
    if req.sla_due_at is None:
        return "on_track"
    if ref_now > req.sla_due_at:
        return "overdue"
    total_seconds = (req.sla_due_at - req.created_at).total_seconds()
    remaining_seconds = (req.sla_due_at - ref_now).total_seconds()
    if total_seconds <= 0 or remaining_seconds <= (0.25 * total_seconds):
        return "at_risk"
    return "on_track"


def next_reference_no(*, at=None):
    target_time = at if at is not None else timezone.now()
    local_year = timezone.localtime(target_time).year

    with transaction.atomic():
        counter = (
            ReferenceCounter.objects.select_for_update()
            .filter(year=local_year)
            .first()
        )
        if counter is None:
            try:
                with transaction.atomic():
                    ReferenceCounter.objects.create(year=local_year, last_number=0)
            except IntegrityError:
                pass
            counter = ReferenceCounter.objects.select_for_update().get(year=local_year)

        counter.last_number += 1
        counter.save(update_fields=["last_number"])
        return f"MR-{local_year}-{counter.last_number:04d}"


def _create_history(request_obj, *, from_status, to_status, changed_by, note, at=None):
    history = StatusHistory.objects.create(
        request=request_obj,
        from_status=from_status,
        to_status=to_status,
        changed_by=changed_by,
        note=note,
    )
    if at is not None:
        models.QuerySet.update(
            StatusHistory.objects.filter(pk=history.pk),
            created_at=at,
        )
        history.created_at = at
    return history


def _create_notification(user, *, request_obj, title, message, at=None):
    notif = Notification.objects.create(
        user=user,
        request=request_obj,
        title=title,
        message=message,
    )
    if at is not None:
        Notification.objects.filter(pk=notif.pk).update(created_at=at)
        notif.created_at = at
    return notif


def notify_new_request(request_obj, *, at=None):
    admins = User.objects.filter(role=User.Role.ADMIN, is_active=True)
    requester_label = (
        request_obj.requester.get_full_name().strip() or request_obj.requester.email
    )
    notifications = []
    for admin_user in admins:
        notifications.append(
            _create_notification(
                admin_user,
                request_obj=request_obj,
                title=f"New request {request_obj.reference_no}",
                message=(
                    f"New maintenance request {request_obj.reference_no} "
                    f"({request_obj.title}) was submitted by {requester_label}."
                ),
                at=at,
            )
        )
    return notifications


def create_request(
    *,
    requester,
    category,
    building,
    title,
    description,
    room=None,
    priority=ServiceRequest.Priority.MEDIUM,
    at=None,
):
    if requester is None or not getattr(requester, "is_authenticated", False) or not requester.is_active:
        raise NotAllowed("An active user is required to create a service request.")
    if requester.role != User.Role.REQUESTER:
        raise NotAllowed("Only requesters may create service requests.")
    if category is None or not category.is_active:
        raise MissingRequirement("An active category is required.")
    if building is None or not building.is_active:
        raise MissingRequirement("An active building is required.")
    if room is not None:
        if not room.is_active:
            raise MissingRequirement("Selected room is not active.")
        if room.building_id != building.id:
            raise MissingRequirement("Selected room does not belong to the selected building.")
    if priority not in ServiceRequest.Priority.values:
        raise MissingRequirement(f"Invalid priority '{priority}'.")
    clean_title = (title or "").strip()
    clean_description = (description or "").strip()
    if not clean_title:
        raise MissingRequirement("Title is required.")
    if not clean_description:
        raise MissingRequirement("Description is required.")

    with transaction.atomic():
        created_base = at if at is not None else timezone.now()
        sla_due_at = compute_sla_due_at(priority, created_base)
        reference_no = next_reference_no(at=at)
        req = ServiceRequest.objects.create(
            reference_no=reference_no,
            requester=requester,
            category=category,
            building=building,
            room=room,
            title=clean_title,
            description=clean_description,
            priority=priority,
            status=ServiceRequest.Status.SUBMITTED,
            sla_due_at=sla_due_at,
        )
        if at is not None:
            ServiceRequest.objects.filter(pk=req.pk).update(
                created_at=at,
                updated_at=at,
            )
            req.created_at = at
            req.updated_at = at
        _create_history(
            req,
            from_status="",
            to_status=ServiceRequest.Status.SUBMITTED,
            changed_by=requester,
            note="Request submitted.",
            at=at,
        )
        notify_new_request(req, at=at)
        return req


def create_request_by_admin(
    admin,
    requester,
    *,
    category,
    building,
    title,
    description,
    room=None,
    priority=ServiceRequest.Priority.MEDIUM,
    at=None,
):
    if admin is None or not getattr(admin, "is_authenticated", False) or not admin.is_active:
        raise NotAllowed("An active authenticated administrator is required.")
    if admin.role != User.Role.ADMIN:
        raise NotAllowed("Only administrators may create requests on behalf of requesters.")
    if requester is None or not requester.is_active or requester.role != User.Role.REQUESTER:
        raise MissingRequirement("An active requester is required.")
    if category is None or not category.is_active:
        raise MissingRequirement("An active category is required.")
    if building is None or not building.is_active:
        raise MissingRequirement("An active building is required.")
    if room is not None:
        if not room.is_active:
            raise MissingRequirement("Selected room is not active.")
        if room.building_id != building.id:
            raise MissingRequirement(
                "Selected room does not belong to the selected building."
            )
    if priority not in ServiceRequest.Priority.values:
        raise MissingRequirement(f"Invalid priority '{priority}'.")
    clean_title = (title or "").strip()
    clean_description = (description or "").strip()
    if not clean_title:
        raise MissingRequirement("Title is required.")
    if len(clean_title) > 120:
        raise MissingRequirement("Title must be at most 120 characters.")
    if not clean_description:
        raise MissingRequirement("Description is required.")

    admin_label = admin.get_full_name().strip() or admin.email

    with transaction.atomic():
        created_base = at if at is not None else timezone.now()
        sla_due_at = compute_sla_due_at(priority, created_base)
        reference_no = next_reference_no(at=at)
        req = ServiceRequest.objects.create(
            reference_no=reference_no,
            requester=requester,
            category=category,
            building=building,
            room=room,
            title=clean_title,
            description=clean_description,
            priority=priority,
            status=ServiceRequest.Status.SUBMITTED,
            sla_due_at=sla_due_at,
        )
        if at is not None:
            ServiceRequest.objects.filter(pk=req.pk).update(
                created_at=at,
                updated_at=at,
            )
            req.created_at = at
            req.updated_at = at
        _create_history(
            req,
            from_status="",
            to_status=ServiceRequest.Status.SUBMITTED,
            changed_by=admin,
            note=f"Request submitted by administrator ({admin_label}).",
            at=at,
        )
        _create_notification(
            requester,
            request_obj=req,
            title=f"Request {req.reference_no} submitted",
            message=(
                f"Maintenance request {req.reference_no} ({req.title}) was submitted "
                f"on your behalf by {admin_label}."
            ),
            at=at,
        )
        return req


def _resolve_technician(value):
    if value is None:
        return None
    if isinstance(value, User):
        return User.objects.filter(pk=value.pk).first()
    try:
        return User.objects.filter(pk=value).first()
    except (TypeError, ValueError):
        return None


def _lock_request(pk):
    return (
        ServiceRequest.objects.select_for_update(of=("self",))
        .select_related("requester", "technician", "category", "building", "room")
        .get(pk=pk)
    )


def transition_request(
    request_obj,
    to_status,
    actor,
    note="",
    *,
    at=None,
    **fields,
):
    if request_obj is None or request_obj.pk is None:
        raise MissingRequirement("A saved service request is required.")
    if actor is None or not getattr(actor, "is_authenticated", False) or not actor.is_active:
        raise NotAllowed("An active authenticated user is required.")

    now = at if at is not None else timezone.now()
    clean_note = (note or "").strip()

    with transaction.atomic():
        req = _lock_request(request_obj.pk)
        from_status = req.status
        expected_next = ALLOWED_TRANSITIONS.get(from_status)
        if to_status not in ServiceRequest.Status.values or expected_next != to_status:
            raise InvalidTransition(
                f"Cannot transition request from '{from_status}' to '{to_status}'."
            )

        if to_status == ServiceRequest.Status.UNDER_REVIEW:
            if actor.role != User.Role.ADMIN:
                raise NotAllowed("Only an administrator may review a submitted request.")
            review_note = (fields.get("review_note") or clean_note).strip()
            if review_note:
                req.review_note = review_note
            req.status = ServiceRequest.Status.UNDER_REVIEW
            history_note = review_note or "Request placed under review."
            notifications_to_send = [
                (
                    req.requester,
                    f"Request {req.reference_no} is under review",
                    f"Your request {req.reference_no} ({req.title}) is now under review.",
                )
            ]

        elif to_status == ServiceRequest.Status.ASSIGNED:
            if actor.role != User.Role.ADMIN:
                raise NotAllowed("Only an administrator may assign a request.")
            technician = _resolve_technician(fields.get("technician"))
            if (
                technician is None
                or not technician.is_active
                or technician.role != User.Role.TECHNICIAN
            ):
                raise MissingRequirement(
                    "An active technician is required when assigning a request."
                )
            priority = fields.get("priority")
            if priority is not None and priority != "":
                if priority not in ServiceRequest.Priority.values:
                    raise MissingRequirement(f"Invalid priority '{priority}'.")
                req.priority = priority
                req.sla_due_at = compute_sla_due_at(priority, req.created_at)

            if clean_note:
                req.review_note = clean_note
            req.technician = technician
            req.assigned_by = actor
            req.assigned_at = now
            req.status = ServiceRequest.Status.ASSIGNED
            tech_label = technician.get_full_name().strip() or technician.email
            history_note = clean_note or f"Assigned to {tech_label}."
            notifications_to_send = [
                (
                    technician,
                    f"New job assigned: {req.reference_no}",
                    f"You have been assigned to maintenance request {req.reference_no} ({req.title}).",
                ),
                (
                    req.requester,
                    f"Request {req.reference_no} assigned",
                    f"Your request {req.reference_no} ({req.title}) has been assigned to {tech_label}.",
                ),
            ]

        elif to_status == ServiceRequest.Status.IN_PROGRESS:
            if actor.role != User.Role.TECHNICIAN or req.technician_id != actor.id:
                raise NotAllowed(
                    "Only the assigned technician may start work on this request."
                )
            req.started_at = now
            req.status = ServiceRequest.Status.IN_PROGRESS
            history_note = clean_note or "Technician started work."
            notifications_to_send = [
                (
                    req.requester,
                    f"Work started on {req.reference_no}",
                    f"A technician has started working on your request {req.reference_no} ({req.title}).",
                )
            ]

        elif to_status == ServiceRequest.Status.COMPLETED:
            if actor.role != User.Role.TECHNICIAN or req.technician_id != actor.id:
                raise NotAllowed(
                    "Only the assigned technician may mark this request as completed."
                )
            completion_notes = (fields.get("completion_notes") or "").strip()
            if not completion_notes:
                raise MissingRequirement(
                    "Completion notes are required to mark a request as completed."
                )
            has_after_photo = req.attachments.filter(
                kind=RequestAttachment.Kind.AFTER
            ).exists()
            if not has_after_photo:
                raise MissingRequirement(
                    "At least one 'after' photo attachment is required to complete a request."
                )
            req.completion_notes = completion_notes
            req.completed_at = now
            req.status = ServiceRequest.Status.COMPLETED
            history_note = clean_note or completion_notes
            tech_label = actor.get_full_name().strip() or actor.email
            notifications_to_send = [
                (
                    req.requester,
                    f"Request {req.reference_no} completed",
                    (
                        f"Your request {req.reference_no} ({req.title}) has been completed. "
                        "Please review the completed work and acknowledge resolution to close the request."
                    ),
                )
            ]
            for admin_user in User.objects.filter(role=User.Role.ADMIN, is_active=True):
                notifications_to_send.append(
                    (
                        admin_user,
                        f"Request {req.reference_no} completed",
                        f"Technician {tech_label} marked request {req.reference_no} ({req.title}) as completed.",
                    )
                )

        elif to_status == ServiceRequest.Status.CLOSED:
            is_owning_requester = (
                actor.role == User.Role.REQUESTER and req.requester_id == actor.id
            )
            is_admin = actor.role == User.Role.ADMIN
            if not (is_owning_requester or is_admin):
                raise NotAllowed(
                    "Only the requester or an administrator may close a completed request."
                )
            req.closed_at = now
            if is_owning_requester:
                req.acknowledged_at = now
                if fields.get("rating") is not None:
                    req.rating = fields["rating"]
                    req.rating_feedback = fields.get("rating_feedback", "")
                    req.rated_at = now
                default_close_note = "Resolution acknowledged by requester."
            else:
                default_close_note = "Closed by administrator."
            req.status = ServiceRequest.Status.CLOSED
            history_note = clean_note or default_close_note
            notifications_to_send = [
                (
                    req.requester,
                    f"Request {req.reference_no} closed",
                    f"Your request {req.reference_no} ({req.title}) is now closed.",
                )
            ]
            if is_owning_requester:
                requester_label = actor.get_full_name().strip() or actor.email
                for admin_user in User.objects.filter(role=User.Role.ADMIN, is_active=True):
                    notifications_to_send.append(
                        (
                            admin_user,
                            f"Request {req.reference_no} acknowledged",
                            f"Requester {requester_label} acknowledged completion of request {req.reference_no} ({req.title}).",
                        )
                    )

        req.save()
        if at is not None:
            ServiceRequest.objects.filter(pk=req.pk).update(updated_at=at)
            req.updated_at = at

        _create_history(
            req,
            from_status=from_status,
            to_status=to_status,
            changed_by=actor,
            note=history_note,
            at=at,
        )

        for recipient, title, message in notifications_to_send:
            _create_notification(
                recipient,
                request_obj=req,
                title=title,
                message=message,
                at=at,
            )

        return req


def set_priority(request_obj, priority, actor, note="", *, at=None):
    if request_obj is None or request_obj.pk is None:
        raise MissingRequirement("A saved service request is required.")
    if actor is None or not getattr(actor, "is_authenticated", False) or not actor.is_active:
        raise NotAllowed("An active authenticated user is required.")
    if actor.role != User.Role.ADMIN:
        raise NotAllowed("Only an administrator may change request priority.")
    if priority not in ServiceRequest.Priority.values:
        raise MissingRequirement(f"Invalid priority '{priority}'.")

    clean_note = (note or "").strip()

    with transaction.atomic():
        req = _lock_request(request_obj.pk)
        if req.status not in PRIORITY_ALLOWED_STATUSES:
            raise InvalidTransition(
                f"Cannot change priority while request status is '{req.status}'."
            )

        old_priority = req.priority
        req.priority = priority
        req.sla_due_at = compute_sla_due_at(priority, req.created_at)
        req.save(update_fields=["priority", "sla_due_at", "updated_at"])
        if at is not None:
            ServiceRequest.objects.filter(pk=req.pk).update(updated_at=at)
            req.updated_at = at

        base_note = f"Priority changed from {old_priority} to {priority}"
        history_note = f"{base_note}. {clean_note}" if clean_note else base_note

        _create_history(
            req,
            from_status=req.status,
            to_status=req.status,
            changed_by=actor,
            note=history_note,
            at=at,
        )

        if req.technician_id is not None and req.technician.is_active:
            _create_notification(
                req.technician,
                request_obj=req,
                title=f"Priority updated for {req.reference_no}",
                message=(
                    f"Priority for request {req.reference_no} ({req.title}) "
                    f"changed from {old_priority} to {priority}."
                ),
                at=at,
            )

        return req


def available_actions(request_obj, user):
    if (
        request_obj is None
        or user is None
        or not getattr(user, "is_authenticated", False)
        or not user.is_active
    ):
        return []

    status = request_obj.status

    if user.role == User.Role.ADMIN:
        if status == ServiceRequest.Status.SUBMITTED:
            return ["review", "reject", "set_priority"]
        if status == ServiceRequest.Status.UNDER_REVIEW:
            return ["assign", "reject", "set_priority"]
        if status in (
            ServiceRequest.Status.ASSIGNED,
            ServiceRequest.Status.IN_PROGRESS,
        ):
            return ["reassign", "set_priority"]
        if status == ServiceRequest.Status.COMPLETED:
            return ["close"]
        return []

    if user.role == User.Role.TECHNICIAN:
        if request_obj.technician_id != user.id:
            return []
        if status == ServiceRequest.Status.ASSIGNED:
            return ["start"]
        if status == ServiceRequest.Status.IN_PROGRESS:
            return ["complete", "add_note", "add_photo"]
        return []

    if user.role == User.Role.REQUESTER:
        if request_obj.requester_id != user.id:
            return []
        if status == ServiceRequest.Status.SUBMITTED:
            return ["edit", "add_photo", "cancel"]
        if status == ServiceRequest.Status.UNDER_REVIEW:
            return ["cancel"]
        if status == ServiceRequest.Status.COMPLETED:
            return ["acknowledge", "reopen"]
        return []

    return []


def acknowledge_request(
    request_obj,
    requester,
    note="",
    *,
    rating=None,
    rating_feedback="",
    at=None,
):
    if request_obj is None or request_obj.pk is None:
        raise MissingRequirement("A saved service request is required.")
    if (
        requester is None
        or not getattr(requester, "is_authenticated", False)
        or not requester.is_active
    ):
        raise NotAllowed("An active authenticated user is required.")
    if requester.role != User.Role.REQUESTER or request_obj.requester_id != requester.id:
        raise NotAllowed("Only the owning requester may acknowledge completion.")

    clean_feedback = (rating_feedback or "").strip()
    if rating is not None:
        if isinstance(rating, bool) or not isinstance(rating, int) or rating < 1 or rating > 5:
            raise MissingRequirement(
                "Rating must be an integer between 1 and 5.",
                details={"rating": ["Rating must be an integer between 1 and 5."]},
            )
    elif clean_feedback:
        raise MissingRequirement(
            "A rating from 1 to 5 is required when providing rating feedback.",
            details={
                "rating": [
                    "A rating from 1 to 5 is required when providing rating feedback."
                ]
            },
        )
    if len(clean_feedback) > MAX_RATING_FEEDBACK_LENGTH:
        raise MissingRequirement(
            f"Rating feedback must be at most {MAX_RATING_FEEDBACK_LENGTH} characters.",
            details={
                "rating_feedback": [
                    f"Rating feedback must be at most {MAX_RATING_FEEDBACK_LENGTH} characters."
                ]
            },
        )

    return transition_request(
        request_obj,
        ServiceRequest.Status.CLOSED,
        requester,
        note=note,
        rating=rating,
        rating_feedback=clean_feedback,
        at=at,
    )


def update_request_by_admin(admin, request_obj, *, at=None, **fields):
    if request_obj is None or request_obj.pk is None:
        raise MissingRequirement("A saved service request is required.")
    if admin is None or not getattr(admin, "is_authenticated", False) or not admin.is_active:
        raise NotAllowed("An active authenticated administrator is required.")
    if admin.role != User.Role.ADMIN:
        raise NotAllowed("Only an administrator may edit this request.")

    with transaction.atomic():
        req = _lock_request(request_obj.pk)
        if req.status not in NON_TERMINAL_EDIT_STATUSES:
            raise InvalidTransition(
                f"Cannot edit request details while status is '{req.status}'."
            )

        category = fields.get("category", req.category)
        building = fields.get("building", req.building)
        room = fields["room"] if "room" in fields else req.room
        title = fields.get("title", req.title)
        description = fields.get("description", req.description)

        if category is None or (category.id != req.category_id and not category.is_active):
            raise MissingRequirement("An active category is required.")
        if building is None or (building.id != req.building_id and not building.is_active):
            raise MissingRequirement("An active building is required.")
        if room is not None:
            if room.id != req.room_id and not room.is_active:
                raise MissingRequirement("Selected room is not active.")
            if room.building_id != building.id:
                raise MissingRequirement(
                    "Selected room does not belong to the selected building."
                )

        clean_title = (title or "").strip()
        clean_description = (description or "").strip()
        if not clean_title:
            raise MissingRequirement("Title is required.")
        if len(clean_title) > 120:
            raise MissingRequirement("Title must be at most 120 characters.")
        if not clean_description:
            raise MissingRequirement("Description is required.")

        changed_parts = []
        if req.title != clean_title:
            changed_parts.append("title")
        if req.description != clean_description:
            changed_parts.append("description")
        if req.category_id != category.id:
            changed_parts.append("category")
        if req.building_id != building.id:
            changed_parts.append("building")
        if req.room_id != (room.id if room is not None else None):
            changed_parts.append("room")

        req.category = category
        req.building = building
        req.room = room
        req.title = clean_title
        req.description = clean_description
        req.save()
        if at is not None:
            ServiceRequest.objects.filter(pk=req.pk).update(updated_at=at)
            req.updated_at = at

        fields_summary = ", ".join(changed_parts) if changed_parts else "no field changes"
        _create_history(
            req,
            from_status=req.status,
            to_status=req.status,
            changed_by=admin,
            note=f"Request details updated by administrator ({fields_summary}).",
            at=at,
        )
        return req


def cancel_request(requester, request_obj, reason, *, at=None):
    if request_obj is None or request_obj.pk is None:
        raise MissingRequirement("A saved service request is required.")
    if (
        requester is None
        or not getattr(requester, "is_authenticated", False)
        or not requester.is_active
    ):
        raise NotAllowed("An active authenticated user is required.")
    if requester.role != User.Role.REQUESTER:
        raise NotAllowed("Only the owning requester may cancel this request.")

    clean_reason = (reason or "").strip()
    now = at if at is not None else timezone.now()

    with transaction.atomic():
        req = _lock_request(request_obj.pk)
        if req.requester_id != requester.id:
            raise NotAllowed("Only the owning requester may cancel this request.")
        if req.status not in (
            ServiceRequest.Status.SUBMITTED,
            ServiceRequest.Status.UNDER_REVIEW,
        ):
            raise InvalidTransition(
                f"Cannot cancel request while status is '{req.status}'."
            )
        if not clean_reason:
            raise MissingRequirement(
                "Cancellation reason is required.",
                details={"reason": ["Cancellation reason is required."]},
            )

        from_status = req.status
        req.status = ServiceRequest.Status.CANCELLED
        req.cancelled_at = now
        req.resolution_reason = clean_reason
        req.save()
        if at is not None:
            ServiceRequest.objects.filter(pk=req.pk).update(updated_at=at)
            req.updated_at = at

        _create_history(
            req,
            from_status=from_status,
            to_status=ServiceRequest.Status.CANCELLED,
            changed_by=requester,
            note=clean_reason,
            at=at,
        )

        requester_label = requester.get_full_name().strip() or requester.email
        for admin_user in User.objects.filter(role=User.Role.ADMIN, is_active=True):
            _create_notification(
                admin_user,
                request_obj=req,
                title=f"Request {req.reference_no} cancelled",
                message=(
                    f"Requester {requester_label} cancelled request {req.reference_no} "
                    f"({req.title}): {clean_reason}"
                ),
                at=at,
            )
        return req


def reject_request(admin, request_obj, reason, *, at=None):
    if request_obj is None or request_obj.pk is None:
        raise MissingRequirement("A saved service request is required.")
    if admin is None or not getattr(admin, "is_authenticated", False) or not admin.is_active:
        raise NotAllowed("An active authenticated administrator is required.")
    if admin.role != User.Role.ADMIN:
        raise NotAllowed("Only an administrator may reject a request.")

    clean_reason = (reason or "").strip()
    now = at if at is not None else timezone.now()

    with transaction.atomic():
        req = _lock_request(request_obj.pk)
        if req.status not in (
            ServiceRequest.Status.SUBMITTED,
            ServiceRequest.Status.UNDER_REVIEW,
        ):
            raise InvalidTransition(
                f"Cannot reject request while status is '{req.status}'."
            )
        if not clean_reason:
            raise MissingRequirement(
                "Rejection reason is required.",
                details={"reason": ["Rejection reason is required."]},
            )

        from_status = req.status
        req.status = ServiceRequest.Status.REJECTED
        req.rejected_at = now
        req.resolution_reason = clean_reason
        req.save()
        if at is not None:
            ServiceRequest.objects.filter(pk=req.pk).update(updated_at=at)
            req.updated_at = at

        _create_history(
            req,
            from_status=from_status,
            to_status=ServiceRequest.Status.REJECTED,
            changed_by=admin,
            note=clean_reason,
            at=at,
        )

        _create_notification(
            req.requester,
            request_obj=req,
            title=f"Request {req.reference_no} rejected",
            message=(
                f"Your request {req.reference_no} ({req.title}) was rejected: "
                f"{clean_reason}"
            ),
            at=at,
        )
        return req


def reassign_technician(admin, request_obj, new_technician, reason, *, at=None):
    if request_obj is None or request_obj.pk is None:
        raise MissingRequirement("A saved service request is required.")
    if admin is None or not getattr(admin, "is_authenticated", False) or not admin.is_active:
        raise NotAllowed("An active authenticated administrator is required.")
    if admin.role != User.Role.ADMIN:
        raise NotAllowed("Only an administrator may reassign a technician.")

    clean_reason = (reason or "").strip()
    now = at if at is not None else timezone.now()

    with transaction.atomic():
        req = _lock_request(request_obj.pk)
        if req.status not in (
            ServiceRequest.Status.ASSIGNED,
            ServiceRequest.Status.IN_PROGRESS,
        ):
            raise InvalidTransition(
                f"Cannot reassign technician while request status is '{req.status}'."
            )

        tech = _resolve_technician(new_technician)
        if (
            tech is None
            or not tech.is_active
            or tech.role != User.Role.TECHNICIAN
        ):
            raise MissingRequirement(
                "An active technician is required for reassignment.",
                details={"technician_id": ["Select an active technician."]},
            )
        if req.technician_id == tech.id:
            raise MissingRequirement(
                "Select a different technician to reassign this request.",
                details={"technician_id": ["Select a different technician."]},
            )
        if not clean_reason:
            raise MissingRequirement(
                "Reassignment reason is required.",
                details={"reason": ["Reassignment reason is required."]},
            )

        previous_tech = req.technician
        from_status = req.status
        prev_label = (
            (previous_tech.get_full_name().strip() or previous_tech.email)
            if previous_tech is not None
            else "Unassigned"
        )
        new_label = tech.get_full_name().strip() or tech.email

        req.technician = tech
        req.assigned_by = admin
        req.assigned_at = now
        req.status = ServiceRequest.Status.ASSIGNED
        if from_status == ServiceRequest.Status.IN_PROGRESS or req.started_at is not None:
            req.started_at = None
        req.save()
        if at is not None:
            ServiceRequest.objects.filter(pk=req.pk).update(updated_at=at)
            req.updated_at = at

        history_note = f"Reassigned from {prev_label} to {new_label}: {clean_reason}"
        _create_history(
            req,
            from_status=from_status,
            to_status=ServiceRequest.Status.ASSIGNED,
            changed_by=admin,
            note=history_note,
            at=at,
        )

        if previous_tech is not None:
            _create_notification(
                previous_tech,
                request_obj=req,
                title=f"Job reassigned: {req.reference_no}",
                message=(
                    f"Request {req.reference_no} ({req.title}) has been reassigned "
                    f"to {new_label}. Reason: {clean_reason}"
                ),
                at=at,
            )
        _create_notification(
            tech,
            request_obj=req,
            title=f"New job assigned: {req.reference_no}",
            message=(
                f"You have been assigned to maintenance request {req.reference_no} "
                f"({req.title}). Reason: {clean_reason}"
            ),
            at=at,
        )
        _create_notification(
            req.requester,
            request_obj=req,
            title=f"Technician reassigned on {req.reference_no}",
            message=(
                f"Your request {req.reference_no} ({req.title}) has been reassigned "
                f"to {new_label}."
            ),
            at=at,
        )
        return req


def reopen_request(requester, request_obj, reason, *, at=None):
    if request_obj is None or request_obj.pk is None:
        raise MissingRequirement("A saved service request is required.")
    if (
        requester is None
        or not getattr(requester, "is_authenticated", False)
        or not requester.is_active
    ):
        raise NotAllowed("An active authenticated user is required.")
    if requester.role != User.Role.REQUESTER:
        raise NotAllowed("Only the owning requester may reopen this request.")

    clean_reason = (reason or "").strip()
    now = at if at is not None else timezone.now()

    with transaction.atomic():
        req = _lock_request(request_obj.pk)
        if req.requester_id != requester.id:
            raise NotAllowed("Only the owning requester may reopen this request.")
        if req.status != ServiceRequest.Status.COMPLETED:
            raise InvalidTransition(
                f"Cannot reopen request while status is '{req.status}'."
            )
        if not clean_reason:
            raise MissingRequirement(
                "Reason for reopening is required.",
                details={"reason": ["Reason for reopening is required."]},
            )

        from_status = req.status
        req.completed_at = None
        req.resolution_reason = clean_reason
        req.rating = None
        req.rating_feedback = ""
        req.rated_at = None

        tech = req.technician
        tech_is_active = (
            tech is not None
            and tech.is_active
            and tech.role == User.Role.TECHNICIAN
        )

        requester_label = requester.get_full_name().strip() or requester.email

        if tech_is_active:
            to_status = ServiceRequest.Status.IN_PROGRESS
            req.status = to_status
            if req.started_at is None:
                req.started_at = now
            req.save()
            if at is not None:
                ServiceRequest.objects.filter(pk=req.pk).update(updated_at=at)
                req.updated_at = at

            _create_history(
                req,
                from_status=from_status,
                to_status=to_status,
                changed_by=requester,
                note=clean_reason,
                at=at,
            )

            _create_notification(
                tech,
                request_obj=req,
                title=f"Request {req.reference_no} reopened",
                message=(
                    f"Requester {requester_label} reopened request {req.reference_no} "
                    f"({req.title}): {clean_reason}"
                ),
                at=at,
            )
            for admin_user in User.objects.filter(role=User.Role.ADMIN, is_active=True):
                _create_notification(
                    admin_user,
                    request_obj=req,
                    title=f"Request {req.reference_no} reopened",
                    message=(
                        f"Requester {requester_label} reopened completed request "
                        f"{req.reference_no} ({req.title}): {clean_reason}"
                    ),
                    at=at,
                )
        else:
            to_status = ServiceRequest.Status.UNDER_REVIEW
            req.technician = None
            req.assigned_at = None
            req.started_at = None
            req.status = to_status
            req.save()
            if at is not None:
                ServiceRequest.objects.filter(pk=req.pk).update(updated_at=at)
                req.updated_at = at

            _create_history(
                req,
                from_status=from_status,
                to_status=to_status,
                changed_by=requester,
                note=clean_reason,
                at=at,
            )

            for admin_user in User.objects.filter(role=User.Role.ADMIN, is_active=True):
                _create_notification(
                    admin_user,
                    request_obj=req,
                    title=f"Request {req.reference_no} reopened (needs reassignment)",
                    message=(
                        f"Requester {requester_label} reopened request {req.reference_no} "
                        f"({req.title}) and the previous technician is inactive. "
                        f"Please reassign: {clean_reason}"
                    ),
                    at=at,
                )

        return req


def update_submitted_request(request_obj, actor, **fields):
    if request_obj is None or request_obj.pk is None:
        raise MissingRequirement("A saved service request is required.")
    if actor is None or not getattr(actor, "is_authenticated", False) or not actor.is_active:
        raise NotAllowed("An active authenticated user is required.")

    with transaction.atomic():
        req = _lock_request(request_obj.pk)
        if actor.role != User.Role.REQUESTER or req.requester_id != actor.id:
            raise NotAllowed("Only the owning requester may edit this request.")
        if req.status != ServiceRequest.Status.SUBMITTED:
            raise InvalidTransition(
                "A service request may only be edited while its status is 'submitted'."
            )

        category = fields.get("category", req.category)
        building = fields.get("building", req.building)
        room = fields["room"] if "room" in fields else req.room
        priority = fields.get("priority", req.priority)
        title = fields.get("title", req.title)
        description = fields.get("description", req.description)

        if category is None or not category.is_active:
            raise MissingRequirement("An active category is required.")
        if building is None or not building.is_active:
            raise MissingRequirement("An active building is required.")
        if room is not None:
            if not room.is_active:
                raise MissingRequirement("Selected room is not active.")
            if room.building_id != building.id:
                raise MissingRequirement(
                    "Selected room does not belong to the selected building."
                )
        if priority not in ServiceRequest.Priority.values:
            raise MissingRequirement(f"Invalid priority '{priority}'.")

        clean_title = (title or "").strip()
        clean_description = (description or "").strip()
        if not clean_title:
            raise MissingRequirement("Title is required.")
        if len(clean_title) > 120:
            raise MissingRequirement("Title must be at most 120 characters.")
        if not clean_description:
            raise MissingRequirement("Description is required.")

        req.category = category
        req.building = building
        req.room = room
        req.priority = priority
        req.title = clean_title
        req.description = clean_description
        req.save()
        return req


def validate_attachment_file(uploaded_file):
    if uploaded_file is None:
        raise FileInvalidError("An image file is required.")

    file_size = getattr(uploaded_file, "size", 0) or 0
    if file_size <= 0:
        raise FileInvalidError("Uploaded file is empty.")
    if file_size > MAX_ATTACHMENT_SIZE_BYTES:
        raise FileInvalidError("File size must not exceed 5 MB.")

    filename = getattr(uploaded_file, "name", "") or ""
    ext = Path(filename).suffix.lower()
    if ext not in ALLOWED_IMAGE_EXTENSIONS:
        raise FileInvalidError(
            "Allowed image extensions are .jpg, .jpeg, .png, and .webp."
        )

    try:
        uploaded_file.seek(0)
        with Image.open(uploaded_file) as img:
            img_format = (img.format or "").upper()
            img.verify()
        if img_format not in ALLOWED_PIL_FORMATS:
            raise FileInvalidError(
                "Image content must be a valid JPEG, PNG, or WebP file."
            )
        uploaded_file.seek(0)
        with Image.open(uploaded_file) as img_reload:
            img_reload.load()
        uploaded_file.seek(0)
    except FileInvalidError:
        raise
    except (
        UnidentifiedImageError,
        Image.DecompressionBombError,
        OSError,
        SyntaxError,
        ValueError,
    ) as exc:
        raise FileInvalidError("Uploaded file is not a valid image.") from exc


def add_attachment(request_obj, *, actor, uploaded_file, kind):
    if request_obj is None or request_obj.pk is None:
        raise MissingRequirement("A saved service request is required.")
    if actor is None or not getattr(actor, "is_authenticated", False) or not actor.is_active:
        raise NotAllowed("An active authenticated user is required.")
    if kind not in RequestAttachment.Kind.values:
        raise FileInvalidError(
            f"Invalid attachment kind '{kind}'. Allowed values: evidence, before, after."
        )

    validate_attachment_file(uploaded_file)

    with transaction.atomic():
        req = _lock_request(request_obj.pk)

        if actor.role == User.Role.REQUESTER and req.requester_id == actor.id:
            if kind != RequestAttachment.Kind.EVIDENCE:
                raise NotAllowed("Requesters may only upload 'evidence' attachments.")
            if req.status != ServiceRequest.Status.SUBMITTED:
                raise InvalidTransition(
                    "Evidence attachments may only be added while the request is submitted."
                )
        elif actor.role == User.Role.TECHNICIAN and req.technician_id == actor.id:
            if kind not in (
                RequestAttachment.Kind.BEFORE,
                RequestAttachment.Kind.AFTER,
            ):
                raise NotAllowed(
                    "Technicians may only upload 'before' or 'after' attachments."
                )
            if req.status != ServiceRequest.Status.IN_PROGRESS:
                raise InvalidTransition(
                    "Technician attachments may only be added while the request is in progress."
                )
        elif actor.role == User.Role.ADMIN:
            if req.status in TERMINAL_STATUSES:
                raise InvalidTransition(
                    f"Attachments cannot be uploaded while the request status is '{req.status}'."
                )
        else:
            raise NotAllowed(
                "You do not have permission to upload attachments for this request."
            )

        existing_count = RequestAttachment.objects.filter(
            request=req, kind=kind
        ).count()
        if existing_count >= MAX_ATTACHMENTS_PER_KIND:
            raise FileInvalidError(
                f"Maximum of {MAX_ATTACHMENTS_PER_KIND} '{kind}' attachments allowed per request."
            )

        return RequestAttachment.objects.create(
            request=req,
            file=uploaded_file,
            kind=kind,
            uploaded_by=actor,
        )


upload_attachment = add_attachment


def delete_attachment(user, attachment):
    if attachment is None or attachment.pk is None:
        raise MissingRequirement("A saved attachment is required.")
    if user is None or not getattr(user, "is_authenticated", False) or not user.is_active:
        raise NotAllowed("An active authenticated user is required.")

    with transaction.atomic():
        req = _lock_request(attachment.request_id)
        att = RequestAttachment.objects.filter(pk=attachment.pk, request=req).first()
        if att is None:
            raise MissingRequirement("Attachment no longer exists.")

        if user.role == User.Role.REQUESTER:
            if req.requester_id != user.id or att.kind != RequestAttachment.Kind.EVIDENCE:
                raise NotAllowed(
                    "Requesters may only delete their own request's 'evidence' attachments."
                )
            if req.status != ServiceRequest.Status.SUBMITTED:
                raise InvalidTransition(
                    "Evidence attachments may only be deleted while the request is submitted."
                )
        elif user.role == User.Role.TECHNICIAN:
            if req.technician_id != user.id or att.kind not in (
                RequestAttachment.Kind.BEFORE,
                RequestAttachment.Kind.AFTER,
            ):
                raise NotAllowed(
                    "Technicians may only delete 'before' or 'after' attachments on assigned jobs."
                )
            if req.status != ServiceRequest.Status.IN_PROGRESS:
                raise InvalidTransition(
                    "Technician attachments may only be deleted while the request is in progress."
                )
        elif user.role == User.Role.ADMIN:
            if req.status in TERMINAL_STATUSES:
                raise InvalidTransition(
                    f"Attachments cannot be deleted while the request status is '{req.status}'."
                )
            if (
                req.status == ServiceRequest.Status.COMPLETED
                and att.kind == RequestAttachment.Kind.AFTER
            ):
                after_count = RequestAttachment.objects.filter(
                    request=req, kind=RequestAttachment.Kind.AFTER
                ).count()
                if after_count <= 1:
                    raise MissingRequirement(
                        "Cannot delete the sole 'after' photo on a completed request."
                    )
        else:
            raise NotAllowed("You do not have permission to delete this attachment.")

        storage = att.file.storage if att.file else None
        file_name = att.file.name if att.file else ""
        att.delete()
        if storage is not None and file_name:
            transaction.on_commit(lambda s=storage, n=file_name: s.delete(n))


def add_worklog(request_obj, *, actor, notes):
    if request_obj is None or request_obj.pk is None:
        raise MissingRequirement("A saved service request is required.")
    if actor is None or not getattr(actor, "is_authenticated", False) or not actor.is_active:
        raise NotAllowed("An active authenticated user is required.")

    clean_notes = (notes or "").strip()
    if not clean_notes:
        raise MissingRequirement("Work log notes are required.")

    with transaction.atomic():
        req = _lock_request(request_obj.pk)
        if actor.role != User.Role.TECHNICIAN or req.technician_id != actor.id:
            raise NotAllowed(
                "Only the assigned technician may record work logs on this request."
            )
        if req.status != ServiceRequest.Status.IN_PROGRESS:
            raise InvalidTransition(
                "Work logs may only be recorded while the request is in progress."
            )
        return WorkLog.objects.create(
            request=req,
            technician=actor,
            notes=clean_notes,
        )


def update_worklog(user, worklog, notes):
    if worklog is None or worklog.pk is None:
        raise MissingRequirement("A saved work log is required.")
    if user is None or not getattr(user, "is_authenticated", False) or not user.is_active:
        raise NotAllowed("An active authenticated user is required.")

    clean_notes = (notes or "").strip()
    if not clean_notes:
        raise MissingRequirement(
            "Work log notes are required.",
            details={"notes": ["Work log notes are required."]},
        )

    with transaction.atomic():
        req = _lock_request(worklog.request_id)
        log = WorkLog.objects.select_related("technician").filter(
            pk=worklog.pk, request=req
        ).first()
        if log is None:
            raise MissingRequirement("Work log no longer exists.")

        if user.role == User.Role.TECHNICIAN:
            if req.technician_id != user.id or log.technician_id != user.id:
                raise NotAllowed("Only the authoring assigned technician may edit this work log.")
            if req.status != ServiceRequest.Status.IN_PROGRESS:
                raise InvalidTransition(
                    "Work logs may only be edited while the request is in progress."
                )
        elif user.role == User.Role.ADMIN:
            if req.status in TERMINAL_STATUSES:
                raise InvalidTransition(
                    f"Work logs cannot be edited while the request status is '{req.status}'."
                )
        else:
            raise NotAllowed("You do not have permission to edit this work log.")

        log.notes = clean_notes
        log.save(update_fields=["notes"])
        return log


def delete_worklog(user, worklog):
    if worklog is None or worklog.pk is None:
        raise MissingRequirement("A saved work log is required.")
    if user is None or not getattr(user, "is_authenticated", False) or not user.is_active:
        raise NotAllowed("An active authenticated user is required.")

    with transaction.atomic():
        req = _lock_request(worklog.request_id)
        log = WorkLog.objects.filter(pk=worklog.pk, request=req).first()
        if log is None:
            raise MissingRequirement("Work log no longer exists.")

        if user.role == User.Role.TECHNICIAN:
            if req.technician_id != user.id or log.technician_id != user.id:
                raise NotAllowed(
                    "Only the authoring assigned technician may delete this work log."
                )
            if req.status != ServiceRequest.Status.IN_PROGRESS:
                raise InvalidTransition(
                    "Work logs may only be deleted while the request is in progress."
                )
        elif user.role == User.Role.ADMIN:
            if req.status in TERMINAL_STATUSES:
                raise InvalidTransition(
                    f"Work logs cannot be deleted while the request status is '{req.status}'."
                )
        else:
            raise NotAllowed("You do not have permission to delete this work log.")

        log.delete()


def _validate_comment_body(body):
    clean_body = (body or "").strip()
    if not clean_body:
        raise MissingRequirement(
            "Comment body is required.",
            details={"body": ["Comment body is required."]},
        )
    if len(clean_body) > MAX_COMMENT_LENGTH:
        raise MissingRequirement(
            f"Comment must be at most {MAX_COMMENT_LENGTH} characters.",
            details={
                "body": [f"Comment must be at most {MAX_COMMENT_LENGTH} characters."]
            },
        )
    return clean_body


def _can_participate_in_comments(user, req):
    if user.role == User.Role.ADMIN:
        return True
    if user.role == User.Role.REQUESTER and req.requester_id == user.id:
        return True
    if user.role == User.Role.TECHNICIAN and req.technician_id == user.id:
        return True
    return False


def create_comment(user, request_obj, body, *, at=None):
    if request_obj is None or request_obj.pk is None:
        raise MissingRequirement("A saved service request is required.")
    if user is None or not getattr(user, "is_authenticated", False) or not user.is_active:
        raise NotAllowed("An active authenticated user is required.")

    clean_body = _validate_comment_body(body)

    with transaction.atomic():
        req = _lock_request(request_obj.pk)
        if not _can_participate_in_comments(user, req):
            raise NotAllowed("You do not have permission to comment on this request.")
        if req.status in TERMINAL_STATUSES:
            raise InvalidTransition(
                f"Comments cannot be added while the request status is '{req.status}'."
            )

        comment = RequestComment.objects.create(
            request=req,
            author=user,
            body=clean_body,
        )
        if at is not None:
            RequestComment.objects.filter(pk=comment.pk).update(
                created_at=at,
                updated_at=at,
            )
            comment.created_at = at
            comment.updated_at = at
        elif comment.updated_at != comment.created_at:
            RequestComment.objects.filter(pk=comment.pk).update(
                updated_at=comment.created_at,
            )
            comment.updated_at = comment.created_at

        recipients = []
        if user.role == User.Role.REQUESTER:
            if req.technician is not None and req.technician.is_active:
                recipients.append(req.technician)
            recipients.extend(User.objects.filter(role=User.Role.ADMIN, is_active=True))
        elif user.role == User.Role.TECHNICIAN:
            if req.requester is not None and req.requester.is_active:
                recipients.append(req.requester)
            recipients.extend(User.objects.filter(role=User.Role.ADMIN, is_active=True))
        elif user.role == User.Role.ADMIN:
            if req.requester is not None and req.requester.is_active:
                recipients.append(req.requester)
            if req.technician is not None and req.technician.is_active:
                recipients.append(req.technician)

        author_label = user.get_full_name().strip() or user.email
        preview = clean_body if len(clean_body) <= 120 else f"{clean_body[:117]}..."
        notified_ids = {user.id}
        for recipient in recipients:
            if recipient.id in notified_ids:
                continue
            notified_ids.add(recipient.id)
            _create_notification(
                recipient,
                request_obj=req,
                title=f"New comment on {req.reference_no}",
                message=f"{author_label} commented on {req.reference_no}: {preview}",
                at=at,
            )

        return comment


def update_comment(user, comment, body):
    if comment is None or comment.pk is None:
        raise MissingRequirement("A saved comment is required.")
    if user is None or not getattr(user, "is_authenticated", False) or not user.is_active:
        raise NotAllowed("An active authenticated user is required.")

    clean_body = _validate_comment_body(body)

    with transaction.atomic():
        req = _lock_request(comment.request_id)
        target = (
            RequestComment.objects.select_related("author")
            .filter(pk=comment.pk, request=req)
            .first()
        )
        if target is None:
            raise MissingRequirement("Comment no longer exists.")
        if target.author_id != user.id:
            raise NotAllowed("Only the comment author may edit this comment.")
        if req.status in TERMINAL_STATUSES:
            raise InvalidTransition(
                f"Comments cannot be edited while the request status is '{req.status}'."
            )
        target.body = clean_body
        target.save(update_fields=["body", "updated_at"])
        return target


def delete_comment(user, comment):
    if comment is None or comment.pk is None:
        raise MissingRequirement("A saved comment is required.")
    if user is None or not getattr(user, "is_authenticated", False) or not user.is_active:
        raise NotAllowed("An active authenticated user is required.")

    with transaction.atomic():
        req = _lock_request(comment.request_id)
        target = RequestComment.objects.filter(pk=comment.pk, request=req).first()
        if target is None:
            raise MissingRequirement("Comment no longer exists.")

        if user.role == User.Role.ADMIN:
            if req.status == ServiceRequest.Status.CLOSED:
                raise InvalidTransition(
                    "Comments cannot be deleted while the request status is 'closed'."
                )
        elif target.author_id == user.id:
            if req.status in TERMINAL_STATUSES:
                raise InvalidTransition(
                    f"Comments cannot be deleted while the request status is '{req.status}'."
                )
        else:
            raise NotAllowed("You do not have permission to delete this comment.")

        target.delete()
