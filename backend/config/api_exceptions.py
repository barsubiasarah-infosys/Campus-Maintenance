from django.core.exceptions import ObjectDoesNotExist, PermissionDenied as DjangoPermissionDenied
from django.http import Http404
from rest_framework import status
from rest_framework.exceptions import (
    APIException,
    AuthenticationFailed,
    MethodNotAllowed,
    NotAuthenticated,
    NotFound,
    ParseError,
    PermissionDenied,
    Throttled,
    UnsupportedMediaType,
    ValidationError,
)
from rest_framework.response import Response

from maintenance.services import DomainError


class TokenExpiredError(AuthenticationFailed):
    default_detail = "Authentication token has expired."
    default_code = "token_expired"


def _first_message(detail, fallback):
    if isinstance(detail, str) and detail.strip():
        return detail.strip()
    if isinstance(detail, list) and detail:
        return _first_message(detail[0], fallback)
    if isinstance(detail, dict) and detail:
        for val in detail.values():
            msg = _first_message(val, "")
            if msg:
                return msg
    return fallback


def _normalize_details(detail):
    if isinstance(detail, dict):
        return {
            str(k): (
                [str(item) for item in v]
                if isinstance(v, list)
                else _normalize_details(v)
                if isinstance(v, dict)
                else [str(v)]
            )
            for k, v in detail.items()
        }
    if isinstance(detail, list):
        return {"non_field_errors": [str(item) for item in detail]}
    return {}


def custom_exception_handler(exc, context):
    from rest_framework.views import (
        exception_handler as drf_exception_handler,
        set_rollback,
    )

    if isinstance(exc, DomainError):
        set_rollback()
        return Response(
            {
                "error": {
                    "code": exc.code,
                    "message": exc.message,
                    "details": exc.details or {},
                }
            },
            status=exc.http_status,
        )

    if isinstance(exc, (Http404, ObjectDoesNotExist)):
        set_rollback()
        return Response(
            {
                "error": {
                    "code": "not_found",
                    "message": "Resource not found.",
                    "details": {},
                }
            },
            status=status.HTTP_404_NOT_FOUND,
        )

    if isinstance(exc, DjangoPermissionDenied):
        set_rollback()
        return Response(
            {
                "error": {
                    "code": "permission_denied",
                    "message": "You do not have permission to perform this action.",
                    "details": {},
                }
            },
            status=status.HTTP_403_FORBIDDEN,
        )

    response = drf_exception_handler(exc, context)
    if response is None:
        return None

    if isinstance(exc, TokenExpiredError):
        code = "token_expired"
        http_status = status.HTTP_401_UNAUTHORIZED
        message = _first_message(exc.detail, "Authentication token has expired.")
        details = {}
    elif isinstance(exc, (AuthenticationFailed, NotAuthenticated)):
        code = "auth_failed"
        http_status = status.HTTP_401_UNAUTHORIZED
        message = _first_message(
            exc.detail,
            "Authentication credentials were not provided or are invalid.",
        )
        details = {}
    elif isinstance(exc, PermissionDenied):
        code = "permission_denied"
        http_status = status.HTTP_403_FORBIDDEN
        message = _first_message(
            exc.detail,
            "You do not have permission to perform this action.",
        )
        details = {}
    elif isinstance(exc, NotFound):
        code = "not_found"
        http_status = status.HTTP_404_NOT_FOUND
        message = _first_message(exc.detail, "Resource not found.")
        details = {}
    elif isinstance(exc, Throttled):
        code = "throttled"
        http_status = status.HTTP_429_TOO_MANY_REQUESTS
        message = "Too many requests. Please try again later."
        details = {"wait_seconds": exc.wait} if exc.wait is not None else {}
    elif isinstance(exc, ValidationError):
        detail_codes = exc.get_codes()
        is_file_invalid = False
        if isinstance(detail_codes, dict):
            flat_codes = []
            for v in detail_codes.values():
                if isinstance(v, list):
                    flat_codes.extend(str(c) for c in v)
                else:
                    flat_codes.append(str(v))
            is_file_invalid = "file_invalid" in flat_codes
        elif isinstance(detail_codes, list):
            is_file_invalid = "file_invalid" in [str(c) for c in detail_codes]
        code = "file_invalid" if is_file_invalid else "validation_error"
        http_status = status.HTTP_400_BAD_REQUEST
        details = _normalize_details(response.data)
        message = _first_message(response.data, "Invalid input.")
    elif isinstance(exc, (ParseError, UnsupportedMediaType, MethodNotAllowed, APIException)):
        code = getattr(exc, "default_code", "validation_error")
        if code not in {
            "validation_error",
            "auth_failed",
            "token_expired",
            "permission_denied",
            "not_found",
            "invalid_transition",
            "file_invalid",
            "throttled",
        }:
            code = "validation_error"
        http_status = response.status_code
        message = _first_message(exc.detail, "Request could not be processed.")
        details = {}
    else:
        code = "validation_error"
        http_status = response.status_code
        message = "Request could not be processed."
        details = {}

    response.status_code = http_status
    response.data = {
        "error": {
            "code": code,
            "message": message,
            "details": details,
        }
    }
    return response
