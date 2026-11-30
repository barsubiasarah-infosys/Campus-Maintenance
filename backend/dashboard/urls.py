from django.urls import path

from dashboard.views import (
    BuildingCreateView,
    BuildingEditView,
    BuildingToggleActiveView,
    CategoryCreateView,
    CategoryEditView,
    CategoryToggleActiveView,
    DashboardView,
    MasterDataIndexView,
    ReportsView,
    RequestAssignActionView,
    RequestCloseActionView,
    RequestDetailView,
    RequestListView,
    RequestReviewActionView,
    RequestSetPriorityActionView,
    RoomCreateView,
    RoomEditView,
    RoomToggleActiveView,
    TechniciansView,
    UserCreateView,
    UserEditView,
    UserListView,
    UserSetPasswordView,
    UserToggleActiveView,
    WebLoginView,
    WebLogoutView,
    WebNotificationUnreadCountView,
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
    path("master-data/", MasterDataIndexView.as_view(), name="master-data"),
    path(
        "master-data/buildings/new/",
        BuildingCreateView.as_view(),
        name="building-create",
    ),
    path(
        "master-data/buildings/<int:pk>/edit/",
        BuildingEditView.as_view(),
        name="building-edit",
    ),
    path(
        "master-data/buildings/<int:pk>/toggle/",
        BuildingToggleActiveView.as_view(),
        name="building-toggle",
    ),
    path(
        "master-data/rooms/new/",
        RoomCreateView.as_view(),
        name="room-create",
    ),
    path(
        "master-data/rooms/<int:pk>/edit/",
        RoomEditView.as_view(),
        name="room-edit",
    ),
    path(
        "master-data/rooms/<int:pk>/toggle/",
        RoomToggleActiveView.as_view(),
        name="room-toggle",
    ),
    path(
        "master-data/categories/new/",
        CategoryCreateView.as_view(),
        name="category-create",
    ),
    path(
        "master-data/categories/<int:pk>/edit/",
        CategoryEditView.as_view(),
        name="category-edit",
    ),
    path(
        "master-data/categories/<int:pk>/toggle/",
        CategoryToggleActiveView.as_view(),
        name="category-toggle",
    ),
    path("users/", UserListView.as_view(), name="users"),
    path("users/new/", UserCreateView.as_view(), name="user-create"),
    path("users/<int:pk>/edit/", UserEditView.as_view(), name="user-edit"),
    path(
        "users/<int:pk>/toggle/",
        UserToggleActiveView.as_view(),
        name="user-toggle",
    ),
    path(
        "users/<int:pk>/password/",
        UserSetPasswordView.as_view(),
        name="user-password",
    ),
    path(
        "notifications/unread-count/",
        WebNotificationUnreadCountView.as_view(),
        name="notifications-unread-count",
    ),
]
