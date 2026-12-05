from django.shortcuts import get_object_or_404
from drf_spectacular.utils import OpenApiResponse, extend_schema
from rest_framework import generics, status
from rest_framework.permissions import IsAuthenticated
from rest_framework.response import Response
from rest_framework.views import APIView

from notifications.models import Notification
from notifications.serializers import (
    ClearReadResponseSerializer,
    NotificationSerializer,
    UnreadCountSerializer,
)


@extend_schema(tags=["Notifications"], summary="List notifications for the current user")
class NotificationListView(generics.ListAPIView):
    permission_classes = [IsAuthenticated]
    serializer_class = NotificationSerializer

    def get_queryset(self):
        return (
            Notification.objects.filter(user=self.request.user)
            .select_related("request")
            .order_by("-created_at", "-id")
        )


class NotificationReadView(APIView):
    permission_classes = [IsAuthenticated]

    @extend_schema(
        tags=["Notifications"],
        summary="Mark a single notification as read",
        request=None,
        responses={200: NotificationSerializer},
    )
    def post(self, request, pk):
        notif = get_object_or_404(
            Notification.objects.select_related("request"),
            pk=pk,
            user=request.user,
        )
        if not notif.is_read:
            notif.is_read = True
            notif.save(update_fields=["is_read"])
        return Response(NotificationSerializer(notif).data, status=status.HTTP_200_OK)


class NotificationReadAllView(APIView):
    permission_classes = [IsAuthenticated]

    @extend_schema(
        tags=["Notifications"],
        summary="Mark all notifications for the current user as read",
        request=None,
        responses={200: UnreadCountSerializer},
    )
    def post(self, request):
        Notification.objects.filter(user=request.user, is_read=False).update(
            is_read=True
        )
        return Response({"unread_count": 0}, status=status.HTTP_200_OK)


class NotificationUnreadCountView(APIView):
    permission_classes = [IsAuthenticated]

    @extend_schema(
        tags=["Notifications"],
        summary="Get unread notification count for the current user",
        responses={200: UnreadCountSerializer},
    )
    def get(self, request):
        count = Notification.objects.filter(
            user=request.user, is_read=False
        ).count()
        return Response({"unread_count": count}, status=status.HTTP_200_OK)


class NotificationDeleteView(APIView):
    permission_classes = [IsAuthenticated]

    @extend_schema(
        tags=["Notifications"],
        summary="Delete a single notification owned by the current user",
        responses={204: OpenApiResponse(description="Notification deleted.")},
    )
    def delete(self, request, pk):
        notif = get_object_or_404(Notification, pk=pk, user=request.user)
        notif.delete()
        return Response(status=status.HTTP_204_NO_CONTENT)


class NotificationClearReadView(APIView):
    permission_classes = [IsAuthenticated]

    @extend_schema(
        tags=["Notifications"],
        summary="Delete all read notifications for the current user",
        responses={200: ClearReadResponseSerializer},
    )
    def delete(self, request):
        deleted_count, _ = Notification.objects.filter(
            user=request.user, is_read=True
        ).delete()
        return Response({"deleted": deleted_count}, status=status.HTTP_200_OK)
