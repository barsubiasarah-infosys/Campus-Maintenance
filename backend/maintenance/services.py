from pathlib import Path

from django.contrib.auth import get_user_model
from django.db import IntegrityError, models, transaction
from django.utils import timezone
from PIL import Image, UnidentifiedImageError

from maintenance.models import (
    ReferenceCounter,
    RequestAttachment,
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
        )
        if at is not None:
            ServiceRequest.objects.filter(pk=req.pk).update(
                created_at=at,
                updated_at=at,
            )
            req.created_at = at
            req.updated_at = at
        notify_new_request(req, at=at)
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
        req.save(update_fields=["priority", "updated_at"])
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
            return ["review", "set_priority"]
        if status == ServiceRequest.Status.UNDER_REVIEW:
            return ["assign", "set_priority"]
        if status in (
            ServiceRequest.Status.ASSIGNED,
            ServiceRequest.Status.IN_PROGRESS,
        ):
            return ["set_priority"]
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
            return ["edit", "add_photo"]
        if status == ServiceRequest.Status.COMPLETED:
            return ["acknowledge"]
        return []

    return []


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
