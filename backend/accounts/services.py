from django.conf import settings
from django.contrib.auth.password_validation import validate_password
from django.core.exceptions import ValidationError as DjangoValidationError
from django.db import IntegrityError, transaction
from django.utils import timezone
from rest_framework.authtoken.models import Token
from rest_framework.exceptions import AuthenticationFailed, ValidationError

from accounts.models import User

GENERIC_LOGIN_ERROR = "Invalid email or password."


def issue_token(user):
    with transaction.atomic():
        Token.objects.filter(user=user).delete()
        token = Token.objects.create(user=user)
    expires_at = token.created + settings.TOKEN_TTL
    return token, expires_at


def authenticate_for_api(email, password):
    normalized_email = User.objects.normalize_email(email)
    if not normalized_email or not password:
        raise AuthenticationFailed(GENERIC_LOGIN_ERROR)

    user = User.objects.filter(email__iexact=normalized_email).first()
    if user is None:
        raise AuthenticationFailed(GENERIC_LOGIN_ERROR)

    if not user.check_password(password) or not user.is_active:
        raise AuthenticationFailed(GENERIC_LOGIN_ERROR)

    user.last_login = timezone.now()
    user.save(update_fields=["last_login"])

    token, expires_at = issue_token(user)
    return user, token, expires_at


def change_user_password(user, *, old_password, new_password, confirm_password=None):
    errors = {}
    if not user.check_password(old_password):
        errors["old_password"] = ["Current password is incorrect."]

    if confirm_password is not None and new_password != confirm_password:
        errors["confirm_password"] = ["Passwords do not match."]

    try:
        validate_password(new_password, user=user)
    except DjangoValidationError as exc:
        errors["new_password"] = list(exc.messages)

    if errors:
        raise ValidationError(errors)

    with transaction.atomic():
        user.set_password(new_password)
        user.save(update_fields=["password"])
        token, expires_at = issue_token(user)

    return token, expires_at


def register_requester(*, email, password, confirm_password, first_name, last_name):
    normalized_email = User.objects.normalize_email(email)
    cleaned_first_name = first_name.strip()
    cleaned_last_name = last_name.strip()

    errors = {}
    if User.objects.filter(email__iexact=normalized_email).exists():
        errors["email"] = ["A user with that email already exists."]

    if password != confirm_password:
        errors["confirm_password"] = ["Passwords do not match."]

    candidate_user = User(
        email=normalized_email,
        first_name=cleaned_first_name,
        last_name=cleaned_last_name,
        role=User.Role.REQUESTER,
    )
    try:
        validate_password(password, user=candidate_user)
    except DjangoValidationError as exc:
        errors["password"] = list(exc.messages)

    if errors:
        raise ValidationError(errors)

    try:
        with transaction.atomic():
            user = User.objects.create_user(
                email=normalized_email,
                password=password,
                first_name=cleaned_first_name,
                last_name=cleaned_last_name,
                role=User.Role.REQUESTER,
                is_staff=False,
                is_superuser=False,
                is_active=True,
            )
            user.last_login = timezone.now()
            user.save(update_fields=["last_login"])
            token, expires_at = issue_token(user)
    except IntegrityError:
        raise ValidationError({"email": ["A user with that email already exists."]})

    return user, token, expires_at
