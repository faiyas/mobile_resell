from django.db import models, transaction
from django.db.models import Prefetch, Q, ProtectedError
from decimal import Decimal
from rest_framework import status
from rest_framework.decorators import api_view, permission_classes
from rest_framework.permissions import AllowAny, IsAuthenticated
from rest_framework.response import Response
from .models import ConditionCategory, ConditionOption, BrandPricingOverride, ModelPricingOverride, PriceHistory, EvaluationTriageQuestion
from .serializers import (
    ConditionCategorySerializer, ConditionOptionSerializer, 
    EstimateCalculationSerializer, PriceHistorySerializer,
    EvaluationTriageQuestionSerializer
)
from apps.catalog.models import StorageVariant, Brand

@api_view(['GET', 'POST'])
@permission_classes([AllowAny])
def condition_categories_view(request):
    if request.method == 'GET':
        show_all = request.GET.get('all', 'false').lower() == 'true'
        device_cat = request.GET.get('device_category')
        brand_param = request.GET.get('brand')
        
        if show_all and getattr(request.user, 'is_admin_role', False):
            categories = ConditionCategory.objects.all()
        else:
            categories = ConditionCategory.objects.filter(is_active=True)

        if device_cat:
            if str(device_cat).isdigit():
                categories = categories.filter(device_category_id=int(device_cat))
            else:
                categories = categories.filter(device_category__slug=device_cat)

        if brand_param:
            if str(brand_param).isdigit():
                categories = categories.filter(Q(brand_id=int(brand_param)) | Q(brand__isnull=True))
            else:
                categories = categories.filter(Q(brand__slug=brand_param) | Q(brand__name__iexact=brand_param) | Q(brand__isnull=True))

        categories = categories.prefetch_related(
            Prefetch('options', queryset=ConditionOption.objects.filter(is_active=True).order_by('display_order'))
        ).order_by('step_number', 'display_order')

        if not show_all:
            # Smart Deduplication for Customer Questionnaire:
            # 1. Separate brand-specific vs universal steps
            # 2. If a brand-specific step exists for a given step name, it overrides the universal step
            # 3. Discard any duplicate steps having the same normalized step name
            brand_specific = [c for c in categories if c.brand_id]
            universal = [c for c in categories if not c.brand_id]

            final_categories = []
            seen_names = set()

            # First, add brand-specific steps
            for cat in brand_specific:
                key = cat.name.strip().lower()
                if key not in seen_names:
                    seen_names.add(key)
                    final_categories.append(cat)

            # Next, add universal steps ONLY if not overridden by a brand-specific step
            for cat in universal:
                key = cat.name.strip().lower()
                if key not in seen_names:
                    seen_names.add(key)
                    final_categories.append(cat)

            final_categories.sort(key=lambda c: (c.step_number, c.display_order))
            serializer = ConditionCategorySerializer(final_categories, many=True)
            return Response(serializer.data)

        serializer = ConditionCategorySerializer(categories, many=True)
        return Response(serializer.data)
    
    elif request.method == 'POST':
        if not getattr(request.user, 'is_admin_role', False):
            return Response({'detail': 'Admin access required'}, status=status.HTTP_403_FORBIDDEN)
        
        try:
            data = request.data.copy() if hasattr(request.data, 'copy') else dict(request.data)
            if data.get('brand') in ['', 0, '0', 'null']:
                data['brand'] = None
            if data.get('device_category') in ['', 0, '0', 'null']:
                data['device_category'] = None
            valid_fields = {'device_category', 'brand', 'step_number', 'name', 'subtitle', 'selection_type', 'pro_tip', 'icon_name', 'image_base64', 'is_mandatory', 'display_order', 'is_active', 'show_if_triage', 'hide_if_codes'}
            sanitized_data = {k: v for k, v in data.items() if k in valid_fields}

            serializer = ConditionCategorySerializer(data=sanitized_data)
            if serializer.is_valid():
                cat = serializer.save()
                from apps.catalog.views import bump_catalog_version
                bump_catalog_version('deductions')
                return Response(ConditionCategorySerializer(cat).data, status=status.HTTP_201_CREATED)
            return Response(serializer.errors, status=status.HTTP_400_BAD_REQUEST)
        except Exception as e:
            import traceback
            traceback.print_exc()
            return Response({'detail': str(e)}, status=status.HTTP_400_BAD_REQUEST)

@api_view(['GET', 'PUT', 'PATCH', 'DELETE'])
@permission_classes([AllowAny])
def condition_category_detail_view(request, pk):
    try:
        try:
            category = ConditionCategory.objects.get(pk=pk)
        except ConditionCategory.DoesNotExist:
            return Response({'detail': 'Category not found'}, status=status.HTTP_404_NOT_FOUND)

        if request.method == 'GET':
            return Response(ConditionCategorySerializer(category).data)

        if not getattr(request.user, 'is_admin_role', False):
            return Response({'detail': 'Admin access required'}, status=status.HTTP_403_FORBIDDEN)

        if request.method in ['PUT', 'PATCH']:
            data = request.data.copy() if hasattr(request.data, 'copy') else dict(request.data)
            if data.get('brand') in ['', 0, '0', 'null']:
                data['brand'] = None
            if data.get('device_category') in ['', 0, '0', 'null']:
                data['device_category'] = None
            valid_fields = {'device_category', 'brand', 'step_number', 'name', 'subtitle', 'selection_type', 'pro_tip', 'icon_name', 'image_base64', 'is_mandatory', 'display_order', 'is_active', 'show_if_triage', 'hide_if_codes'}
            sanitized_data = {k: v for k, v in data.items() if k in valid_fields}

            serializer = ConditionCategorySerializer(category, data=sanitized_data, partial=True)
            if serializer.is_valid():
                serializer.save()
                from apps.catalog.views import bump_catalog_version
                bump_catalog_version('deductions')
                return Response(serializer.data)
            return Response(serializer.errors, status=status.HTTP_400_BAD_REQUEST)

        elif request.method == 'DELETE':
            from apps.catalog.views import bump_catalog_version
            try:
                category.delete()
            except ProtectedError:
                # Existing orders reference this category; soft-delete/deactivate to preserve order history
                category.is_active = False
                category.save()
                bump_catalog_version('deductions')
                return Response(
                    {'detail': 'Category has historical orders referencing it; it has been deactivated from active quizzes.'},
                    status=status.HTTP_200_OK
                )
            bump_catalog_version('deductions')
            return Response(status=status.HTTP_204_NO_CONTENT)
    except Exception as e:
        import traceback
        traceback.print_exc()
        return Response({'detail': f"Server error: {str(e)}"}, status=status.HTTP_400_BAD_REQUEST)

@api_view(['GET', 'POST'])
@permission_classes([AllowAny])
def condition_options_view(request):
    if request.method == 'GET':
        category_id = request.GET.get('category')
        show_all = request.GET.get('all', 'false').lower() == 'true'
        if show_all and getattr(request.user, 'is_admin_role', False):
            options = ConditionOption.objects.all().select_related('category')
        else:
            options = ConditionOption.objects.filter(is_active=True).select_related('category')
        
        if category_id:
            options = options.filter(category_id=category_id)
        serializer = ConditionOptionSerializer(options, many=True)
        return Response(serializer.data)

    elif request.method == 'POST':
        if not getattr(request.user, 'is_admin_role', False):
            return Response({'detail': 'Admin access required'}, status=status.HTTP_403_FORBIDDEN)
        
        data = request.data.copy() if hasattr(request.data, 'copy') else dict(request.data)
        if not data.get('code'):
            import uuid, re
            raw_title = str(data.get('title', 'OPT')).strip()
            clean_title = re.sub(r'[^A-Za-z0-9]+', '_', raw_title).upper().strip('_')[:20]
            if not clean_title:
                clean_title = 'OPT'
            data['code'] = f"{clean_title}_{uuid.uuid4().hex[:8].upper()}"

        serializer = ConditionOptionSerializer(data=data)
        if serializer.is_valid():
            opt = serializer.save()
            from apps.catalog.views import bump_catalog_version
            bump_catalog_version('deductions')
            return Response(ConditionOptionSerializer(opt).data, status=status.HTTP_201_CREATED)
        return Response(serializer.errors, status=status.HTTP_400_BAD_REQUEST)

@api_view(['GET', 'PUT', 'PATCH', 'DELETE'])
@permission_classes([AllowAny])
def condition_option_detail_view(request, pk):
    try:
        option = ConditionOption.objects.get(pk=pk)
    except ConditionOption.DoesNotExist:
        return Response({'detail': 'Option not found'}, status=status.HTTP_404_NOT_FOUND)

    if request.method == 'GET':
        return Response(ConditionOptionSerializer(option).data)

    if not getattr(request.user, 'is_admin_role', False):
        return Response({'detail': 'Admin access required'}, status=status.HTTP_403_FORBIDDEN)

    if request.method in ['PUT', 'PATCH']:
        serializer = ConditionOptionSerializer(option, data=request.data, partial=True)
        if serializer.is_valid():
            serializer.save()
            from apps.catalog.views import bump_catalog_version
            bump_catalog_version('deductions')
            return Response(serializer.data)
        return Response(serializer.errors, status=status.HTTP_400_BAD_REQUEST)

    elif request.method == 'DELETE':
        from apps.catalog.views import bump_catalog_version
        try:
            option.delete()
        except ProtectedError:
            # Existing customer orders reference this option; soft-delete to preserve audit trail
            option.is_active = False
            option.save()
            bump_catalog_version('deductions')
            return Response(
                {'detail': 'Option is referenced in historical sales records; it has been deactivated.'},
                status=status.HTTP_200_OK
            )
        return Response(status=status.HTTP_204_NO_CONTENT)

def get_operational_pricing_rules():
    """Reads minPayoutFloor and doorstepFee from SYSTEM_SETTINGS CMS section."""
    min_floor = Decimal('0.00')
    doorstep_fee = Decimal('0.00')
    try:
        from apps.catalog.models import CMSHomeSection
        sec = CMSHomeSection.objects.filter(section_type='SYSTEM_SETTINGS', is_active=True).first()
        if sec and isinstance(sec.data_json, dict):
            raw_floor = sec.data_json.get('minPayoutFloor')
            if raw_floor is not None and str(raw_floor).strip() != '':
                min_floor = max(Decimal(str(raw_floor)), Decimal('0.00'))
            raw_fee = sec.data_json.get('doorstepFee')
            if raw_fee is not None and str(raw_fee).strip() != '':
                doorstep_fee = max(Decimal(str(raw_fee)), Decimal('0.00'))
    except Exception:
        pass
    return min_floor, doorstep_fee


def _resolve_triage_questions(brand_param=None):
    """
    Returns active EvaluationTriageQuestion list:
    - If brand_param is None/empty: Universal (brand__isnull=True) only (safe for published mobile app).
    - If brand_param is given: Brand-specific questions override Universal questions sharing the same code.
    """
    qs = EvaluationTriageQuestion.objects.filter(is_active=True).select_related('brand')
    if not brand_param:
        return list(qs.filter(brand__isnull=True).order_by('display_order', 'id'))

    if str(brand_param).isdigit():
        qs = qs.filter(Q(brand_id=int(brand_param)) | Q(brand__isnull=True))
    else:
        qs = qs.filter(Q(brand__slug=brand_param) | Q(brand__name__iexact=brand_param) | Q(brand__isnull=True))

    all_rows = list(qs.order_by('display_order', 'id'))
    brand_specific = [q for q in all_rows if q.brand_id]
    universal = [q for q in all_rows if not q.brand_id]

    final_questions = []
    seen_codes = set()
    for q in brand_specific:
        key = str(q.code or '').strip().upper()
        if key not in seen_codes:
            seen_codes.add(key)
            final_questions.append(q)
    for q in universal:
        key = str(q.code or '').strip().upper()
        if key not in seen_codes:
            seen_codes.add(key)
            final_questions.append(q)

    final_questions.sort(key=lambda q: (q.display_order, q.id))
    return final_questions


def load_model_overrides(phone_model) -> dict:
    """
    Loads active option and triage deduction overrides for a PhoneModel.
    Priority: ModelPricingOverride > BrandPricingOverride > Default question/option rule.
    """
    option_ov = {}
    triage_ov = {}
    triage_code_ov = {}
    if not phone_model:
        return {'options': option_ov, 'triage': triage_ov, 'triage_codes': triage_code_ov}

    # 1. Brand-level overrides (apply to all models of this brand)
    if phone_model.brand_id:
        for bo in BrandPricingOverride.objects.filter(brand_id=phone_model.brand_id, is_active=True).select_related('triage_question'):
            ov_tuple = (bo.override_deduction_type or 'PERCENTAGE', bo.override_deduction_value)
            if bo.option_id:
                option_ov[bo.option_id] = ov_tuple
            elif bo.triage_question_id:
                triage_ov[bo.triage_question_id] = ov_tuple
                if bo.triage_question and bo.triage_question.code:
                    triage_code_ov[bo.triage_question.code.strip().upper()] = ov_tuple

    # 2. Model-level overrides (highest priority, override brand-level)
    for mo in ModelPricingOverride.objects.filter(phone_model=phone_model, is_active=True).select_related('triage_question'):
        ov_tuple = (mo.override_deduction_type or 'PERCENTAGE', mo.override_deduction_value)
        if mo.option_id:
            option_ov[mo.option_id] = ov_tuple
        elif mo.triage_question_id:
            triage_ov[mo.triage_question_id] = ov_tuple
            if mo.triage_question and mo.triage_question.code:
                triage_code_ov[mo.triage_question.code.strip().upper()] = ov_tuple

    return {'options': option_ov, 'triage': triage_ov, 'triage_codes': triage_code_ov}


def _is_item_allowed_for_quote(item, triage_answers: dict, selected_code_set: set) -> bool:
    """Checks show_if_triage and hide_if_codes on a ConditionCategory or ConditionOption."""
    if not item:
        return True
    req_triage = getattr(item, 'show_if_triage', None)
    if isinstance(req_triage, dict):
        for tq_code, expected in req_triage.items():
            if not expected:
                continue
            actual = str((triage_answers or {}).get(tq_code, '')).strip().upper()
            if actual != str(expected).strip().upper():
                return False
    hide_list = getattr(item, 'hide_if_codes', None)
    if isinstance(hide_list, list) and hide_list:
        if any(str(c) in selected_code_set for c in hide_list):
            return False
    return True


def evaluate_device_quote(base_price: Decimal, min_price: Decimal, selected_codes: list, triage_answers: dict, overrides: dict, brand_id=None):
    """
    Shared DB-driven valuation engine used by both estimate preview and order creation:
    - Cascading triage dynamic gating (disables_question_codes)
    - Component-based exclusive_group deduplication (max deduction per group)
    - ModelPricingOverride priority over default option deductions
    - Accessory bonuses (is_accessory_bonus=True, never exceeding base_price)
    - Operational minPayoutFloor & doorstepFee from SYSTEM_SETTINGS
    """
    config_floor, doorstep_fee = get_operational_pricing_rules()
    options = list(ConditionOption.objects.filter(code__in=selected_codes, is_active=True).select_related('category'))

    rejection_reasons = [opt.title for opt in options if opt.is_rejection]
    if rejection_reasons:
        return {
            'is_rejected': True,
            'rejection_reasons': rejection_reasons,
            'min_floor': Decimal('0.00'),
            'doorstep_fee': doorstep_fee,
            'total_deduction': base_price,
            'total_bonus': Decimal('0.00'),
            'gross_offer': Decimal('0.00'),
            'estimated_price': Decimal('0.00'),
            'deductions': [],
            'answer_records': [],
        }

    grouped_items = {}
    standalone_items = []
    deductions_breakdown = []
    answer_records = []
    total_deduction = Decimal('0.00')

    # Support both new {'options': ..., 'triage': ..., 'triage_codes': ...} and legacy {opt_id: val} override dicts
    if isinstance(overrides, dict) and ('options' in overrides or 'triage' in overrides):
        option_overrides = overrides.get('options') or {}
        triage_overrides = overrides.get('triage') or {}
        triage_code_overrides = overrides.get('triage_codes') or {}
    else:
        option_overrides = overrides or {}
        triage_overrides = {}
        triage_code_overrides = {}

    # 1. Triage Questions (in display order, respecting brand resolution & cascading disables_question_codes)
    triage_questions = _resolve_triage_questions(brand_param=brand_id)
    disabled_codes = set()

    for tq in triage_questions:
        if tq.code in disabled_codes:
            continue
        ans = str((triage_answers or {}).get(tq.code, '')).strip().upper()
        if ans == 'NO':
            if tq.disables_question_codes and isinstance(tq.disables_question_codes, list):
                for dc in tq.disables_question_codes:
                    disabled_codes.add(str(dc).strip())

            t_ov = triage_overrides.get(tq.id) or triage_code_overrides.get(str(tq.code or '').strip().upper())
            if t_ov:
                ov_type, ov_val = t_ov
                amt = (base_price * ov_val) / Decimal('100.00') if ov_type == 'PERCENTAGE' else ov_val
            elif tq.deduction_type == 'PERCENTAGE':
                amt = (base_price * tq.deduction_value_on_no) / Decimal('100.00')
            else:
                amt = tq.deduction_value_on_no
            rtype = "Health Check"

            standalone_items.append({
                'opt': None,
                'code': tq.code,
                'title': f"{tq.question_text} (Answered No)",
                'category': "Initial Health Check",
                'amt': amt,
                'rule_type': rtype,
                'note': f"{tq.question_text}: NO",
            })

    def _resolve_option_deduction(opt):
        if opt.is_accessory_bonus:
            label = "Missing Accessory"
        elif opt.is_warranty:
            label = "Warranty Adjustment"
        else:
            label = "Condition Adjustment"

        if opt.id in option_overrides:
            ov = option_overrides[opt.id]
            if isinstance(ov, tuple):
                ov_type, override_val = ov
            else:
                ov_type, override_val = opt.deduction_type, ov
            amt = (base_price * override_val) / Decimal('100.00') if ov_type == 'PERCENTAGE' else override_val
            return amt, label
        if opt.deduction_type == 'PERCENTAGE':
            return (base_price * opt.default_deduction_value) / Decimal('100.00'), label
        return opt.default_deduction_value, label

    # 2. Condition Options (Defects + Missing Accessories)
    # Warranty is disabled if ANY triage question was answered NO, or if a WARRANTY triage gate exists and wasn't answered YES
    any_triage_no = any(
        str(v).strip().upper() == 'NO'
        for v in (triage_answers or {}).values()
    )
    warranty_tqs = [tq for tq in triage_questions if 'WARRANTY' in str(tq.code or '').upper()]
    warranty_not_yes = bool(warranty_tqs) and not any(
        str((triage_answers or {}).get(tq.code, '')).strip().upper() == 'YES'
        for tq in warranty_tqs
    )
    warranty_no_in_triage = any_triage_no or warranty_not_yes
    selected_code_set = set(selected_codes or [])
    for opt in options:
        if warranty_no_in_triage and opt.is_warranty:
            continue
        if not _is_item_allowed_for_quote(opt.category, triage_answers, selected_code_set):
            continue
        if not _is_item_allowed_for_quote(opt, triage_answers, selected_code_set):
            continue
        if opt.is_accessory_bonus:
            # Selected accessory = included (₹0 deduction; full value retained)
            answer_records.append((opt, Decimal('0.00'), "Accessory Included"))
            continue
        has_override = opt.id in option_overrides
        if not opt.is_defect and not has_override and not (opt.is_warranty and opt.default_deduction_value > 0):
            continue

        amt, rule_type = _resolve_option_deduction(opt)

        item = {
            'opt': opt,
            'code': opt.code,
            'title': opt.title,
            'category': opt.category.name if (opt and opt.category) else 'Condition',
            'amt': amt,
            'rule_type': rule_type,
            'note': '',
        }
        if opt.exclusive_group and opt.exclusive_group.strip():
            grp = opt.exclusive_group.strip().lower()
            grouped_items.setdefault(grp, []).append(item)
        else:
            standalone_items.append(item)

    # Deduct for any active accessory option NOT selected by the customer
    acc_qs = ConditionOption.objects.filter(
        is_accessory_bonus=True, is_active=True, category__is_active=True
    ).select_related('category')
    brand_acc = list(acc_qs.filter(category__brand_id=brand_id)) if brand_id else []
    accessory_options = brand_acc if brand_acc else list(acc_qs.filter(category__brand__isnull=True))
    for acc_opt in accessory_options:
        if acc_opt.code not in selected_code_set:
            amt, rule_type = _resolve_option_deduction(acc_opt)
            if amt > 0:
                standalone_items.append({
                    'opt': acc_opt,
                    'code': acc_opt.code,
                    'title': f"Missing: {acc_opt.title}",
                    'category': acc_opt.category.name if acc_opt.category else 'Accessories',
                    'amt': amt,
                    'rule_type': rule_type,
                    'note': 'Accessory not included',
                })

    for item in standalone_items:
        total_deduction += item['amt']
        deductions_breakdown.append({
            'code': item['code'],
            'title': item['title'],
            'category': item['category'],
            'deduction_amount': float(item['amt']),
            'rule_type': item['rule_type'],
        })
        answer_records.append((item['opt'], item['amt'], item['note']))

    for grp_name, grp_items in grouped_items.items():
        chosen = max(grp_items, key=lambda x: x['amt'])
        total_deduction += chosen['amt']
        deductions_breakdown.append({
            'code': chosen['code'],
            'title': f"{chosen['title']} ({grp_name.replace('_', ' ').title()})",
            'category': chosen['category'],
            'deduction_amount': float(chosen['amt']),
            'rule_type': chosen['rule_type'],
        })
        answer_records.append((chosen['opt'], chosen['amt'], chosen['note']))

    total_bonus = Decimal('0.00')

    effective_config_floor = config_floor if config_floor < base_price else Decimal('0.00')
    variant_floor = (min_price or Decimal('0.00')) if (min_price or Decimal('0.00')) < base_price else Decimal('0.00')
    min_floor = max(variant_floor, effective_config_floor)
    base_offer = max(base_price - total_deduction, min_floor)
    gross_offer = min(base_offer + total_bonus, base_price)
    estimated_price = max(gross_offer - doorstep_fee, Decimal('0.00'))

    return {
        'is_rejected': False,
        'rejection_reasons': [],
        'min_floor': min_floor,
        'doorstep_fee': doorstep_fee,
        'total_deduction': total_deduction,
        'total_bonus': total_bonus,
        'gross_offer': gross_offer,
        'estimated_price': estimated_price,
        'deductions': deductions_breakdown,
        'answer_records': answer_records,
    }


@api_view(['POST'])
@permission_classes([AllowAny])
def calculate_estimate_view(request):
    """
    Calculates dynamic valuation quote based on:
    - Base variant price & min floor
    - Cascading triage health-check questions
    - Price-tier percentages & component-grouped deductions
    - Capped accessory bonuses & doorstep fee
    """
    serializer = EstimateCalculationSerializer(data=request.data)
    if not serializer.is_valid():
        return Response(serializer.errors, status=status.HTTP_400_BAD_REQUEST)

    variant_id = serializer.validated_data['variant_id']
    selected_codes = serializer.validated_data.get('selected_option_codes', [])

    try:
        variant = StorageVariant.objects.select_related('model__brand').get(id=variant_id, is_active=True)
    except StorageVariant.DoesNotExist:
        return Response({'detail': 'Storage variant not found or inactive'}, status=status.HTTP_404_NOT_FOUND)

    base_price = variant.base_price
    phone_model = variant.model
    overrides = load_model_overrides(phone_model)
    triage_answers = serializer.validated_data.get('triage_answers', {})
    result = evaluate_device_quote(base_price, variant.min_price, selected_codes, triage_answers, overrides, brand_id=phone_model.brand_id)

    if result['is_rejected']:
        return Response({
            'brand': phone_model.brand.name,
            'model': phone_model.name,
            'variant': f"{variant.ram} / {variant.storage}" if variant.ram else variant.storage,
            'base_price': float(base_price),
            'min_price': 0.0,
            'total_deduction': float(base_price),
            'estimated_price': 0.0,
            'is_rejected': True,
            'rejection_reasons': result['rejection_reasons'],
            'message': 'Device cannot be accepted for buyback due to safety hazards or ownership lock.',
            'currency': 'INR',
            'deductions': [],
        })

    return Response({
        'brand': phone_model.brand.name,
        'model': phone_model.name,
        'variant': f"{variant.ram} / {variant.storage}" if variant.ram else variant.storage,
        'variant_id': variant.id,
        'base_price': float(base_price),
        'mint_price': float(base_price),
        'min_price': float(result['min_floor']),
        'doorstep_fee': float(result['doorstep_fee']),
        'accessory_bonus': float(result['total_bonus']),
        'gross_estimated_price': float(result['gross_offer']),
        'total_deduction': float(result['total_deduction']),
        'estimated_price': float(result['estimated_price']),
        'is_rejected': False,
        'is_dead_device': False,
        'currency': 'INR',
        'deductions': result['deductions'],
    })

# ================= 6. INITIAL HEALTH CHECK TRIAGE QUESTIONS =================
def _normalize_triage_data(raw_data):
    data = raw_data.copy() if hasattr(raw_data, 'copy') else dict(raw_data)
    if data.get('brand') in ['', 0, '0', 'null', None]:
        data['brand'] = None
    if str(data.get('deduction_type', '')).upper() == 'FIXED':
        data['deduction_type'] = 'FLAT'
    return data


def _sync_triage_brand_overrides(triage_question, brand_overrides_data):
    """Syncs inline BrandPricingOverride rows submitted with a triage question."""
    if not isinstance(brand_overrides_data, list):
        return
    keep_brand_ids = set()
    with transaction.atomic():
        for item in brand_overrides_data:
            if not isinstance(item, dict) or not str(item.get('brand', '')).isdigit():
                continue
            raw_val = item.get('deduction_value')
            if raw_val is None or str(raw_val).strip() == '':
                continue
            bid = int(item['brand'])
            dtype = 'FLAT' if str(item.get('deduction_type', '')).upper() in ('FLAT', 'FIXED') else 'PERCENTAGE'
            val = Decimal(str(raw_val))
            BrandPricingOverride.objects.update_or_create(
                brand_id=bid,
                triage_question=triage_question,
                defaults={
                    'option': None,
                    'override_deduction_type': dtype,
                    'override_deduction_value': val,
                    'is_active': True,
                },
            )
            keep_brand_ids.add(bid)
        BrandPricingOverride.objects.filter(triage_question=triage_question).exclude(brand_id__in=keep_brand_ids).delete()


@api_view(['GET', 'POST'])
@permission_classes([AllowAny])
def triage_questions_view(request):
    """List or create Initial Health Check Yes/No questions (supports ?brand= and ?all=true)."""
    if request.method == 'GET':
        include_all = request.GET.get('all', 'false').lower() == 'true'
        brand_param = request.GET.get('brand')
        if include_all:
            questions = (
                EvaluationTriageQuestion.objects.all()
                .select_related('brand')
                .prefetch_related('brand_overrides__brand')
                .order_by('display_order', 'id')
            )
            if brand_param:
                if str(brand_param).isdigit():
                    questions = questions.filter(Q(brand_id=int(brand_param)) | Q(brand__isnull=True))
                elif str(brand_param).lower() == 'universal':
                    questions = questions.filter(brand__isnull=True)
            return Response(EvaluationTriageQuestionSerializer(questions, many=True).data)

        resolved = _resolve_triage_questions(brand_param=brand_param)
        return Response(EvaluationTriageQuestionSerializer(resolved, many=True).data)

    if not getattr(request.user, 'is_admin_role', False):
        return Response({'detail': 'Admin access required'}, status=status.HTTP_403_FORBIDDEN)

    serializer = EvaluationTriageQuestionSerializer(data=_normalize_triage_data(request.data))
    if serializer.is_valid():
        q = serializer.save()
        if isinstance(request.data, dict) and 'brand_overrides' in request.data:
            _sync_triage_brand_overrides(q, request.data.get('brand_overrides'))
        from apps.catalog.views import bump_catalog_version
        bump_catalog_version('triage')
        bump_catalog_version('deductions')
        return Response(EvaluationTriageQuestionSerializer(q).data, status=status.HTTP_201_CREATED)
    return Response(serializer.errors, status=status.HTTP_400_BAD_REQUEST)

@api_view(['GET', 'PUT', 'PATCH', 'DELETE'])
@permission_classes([AllowAny])
def triage_question_detail_view(request, pk):
    try:
        q = EvaluationTriageQuestion.objects.get(pk=pk)
    except EvaluationTriageQuestion.DoesNotExist:
        return Response({'detail': 'Question not found'}, status=status.HTTP_404_NOT_FOUND)

    if request.method == 'GET':
        return Response(EvaluationTriageQuestionSerializer(q).data)

    if not getattr(request.user, 'is_admin_role', False):
        return Response({'detail': 'Admin access required'}, status=status.HTTP_403_FORBIDDEN)

    if request.method in ['PUT', 'PATCH']:
        serializer = EvaluationTriageQuestionSerializer(q, data=_normalize_triage_data(request.data), partial=True)
        if serializer.is_valid():
            q = serializer.save()
            if isinstance(request.data, dict) and 'brand_overrides' in request.data:
                _sync_triage_brand_overrides(q, request.data.get('brand_overrides'))
            from apps.catalog.views import bump_catalog_version
            bump_catalog_version('triage')
            bump_catalog_version('deductions')
            return Response(EvaluationTriageQuestionSerializer(q).data)
        return Response(serializer.errors, status=status.HTTP_400_BAD_REQUEST)

    elif request.method == 'DELETE':
        permanent = request.GET.get('permanent', 'false').lower() == 'true'
        if permanent:
            q.delete()
        else:
            q.is_active = not q.is_active  # Toggle active status or deactivate
            q.save()
        from apps.catalog.views import bump_catalog_version
        bump_catalog_version('triage')
        return Response(status=status.HTTP_204_NO_CONTENT)

@api_view(['GET'])
@permission_classes([IsAuthenticated])
def price_history_list_view(request):
    """Admin view of all price changes and audit log"""
    if not getattr(request.user, 'is_admin_role', False):
        return Response({'detail': 'Admin access required'}, status=status.HTTP_403_FORBIDDEN)
    
    variant_id = request.GET.get('variant')
    queryset = PriceHistory.objects.all().select_related('variant__model__brand', 'changed_by')
    if variant_id:
        queryset = queryset.filter(variant_id=variant_id)
    
    serializer = PriceHistorySerializer(queryset, many=True)
    return Response(serializer.data)

@api_view(['POST'])
@permission_classes([IsAuthenticated])
def copy_questions_from_brand_view(request):
    """
    Clones all condition questions, visual Base64 illustrations, and deduction values
    from a source brand to a target brand, with optional mandatory toggle.
    Guarantees unique codes <= 50 chars and transaction atomicity with JSON responses.
    """
    if not getattr(request.user, 'is_admin_role', False):
        return Response({'detail': 'Admin access required'}, status=status.HTTP_403_FORBIDDEN)
    
    source_brand_id = request.data.get('source_brand_id')
    target_brand_id = request.data.get('target_brand_id')
    mark_mandatory = request.data.get('mark_mandatory', True)
    overwrite = request.data.get('overwrite', False)
    
    if not target_brand_id:
        return Response({'detail': 'target_brand_id is required'}, status=status.HTTP_400_BAD_REQUEST)
    
    try:
        target_brand = Brand.objects.get(id=target_brand_id)
    except Brand.DoesNotExist:
        return Response({'detail': 'Target brand not found'}, status=status.HTTP_404_NOT_FOUND)
    
    if source_brand_id:
        try:
            source_brand = Brand.objects.get(id=source_brand_id)
            source_cats = ConditionCategory.objects.filter(brand=source_brand, is_active=True).prefetch_related('options')
            if not source_cats.exists():
                # Fallback to universal questions if brand has none configured specifically
                source_cats = ConditionCategory.objects.filter(brand__isnull=True, is_active=True).prefetch_related('options')
        except Brand.DoesNotExist:
            return Response({'detail': 'Source brand not found'}, status=status.HTTP_404_NOT_FOUND)
    else:
        source_cats = ConditionCategory.objects.filter(brand__isnull=True, is_active=True).prefetch_related('options')
    
    if not source_cats.exists():
        return Response({'detail': 'No condition questions found to copy from.'}, status=status.HTTP_404_NOT_FOUND)
    
    import uuid
    from django.db import transaction
    
    brand_prefix = (target_brand.slug or target_brand.name[:6]).upper().replace('-', '_')[:8]
    
    try:
        with transaction.atomic():
            if overwrite:
                ConditionCategory.objects.filter(brand=target_brand).delete()
                
            copied_cats = 0
            copied_opts = 0
            
            for src_cat in source_cats:
                new_cat = ConditionCategory.objects.create(
                    device_category=src_cat.device_category,
                    brand=target_brand,
                    step_number=src_cat.step_number,
                    name=src_cat.name,
                    subtitle=src_cat.subtitle,
                    selection_type=src_cat.selection_type,
                    pro_tip=src_cat.pro_tip,
                    icon_name=src_cat.icon_name,
                    image_base64=src_cat.image_base64,
                    is_mandatory=mark_mandatory if mark_mandatory is not None else src_cat.is_mandatory,
                    display_order=src_cat.display_order,
                    is_active=True
                )
                copied_cats += 1
                
                for src_opt in src_cat.options.filter(is_active=True):
                    clean_code = src_opt.code.split('_', 1)[-1] if '_' in src_opt.code else src_opt.code
                    short_hash = uuid.uuid4().hex[:6].upper()
                    unique_code = f"{brand_prefix}_{clean_code[:30]}_{short_hash}"[:50]
                    
                    while ConditionOption.objects.filter(code=unique_code).exists():
                        short_hash = uuid.uuid4().hex[:6].upper()
                        unique_code = f"{brand_prefix}_{clean_code[:30]}_{short_hash}"[:50]
                    
                    ConditionOption.objects.create(
                        category=new_cat,
                        code=unique_code,
                        title=src_opt.title,
                        description=src_opt.description,
                        image_base64=src_opt.image_base64,
                        is_defect=src_opt.is_defect,
                        is_accessory_bonus=src_opt.is_accessory_bonus,
                        is_warranty=src_opt.is_warranty,
                        deduction_type=src_opt.deduction_type,
                        default_deduction_value=src_opt.default_deduction_value,
                        exclusive_group=src_opt.exclusive_group,
                        is_rejection=src_opt.is_rejection,
                        display_order=src_opt.display_order,
                        is_active=True
                    )
                    copied_opts += 1
                    
        return Response({
            'detail': f'Successfully cloned {copied_cats} question categories and {copied_opts} options to {target_brand.name}.',
            'target_brand': target_brand.name,
            'copied_categories': copied_cats,
            'copied_options': copied_opts
        }, status=status.HTTP_201_CREATED)
    except Exception as e:
        return Response({'detail': f'Failed to copy questions: {str(e)}'}, status=status.HTTP_400_BAD_REQUEST)


@api_view(['POST'])
@permission_classes([IsAuthenticated])
def valuation_bulk_delete_view(request):
    """Bulk delete questionnaire steps (categories) or deduction options (Admin only)"""
    if not getattr(request.user, 'is_admin_role', False):
        return Response({'detail': 'Admin access required'}, status=status.HTTP_403_FORBIDDEN)

    target = str(request.data.get('target', '')).strip().lower()
    ids = request.data.get('ids', [])
    delete_all = bool(request.data.get('all', False))

    if not delete_all and (not isinstance(ids, list) or len(ids) == 0):
        return Response({'detail': 'Provide ids list or set all=true'}, status=status.HTTP_400_BAD_REQUEST)

    from apps.sales.models import PhoneSaleConditionAnswer

    with transaction.atomic():
        if target == 'categories':
            qs = ConditionCategory.objects.all() if delete_all else ConditionCategory.objects.filter(id__in=ids)
            opt_ids = list(ConditionOption.objects.filter(category__in=qs).values_list('id', flat=True))
            if opt_ids:
                PhoneSaleConditionAnswer.objects.filter(option_id__in=opt_ids).update(option=None)
            count = qs.count()
            ConditionOption.objects.filter(category__in=qs).delete()
            qs.delete()
        elif target == 'options':
            qs = ConditionOption.objects.all() if delete_all else ConditionOption.objects.filter(id__in=ids)
            PhoneSaleConditionAnswer.objects.filter(option__in=qs).update(option=None)
            count = qs.count()
            qs.delete()
        else:
            return Response({'detail': f'Unsupported target: {target}'}, status=status.HTTP_400_BAD_REQUEST)

    return Response({'deleted': count, 'target': target, 'message': f'Successfully deleted {count} {target}'})


def _build_overrides_payload(brand_id, existing_qs, brand_overrides_qs=None):
    """Builds shared triage + questionnaire + warranty items payload for Model or Brand override UIs."""
    opt_ov_map = {
        ov.option_id: {'deduction_type': ov.override_deduction_type, 'deduction_value': float(ov.override_deduction_value)}
        for ov in existing_qs if ov.option_id
    }
    tq_ov_map = {
        ov.triage_question_id: {'deduction_type': ov.override_deduction_type, 'deduction_value': float(ov.override_deduction_value)}
        for ov in existing_qs if ov.triage_question_id
    }

    brand_opt_map = {}
    brand_tq_map = {}
    brand_tq_code_map = {}
    if brand_overrides_qs is not None:
        for bo in brand_overrides_qs:
            ov_dict = {'deduction_type': bo.override_deduction_type, 'deduction_value': float(bo.override_deduction_value)}
            if bo.option_id:
                brand_opt_map[bo.option_id] = ov_dict
            elif bo.triage_question_id:
                brand_tq_map[bo.triage_question_id] = ov_dict
                if getattr(bo, 'triage_question', None) and bo.triage_question.code:
                    brand_tq_code_map[bo.triage_question.code.strip().upper()] = ov_dict

    triage_list = []
    for tq in _resolve_triage_questions(brand_param=brand_id):
        b_ov = brand_tq_map.get(tq.id) or brand_tq_code_map.get(str(tq.code or '').strip().upper())
        triage_list.append({
            'id': tq.id,
            'code': tq.code,
            'brand': tq.brand_id,
            'question_text': tq.question_text,
            'default_type': tq.deduction_type,
            'default_value': float(tq.deduction_value_on_no),
            'brand_override': b_ov,
            'override': tq_ov_map.get(tq.id),
        })

    cats_qs = list(ConditionCategory.objects.filter(is_active=True).filter(
        Q(brand__isnull=True) | Q(brand_id=brand_id)
    ).prefetch_related('options').order_by('step_number', 'display_order'))

    # Deduplicate Brand-specific vs Universal steps by normalized name (Brand wins)
    brand_specific_cats = [c for c in cats_qs if c.brand_id]
    universal_cats = [c for c in cats_qs if not c.brand_id]
    dedup_cats = []
    seen_cat_names = set()
    for cat in brand_specific_cats + universal_cats:
        key = cat.name.strip().lower()
        if key not in seen_cat_names:
            seen_cat_names.add(key)
            dedup_cats.append(cat)
    dedup_cats.sort(key=lambda c: (c.step_number, c.display_order))

    cat_list = []
    for cat in dedup_cats:
        opts = []
        for opt in cat.options.filter(is_active=True).order_by('display_order'):
            opts.append({
                'id': opt.id,
                'code': opt.code,
                'title': opt.title,
                'is_warranty': bool(opt.is_warranty),
                'is_accessory_bonus': bool(opt.is_accessory_bonus),
                'default_type': opt.deduction_type,
                'default_value': float(opt.default_deduction_value),
                'brand_override': brand_opt_map.get(opt.id),
                'override': opt_ov_map.get(opt.id),
            })
        cat_list.append({
            'id': cat.id,
            'step_number': cat.step_number,
            'name': cat.name,
            'brand': cat.brand_id,
            'options': opts,
        })

    return triage_list, cat_list


def _save_override_records(override_cls, scope_kwargs, option_overrides, triage_overrides):
    """Shared atomic saver for ModelPricingOverride and BrandPricingOverride."""
    saved = 0
    cleared = 0
    with transaction.atomic():
        for item in option_overrides:
            if not isinstance(item, dict) or not str(item.get('option_id', '')).isdigit():
                continue
            oid = int(item['option_id'])
            raw_val = item.get('deduction_value')
            if raw_val is None or str(raw_val).strip() == '':
                deleted, _ = override_cls.objects.filter(**scope_kwargs, option_id=oid).delete()
                cleared += deleted
            else:
                dtype = 'FLAT' if str(item.get('deduction_type', '')).upper() in ('FLAT', 'FIXED') else 'PERCENTAGE'
                val = Decimal(str(raw_val))
                override_cls.objects.update_or_create(
                    **scope_kwargs,
                    option_id=oid,
                    defaults={
                        'triage_question': None,
                        'override_deduction_type': dtype,
                        'override_deduction_value': val,
                        'is_active': True,
                    },
                )
                saved += 1

        for item in triage_overrides:
            if not isinstance(item, dict) or not str(item.get('triage_id', '')).isdigit():
                continue
            tid = int(item['triage_id'])
            raw_val = item.get('deduction_value')
            if raw_val is None or str(raw_val).strip() == '':
                deleted, _ = override_cls.objects.filter(**scope_kwargs, triage_question_id=tid).delete()
                cleared += deleted
            else:
                dtype = 'FLAT' if str(item.get('deduction_type', '')).upper() in ('FLAT', 'FIXED') else 'PERCENTAGE'
                val = Decimal(str(raw_val))
                override_cls.objects.update_or_create(
                    **scope_kwargs,
                    triage_question_id=tid,
                    defaults={
                        'option': None,
                        'override_deduction_type': dtype,
                        'override_deduction_value': val,
                        'is_active': True,
                    },
                )
                saved += 1
    return saved, cleared


@api_view(['GET'])
@permission_classes([IsAuthenticated])
def model_overrides_view(request):
    """Returns triage, questionnaire, and warranty/age items with active model overrides."""
    if not getattr(request.user, 'is_admin_role', False):
        return Response({'detail': 'Admin access required'}, status=status.HTTP_403_FORBIDDEN)

    model_id = request.GET.get('model_id')
    if not model_id or not str(model_id).isdigit():
        return Response({'detail': 'Valid model_id is required'}, status=status.HTTP_400_BAD_REQUEST)

    from apps.catalog.models import PhoneModel
    try:
        phone_model = PhoneModel.objects.select_related('brand').get(pk=int(model_id))
    except PhoneModel.DoesNotExist:
        return Response({'detail': 'Phone model not found'}, status=status.HTTP_404_NOT_FOUND)

    existing_qs = ModelPricingOverride.objects.filter(phone_model=phone_model, is_active=True)
    brand_qs = BrandPricingOverride.objects.filter(brand_id=phone_model.brand_id, is_active=True).select_related('triage_question') if phone_model.brand_id else []
    triage_list, cat_list = _build_overrides_payload(phone_model.brand_id, existing_qs, brand_overrides_qs=brand_qs)

    return Response({
        'model': {
            'id': phone_model.id,
            'name': phone_model.name,
            'brand_id': phone_model.brand_id,
            'brand_name': phone_model.brand.name if phone_model.brand else '',
        },
        'triage_questions': triage_list,
        'categories': cat_list,
    })


@api_view(['POST'])
@permission_classes([IsAuthenticated])
def model_overrides_save_view(request):
    """Saves or resets model-wise percentage/flat overrides for triage & condition options."""
    if not getattr(request.user, 'is_admin_role', False):
        return Response({'detail': 'Admin access required'}, status=status.HTTP_403_FORBIDDEN)

    data = request.data if isinstance(request.data, dict) else {}
    model_id = data.get('model_id')
    if not model_id or not str(model_id).isdigit():
        return Response({'detail': 'Valid model_id is required'}, status=status.HTTP_400_BAD_REQUEST)

    from apps.catalog.models import PhoneModel
    try:
        phone_model = PhoneModel.objects.get(pk=int(model_id))
    except PhoneModel.DoesNotExist:
        return Response({'detail': 'Phone model not found'}, status=status.HTTP_404_NOT_FOUND)

    saved, cleared = _save_override_records(
        ModelPricingOverride,
        {'phone_model': phone_model},
        data.get('option_overrides') or [],
        data.get('triage_overrides') or [],
    )
    return Response({'success': True, 'saved': saved, 'cleared': cleared})


@api_view(['GET'])
@permission_classes([IsAuthenticated])
def brand_overrides_view(request):
    """Returns triage, questionnaire, and warranty/age items with active brand-level overrides."""
    if not getattr(request.user, 'is_admin_role', False):
        return Response({'detail': 'Admin access required'}, status=status.HTTP_403_FORBIDDEN)

    brand_id = request.GET.get('brand_id')
    if not brand_id or not str(brand_id).isdigit():
        return Response({'detail': 'Valid brand_id is required'}, status=status.HTTP_400_BAD_REQUEST)

    try:
        brand = Brand.objects.get(pk=int(brand_id))
    except Brand.DoesNotExist:
        return Response({'detail': 'Brand not found'}, status=status.HTTP_404_NOT_FOUND)

    existing_qs = BrandPricingOverride.objects.filter(brand=brand, is_active=True)
    triage_list, cat_list = _build_overrides_payload(brand.id, existing_qs)

    return Response({
        'brand': {'id': brand.id, 'name': brand.name},
        'triage_questions': triage_list,
        'categories': cat_list,
    })


@api_view(['POST'])
@permission_classes([IsAuthenticated])
def brand_overrides_save_view(request):
    """Saves or resets brand-wise percentage/flat overrides (applies to all models of that brand)."""
    if not getattr(request.user, 'is_admin_role', False):
        return Response({'detail': 'Admin access required'}, status=status.HTTP_403_FORBIDDEN)

    data = request.data if isinstance(request.data, dict) else {}
    brand_id = data.get('brand_id')
    if not brand_id or not str(brand_id).isdigit():
        return Response({'detail': 'Valid brand_id is required'}, status=status.HTTP_400_BAD_REQUEST)

    try:
        brand = Brand.objects.get(pk=int(brand_id))
    except Brand.DoesNotExist:
        return Response({'detail': 'Brand not found'}, status=status.HTTP_404_NOT_FOUND)

    saved, cleared = _save_override_records(
        BrandPricingOverride,
        {'brand': brand},
        data.get('option_overrides') or [],
        data.get('triage_overrides') or [],
    )
    from apps.catalog.views import bump_catalog_version
    bump_catalog_version('deductions')
    bump_catalog_version('triage')
    return Response({'success': True, 'saved': saved, 'cleared': cleared})

