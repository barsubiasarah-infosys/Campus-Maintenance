from django.urls import path

from dashboard.views import (
    ComingSoonView,
    DashboardView,
    ReportsView,
    RequestAssignActionView,
    RequestCloseActionView,
    RequestDetailView,
    RequestListView,
    RequestReviewActionView,
    RequestSetPriorityActionView,
    TechniciansView,
    WebLoginView,
    WebLogoutView,
)

app_name = "dashboard"

urlpatterns = [
    path("", DashboardView.as_view(), name="home"),
    path("login/", WebLoginView.as_view(), name="login"),
    path("logout/", WebLogoutView.as_view(), name="logout"),
    path("requests/", RequestListView.as_view(), name="requests"),
    path("requests/<int:pk>/", RequestDetailView.as_view(), name="request-detail"),
    path(
        "requests/<int:pk>/actions/review/",
        RequestReviewActionView.as_view(),
        name="request-action-review",
    ),
    path(
        "requests/<int:pk>/actions/assign/",
        RequestAssignActionView.as_view(),
        name="request-action-assign",
    ),
    path(
        "requests/<int:pk>/actions/set-priority/",
        RequestSetPriorityActionView.as_view(),
        name="request-action-set-priority",
    ),
    path(
        "requests/<int:pk>/actions/close/",
        RequestCloseActionView.as_view(),
        name="request-action-close",
    ),
    path("technicians/", TechniciansView.as_view(), name="technicians"),
    path("reports/", ReportsView.as_view(), name="reports"),
    path(
        "master-data/",
        ComingSoonView.as_view(
            page_title="Master data",
            nav_key="master-data",
            section_description="Buildings, rooms, and maintenance categories management will appear here.",
        ),
        name="master-data",
    ),
    path(
        "users/",
        ComingSoonView.as_view(
            page_title="Users",
            nav_key="users",
            section_description="User account management, role assignment, and password resets will appear here.",
        ),
        name="users",
    ),
]
