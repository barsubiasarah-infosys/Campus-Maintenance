from django.conf import settings
from django.contrib.auth.views import redirect_to_login
from django.shortcuts import render

from accounts.models import User


class AdminRequiredMixin:
    """Restrict web views to authenticated administrator accounts."""

    def dispatch(self, request, *args, **kwargs):
        if not request.user.is_authenticated:
            return redirect_to_login(
                request.get_full_path(),
                login_url=settings.LOGIN_URL,
                redirect_field_name="next",
            )
        if getattr(request.user, "role", None) != User.Role.ADMIN:
            return render(
                request,
                "dashboard/forbidden.html",
                {"page_title": "Administrators only"},
                status=403,
            )
        return super().dispatch(request, *args, **kwargs)
