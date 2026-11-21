from django.conf import settings
from django.contrib.auth.password_validation import validate_password
from django.core.exceptions import ValidationError as DjangoValidationError
from django.db import transaction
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


def change_user_password(user, *, old_password, new_password):
    if not user.check_password(old_password):
        raise ValidationError({"old_password": ["Current password is incorrect."]})

    try:
        validate_password(new_password, user=user)
    except DjangoValidationError as exc:
        raise ValidationError({"new_password": list(exc.messages)})

    with transaction.atomic():
        user.set_password(new_password)
        user.save(update_fields=["password"])
        token, expires_at = issue_token(user)

    return token, expires_at
