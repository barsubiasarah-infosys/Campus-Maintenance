"""Template context processors for the dashboard."""

from notifications.models import Notification


def admin_unread_notifications(request):
    """Inject ``unread_notifications_count`` into every authenticated web view.

    Returns the count only for logged-in admin users; everyone else gets 0 so
    templates can safely reference the variable without an ``{% if %}`` guard.
    """
    user = getattr(request, "user", None)
    if not user or not getattr(user, "is_authenticated", False):
        return {"unread_notifications_count": 0}
    # Avoid importing User.Role at module level to keep the processor lean.
    if getattr(user, "role", None) != "admin":
        return {"unread_notifications_count": 0}
    count = Notification.objects.filter(user=user, is_read=False).count()
    return {"unread_notifications_count": count}
