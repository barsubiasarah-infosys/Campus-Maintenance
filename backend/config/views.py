from django.db import DatabaseError
from drf_spectacular.utils import OpenApiResponse, extend_schema
from rest_framework import serializers, status
from rest_framework.permissions import AllowAny
from rest_framework.response import Response
from rest_framework.views import APIView

from accounts.models import User


def _ping_database():
    User.objects.exists()


class HealthStatusSerializer(serializers.Serializer):
    status = serializers.CharField()
    database = serializers.CharField()


class HealthCheckView(APIView):
    authentication_classes = []
    permission_classes = [AllowAny]
    throttle_classes = []

    @extend_schema(
        tags=["Auth"],
        summary="Unauthenticated service and database health check",
        responses={
            200: HealthStatusSerializer,
            503: OpenApiResponse(
                response=HealthStatusSerializer,
                description="Database unavailable.",
            ),
        },
    )
    def get(self, request):
        try:
            _ping_database()
        except (DatabaseError, Exception):
            return Response(
                {"status": "error", "database": "unavailable"},
                status=status.HTTP_503_SERVICE_UNAVAILABLE,
            )

        return Response(
            {"status": "ok", "database": "ok"},
            status=status.HTTP_200_OK,
        )
