from django.db.models import Prefetch
from django_filters.rest_framework import DjangoFilterBackend
from drf_spectacular.utils import OpenApiExample, OpenApiResponse, extend_schema
from rest_framework import generics, mixins, status, viewsets
from rest_framework.decorators import action
from rest_framework.exceptions import PermissionDenied
from rest_framework.filters import SearchFilter
from rest_framework.generics import get_object_or_404
from rest_framework.parsers import FormParser, JSONParser, MultiPartParser
from rest_framework.permissions import IsAuthenticated
from rest_framework.response import Response
from rest_framework.views import APIView

from accounts.models import User
from accounts.permissions import IsAdminRole, IsRequesterRole
from maintenance.filters import (
    PRIORITY_RANK_EXPRESSION,
    CreatedAtOrderingFilter,
    RequestAttachmentFilterSet,
    ServiceRequestFilterSet,
    ServiceRequestOrderingFilter,
    StatusHistoryFilterSet,
    WorkLogFilterSet,
)
from maintenance.models import (
    RequestAttachment,
    RequestComment,
    ServiceRequest,
    StatusHistory,
    WorkLog,
)
from maintenance.serializers import (
    AcknowledgeActionSerializer,
    AssignActionSerializer,
    CompleteActionSerializer,
    OptionalNoteSerializer,
    ReasonActionSerializer,
    ReassignActionSerializer,
    RequestAttachmentSerializer,
    RequestAttachmentUploadSerializer,
    RequestCommentSerializer,
    RequestCommentWriteSerializer,
    ReviewActionSerializer,
    ServiceRequestCreateSerializer,
    ServiceRequestDetailSerializer,
    ServiceRequestListSerializer,
    ServiceRequestUpdateSerializer,
    SetPriorityActionSerializer,
    StatusHistorySerializer,
    WorkLogCreateSerializer,
    WorkLogSerializer,
    WorkLogUpdateSerializer,
)
from maintenance.services import (
    FileInvalidError,
    acknowledge_request,
    add_attachment,
    add_worklog,
    cancel_request,
    create_comment,
    create_request,
    delete_attachment,
    delete_comment,
    delete_worklog,
    reassign_technician,
    reject_request,
    reopen_request,
    set_priority,
    transition_request,
    update_comment,
    update_submitted_request,
    update_worklog,
)


@extend_schema(tags=["Requests"])
class ServiceRequestViewSet(
    mixins.ListModelMixin,
    mixins.CreateModelMixin,
    mixins.RetrieveModelMixin,
    viewsets.GenericViewSet,
):
    permission_classes = [IsAuthenticated]
    filter_backends = [
        DjangoFilterBackend,
        SearchFilter,
        ServiceRequestOrderingFilter,
    ]
    filterset_class = ServiceRequestFilterSet
    search_fields = ["reference_no", "title", "description"]
    ordering_fields = ["created_at", "priority", "status", "sla_due_at"]

    def get_permissions(self):
        if self.action == "create":
            return [IsAuthenticated(), IsRequesterRole()]
        if self.action in {
            "review",
            "assign",
            "close",
            "set_priority_action",
            "reject",
            "reassign",
        }:
            return [IsAuthenticated(), IsAdminRole()]
        if self.action in {"acknowledge", "cancel", "reopen"}:
            return [IsAuthenticated(), IsRequesterRole()]
        return [IsAuthenticated()]

    def get_queryset(self):
        user = self.request.user
        qs = ServiceRequest.objects.annotate(
            priority_rank=PRIORITY_RANK_EXPRESSION
        ).select_related(
            "requester",
            "technician",
            "assigned_by",
            "category",
            "building",
            "room",
            "room__building",
        )

        if self.action != "list":
            qs = qs.prefetch_related(
                Prefetch(
                    "attachments",
                    queryset=RequestAttachment.objects.select_related(
                        "uploaded_by"
                    ).order_by("created_at", "id"),
                ),
                Prefetch(
                    "work_logs",
                    queryset=WorkLog.objects.select_related("technician").order_by(
                        "created_at", "id"
                    ),
                ),
                Prefetch(
                    "status_history",
                    queryset=StatusHistory.objects.select_related(
                        "changed_by"
                    ).order_by("created_at", "id"),
                ),
                Prefetch(
                    "comments",
                    queryset=RequestComment.objects.select_related(
                        "author", "request"
                    ).order_by("created_at", "id"),
                ),
            )

        if not user or not user.is_authenticated:
            return qs.none()
        if user.role == User.Role.ADMIN:
            return qs
        if user.role == User.Role.TECHNICIAN:
            return qs.filter(technician=user)
        return qs.filter(requester=user)

    def get_serializer_class(self):
        if self.action == "list":
            return ServiceRequestListSerializer
        if self.action == "create":
            return ServiceRequestCreateSerializer
        if self.action == "partial_update":
            return ServiceRequestUpdateSerializer
        return ServiceRequestDetailSerializer

    def _detail_response(self, req_obj, http_status=status.HTTP_200_OK):
        refreshed = self.get_queryset().get(pk=req_obj.pk)
        serializer = ServiceRequestDetailSerializer(
            refreshed, context={"request": self.request}
        )
        return Response(serializer.data, status=http_status)

    @extend_schema(
        summary="Create a new maintenance service request (requester only)",
        request=ServiceRequestCreateSerializer,
        responses={
            201: ServiceRequestDetailSerializer,
            400: OpenApiResponse(description="Validation error (`validation_error`)."),
            403: OpenApiResponse(description="Forbidden for non-requesters (`permission_denied`)."),
        },
        examples=[
            OpenApiExample(
                "CreateServiceRequest",
                value={
                    "category": 1,
                    "building": 2,
                    "room": 5,
                    "title": "Flickering fluorescent light over Row B",
                    "description": "Two tubes flicker and buzz loudly whenever switched on.",
                    "priority": "medium",
                },
                request_only=True,
            ),
        ],
    )
    def create(self, request, *args, **kwargs):
        serializer = ServiceRequestCreateSerializer(data=request.data)
        serializer.is_valid(raise_exception=True)
        req_obj = create_request(
            requester=request.user,
            **serializer.validated_data,
        )
        return self._detail_response(req_obj, http_status=status.HTTP_201_CREATED)

    @extend_schema(
        summary="Edit a submitted service request (owning requester only while status=submitted)",
        request=ServiceRequestUpdateSerializer,
        responses={200: ServiceRequestDetailSerializer},
    )
    def partial_update(self, request, *args, **kwargs):
        req_obj = self.get_object()
        serializer = ServiceRequestUpdateSerializer(data=request.data, partial=True)
        serializer.is_valid(raise_exception=True)
        updated = update_submitted_request(
            req_obj,
            request.user,
            **serializer.validated_data,
        )
        return self._detail_response(updated)

    @extend_schema(
        summary="Transition request from submitted to under_review (admin only)",
        request=ReviewActionSerializer,
        responses={200: ServiceRequestDetailSerializer},
        examples=[
            OpenApiExample(
                "ReviewRequest",
                value={"note": "Verified location and scope with department."},
                request_only=True,
            ),
        ],
    )
    @action(detail=True, methods=["post"], url_path="review")
    def review(self, request, pk=None):
        req_obj = self.get_object()
        serializer = ReviewActionSerializer(data=request.data)
        serializer.is_valid(raise_exception=True)
        updated = transition_request(
            req_obj,
            ServiceRequest.Status.UNDER_REVIEW,
            request.user,
            note=serializer.validated_data.get("note", ""),
        )
        return self._detail_response(updated)

    @extend_schema(
        summary="Assign an under_review request to an active technician (admin only)",
        request=AssignActionSerializer,
        responses={200: ServiceRequestDetailSerializer},
        examples=[
            OpenApiExample(
                "AssignRequest",
                value={
                    "technician": 2,
                    "priority": "high",
                    "note": "Please inspect before afternoon laboratory class.",
                },
                request_only=True,
            ),
        ],
    )
    @action(detail=True, methods=["post"], url_path="assign")
    def assign(self, request, pk=None):
        req_obj = self.get_object()
        serializer = AssignActionSerializer(data=request.data)
        serializer.is_valid(raise_exception=True)
        updated = transition_request(
            req_obj,
            ServiceRequest.Status.ASSIGNED,
            request.user,
            note=serializer.validated_data.get("note", ""),
            technician=serializer.validated_data["technician"],
            priority=serializer.validated_data.get("priority"),
        )
        return self._detail_response(updated)

    @extend_schema(
        summary="Start work on an assigned request (assigned technician only)",
        request=OptionalNoteSerializer,
        responses={200: ServiceRequestDetailSerializer},
        examples=[
            OpenApiExample(
                "StartWork",
                value={"note": "Arrived on site and started inspection."},
                request_only=True,
            ),
        ],
    )
    @action(detail=True, methods=["post"], url_path="start")
    def start(self, request, pk=None):
        req_obj = self.get_object()
        serializer = OptionalNoteSerializer(data=request.data)
        serializer.is_valid(raise_exception=True)
        updated = transition_request(
            req_obj,
            ServiceRequest.Status.IN_PROGRESS,
            request.user,
            note=serializer.validated_data.get("note", ""),
        )
        return self._detail_response(updated)

    @extend_schema(
        summary="Mark an in_progress request as completed (assigned technician; requires completion_notes and >=1 'after' photo)",
        request=CompleteActionSerializer,
        responses={200: ServiceRequestDetailSerializer},
        examples=[
            OpenApiExample(
                "CompleteRequest",
                value={
                    "completion_notes": "Replaced ballast and two T8 LED tubes; verified normal operation.",
                },
                request_only=True,
            ),
        ],
    )
    @action(detail=True, methods=["post"], url_path="complete")
    def complete(self, request, pk=None):
        req_obj = self.get_object()
        serializer = CompleteActionSerializer(data=request.data)
        serializer.is_valid(raise_exception=True)
        updated = transition_request(
            req_obj,
            ServiceRequest.Status.COMPLETED,
            request.user,
            note=serializer.validated_data.get("note", ""),
            completion_notes=serializer.validated_data["completion_notes"],
        )
        return self._detail_response(updated)

    @extend_schema(
        summary="Acknowledge resolution and close a completed request (owning requester)",
        request=AcknowledgeActionSerializer,
        responses={200: ServiceRequestDetailSerializer},
        examples=[
            OpenApiExample(
                "AcknowledgeResolution",
                value={
                    "note": "Confirmed repaired and working properly.",
                    "rating": 5,
                    "rating_feedback": "Fast and clean repair.",
                },
                request_only=True,
            ),
        ],
    )
    @action(detail=True, methods=["post"], url_path="acknowledge")
    def acknowledge(self, request, pk=None):
        req_obj = self.get_object()
        if req_obj.requester_id != request.user.id:
            raise PermissionDenied("Only the owning requester may acknowledge completion.")
        serializer = AcknowledgeActionSerializer(data=request.data)
        serializer.is_valid(raise_exception=True)
        updated = acknowledge_request(
            req_obj,
            request.user,
            note=serializer.validated_data.get("note", ""),
            rating=serializer.validated_data.get("rating"),
            rating_feedback=serializer.validated_data.get("rating_feedback", ""),
        )
        return self._detail_response(updated)

    @extend_schema(
        summary="Cancel a submitted or under_review request (owning requester only)",
        request=ReasonActionSerializer,
        responses={200: ServiceRequestDetailSerializer},
    )
    @action(detail=True, methods=["post"], url_path="cancel")
    def cancel(self, request, pk=None):
        req_obj = self.get_object()
        serializer = ReasonActionSerializer(data=request.data)
        serializer.is_valid(raise_exception=True)
        updated = cancel_request(
            request.user, req_obj, serializer.validated_data["reason"]
        )
        return self._detail_response(updated)

    @extend_schema(
        summary="Reject a submitted or under_review request (admin only)",
        request=ReasonActionSerializer,
        responses={200: ServiceRequestDetailSerializer},
    )
    @action(detail=True, methods=["post"], url_path="reject")
    def reject(self, request, pk=None):
        req_obj = self.get_object()
        serializer = ReasonActionSerializer(data=request.data)
        serializer.is_valid(raise_exception=True)
        updated = reject_request(
            request.user, req_obj, serializer.validated_data["reason"]
        )
        return self._detail_response(updated)

    @extend_schema(
        summary="Reassign an assigned or in_progress request to another technician (admin only)",
        request=ReassignActionSerializer,
        responses={200: ServiceRequestDetailSerializer},
    )
    @action(detail=True, methods=["post"], url_path="reassign")
    def reassign(self, request, pk=None):
        req_obj = self.get_object()
        serializer = ReassignActionSerializer(data=request.data)
        serializer.is_valid(raise_exception=True)
        updated = reassign_technician(
            request.user,
            req_obj,
            serializer.validated_data["technician_id"],
            serializer.validated_data["reason"],
        )
        return self._detail_response(updated)

    @extend_schema(
        summary="Dispute and reopen a completed request (owning requester only)",
        request=ReasonActionSerializer,
        responses={200: ServiceRequestDetailSerializer},
    )
    @action(detail=True, methods=["post"], url_path="reopen")
    def reopen(self, request, pk=None):
        req_obj = self.get_object()
        serializer = ReasonActionSerializer(data=request.data)
        serializer.is_valid(raise_exception=True)
        updated = reopen_request(
            request.user, req_obj, serializer.validated_data["reason"]
        )
        return self._detail_response(updated)

    @extend_schema(
        summary="Close a completed request (admin only)",
        request=OptionalNoteSerializer,
        responses={200: ServiceRequestDetailSerializer},
        examples=[
            OpenApiExample(
                "CloseRequest",
                value={"note": "Verified completion during facility inspection."},
                request_only=True,
            ),
        ],
    )
    @action(detail=True, methods=["post"], url_path="close")
    def close(self, request, pk=None):
        req_obj = self.get_object()
        serializer = OptionalNoteSerializer(data=request.data)
        serializer.is_valid(raise_exception=True)
        updated = transition_request(
            req_obj,
            ServiceRequest.Status.CLOSED,
            request.user,
            note=serializer.validated_data.get("note", ""),
        )
        return self._detail_response(updated)

    @extend_schema(
        summary="Change request priority and record a StatusHistory audit entry (admin only)",
        request=SetPriorityActionSerializer,
        responses={200: ServiceRequestDetailSerializer},
        examples=[
            OpenApiExample(
                "SetPriority",
                value={
                    "priority": "urgent",
                    "note": "Escalated due to afternoon examination schedule.",
                },
                request_only=True,
            ),
        ],
    )
    @action(detail=True, methods=["post"], url_path="set-priority")
    def set_priority_action(self, request, pk=None):
        req_obj = self.get_object()
        serializer = SetPriorityActionSerializer(data=request.data)
        serializer.is_valid(raise_exception=True)
        updated = set_priority(
            req_obj,
            serializer.validated_data["priority"],
            request.user,
            note=serializer.validated_data.get("note", ""),
        )
        return self._detail_response(updated)


def _scoped_service_requests(user):
    if not user or not user.is_authenticated:
        return ServiceRequest.objects.none()
    if user.role == User.Role.ADMIN:
        return ServiceRequest.objects.all()
    if user.role == User.Role.TECHNICIAN:
        return ServiceRequest.objects.filter(technician=user)
    return ServiceRequest.objects.filter(requester=user)


class _RequestSubresourceMixin:
    permission_classes = [IsAuthenticated]

    def _get_parent_request(self):
        if not hasattr(self, "_cached_parent_request"):
            self._cached_parent_request = get_object_or_404(
                _scoped_service_requests(self.request.user),
                pk=self.kwargs["id"],
            )
        return self._cached_parent_request


@extend_schema(
    tags=["Requests"],
    summary="List append-only status history entries for a request",
)
class ServiceRequestHistoryListView(_RequestSubresourceMixin, generics.ListAPIView):
    serializer_class = StatusHistorySerializer
    filter_backends = [
        DjangoFilterBackend,
        SearchFilter,
        CreatedAtOrderingFilter,
    ]
    filterset_class = StatusHistoryFilterSet
    search_fields = ["note"]
    ordering_fields = ["created_at"]

    def get_queryset(self):
        if getattr(self, "swagger_fake_view", False):
            return StatusHistory.objects.none()
        req_obj = self._get_parent_request()
        return StatusHistory.objects.filter(request=req_obj).select_related(
            "changed_by"
        )


@extend_schema(tags=["Requests"])
class ServiceRequestAttachmentListCreateView(
    _RequestSubresourceMixin, generics.ListCreateAPIView
):
    serializer_class = RequestAttachmentSerializer
    parser_classes = [MultiPartParser, FormParser, JSONParser]
    filter_backends = [DjangoFilterBackend, CreatedAtOrderingFilter]
    filterset_class = RequestAttachmentFilterSet
    ordering_fields = ["created_at"]

    def get_queryset(self):
        if getattr(self, "swagger_fake_view", False):
            return RequestAttachment.objects.none()
        req_obj = self._get_parent_request()
        return RequestAttachment.objects.filter(request=req_obj).select_related(
            "uploaded_by"
        )

    @extend_schema(
        summary="List photo attachments for a request",
        responses={200: RequestAttachmentSerializer(many=True)},
    )
    def get(self, request, *args, **kwargs):
        return super().get(request, *args, **kwargs)

    @extend_schema(
        summary="Upload a photo attachment for a request (JPEG, PNG, WebP up to 5 MB; max 5 per kind)",
        request={"multipart/form-data": RequestAttachmentUploadSerializer},
        responses={
            201: RequestAttachmentSerializer,
            400: OpenApiResponse(
                description="Invalid file or limit exceeded (`file_invalid`)."
            ),
        },
    )
    def post(self, request, *args, **kwargs):
        req_obj = self._get_parent_request()
        uploaded_file = request.FILES.get("file")
        kind = (request.data.get("kind") or "").strip()
        if uploaded_file is None:
            raise FileInvalidError("An image file ('file') is required.")
        if not kind:
            raise FileInvalidError("Attachment 'kind' is required.")

        attachment = add_attachment(
            req_obj,
            actor=request.user,
            uploaded_file=uploaded_file,
            kind=kind,
        )
        return Response(
            RequestAttachmentSerializer(
                attachment, context={"request": request}
            ).data,
            status=status.HTTP_201_CREATED,
        )


@extend_schema(tags=["Requests"])
class ServiceRequestWorkLogListCreateView(
    _RequestSubresourceMixin, generics.ListCreateAPIView
):
    serializer_class = WorkLogSerializer
    filter_backends = [
        DjangoFilterBackend,
        SearchFilter,
        CreatedAtOrderingFilter,
    ]
    filterset_class = WorkLogFilterSet
    search_fields = ["notes"]
    ordering_fields = ["created_at"]

    def get_queryset(self):
        if getattr(self, "swagger_fake_view", False):
            return WorkLog.objects.none()
        req_obj = self._get_parent_request()
        return WorkLog.objects.filter(request=req_obj).select_related(
            "technician"
        )

    @extend_schema(
        summary="List technician work logs for a request",
        responses={200: WorkLogSerializer(many=True)},
    )
    def get(self, request, *args, **kwargs):
        return super().get(request, *args, **kwargs)

    @extend_schema(
        summary="Record a technician work log entry for an in_progress request",
        request=WorkLogCreateSerializer,
        responses={201: WorkLogSerializer},
        examples=[
            OpenApiExample(
                "CreateWorkLog",
                value={
                    "notes": "Isolated circuit breaker and replaced faulty starter.",
                },
                request_only=True,
            ),
        ],
    )
    def post(self, request, *args, **kwargs):
        req_obj = self._get_parent_request()
        serializer = WorkLogCreateSerializer(data=request.data)
        serializer.is_valid(raise_exception=True)
        worklog = add_worklog(
            req_obj,
            actor=request.user,
            notes=serializer.validated_data["notes"],
        )
        return Response(
            WorkLogSerializer(worklog).data,
            status=status.HTTP_201_CREATED,
        )


@extend_schema(tags=["Requests"])
class ServiceRequestAttachmentDetailView(_RequestSubresourceMixin, APIView):
    @extend_schema(
        summary="Delete a photo attachment from a request",
        responses={204: OpenApiResponse(description="Attachment deleted.")},
    )
    def delete(self, request, id, att_id):
        req_obj = self._get_parent_request()
        attachment = get_object_or_404(
            RequestAttachment, pk=att_id, request=req_obj
        )
        delete_attachment(request.user, attachment)
        return Response(status=status.HTTP_204_NO_CONTENT)


@extend_schema(tags=["Requests"])
class ServiceRequestWorkLogDetailView(_RequestSubresourceMixin, APIView):
    @extend_schema(
        summary="Edit a work log entry on a request",
        request=WorkLogUpdateSerializer,
        responses={200: WorkLogSerializer},
    )
    def patch(self, request, id, log_id):
        req_obj = self._get_parent_request()
        worklog = get_object_or_404(WorkLog, pk=log_id, request=req_obj)
        serializer = WorkLogUpdateSerializer(data=request.data)
        serializer.is_valid(raise_exception=True)
        updated = update_worklog(
            request.user, worklog, serializer.validated_data["notes"]
        )
        return Response(
            WorkLogSerializer(updated).data,
            status=status.HTTP_200_OK,
        )

    @extend_schema(
        summary="Delete a work log entry from a request",
        responses={204: OpenApiResponse(description="Work log deleted.")},
    )
    def delete(self, request, id, log_id):
        req_obj = self._get_parent_request()
        worklog = get_object_or_404(WorkLog, pk=log_id, request=req_obj)
        delete_worklog(request.user, worklog)
        return Response(status=status.HTTP_204_NO_CONTENT)


@extend_schema(tags=["Requests"])
class ServiceRequestCommentListCreateView(
    _RequestSubresourceMixin, generics.ListCreateAPIView
):
    serializer_class = RequestCommentSerializer
    filter_backends = [CreatedAtOrderingFilter]
    ordering_fields = ["created_at"]

    def get_queryset(self):
        if getattr(self, "swagger_fake_view", False):
            return RequestComment.objects.none()
        req_obj = self._get_parent_request()
        return RequestComment.objects.filter(request=req_obj).select_related(
            "author", "request"
        )

    def get_serializer_context(self):
        ctx = super().get_serializer_context()
        if not getattr(self, "swagger_fake_view", False):
            ctx["parent_request"] = self._get_parent_request()
        return ctx

    @extend_schema(
        summary="List discussion comments for a service request",
        responses={200: RequestCommentSerializer(many=True)},
    )
    def get(self, request, *args, **kwargs):
        return super().get(request, *args, **kwargs)

    @extend_schema(
        summary="Add a discussion comment to a service request",
        request=RequestCommentWriteSerializer,
        responses={201: RequestCommentSerializer},
    )
    def post(self, request, *args, **kwargs):
        req_obj = self._get_parent_request()
        serializer = RequestCommentWriteSerializer(data=request.data)
        serializer.is_valid(raise_exception=True)
        comment = create_comment(
            request.user,
            req_obj,
            serializer.validated_data["body"],
        )
        return Response(
            RequestCommentSerializer(
                comment,
                context={"request": request, "parent_request": req_obj},
            ).data,
            status=status.HTTP_201_CREATED,
        )


@extend_schema(tags=["Requests"])
class ServiceRequestCommentDetailView(_RequestSubresourceMixin, APIView):
    @extend_schema(
        summary="Edit a discussion comment (author only on non-terminal request)",
        request=RequestCommentWriteSerializer,
        responses={200: RequestCommentSerializer},
    )
    def patch(self, request, id, comment_id):
        req_obj = self._get_parent_request()
        comment = get_object_or_404(
            RequestComment.objects.select_related("author", "request"),
            pk=comment_id,
            request=req_obj,
        )
        serializer = RequestCommentWriteSerializer(data=request.data)
        serializer.is_valid(raise_exception=True)
        updated = update_comment(
            request.user,
            comment,
            serializer.validated_data["body"],
        )
        return Response(
            RequestCommentSerializer(
                updated,
                context={"request": request, "parent_request": req_obj},
            ).data,
            status=status.HTTP_200_OK,
        )

    @extend_schema(
        summary="Delete a discussion comment (author on non-terminal or admin on non-closed request)",
        responses={204: OpenApiResponse(description="Comment deleted.")},
    )
    def delete(self, request, id, comment_id):
        req_obj = self._get_parent_request()
        comment = get_object_or_404(
            RequestComment.objects.select_related("request"),
            pk=comment_id,
            request=req_obj,
        )
        delete_comment(request.user, comment)
        return Response(status=status.HTTP_204_NO_CONTENT)
