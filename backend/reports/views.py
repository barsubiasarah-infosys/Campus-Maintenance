from drf_spectacular.utils import OpenApiParameter, extend_schema
from rest_framework import status
from rest_framework.permissions import IsAuthenticated
from rest_framework.response import Response
from rest_framework.views import APIView

from accounts.permissions import IsAdminRole
from reports.queries import (
    get_by_building_report,
    get_by_category_report,
    get_summary_report,
    get_turnaround_report,
    get_workload_report,
)
from reports.serializers import (
    BuildingReportItemSerializer,
    CategoryReportItemSerializer,
    SummaryReportSerializer,
    TurnaroundReportSerializer,
    WorkloadReportItemSerializer,
)

DATE_RANGE_PARAMETERS = [
    OpenApiParameter(
        name="date_from",
        type=str,
        location=OpenApiParameter.QUERY,
        required=False,
        description="Start bound: YYYY-MM-DD (00:00:00 Asia/Manila) or ISO datetime.",
    ),
    OpenApiParameter(
        name="date_to",
        type=str,
        location=OpenApiParameter.QUERY,
        required=False,
        description="End bound: YYYY-MM-DD (23:59:59.999999 Asia/Manila) or ISO datetime.",
    ),
]


class _BaseAdminReportView(APIView):
    permission_classes = [IsAuthenticated, IsAdminRole]

    def _date_params(self, request):
        return {
            "date_from": request.query_params.get("date_from"),
            "date_to": request.query_params.get("date_to"),
        }


class SummaryReportView(_BaseAdminReportView):
    @extend_schema(
        tags=["Reports"],
        summary="Current backlog snapshot and date-range summary report (admin only)",
        parameters=DATE_RANGE_PARAMETERS,
        responses={200: SummaryReportSerializer},
    )
    def get(self, request):
        data = get_summary_report(**self._date_params(request))
        serializer = SummaryReportSerializer(data, context={"request": request})
        return Response(serializer.data, status=status.HTTP_200_OK)


class TurnaroundReportView(_BaseAdminReportView):
    @extend_schema(
        tags=["Reports"],
        summary="Average and median turnaround hours for completed requests (admin only)",
        parameters=DATE_RANGE_PARAMETERS,
        responses={200: TurnaroundReportSerializer},
    )
    def get(self, request):
        data = get_turnaround_report(**self._date_params(request))
        serializer = TurnaroundReportSerializer(data)
        return Response(serializer.data, status=status.HTTP_200_OK)


class WorkloadReportView(_BaseAdminReportView):
    @extend_schema(
        tags=["Reports"],
        summary="Technician workload report: current open jobs, completed this month, and completed in range (admin only)",
        parameters=DATE_RANGE_PARAMETERS,
        responses={200: WorkloadReportItemSerializer(many=True)},
    )
    def get(self, request):
        qs = get_workload_report(**self._date_params(request))
        serializer = WorkloadReportItemSerializer(qs, many=True)
        return Response(serializer.data, status=status.HTTP_200_OK)


class ByCategoryReportView(_BaseAdminReportView):
    @extend_schema(
        tags=["Reports"],
        summary="Service request counts grouped by category within date range (admin only)",
        parameters=DATE_RANGE_PARAMETERS,
        responses={200: CategoryReportItemSerializer(many=True)},
    )
    def get(self, request):
        qs = get_by_category_report(**self._date_params(request))
        serializer = CategoryReportItemSerializer(qs, many=True)
        return Response(serializer.data, status=status.HTTP_200_OK)


class ByBuildingReportView(_BaseAdminReportView):
    @extend_schema(
        tags=["Reports"],
        summary="Service request counts grouped by building within date range (admin only)",
        parameters=DATE_RANGE_PARAMETERS,
        responses={200: BuildingReportItemSerializer(many=True)},
    )
    def get(self, request):
        qs = get_by_building_report(**self._date_params(request))
        serializer = BuildingReportItemSerializer(qs, many=True)
        return Response(serializer.data, status=status.HTTP_200_OK)
