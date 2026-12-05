from rest_framework import serializers

from notifications.models import Notification


class NotificationSerializer(serializers.ModelSerializer):
    reference_no = serializers.CharField(
        source="request.reference_no", read_only=True, default=None
    )

    class Meta:
        model = Notification
        fields = (
            "id",
            "request",
            "reference_no",
            "title",
            "message",
            "is_read",
            "created_at",
        )
        read_only_fields = fields


class UnreadCountSerializer(serializers.Serializer):
    unread_count = serializers.IntegerField()


class ClearReadResponseSerializer(serializers.Serializer):
    deleted = serializers.IntegerField()
