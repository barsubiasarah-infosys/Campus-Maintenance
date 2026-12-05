from django.conf import settings
from django.urls import include, path, re_path
from drf_spectacular.utils import extend_schema
from drf_spectacular.views import SpectacularAPIView, SpectacularSwaggerView
from rest_framework.exceptions import NotFound
from rest_framework.permissions import AllowAny
from rest_framework.routers import DefaultRouter
from rest_framework.views import APIView

from accounts.views import (
    ChangePasswordView,
    LoginView,
    LogoutView,
    MeView,
    RegisterView,
    TechnicianListView,
)
from facilities.views import BuildingListView, CategoryListView, RoomListView
from maintenance.views import (
    ServiceRequestAttachmentDetailView,
    ServiceRequestAttachmentListCreateView,
    ServiceRequestCommentDetailView,
    ServiceRequestCommentListCreateView,
    ServiceRequestHistoryListView,
    ServiceRequestViewSet,
    ServiceRequestWorkLogDetailView,
    ServiceRequestWorkLogListCreateView,
)
from notifications.views import (
    NotificationClearReadView,
    NotificationDeleteView,
    NotificationListView,
    NotificationReadAllView,
    NotificationReadView,
    NotificationUnreadCountView,
)
from reports.views import (
    ByBuildingReportView,
    ByCategoryReportView,
    SummaryReportView,
    TurnaroundReportView,
    WorkloadReportView,
)

router = DefaultRouter()
router.register("requests", ServiceRequestViewSet, basename="service-request")


@extend_schema(exclude=True)
class APINotFoundView(APIView):
    authentication_classes = []
    permission_classes = [AllowAny]
    throttle_classes = []

    def initial(self, request, *args, **kwargs):
        super().initial(request, *args, **kwargs)
        raise NotFound("Endpoint not found.")


v1_urlpatterns = [
    path("auth/login/", LoginView.as_view(), name="api-auth-login"),
    path("auth/register/", RegisterView.as_view(), name="api-auth-register"),
    path("auth/logout/", LogoutView.as_view(), name="api-auth-logout"),
    path("auth/me/", MeView.as_view(), name="api-auth-me"),
    path(
        "auth/change-password/",
        ChangePasswordView.as_view(),
        name="api-auth-change-password",
    ),
    path("buildings/", BuildingListView.as_view(), name="api-buildings-list"),
    path("rooms/", RoomListView.as_view(), name="api-rooms-list"),
    path("categories/", CategoryListView.as_view(), name="api-categories-list"),
    path("technicians/", TechnicianListView.as_view(), name="api-technicians-list"),
    path(
        "notifications/",
        NotificationListView.as_view(),
        name="api-notifications-list",
    ),
    path(
        "notifications/read-all/",
        NotificationReadAllView.as_view(),
        name="api-notifications-read-all",
    ),
    path(
        "notifications/clear-read/",
        NotificationClearReadView.as_view(),
        name="api-notifications-clear-read",
    ),
    path(
        "notifications/unread-count/",
        NotificationUnreadCountView.as_view(),
        name="api-notifications-unread-count",
    ),
    path(
        "notifications/<int:pk>/read/",
        NotificationReadView.as_view(),
        name="api-notifications-read",
    ),
    path(
        "notifications/<int:pk>/",
        NotificationDeleteView.as_view(),
        name="api-notifications-delete",
    ),
    path(
        "reports/summary/",
        SummaryReportView.as_view(),
        name="api-reports-summary",
    ),
    path(
        "reports/workload/",
        WorkloadReportView.as_view(),
        name="api-reports-workload",
    ),
    path(
        "reports/turnaround/",
        TurnaroundReportView.as_view(),
        name="api-reports-turnaround",
    ),
    path(
        "reports/by-category/",
        ByCategoryReportView.as_view(),
        name="api-reports-by-category",
    ),
    path(
        "reports/by-building/",
        ByBuildingReportView.as_view(),
        name="api-reports-by-building",
    ),
    path(
        "requests/<int:id>/history/",
        ServiceRequestHistoryListView.as_view(),
        name="service-request-history",
    ),
    path(
        "requests/<int:id>/attachments/",
        ServiceRequestAttachmentListCreateView.as_view(),
        name="service-request-attachments",
    ),
    path(
        "requests/<int:id>/attachments/<int:att_id>/",
        ServiceRequestAttachmentDetailView.as_view(),
        name="service-request-attachment-detail",
    ),
    path(
        "requests/<int:id>/worklogs/",
        ServiceRequestWorkLogListCreateView.as_view(),
        name="service-request-worklogs",
    ),
    path(
        "requests/<int:id>/worklogs/<int:log_id>/",
        ServiceRequestWorkLogDetailView.as_view(),
        name="service-request-worklog-detail",
    ),
    path(
        "requests/<int:id>/comments/",
        ServiceRequestCommentListCreateView.as_view(),
        name="service-request-comments",
    ),
    path(
        "requests/<int:id>/comments/<int:comment_id>/",
        ServiceRequestCommentDetailView.as_view(),
        name="service-request-comment-detail",
    ),
    path("", include(router.urls)),
    re_path(r"^.*$", APINotFoundView.as_view(), name="api-v1-not-found"),
]


@extend_schema(exclude=True)
class SchemaView(SpectacularAPIView):
    def get(self, request, *args, **kwargs):
        response = super().get(request, *args, **kwargs)
        if settings.DEBUG:
            response["Cache-Control"] = "no-store"
        return response


urlpatterns = [
    path("api/v1/", include(v1_urlpatterns)),
    path("api/schema/", SchemaView.as_view(), name="api-schema"),
    path(
        "api/docs/",
        SpectacularSwaggerView.as_view(url_name="api-schema"),
        name="api-docs",
    ),
]
