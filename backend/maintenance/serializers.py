from rest_framework import serializers

from accounts.models import User
from accounts.serializers import UserBriefSerializer
from facilities.models import Building, Category, Room
from facilities.serializers import (
    BuildingSerializer,
    CategorySerializer,
    RoomSerializer,
)
from maintenance.models import (
    RequestAttachment,
    RequestComment,
    ServiceRequest,
    StatusHistory,
    WorkLog,
)
from maintenance.services import (
    TERMINAL_STATUSES,
    available_actions,
    compute_sla_state,
)


class RequestAttachmentSerializer(serializers.ModelSerializer):
    file_url = serializers.SerializerMethodField()
    uploaded_by = UserBriefSerializer(read_only=True)

    class Meta:
        model = RequestAttachment
        fields = (
            "id",
            "request",
            "kind",
            "file_url",
            "uploaded_by",
            "created_at",
        )
        read_only_fields = fields

    def get_file_url(self, obj) -> str:
        if not obj.file:
            return ""
        request = self.context.get("request")
        url = obj.file.url
        return request.build_absolute_uri(url) if request is not None else url


class RequestAttachmentUploadSerializer(serializers.Serializer):
    file = serializers.FileField(
        error_messages={
            "required": "An image file is required.",
            "empty": "Uploaded file is empty.",
            "invalid": "Uploaded file is not valid.",
        }
    )
    kind = serializers.ChoiceField(choices=RequestAttachment.Kind.choices)


class WorkLogSerializer(serializers.ModelSerializer):
    technician = UserBriefSerializer(read_only=True)

    class Meta:
        model = WorkLog
        fields = ("id", "request", "technician", "notes", "created_at")
        read_only_fields = fields


class WorkLogCreateSerializer(serializers.Serializer):
    notes = serializers.CharField(trim_whitespace=True)


class WorkLogUpdateSerializer(serializers.Serializer):
    notes = serializers.CharField(trim_whitespace=True)


class CommentAuthorSerializer(serializers.ModelSerializer):
    full_name = serializers.SerializerMethodField()

    class Meta:
        model = User
        fields = ("id", "full_name", "role")
        read_only_fields = fields

    def get_full_name(self, obj) -> str:
        return obj.get_full_name().strip() or obj.email


class RequestCommentSerializer(serializers.ModelSerializer):
    author = CommentAuthorSerializer(read_only=True)
    is_edited = serializers.SerializerMethodField()
    can_edit = serializers.SerializerMethodField()
    can_delete = serializers.SerializerMethodField()

    class Meta:
        model = RequestComment
        fields = (
            "id",
            "request",
            "author",
            "body",
            "created_at",
            "updated_at",
            "is_edited",
            "can_edit",
            "can_delete",
        )
        read_only_fields = fields

    def _get_request_status(self, obj):
        parent = self.context.get("parent_request")
        if parent is not None and parent.pk == obj.request_id:
            return parent.status
        return obj.request.status

    def get_is_edited(self, obj) -> bool:
        return bool(obj.updated_at and obj.created_at and obj.updated_at > obj.created_at)

    def get_can_edit(self, obj) -> bool:
        request = self.context.get("request")
        user = getattr(request, "user", None)
        if not user or not user.is_authenticated or not user.is_active:
            return False
        req_status = self._get_request_status(obj)
        return obj.author_id == user.id and req_status not in TERMINAL_STATUSES

    def get_can_delete(self, obj) -> bool:
        request = self.context.get("request")
        user = getattr(request, "user", None)
        if not user or not user.is_authenticated or not user.is_active:
            return False
        req_status = self._get_request_status(obj)
        if user.role == User.Role.ADMIN:
            return req_status != ServiceRequest.Status.CLOSED
        return obj.author_id == user.id and req_status not in TERMINAL_STATUSES


class RequestCommentWriteSerializer(serializers.Serializer):
    body = serializers.CharField(max_length=2000, trim_whitespace=True)


class ReasonActionSerializer(serializers.Serializer):
    reason = serializers.CharField(trim_whitespace=True)


class ReassignActionSerializer(serializers.Serializer):
    technician_id = serializers.IntegerField()
    reason = serializers.CharField(trim_whitespace=True)


class StatusHistorySerializer(serializers.ModelSerializer):
    changed_by = UserBriefSerializer(read_only=True)

    class Meta:
        model = StatusHistory
        fields = (
            "id",
            "request",
            "from_status",
            "to_status",
            "changed_by",
            "note",
            "created_at",
        )
        read_only_fields = fields


class ServiceRequestListSerializer(serializers.ModelSerializer):
    category = CategorySerializer(read_only=True)
    building = BuildingSerializer(read_only=True)
    room = RoomSerializer(read_only=True)
    requester = UserBriefSerializer(read_only=True)
    technician = UserBriefSerializer(read_only=True)
    sla_state = serializers.SerializerMethodField()

    class Meta:
        model = ServiceRequest
        fields = (
            "id",
            "reference_no",
            "title",
            "status",
            "priority",
            "category",
            "building",
            "room",
            "requester",
            "technician",
            "sla_due_at",
            "sla_state",
            "rating",
            "created_at",
            "updated_at",
        )
        read_only_fields = fields

    def get_sla_state(self, obj) -> str:
        return compute_sla_state(obj)


class ServiceRequestDetailSerializer(serializers.ModelSerializer):
    category = CategorySerializer(read_only=True)
    building = BuildingSerializer(read_only=True)
    room = RoomSerializer(read_only=True)
    requester = UserBriefSerializer(read_only=True)
    technician = UserBriefSerializer(read_only=True)
    assigned_by = UserBriefSerializer(read_only=True)
    sla_state = serializers.SerializerMethodField()
    attachments = RequestAttachmentSerializer(many=True, read_only=True)
    work_logs = WorkLogSerializer(many=True, read_only=True)
    status_history = StatusHistorySerializer(many=True, read_only=True)
    comments = RequestCommentSerializer(many=True, read_only=True)
    available_actions = serializers.SerializerMethodField()

    class Meta:
        model = ServiceRequest
        fields = (
            "id",
            "reference_no",
            "title",
            "description",
            "status",
            "priority",
            "category",
            "building",
            "room",
            "requester",
            "technician",
            "assigned_by",
            "review_note",
            "completion_notes",
            "assigned_at",
            "started_at",
            "completed_at",
            "closed_at",
            "acknowledged_at",
            "cancelled_at",
            "rejected_at",
            "resolution_reason",
            "sla_due_at",
            "sla_state",
            "rating",
            "rating_feedback",
            "rated_at",
            "created_at",
            "updated_at",
            "attachments",
            "work_logs",
            "status_history",
            "comments",
            "available_actions",
        )
        read_only_fields = fields

    def get_sla_state(self, obj) -> str:
        return compute_sla_state(obj)

    def get_available_actions(self, obj) -> list[str]:
        request = self.context.get("request")
        user = getattr(request, "user", None)
        return available_actions(obj, user)


class ServiceRequestCreateSerializer(serializers.Serializer):
    category = serializers.PrimaryKeyRelatedField(
        queryset=Category.objects.filter(is_active=True)
    )
    building = serializers.PrimaryKeyRelatedField(
        queryset=Building.objects.filter(is_active=True)
    )
    room = serializers.PrimaryKeyRelatedField(
        queryset=Room.objects.filter(is_active=True),
        required=False,
        allow_null=True,
        default=None,
    )
    title = serializers.CharField(max_length=120, trim_whitespace=True)
    description = serializers.CharField(trim_whitespace=True)
    priority = serializers.ChoiceField(
        choices=ServiceRequest.Priority.choices,
        default=ServiceRequest.Priority.MEDIUM,
        required=False,
    )

    def validate(self, attrs):
        room = attrs.get("room")
        building = attrs.get("building")
        if room is not None and building is not None and room.building_id != building.id:
            raise serializers.ValidationError(
                {"room": "Selected room does not belong to the selected building."}
            )
        return attrs


class ServiceRequestUpdateSerializer(serializers.Serializer):
    category = serializers.PrimaryKeyRelatedField(
        queryset=Category.objects.filter(is_active=True),
        required=False,
    )
    building = serializers.PrimaryKeyRelatedField(
        queryset=Building.objects.filter(is_active=True),
        required=False,
    )
    room = serializers.PrimaryKeyRelatedField(
        queryset=Room.objects.filter(is_active=True),
        required=False,
        allow_null=True,
    )
    title = serializers.CharField(
        max_length=120, trim_whitespace=True, required=False
    )
    description = serializers.CharField(trim_whitespace=True, required=False)
    priority = serializers.ChoiceField(
        choices=ServiceRequest.Priority.choices,
        required=False,
    )


class ReviewActionSerializer(serializers.Serializer):
    note = serializers.CharField(required=False, allow_blank=True, default="")


class AssignActionSerializer(serializers.Serializer):
    technician = serializers.IntegerField()
    priority = serializers.ChoiceField(
        choices=ServiceRequest.Priority.choices,
        required=False,
        allow_blank=True,
    )
    note = serializers.CharField(required=False, allow_blank=True, default="")


class CompleteActionSerializer(serializers.Serializer):
    completion_notes = serializers.CharField(trim_whitespace=True)
    note = serializers.CharField(required=False, allow_blank=True, default="")


class SetPriorityActionSerializer(serializers.Serializer):
    priority = serializers.ChoiceField(choices=ServiceRequest.Priority.choices)
    note = serializers.CharField(required=False, allow_blank=True, default="")


class OptionalNoteSerializer(serializers.Serializer):
    note = serializers.CharField(required=False, allow_blank=True, default="")


class AcknowledgeActionSerializer(serializers.Serializer):
    note = serializers.CharField(required=False, allow_blank=True, default="")
    rating = serializers.IntegerField(
        min_value=1,
        max_value=5,
        required=False,
        allow_null=True,
        default=None,
    )
    rating_feedback = serializers.CharField(
        max_length=500,
        required=False,
        allow_blank=True,
        default="",
        trim_whitespace=True,
    )
