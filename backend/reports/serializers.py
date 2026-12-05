from rest_framework import serializers

from accounts.models import User
from facilities.models import Building, Category
from maintenance.serializers import ServiceRequestListSerializer


class SummaryCurrentBlockSerializer(serializers.Serializer):
    pending_count = serializers.IntegerField()
    in_progress_count = serializers.IntegerField()
    unresolved_count = serializers.IntegerField()
    overdue_open_count = serializers.IntegerField()
    oldest_unresolved = ServiceRequestListSerializer(many=True)


class SLAByPriorityItemSerializer(serializers.Serializer):
    priority = serializers.CharField()
    label = serializers.CharField()
    target_hours = serializers.IntegerField()
    evaluated = serializers.IntegerField()
    met = serializers.IntegerField()
    breached = serializers.IntegerField()
    overdue_open = serializers.IntegerField()
    compliance_pct = serializers.FloatField(allow_null=True)


class SummaryRangeBlockSerializer(serializers.Serializer):
    created_in_range = serializers.IntegerField()
    completed_in_range = serializers.IntegerField()
    unresolved_count = serializers.IntegerField()
    completed_count = serializers.IntegerField()
    sla_evaluated_count = serializers.IntegerField()
    sla_met_count = serializers.IntegerField()
    sla_compliance_pct = serializers.FloatField(allow_null=True)
    sla_by_priority = SLAByPriorityItemSerializer(many=True)
    avg_rating = serializers.FloatField(allow_null=True)
    rated_count = serializers.IntegerField()
    by_status = serializers.DictField(child=serializers.IntegerField())


class SummaryReportSerializer(serializers.Serializer):
    current = SummaryCurrentBlockSerializer()
    range = SummaryRangeBlockSerializer()


class TurnaroundMetricBlockSerializer(serializers.Serializer):
    count = serializers.IntegerField()
    average_hours = serializers.FloatField(allow_null=True)
    median_hours = serializers.FloatField(allow_null=True)


class TurnaroundReportSerializer(serializers.Serializer):
    created_to_completed = TurnaroundMetricBlockSerializer()
    assigned_to_completed = TurnaroundMetricBlockSerializer()


class WorkloadReportItemSerializer(serializers.ModelSerializer):
    open_jobs = serializers.IntegerField(read_only=True)
    completed_this_month = serializers.IntegerField(read_only=True)
    completed_in_range = serializers.IntegerField(read_only=True)
    rated_count = serializers.IntegerField(read_only=True)
    avg_rating = serializers.SerializerMethodField()

    class Meta:
        model = User
        fields = (
            "id",
            "email",
            "first_name",
            "last_name",
            "phone",
            "department",
            "open_jobs",
            "completed_this_month",
            "completed_in_range",
            "rated_count",
            "avg_rating",
        )
        read_only_fields = fields

    def get_avg_rating(self, obj) -> float | None:
        val = getattr(obj, "avg_rating", None)
        return round(float(val), 1) if val is not None else None


class CategoryReportItemSerializer(serializers.ModelSerializer):
    total = serializers.IntegerField(read_only=True)
    pending_count = serializers.IntegerField(read_only=True)
    in_progress_count = serializers.IntegerField(read_only=True)
    unresolved_count = serializers.IntegerField(read_only=True)
    completed_count = serializers.IntegerField(read_only=True)

    class Meta:
        model = Category
        fields = (
            "id",
            "name",
            "is_active",
            "total",
            "pending_count",
            "in_progress_count",
            "unresolved_count",
            "completed_count",
        )
        read_only_fields = fields


class BuildingReportItemSerializer(serializers.ModelSerializer):
    total = serializers.IntegerField(read_only=True)
    pending_count = serializers.IntegerField(read_only=True)
    in_progress_count = serializers.IntegerField(read_only=True)
    unresolved_count = serializers.IntegerField(read_only=True)
    completed_count = serializers.IntegerField(read_only=True)

    class Meta:
        model = Building
        fields = (
            "id",
            "name",
            "code",
            "is_active",
            "total",
            "pending_count",
            "in_progress_count",
            "unresolved_count",
            "completed_count",
        )
        read_only_fields = fields
