from drf_spectacular.utils import OpenApiParameter, extend_schema
from rest_framework import generics
from rest_framework.exceptions import ValidationError
from rest_framework.permissions import IsAuthenticated

from facilities.models import Building, Category, Room
from facilities.serializers import (
    BuildingSerializer,
    CategorySerializer,
    RoomSerializer,
)


@extend_schema(tags=["Lookups"], summary="List active buildings")
class BuildingListView(generics.ListAPIView):
    permission_classes = [IsAuthenticated]
    serializer_class = BuildingSerializer
    pagination_class = None

    def get_queryset(self):
        return Building.objects.filter(is_active=True).order_by("name")


@extend_schema(
    tags=["Lookups"],
    summary="List active rooms (optionally filtered by building ID)",
    parameters=[
        OpenApiParameter(
            name="building",
            type=int,
            location=OpenApiParameter.QUERY,
            required=False,
            description="Filter rooms by building ID.",
        )
    ],
)
class RoomListView(generics.ListAPIView):
    permission_classes = [IsAuthenticated]
    serializer_class = RoomSerializer
    pagination_class = None

    def get_queryset(self):
        queryset = (
            Room.objects.filter(is_active=True, building__is_active=True)
            .select_related("building")
            .order_by("building__name", "floor", "name")
        )
        building_param = self.request.query_params.get("building")
        if building_param is not None:
            cleaned = building_param.strip()
            if cleaned == "":
                return queryset.none()
            try:
                building_id = int(cleaned)
                if building_id <= 0:
                    raise ValueError
            except ValueError:
                raise ValidationError(
                    {"building": ["Building ID must be a positive integer."]}
                )
            queryset = queryset.filter(building_id=building_id)
        return queryset


@extend_schema(tags=["Lookups"], summary="List active maintenance categories")
class CategoryListView(generics.ListAPIView):
    permission_classes = [IsAuthenticated]
    serializer_class = CategorySerializer
    pagination_class = None

    def get_queryset(self):
        return Category.objects.filter(is_active=True).order_by("name")
