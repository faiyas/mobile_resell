from decimal import Decimal
from rest_framework import serializers
from .models import ConditionCategory, ConditionOption, BrandPricingOverride, ModelPricingOverride, PriceHistory, EvaluationTriageQuestion
from apps.catalog.models import StorageVariant

class EvaluationTriageQuestionSerializer(serializers.ModelSerializer):
    brand_name = serializers.ReadOnlyField(source='brand.name')
    brand_overrides = serializers.SerializerMethodField()

    class Meta:
        model = EvaluationTriageQuestion
        fields = [
            'id', 'brand', 'brand_name', 'code', 'question_text', 'subtitle', 'is_power_on_gate',
            'skip_to_summary_on_no',
            'deduction_type', 'deduction_value_on_no', 'disables_question_codes',
            'display_order', 'is_active', 'brand_overrides'
        ]

    def get_brand_overrides(self, obj):
        if hasattr(obj, '_prefetched_objects_cache') and 'brand_overrides' in obj._prefetched_objects_cache:
            rows = [bo for bo in obj.brand_overrides.all() if bo.is_active]
        else:
            rows = obj.brand_overrides.filter(is_active=True).select_related('brand')
        return [
            {
                'brand': bo.brand_id,
                'brand_name': bo.brand.name if bo.brand else '',
                'deduction_type': bo.override_deduction_type,
                'deduction_value': float(bo.override_deduction_value),
            }
            for bo in rows
        ]

class ConditionOptionSerializer(serializers.ModelSerializer):
    category_name = serializers.ReadOnlyField(source='category.name')

    class Meta:
        model = ConditionOption
        fields = [
            'id', 'category', 'category_name', 'code', 'title', 'description',
            'image_base64',
            'is_defect', 'is_accessory_bonus', 'is_warranty',
            'deduction_type', 'default_deduction_value',
            'exclusive_group', 'is_rejection',
            'display_order', 'is_active', 'show_if_triage', 'hide_if_codes'
        ]

class ConditionCategorySerializer(serializers.ModelSerializer):
    options = serializers.SerializerMethodField()
    device_category_name = serializers.ReadOnlyField(source='device_category.name')
    brand_name = serializers.ReadOnlyField(source='brand.name')

    class Meta:
        model = ConditionCategory
        fields = [
            'id', 'device_category', 'device_category_name', 'brand', 'brand_name',
            'step_number', 'name', 'subtitle', 'selection_type', 'pro_tip',
            'icon_name', 'image_base64', 'is_mandatory', 'display_order', 'is_active',
            'show_if_triage', 'hide_if_codes', 'options'
        ]

    def get_options(self, obj):
        if hasattr(obj, '_prefetched_objects_cache') and 'options' in obj._prefetched_objects_cache:
            active_options = [opt for opt in obj.options.all() if opt.is_active]
        else:
            active_options = obj.options.filter(is_active=True).order_by('display_order')
        return ConditionOptionSerializer(active_options, many=True).data

class EstimateCalculationSerializer(serializers.Serializer):
    variant_id = serializers.IntegerField()
    selected_option_codes = serializers.ListField(
        child=serializers.CharField(),
        required=False,
        default=list
    )
    triage_answers = serializers.DictField(
        child=serializers.CharField(),
        required=False,
        default=dict
    )

class PriceHistorySerializer(serializers.ModelSerializer):
    variant_spec = serializers.SerializerMethodField()
    changed_by_name = serializers.ReadOnlyField(source='changed_by.full_name')

    class Meta:
        model = PriceHistory
        fields = [
            'id', 'variant', 'variant_spec', 'old_base_price', 'new_base_price',
            'changed_by', 'changed_by_name', 'reason', 'created_at'
        ]

    def get_variant_spec(self, obj):
        return f"{obj.variant.model.brand.name} {obj.variant.model.name} ({obj.variant.storage})"
