from django.urls import path

from dashboard.views import (
    ComingSoonView,
    DashboardView,
    RequestAssignActionView,
    RequestCloseActionView,
    RequestDetailView,
    RequestListView,
    RequestReviewActionView,
    RequestSetPriorityActionView,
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
    path(
        "technicians/",
        ComingSoonView.as_view(
            page_title="Technicians",
            nav_key="technicians",
            section_description="Active technician directory and workload breakdown will appear here.",
        ),
        name="technicians",
    ),
    path(
        "reports/",
        ComingSoonView.as_view(
            page_title="Reports",
            nav_key="reports",
            section_description="Date-range reports, turnaround metrics, and CSV exports will appear here.",
        ),
        name="reports",
    ),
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
