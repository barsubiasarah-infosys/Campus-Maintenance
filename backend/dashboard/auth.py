import hashlib

from django.conf import settings
from django.core.cache import cache
from django.utils.http import url_has_allowed_host_and_scheme

LOCKOUT_THRESHOLD = 5
FAIL_WINDOW_SECONDS = 10 * 60
LOCKOUT_DURATION_SECONDS = 5 * 60

GENERIC_LOGIN_ERROR = "Invalid email or password."
LOCKOUT_ERROR = "Too many attempts. Please try again in a few minutes."
NON_ADMIN_ERROR = "This site is for administrators. Please use the CampusFix mobile app."


def normalize_email(email: str) -> str:
    return (email or "").strip().lower()


def get_client_ip(request) -> str:
    return request.META.get("REMOTE_ADDR") or "unknown"


def get_lockout_keys(ip: str, normalized_email: str) -> tuple[str, str]:
    email_digest = hashlib.sha256(normalized_email.encode("utf-8")).hexdigest()
    fail_key = f"web_login_fail:{ip}:{email_digest}"
    lock_key = f"web_login_lock:{ip}:{email_digest}"
    return fail_key, lock_key


def is_locked_out(ip: str, normalized_email: str) -> bool:
    _, lock_key = get_lockout_keys(ip, normalized_email)
    return bool(cache.get(lock_key))


def record_login_failure(ip: str, normalized_email: str) -> bool:
    fail_key, lock_key = get_lockout_keys(ip, normalized_email)
    if cache.add(fail_key, 1, timeout=FAIL_WINDOW_SECONDS):
        count = 1
    else:
        try:
            count = cache.incr(fail_key)
        except ValueError:
            cache.set(fail_key, 1, timeout=FAIL_WINDOW_SECONDS)
            count = 1

    if count >= LOCKOUT_THRESHOLD:
        cache.set(lock_key, 1, timeout=LOCKOUT_DURATION_SECONDS)
        cache.delete(fail_key)
        return True
    return False


def clear_login_failures(ip: str, normalized_email: str) -> None:
    fail_key, lock_key = get_lockout_keys(ip, normalized_email)
    cache.delete_many([fail_key, lock_key])


def get_safe_next_url(request, candidate: str | None) -> str:
    raw = (candidate or "").strip()
    if (
        raw
        and raw.startswith("/")
        and not raw.startswith("//")
        and not raw.startswith("/\\")
        and url_has_allowed_host_and_scheme(
            url=raw,
            allowed_hosts={request.get_host()},
            require_https=request.is_secure(),
        )
    ):
        return raw
    return settings.LOGIN_REDIRECT_URL
