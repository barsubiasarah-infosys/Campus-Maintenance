from django.conf import settings
from django.utils import timezone
from rest_framework.authentication import TokenAuthentication
from rest_framework.exceptions import AuthenticationFailed

from config.api_exceptions import TokenExpiredError


class ExpiringTokenAuthentication(TokenAuthentication):
    def authenticate_credentials(self, key):
        model = self.get_model()
        try:
            token = model.objects.select_related("user").get(key=key)
        except model.DoesNotExist:
            raise AuthenticationFailed("Invalid token.")

        if not token.user.is_active:
            token.delete()
            raise AuthenticationFailed("User account is inactive.")

        expires_at = token.created + settings.TOKEN_TTL
        if timezone.now() >= expires_at:
            token.delete()
            raise TokenExpiredError("Authentication token has expired.")

        return (token.user, token)
