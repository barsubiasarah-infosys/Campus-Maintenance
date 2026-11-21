from django.urls import path

from dashboard.views import (
    ComingSoonView,
    DashboardView,
    RequestListView,
    WebLoginView,
    WebLogoutView,
)

app_name = "dashboard"

urlpatterns = [
    path("", DashboardView.as_view(), name="home"),
    path("login/", WebLoginView.as_view(), name="login"),
    path("logout/", WebLogoutView.as_view(), name="logout"),
    path("requests/", RequestListView.as_view(), name="requests"),
    path(
        "requests/<int:pk>/",
        ComingSoonView.as_view(
            page_title="Request detail",
            nav_key="requests",
            section_description="Request summary, photos, timeline, work logs, and admin workflow actions will appear here.",
        ),
        name="request-detail",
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
