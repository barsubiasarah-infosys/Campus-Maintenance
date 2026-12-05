from django.db.models import Count, Q
from django.utils import timezone
from drf_spectacular.utils import OpenApiExample, OpenApiResponse, extend_schema
from rest_framework import generics, status
from rest_framework.permissions import AllowAny, IsAuthenticated
from rest_framework.response import Response
from rest_framework.views import APIView

from accounts.models import User
from accounts.permissions import IsAdminRole
from accounts.serializers import (
    ChangePasswordSerializer,
    LoginResponseSerializer,
    LoginSerializer,
    RegisterSerializer,
    TechnicianWorkloadSerializer,
    TokenResponseSerializer,
    UserMeSerializer,
)
from accounts.services import (
    authenticate_for_api,
    change_user_password,
    register_requester,
)
from accounts.throttles import LoginRateThrottle, RegisterRateThrottle
from maintenance.models import ServiceRequest


class LoginView(APIView):
    authentication_classes = []
    permission_classes = [AllowAny]
    throttle_classes = [LoginRateThrottle]

    @extend_schema(
        tags=["Auth"],
        summary="Authenticate with email and password",
        request=LoginSerializer,
        responses={
            200: LoginResponseSerializer,
            401: OpenApiResponse(description="Invalid email or password (`auth_failed`)."),
            429: OpenApiResponse(description="Too many login attempts (`throttled`)."),
        },
        examples=[
            OpenApiExample(
                "LoginRequest",
                value={"email": "requester1@campusfix.test", "password": "your-demo-password"},
                request_only=True,
            ),
            OpenApiExample(
                "LoginSuccess",
                value={
                    "token": "9944b09199c62bcf9418ad846dd0e4bbdfc6ee4b",
                    "expires_at": "2026-11-23T16:30:00+08:00",
                    "user": {
                        "id": 4,
                        "email": "requester1@campusfix.test",
                        "first_name": "Andrea",
                        "last_name": "Cruz",
                        "role": "requester",
                        "phone": "09171000004",
                        "department": "College of Science",
                    },
                },
                response_only=True,
                status_codes=["200"],
            ),
            OpenApiExample(
                "LoginFailed",
                value={
                    "error": {
                        "code": "auth_failed",
                        "message": "Invalid email or password.",
                        "details": {},
                    }
                },
                response_only=True,
                status_codes=["401"],
            ),
        ],
    )
    def post(self, request):
        serializer = LoginSerializer(data=request.data)
        serializer.is_valid(raise_exception=True)
        user, token, expires_at = authenticate_for_api(
            email=serializer.validated_data["email"],
            password=serializer.validated_data["password"],
        )
        return Response(
            {
                "token": token.key,
                "expires_at": expires_at,
                "user": UserMeSerializer(user).data,
            },
            status=status.HTTP_200_OK,
        )


class RegisterView(APIView):
    authentication_classes = []
    permission_classes = [AllowAny]
    throttle_classes = [RegisterRateThrottle]

    @extend_schema(
        tags=["Auth"],
        summary="Register a new requester account",
        request=RegisterSerializer,
        responses={
            201: LoginResponseSerializer,
            400: OpenApiResponse(
                description="Invalid or conflicting registration data (`validation_error`)."
            ),
            429: OpenApiResponse(
                description="Too many registration attempts (`throttled`)."
            ),
        },
        examples=[
            OpenApiExample(
                "RegisterRequest",
                value={
                    "first_name": "Elena",
                    "last_name": "Ramos",
                    "email": "elena.ramos@campusfix.test",
                    "password": "CampusFix2026!",
                    "confirm_password": "CampusFix2026!",
                },
                request_only=True,
            ),
            OpenApiExample(
                "RegisterSuccess",
                value={
                    "token": "9944b09199c62bcf9418ad846dd0e4bbdfc6ee4b",
                    "expires_at": "2026-11-23T16:30:00+08:00",
                    "user": {
                        "id": 12,
                        "email": "elena.ramos@campusfix.test",
                        "first_name": "Elena",
                        "last_name": "Ramos",
                        "role": "requester",
                        "phone": "",
                        "department": "",
                    },
                },
                response_only=True,
                status_codes=["201"],
            ),
        ],
    )
    def post(self, request):
        serializer = RegisterSerializer(data=request.data)
        serializer.is_valid(raise_exception=True)
        user, token, expires_at = register_requester(
            email=serializer.validated_data["email"],
            password=serializer.validated_data["password"],
            confirm_password=serializer.validated_data["confirm_password"],
            first_name=serializer.validated_data["first_name"],
            last_name=serializer.validated_data["last_name"],
        )
        return Response(
            {
                "token": token.key,
                "expires_at": expires_at,
                "user": UserMeSerializer(user).data,
            },
            status=status.HTTP_201_CREATED,
        )


class LogoutView(APIView):
    permission_classes = [IsAuthenticated]

    @extend_schema(
        tags=["Auth"],
        summary="Log out and delete the current token",
        request=None,
        responses={204: OpenApiResponse(description="Token deleted.")},
    )
    def post(self, request):
        if request.auth is not None:
            request.auth.delete()
        return Response(status=status.HTTP_204_NO_CONTENT)


class MeView(APIView):
    permission_classes = [IsAuthenticated]

    @extend_schema(
        tags=["Auth"],
        summary="Retrieve current user profile",
        responses={200: UserMeSerializer},
    )
    def get(self, request):
        return Response(UserMeSerializer(request.user).data)

    @extend_schema(
        tags=["Auth"],
        summary="Update current user profile (name, phone, department)",
        request=UserMeSerializer,
        responses={200: UserMeSerializer},
    )
    def patch(self, request):
        serializer = UserMeSerializer(
            request.user,
            data=request.data,
            partial=True,
        )
        serializer.is_valid(raise_exception=True)
        serializer.save()
        return Response(serializer.data)


class ChangePasswordView(APIView):
    permission_classes = [IsAuthenticated]

    @extend_schema(
        tags=["Auth"],
        summary="Change password and rotate authentication token",
        request=ChangePasswordSerializer,
        responses={200: TokenResponseSerializer},
    )
    def post(self, request):
        serializer = ChangePasswordSerializer(data=request.data)
        serializer.is_valid(raise_exception=True)
        token, expires_at = change_user_password(
            request.user,
            old_password=serializer.validated_data["old_password"],
            new_password=serializer.validated_data["new_password"],
            confirm_password=serializer.validated_data["confirm_password"],
        )
        return Response(
            {
                "token": token.key,
                "expires_at": expires_at,
            },
            status=status.HTTP_200_OK,
        )


@extend_schema(
    tags=["Technicians"],
    summary="List active technicians with workload counts (admin only)",
)
class TechnicianListView(generics.ListAPIView):
    permission_classes = [IsAuthenticated, IsAdminRole]
    serializer_class = TechnicianWorkloadSerializer
    pagination_class = None

    def get_queryset(self):
        local_now = timezone.localtime(timezone.now())
        month_start = local_now.replace(
            day=1, hour=0, minute=0, second=0, microsecond=0
        )
        return (
            User.objects.filter(role=User.Role.TECHNICIAN, is_active=True)
            .annotate(
                open_jobs=Count(
                    "assigned_requests",
                    filter=Q(
                        assigned_requests__status__in=[
                            ServiceRequest.Status.ASSIGNED,
                            ServiceRequest.Status.IN_PROGRESS,
                        ]
                    ),
                ),
                completed_this_month=Count(
                    "assigned_requests",
                    filter=Q(
                        assigned_requests__status__in=[
                            ServiceRequest.Status.COMPLETED,
                            ServiceRequest.Status.CLOSED,
                        ],
                        assigned_requests__completed_at__gte=month_start,
                    ),
                ),
            )
            .order_by("first_name", "last_name", "email")
        )
