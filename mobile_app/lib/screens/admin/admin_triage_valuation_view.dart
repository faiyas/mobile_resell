import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import '../../config/theme.dart';
import '../../models/models.dart';
import '../../services/api_service.dart';
import '../../widgets/glass_container.dart';
import '../../widgets/model_overrides_sheet.dart';
import '../../utils/image_helper.dart';
import '../../utils/app_toast.dart';

class AdminTriageValuationView extends StatefulWidget {
  final VoidCallback onRefresh;

  const AdminTriageValuationView({super.key, required this.onRefresh});

  @override
  State<AdminTriageValuationView> createState() => _AdminTriageValuationViewState();
}

class _AdminTriageValuationViewState extends State<AdminTriageValuationView> with SingleTickerProviderStateMixin {
  final ApiService _api = ApiService();
  final ImagePicker _picker = ImagePicker();
  late TabController _tabController;

  List<EvaluationTriageQuestionModel> _triageQuestions = [];
  List<ConditionCategoryModel> _conditionSteps = [];
  List<BrandModel> _brands = [];
  BrandModel? _selectedBrandFilter;
  Map<int, Map<String, dynamic>> _brandOptionOverrides = {};
  final Set<int> _expandedStepIds = {};
  bool _isLoading = true;
  String _stepsSearch = '';
  int _stepsPage = 1;
  String _rulesSearch = '';
  int _rulesPage = 1;

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 3, vsync: this);
    _loadAllValuationData();
  }

  @override
  void dispose() {
    _tabController.dispose();
    super.dispose();
  }

  Future<void> _loadAllValuationData() async {
    setState(() => _isLoading = true);
    try {
      final triage = await _api.getTriageQuestions(all: true);
      final brands = await _api.getBrands();
      final steps = await _api.getConditionCategories(brandId: _selectedBrandFilter?.id, forceRefresh: true);
      final Map<int, Map<String, dynamic>> bOptMap = {};
      if (_selectedBrandFilter != null) {
        try {
          final boRes = await _api.getBrandOverrides(_selectedBrandFilter!.id);
          for (final rawCat in (boRes['categories'] as List? ?? [])) {
            for (final rawOpt in ((rawCat as Map)['options'] as List? ?? [])) {
              final opt = Map<String, dynamic>.from(rawOpt as Map);
              final ov = opt['override'] as Map?;
              final oid = int.tryParse(opt['id']?.toString() ?? '');
              if (oid != null && ov != null) {
                bOptMap[oid] = Map<String, dynamic>.from(ov);
              }
            }
          }
        } catch (_) {}
      }

      if (mounted) {
        setState(() {
          _triageQuestions = triage;
          _brands = brands;
          _conditionSteps = steps;
          _brandOptionOverrides = bOptMap;
          _isLoading = false;
        });
      }
    } catch (_) {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  // ================= 1. TRIAGE QUESTION CRUD =================
  void _showTriageQuestionModal([EvaluationTriageQuestionModel? existing]) {
    final textCtrl = TextEditingController(text: existing?.questionText ?? '');
    final subCtrl = TextEditingController(text: existing?.subtitle ?? '');
    final orderCtrl = TextEditingController(text: (existing?.displayOrder ?? (_triageQuestions.length + 1)).toString());
    final deductionCtrl = TextEditingController(text: (existing?.deductionValueOnNo ?? 0.0).toStringAsFixed(0));
    final List<String> selectedDisabledCodes = List<String>.from(existing?.disablesQuestionCodes ?? []);
    int? selectedBrandId = existing?.brand;
    if (selectedBrandId != null && !_brands.any((b) => b.id == selectedBrandId)) {
      selectedBrandId = null;
    }
    String deductionType = (existing?.deductionType == 'FLAT' || existing?.deductionType == 'FIXED')
        ? 'FLAT'
        : 'PERCENTAGE';

    final List<Map<String, dynamic>> brandOverrides = (existing?.brandOverrides ?? []).map((bo) {
      final bId = int.tryParse(bo['brand']?.toString() ?? '');
      final matchedBrand = _brands.where((b) => b.id == bId).firstOrNull;
      return {
        'brand': bId,
        'brand_name': bo['brand_name']?.toString() ?? matchedBrand?.name ?? 'Brand',
        'deduction_type': bo['deduction_type'] == 'FLAT' ? 'FLAT' : 'PERCENTAGE',
        'deduction_value': double.tryParse(bo['deduction_value']?.toString() ?? '') ?? 0.0,
      };
    }).where((bo) => bo['brand'] != null).toList();

    final usedBrandIds = brandOverrides.map((e) => e['brand'] as int).toSet();
    final appleBrand = _brands.where((b) => b.name.toLowerCase() == 'apple' && !usedBrandIds.contains(b.id)).firstOrNull;
    final firstAvailBrand = appleBrand ?? _brands.where((b) => !usedBrandIds.contains(b.id)).firstOrNull;
    int? newOverrideBrandId = firstAvailBrand?.id;

    bool isSaving = false;

    final otherQuestions = _triageQuestions.where((q) => q.code != existing?.code).toList();

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setM) => Padding(
          padding: EdgeInsets.only(bottom: MediaQuery.of(ctx).viewInsets.bottom, left: 20, right: 20, top: 20),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Center(child: Container(width: 40, height: 4, decoration: BoxDecoration(color: Colors.grey.shade300, borderRadius: BorderRadius.circular(10)))),
                const SizedBox(height: 14),
                Text(existing == null ? 'Add Triage Health Check' : 'Edit Triage Gate #${existing.displayOrder}', style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 17)),
                const Text('Initial pre-qualification Yes/No question for device valuation', style: TextStyle(color: AppTheme.textSecondary, fontSize: 12)),
                const SizedBox(height: 16),
                DropdownButtonFormField<int?>(
                  value: selectedBrandId,
                  decoration: InputDecoration(
                    labelText: 'Question Wording Scope',
                    filled: true,
                    fillColor: Colors.grey.shade100,
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide.none),
                    contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
                  ),
                  items: [
                    const DropdownMenuItem<int?>(value: null, child: Text('🌐 Universal (App + Web)', style: TextStyle(fontSize: 13))),
                    ..._brands.map((b) => DropdownMenuItem<int?>(
                          value: b.id,
                          child: Text('${b.name} (Brand Wording)', style: const TextStyle(fontSize: 13)),
                        )),
                  ],
                  onChanged: (val) => setM(() => selectedBrandId = val),
                ),
                const SizedBox(height: 12),
                const Text('Question Text', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 12)),
                const SizedBox(height: 6),
                TextField(
                  controller: textCtrl,
                  decoration: InputDecoration(
                    hintText: 'e.g. Does the phone switch on?',
                    filled: true,
                    fillColor: Colors.grey.shade100,
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide.none),
                  ),
                ),
                const SizedBox(height: 12),
                const Text('Subtitle / Hint', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 12)),
                const SizedBox(height: 6),
                TextField(
                  controller: subCtrl,
                  decoration: InputDecoration(
                    hintText: 'e.g. Device must display home screen without charger',
                    filled: true,
                    fillColor: Colors.grey.shade100,
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide.none),
                  ),
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text('Deduction Type', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 12)),
                          const SizedBox(height: 6),
                          DropdownButtonFormField<String>(
                            value: deductionType,
                            decoration: InputDecoration(
                              filled: true,
                              fillColor: Colors.grey.shade100,
                              border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide.none),
                              contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
                            ),
                            items: const [
                              DropdownMenuItem(value: 'PERCENTAGE', child: Text('Percentage (%)', style: TextStyle(fontSize: 13))),
                              DropdownMenuItem(value: 'FLAT', child: Text('Flat Rupee (₹)', style: TextStyle(fontSize: 13))),
                            ],
                            onChanged: (val) {
                              if (val != null) setM(() => deductionType = val);
                            },
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            deductionType == 'PERCENTAGE' ? 'Default (Android/Other) %' : 'Default (Android/Other) ₹',
                            style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 12),
                          ),
                          const SizedBox(height: 6),
                          TextField(
                            controller: deductionCtrl,
                            keyboardType: TextInputType.number,
                            decoration: InputDecoration(
                              suffixText: deductionType == 'PERCENTAGE' ? '%' : '₹',
                              filled: true,
                              fillColor: Colors.grey.shade100,
                              border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide.none),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                // Brand-Wise % Overrides (Applies to App + Web)
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: Colors.amber.shade50,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: Colors.amber.shade200),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'Brand-Wise % Overrides (App + Web)',
                        style: TextStyle(fontWeight: FontWeight.w900, fontSize: 12),
                      ),
                      const SizedBox(height: 2),
                      const Text(
                        'Default above applies to Android/other brands. Add Apple (or any brand) here for a separate rate.',
                        style: TextStyle(fontSize: 11, color: AppTheme.textSecondary),
                      ),
                      const SizedBox(height: 8),
                      ...brandOverrides.asMap().entries.map((entry) {
                        final idx = entry.key;
                        final bo = entry.value;
                        return Container(
                          margin: const EdgeInsets.only(bottom: 6),
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                          decoration: BoxDecoration(
                            color: Colors.white,
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(color: Colors.amber.shade200),
                          ),
                          child: Row(
                            children: [
                              Expanded(
                                child: Text(bo['brand_name']?.toString() ?? 'Brand',
                                    style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 12)),
                              ),
                              DropdownButton<String>(
                                value: bo['deduction_type'] == 'FLAT' ? 'FLAT' : 'PERCENTAGE',
                                underline: const SizedBox.shrink(),
                                items: const [
                                  DropdownMenuItem(value: 'PERCENTAGE', child: Text('%', style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold))),
                                  DropdownMenuItem(value: 'FLAT', child: Text('₹', style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold))),
                                ],
                                onChanged: (v) {
                                  if (v != null) setM(() => brandOverrides[idx]['deduction_type'] = v);
                                },
                              ),
                              const SizedBox(width: 6),
                              SizedBox(
                                width: 68,
                                child: TextFormField(
                                  initialValue: (bo['deduction_value'] ?? 0).toString(),
                                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                                  decoration: InputDecoration(
                                    isDense: true,
                                    contentPadding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
                                  ),
                                  onChanged: (v) => brandOverrides[idx]['deduction_value'] = double.tryParse(v) ?? 0.0,
                                ),
                              ),
                              IconButton(
                                icon: const Icon(Icons.close, size: 16, color: Colors.red),
                                onPressed: () => setM(() {
                                  brandOverrides.removeAt(idx);
                                  final used = brandOverrides.map((e) => e['brand'] as int).toSet();
                                  newOverrideBrandId = _brands.where((b) => !used.contains(b.id)).firstOrNull?.id;
                                }),
                              ),
                            ],
                          ),
                        );
                      }),
                      if (_brands.any((b) => !brandOverrides.any((bo) => bo['brand'] == b.id)))
                        Row(
                          children: [
                            Expanded(
                              child: DropdownButtonFormField<int>(
                                value: newOverrideBrandId,
                                decoration: InputDecoration(
                                  isDense: true,
                                  filled: true,
                                  fillColor: Colors.white,
                                  contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: BorderSide.none),
                                ),
                                items: _brands
                                    .where((b) => !brandOverrides.any((bo) => bo['brand'] == b.id))
                                    .map((b) => DropdownMenuItem<int>(value: b.id, child: Text(b.name, style: const TextStyle(fontSize: 12))))
                                    .toList(),
                                onChanged: (v) => setM(() => newOverrideBrandId = v),
                              ),
                            ),
                            const SizedBox(width: 8),
                            ElevatedButton(
                              style: ElevatedButton.styleFrom(
                                backgroundColor: Colors.amber.shade700,
                                foregroundColor: Colors.white,
                                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                              ),
                              onPressed: () {
                                final bObj = _brands.where((b) => b.id == newOverrideBrandId).firstOrNull;
                                if (bObj == null) return;
                                setM(() {
                                  brandOverrides.add({
                                    'brand': bObj.id,
                                    'brand_name': bObj.name,
                                    'deduction_type': deductionType,
                                    'deduction_value': double.tryParse(deductionCtrl.text) ?? 0.0,
                                  });
                                  final used = brandOverrides.map((e) => e['brand'] as int).toSet();
                                  newOverrideBrandId = _brands.where((b) => !used.contains(b.id)).firstOrNull?.id;
                                });
                              },
                              child: const Text('+ Add Brand %', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800)),
                            ),
                          ],
                        ),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                const Text('Gate Order', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 12)),
                const SizedBox(height: 6),
                TextField(
                  controller: orderCtrl,
                  keyboardType: TextInputType.number,
                  decoration: InputDecoration(
                    filled: true,
                    fillColor: Colors.grey.shade100,
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide.none),
                  ),
                ),
                if (otherQuestions.isNotEmpty) ...[
                  const SizedBox(height: 14),
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: Colors.grey.shade50,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: Colors.grey.shade200),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          '🔗 Dynamic Gating: If answered "NO", automatically turn OFF:',
                          style: TextStyle(fontWeight: FontWeight.w800, fontSize: 12, color: AppTheme.textPrimary),
                        ),
                        const SizedBox(height: 4),
                        const Text(
                          'Select follow-up questions to skip/hide when customer answers "No".',
                          style: TextStyle(fontSize: 11, color: AppTheme.textSecondary),
                        ),
                        const SizedBox(height: 6),
                        ...otherQuestions.map((otherQ) {
                          final isChecked = selectedDisabledCodes.contains(otherQ.code);
                          return CheckboxListTile(
                            dense: true,
                            contentPadding: EdgeInsets.zero,
                            controlAffinity: ListTileControlAffinity.leading,
                            activeColor: AppTheme.primaryGreen,
                            title: Text(otherQ.questionText, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
                            value: isChecked,
                            onChanged: (checked) {
                              setM(() {
                                if (checked == true) {
                                  if (!selectedDisabledCodes.contains(otherQ.code)) {
                                    selectedDisabledCodes.add(otherQ.code);
                                  }
                                } else {
                                  selectedDisabledCodes.remove(otherQ.code);
                                }
                              });
                            },
                          );
                        }),
                      ],
                    ),
                  ),
                ],
                const SizedBox(height: 16),
                SizedBox(
                  width: double.infinity,
                  height: 50,
                  child: ElevatedButton(
                    style: ElevatedButton.styleFrom(backgroundColor: AppTheme.primaryGreen, foregroundColor: Colors.white, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14))),
                    onPressed: isSaving
                        ? null
                        : () async {
                            final qText = textCtrl.text.trim();
                            if (qText.isEmpty) return;
                            final order = int.tryParse(orderCtrl.text) ?? 1;
                            final ded = double.tryParse(deductionCtrl.text) ?? 0.0;
                            setM(() => isSaving = true);
                            try {
                              final payload = {
                                'brand': selectedBrandId,
                                'question_text': qText,
                                'subtitle': subCtrl.text.trim(),
                                'display_order': order,
                                'deduction_value_on_no': ded,
                                'deduction_type': deductionType,
                                'is_power_on_gate': false,
                                'disables_question_codes': selectedDisabledCodes,
                                'brand_overrides': brandOverrides,
                                'is_active': true,
                              };
                              if (existing == null) {
                                await _api.createTriageQuestion(payload);
                              } else {
                                await _api.updateTriageQuestion(existing.id, payload);
                              }
                              if (ctx.mounted) Navigator.pop(ctx);
                              _loadAllValuationData();
                            } catch (e) {
                              setM(() => isSaving = false);
                              if (ctx.mounted) AppToast.show(ctx, 'Error: $e');
                            }
                          },
                    child: isSaving
                        ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2))
                        : Text(existing == null ? 'Create Question' : 'Save Changes', style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 15)),
                  ),
                ),
                const SizedBox(height: 20),
              ],
            ),
          ),
        ),
      ),
    );
  }

  void _confirmDeleteTriage(EvaluationTriageQuestionModel q) {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delete Triage Question?'),
        content: Text('Remove "${q.questionText}" from pre-qualification?'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: Colors.red),
            onPressed: () async {
              Navigator.pop(ctx);
              try {
                await _api.deleteTriageQuestion(q.id);
                _loadAllValuationData();
              } catch (e) {
                if (mounted) AppToast.show(context, 'Error: $e');
              }
            },
            child: const Text('Delete', style: TextStyle(color: Colors.white)),
          ),
        ],
      ),
    );
  }

  Future<void> _openConditionImageCrawlPicker(String initialQuery, ValueChanged<String> onSelected) async {
    final qCtrl = TextEditingController(text: initialQuery.trim());
    bool loading = false;
    String? errorMsg;
    List<String> images = [];

    Future<void> runSearch(StateSetter setS) async {
      final q = qCtrl.text.trim();
      if (q.length < 2) {
        setS(() => errorMsg = 'Enter at least 2 characters');
        return;
      }
      setS(() {
        loading = true;
        errorMsg = null;
      });
      try {
        final res = await _api.aiSearchModelImages(q, limit: 6, kind: 'condition');
        final raw = (res['images'] as List? ?? []);
        final list = raw
            .map((e) => (e is Map ? e['image_base64']?.toString() : null) ?? '')
            .where((s) => s.isNotEmpty)
            .toList();
        setS(() {
          images = list;
          loading = false;
          if (list.isEmpty) errorMsg = 'No images found.';
        });
      } catch (e) {
        setS(() {
          loading = false;
          errorMsg = e.toString().replaceFirst('Exception: ', '');
        });
      }
    }

    await showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setS) => Padding(
          padding: EdgeInsets.only(bottom: MediaQuery.of(ctx).viewInsets.bottom + 20, left: 20, right: 20, top: 18),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text('Crawl Defect / Step Illustration', style: TextStyle(fontWeight: FontWeight.w900, fontSize: 16)),
              const Text('Returns WebP/PNG icons compatible with both Web & Play Store 1.0.0', style: TextStyle(fontSize: 11.5, color: AppTheme.textSecondary)),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: qCtrl,
                      decoration: InputDecoration(
                        hintText: 'e.g. cracked phone screen icon',
                        isDense: true,
                        filled: true,
                        fillColor: Colors.grey.shade100,
                        border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide.none),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  ElevatedButton(
                    style: ElevatedButton.styleFrom(backgroundColor: AppTheme.primaryGreen, foregroundColor: Colors.white),
                    onPressed: loading ? null : () => runSearch(setS),
                    child: Text(loading ? '...' : 'Search', style: const TextStyle(fontWeight: FontWeight.w800)),
                  ),
                ],
              ),
              if (errorMsg != null) ...[
                const SizedBox(height: 8),
                Text(errorMsg!, style: const TextStyle(color: Colors.red, fontSize: 12, fontWeight: FontWeight.bold)),
              ],
              const SizedBox(height: 12),
              if (loading)
                const Center(child: Padding(padding: EdgeInsets.all(20), child: CircularProgressIndicator()))
              else if (images.isNotEmpty)
                GridView.builder(
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: 3,
                    crossAxisSpacing: 8,
                    mainAxisSpacing: 8,
                  ),
                  itemCount: images.length,
                  itemBuilder: (_, idx) {
                    final uri = images[idx];
                    final bytes = ImageHelper.decodeBase64(uri);
                    return InkWell(
                      onTap: () {
                        onSelected(uri);
                        Navigator.pop(ctx);
                      },
                      borderRadius: BorderRadius.circular(12),
                      child: Container(
                        padding: const EdgeInsets.all(6),
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: AppTheme.border),
                        ),
                        child: bytes != null ? Image.memory(bytes, fit: BoxFit.contain) : const Icon(Icons.broken_image),
                      ),
                    );
                  },
                ),
            ],
          ),
        ),
      ),
    );
  }

  // ================= 2. CONDITION STEP (QUESTIONNAIRE) CRUD =================
  void _showConditionStepModal([ConditionCategoryModel? existing]) {
    final nameCtrl = TextEditingController(text: existing?.name ?? '');
    final subCtrl = TextEditingController(text: existing?.subtitle ?? '');
    final stepCtrl = TextEditingController(text: (existing?.stepNumber ?? (_conditionSteps.length + 1)).toString());
    const allowedTypes = ['SINGLE', 'MULTIPLE', 'RADIO', 'ACCESSORY', 'WARRANTY'];
    String selType = (existing?.selectionType != null && allowedTypes.contains(existing!.selectionType))
        ? existing.selectionType
        : 'MULTIPLE';
    int? brandId = existing?.brand ?? _selectedBrandFilter?.id;
    if (brandId != null && !_brands.any((b) => b.id == brandId)) {
      brandId = null;
    }
    bool isMandatory = existing?.isMandatory ?? true;
    String? base64Img = (existing?.imageBase64 != null && existing!.imageBase64!.trim().isNotEmpty)
        ? existing.imageBase64
        : null;
    bool isSaving = false;

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setM) {
          final decodedImg = base64Img != null ? ImageHelper.decodeBase64(base64Img!) : null;
          return Padding(
            padding: EdgeInsets.only(bottom: MediaQuery.of(ctx).viewInsets.bottom, left: 20, right: 20, top: 20),
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Center(child: Container(width: 40, height: 4, decoration: BoxDecoration(color: Colors.grey.shade300, borderRadius: BorderRadius.circular(10)))),
                  const SizedBox(height: 14),
                  Text(existing == null ? 'Add Questionnaire Step' : 'Edit Step: ${existing.name}', style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 17)),
                  const Text('Questionnaire evaluation section for device defects/accessories', style: TextStyle(color: AppTheme.textSecondary, fontSize: 12)),
                  const SizedBox(height: 16),
                  const Text('Step Name', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 12)),
                  const SizedBox(height: 6),
                  TextField(
                    controller: nameCtrl,
                    decoration: InputDecoration(
                      hintText: 'e.g. Screen Condition, Body / Frame, Functional Tests',
                      filled: true,
                      fillColor: Colors.grey.shade100,
                      border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide.none),
                    ),
                  ),
                  const SizedBox(height: 12),
                  const Text('Subtitle / Guidance', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 12)),
                  const SizedBox(height: 6),
                  TextField(
                    controller: subCtrl,
                    decoration: InputDecoration(
                      hintText: 'e.g. Select all physical cracks and dead pixels',
                      filled: true,
                      fillColor: Colors.grey.shade100,
                      border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide.none),
                    ),
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        child: DropdownButtonFormField<String>(
                          value: selType,
                          decoration: InputDecoration(
                            labelText: 'Selection Type',
                            filled: true,
                            fillColor: Colors.grey.shade100,
                            border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide.none),
                          ),
                          items: const [
                            DropdownMenuItem(value: 'SINGLE', child: Text('Single Choice')),
                            DropdownMenuItem(value: 'MULTIPLE', child: Text('Multi-Select')),
                            DropdownMenuItem(value: 'RADIO', child: Text('Radio List')),
                            DropdownMenuItem(value: 'ACCESSORY', child: Text('Accessories')),
                            DropdownMenuItem(value: 'WARRANTY', child: Text('Warranty Gate')),
                          ],
                          onChanged: (val) => setM(() => selType = val ?? 'MULTIPLE'),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: TextField(
                          controller: stepCtrl,
                          keyboardType: TextInputType.number,
                          decoration: InputDecoration(
                            labelText: 'Step #',
                            filled: true,
                            fillColor: Colors.grey.shade100,
                            border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide.none),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  DropdownButtonFormField<int?>(
                    value: brandId,
                    decoration: InputDecoration(
                      labelText: 'Brand Specific (Optional)',
                      filled: true,
                      fillColor: Colors.grey.shade100,
                      border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide.none),
                    ),
                    items: [
                      const DropdownMenuItem(value: null, child: Text('Universal (All Brands)')),
                      ..._brands.map((b) => DropdownMenuItem(value: b.id, child: Text(b.name))),
                    ],
                    onChanged: (val) => setM(() => brandId = val),
                  ),
                  const SizedBox(height: 8),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Mandatory Step', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
                    subtitle: const Text('Customer must choose an option before proceeding', style: TextStyle(fontSize: 11, color: AppTheme.textSecondary)),
                    value: isMandatory,
                    activeColor: AppTheme.primaryGreen,
                    onChanged: (val) => setM(() => isMandatory = val),
                  ),
                  const SizedBox(height: 8),
                  const Text('Step Icon / Illustration', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 12)),
                  const SizedBox(height: 6),
                  Row(
                    children: [
                      Container(
                        width: 48,
                        height: 48,
                        decoration: BoxDecoration(color: Colors.grey.shade100, borderRadius: BorderRadius.circular(12), border: Border.all(color: AppTheme.border)),
                        child: decodedImg != null
                            ? ClipRRect(borderRadius: BorderRadius.circular(11), child: Image.memory(decodedImg, fit: BoxFit.contain))
                            : const Icon(Icons.category_rounded, color: AppTheme.textSecondary),
                      ),
                      const SizedBox(width: 12),
                      ElevatedButton.icon(
                        style: ElevatedButton.styleFrom(backgroundColor: Colors.grey.shade200, foregroundColor: Colors.black87),
                        icon: const Icon(Icons.photo_library_outlined, size: 16),
                        label: Text(base64Img != null ? 'Gallery' : 'Pick Icon', style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold)),
                        onPressed: () async {
                          final xfile = await _picker.pickImage(source: ImageSource.gallery, maxWidth: 600, imageQuality: 85);
                          if (xfile != null) {
                            final bytes = await xfile.readAsBytes();
                            setM(() => base64Img = base64Encode(bytes));
                          }
                        },
                      ),
                      const SizedBox(width: 6),
                      OutlinedButton.icon(
                        icon: const Icon(Icons.camera_alt_outlined, size: 15),
                        label: const Text('Camera', style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold)),
                        onPressed: () async {
                          final xfile = await _picker.pickImage(source: ImageSource.camera, maxWidth: 600, imageQuality: 85);
                          if (xfile != null) {
                            final bytes = await xfile.readAsBytes();
                            setM(() => base64Img = base64Encode(bytes));
                          }
                        },
                      ),
                      const SizedBox(width: 6),
                      OutlinedButton.icon(
                        icon: const Icon(Icons.travel_explore_rounded, size: 15),
                        label: const Text('Crawl', style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold)),
                        onPressed: () => _openConditionImageCrawlPicker(
                          '${nameCtrl.text.trim()} mobile phone'.trim(),
                          (uri) => setM(() => base64Img = uri),
                        ),
                      ),
                      if (base64Img != null) ...[
                        const SizedBox(width: 8),
                        IconButton(
                          icon: const Icon(Icons.delete_outline, size: 20, color: Colors.red),
                          tooltip: 'Remove Icon',
                          onPressed: () => setM(() => base64Img = null),
                        ),
                      ],
                    ],
                  ),
                  const SizedBox(height: 20),
                  SizedBox(
                    width: double.infinity,
                    height: 50,
                    child: ElevatedButton(
                      style: ElevatedButton.styleFrom(backgroundColor: AppTheme.primaryGreen, foregroundColor: Colors.white, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14))),
                      onPressed: isSaving
                          ? null
                          : () async {
                              final name = nameCtrl.text.trim();
                              if (name.isEmpty) return;
                              final sNum = int.tryParse(stepCtrl.text) ?? 1;
                              setM(() => isSaving = true);
                              try {
                                final payload = {
                                  'name': name,
                                  'subtitle': subCtrl.text.trim(),
                                  'step_number': sNum,
                                  'selection_type': selType,
                                  'brand': brandId,
                                  'is_mandatory': isMandatory,
                                  'image_base64': base64Img ?? '',
                                  'is_active': true,
                                };
                                if (existing == null) {
                                  await _api.createConditionCategory(payload);
                                } else {
                                  await _api.updateConditionCategory(existing.id, payload);
                                }
                                if (ctx.mounted) Navigator.pop(ctx);
                                _loadAllValuationData();
                              } catch (e) {
                                setM(() => isSaving = false);
                                if (ctx.mounted) AppToast.show(ctx, 'Error: $e');
                              }
                            },
                      child: isSaving
                          ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2))
                          : Text(existing == null ? 'Create Step' : 'Save Changes', style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 15)),
                    ),
                  ),
                  const SizedBox(height: 20),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  void _confirmDeleteStep(ConditionCategoryModel step) {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Delete Step: ${step.name}?'),
        content: const Text('This will remove the step and all its options. Are you sure?'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: Colors.red),
            onPressed: () async {
              Navigator.pop(ctx);
              try {
                await _api.deleteConditionCategory(step.id);
                _loadAllValuationData();
              } catch (e) {
                if (mounted) AppToast.show(context, 'Error: $e');
              }
            },
            child: const Text('Delete', style: TextStyle(color: Colors.white)),
          ),
        ],
      ),
    );
  }

  // ================= 3. CLONE QUESTIONS MODAL =================
  void _showCloneModal() {
    int? fromBrandId;
    int? toBrandId;
    bool isCloning = false;

    showModalBottomSheet(
      context: context,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setM) => Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Center(child: Container(width: 40, height: 4, decoration: BoxDecoration(color: Colors.grey.shade300, borderRadius: BorderRadius.circular(10)))),
              const SizedBox(height: 14),
              const Text('Clone Questionnaire Steps', style: TextStyle(fontWeight: FontWeight.w900, fontSize: 17)),
              const Text('Copy all evaluation steps & deduction rules from one brand to another', style: TextStyle(color: AppTheme.textSecondary, fontSize: 12)),
              const SizedBox(height: 16),
              DropdownButtonFormField<int>(
                value: fromBrandId,
                decoration: InputDecoration(
                  labelText: 'Source Brand (Copy From)',
                  filled: true,
                  fillColor: Colors.grey.shade100,
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide.none),
                ),
                items: _brands.map((b) => DropdownMenuItem(value: b.id, child: Text(b.name))).toList(),
                onChanged: (val) => setM(() => fromBrandId = val),
              ),
              const SizedBox(height: 12),
              DropdownButtonFormField<int>(
                value: toBrandId,
                decoration: InputDecoration(
                  labelText: 'Target Brand (Copy To)',
                  filled: true,
                  fillColor: Colors.grey.shade100,
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide.none),
                ),
                items: _brands.map((b) => DropdownMenuItem(value: b.id, child: Text(b.name))).toList(),
                onChanged: (val) => setM(() => toBrandId = val),
              ),
              const SizedBox(height: 20),
              SizedBox(
                width: double.infinity,
                height: 50,
                child: ElevatedButton(
                  style: ElevatedButton.styleFrom(backgroundColor: AppTheme.primaryGreen, foregroundColor: Colors.white, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14))),
                  onPressed: isCloning || fromBrandId == null || toBrandId == null || fromBrandId == toBrandId
                      ? null
                      : () async {
                          setM(() => isCloning = true);
                          try {
                            await _api.copyQuestionsFromBrand(sourceBrandId: fromBrandId!, targetBrandId: toBrandId!);
                            if (ctx.mounted) Navigator.pop(ctx);
                            _loadAllValuationData();
                          } catch (e) {
                            setM(() => isCloning = false);
                            if (ctx.mounted) AppToast.show(ctx, 'Error: $e');
                          }
                        },
                  child: isCloning
                      ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2))
                      : const Text('Clone Entire Questionnaire', style: TextStyle(fontWeight: FontWeight.w900, fontSize: 15)),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  // ================= 4. DEDUCTION OPTION CRUD =================
  void _showOptionModal(ConditionCategoryModel step, [ConditionOptionModel? existing, bool defaultWarranty = false]) {
    final titleCtrl = TextEditingController(text: existing?.title ?? '');
    final descCtrl = TextEditingController(text: existing?.description ?? '');
    final valCtrl = TextEditingController(text: (existing?.defaultDeductionValue ?? 10.0).toStringAsFixed(0));
    final groupCtrl = TextEditingController(text: existing?.exclusiveGroup ?? '');
    String dedType = (existing?.deductionType == 'FLAT' || existing?.deductionType == 'PERCENTAGE')
        ? existing!.deductionType
        : 'PERCENTAGE';
    bool isRejection = existing?.isRejection ?? false;
    bool isBonus = existing?.isAccessoryBonus ?? false;
    bool isWarranty = existing?.isWarranty ?? defaultWarranty;
    String? base64Img = (existing?.imageBase64 != null && existing!.imageBase64!.trim().isNotEmpty)
        ? existing.imageBase64
        : null;
    bool isSaving = false;

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setM) {
          final decodedImg = base64Img != null ? ImageHelper.decodeBase64(base64Img!) : null;
          return Padding(
            padding: EdgeInsets.only(bottom: MediaQuery.of(ctx).viewInsets.bottom, left: 20, right: 20, top: 20),
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Center(child: Container(width: 40, height: 4, decoration: BoxDecoration(color: Colors.grey.shade300, borderRadius: BorderRadius.circular(10)))),
                  const SizedBox(height: 14),
                  Text(existing == null ? 'Add Deduction Rule · ${step.name}' : 'Edit Rule: ${existing.title}', style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 17)),
                  const SizedBox(height: 16),
                  TextField(
                    controller: titleCtrl,
                    decoration: InputDecoration(
                      labelText: 'Option Title (e.g. Major Scratch, Screen Broken)',
                      filled: true,
                      fillColor: Colors.grey.shade100,
                      border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide.none),
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: descCtrl,
                    decoration: InputDecoration(
                      labelText: 'Customer Description',
                      filled: true,
                      fillColor: Colors.grey.shade100,
                      border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide.none),
                    ),
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: DropdownButtonFormField<String>(
                          value: dedType,
                          decoration: InputDecoration(
                            labelText: 'Deduction Type',
                            filled: true,
                            fillColor: Colors.grey.shade100,
                            border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide.none),
                          ),
                          items: const [
                            DropdownMenuItem(value: 'PERCENTAGE', child: Text('Percentage (%)')),
                            DropdownMenuItem(value: 'FLAT', child: Text('Flat Amount (₹)')),
                          ],
                          onChanged: (val) => setM(() => dedType = val ?? 'PERCENTAGE'),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: TextField(
                          controller: valCtrl,
                          keyboardType: TextInputType.number,
                          decoration: InputDecoration(
                            labelText: 'Penalty Value',
                            filled: true,
                            fillColor: Colors.grey.shade100,
                            border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide.none),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: groupCtrl,
                    decoration: InputDecoration(
                      labelText: 'Component Group (Optional, e.g. display_assembly)',
                      filled: true,
                      fillColor: Colors.grey.shade100,
                      border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide.none),
                    ),
                  ),
                  const SizedBox(height: 10),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Auto-Rejection (Dead/Unsalvageable)', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
                    value: isRejection,
                    activeColor: Colors.redAccent,
                    onChanged: (val) => setM(() => isRejection = val),
                  ),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Accessory Bonus (Adds Value instead of Deduction)', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
                    value: isBonus,
                    activeColor: AppTheme.primaryGreen,
                    onChanged: (val) => setM(() => isBonus = val),
                  ),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Warranty / Device Age Tier (Shown if Warranty = Yes)', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
                    value: isWarranty,
                    activeColor: AppTheme.primaryGreen,
                    onChanged: (val) => setM(() => isWarranty = val),
                  ),
                  const SizedBox(height: 12),
                  const Text('Sample Defect / Accessory Photo', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 12)),
                  const SizedBox(height: 6),
                  Row(
                    children: [
                      Container(
                        width: 48,
                        height: 48,
                        decoration: BoxDecoration(color: Colors.grey.shade100, borderRadius: BorderRadius.circular(12), border: Border.all(color: AppTheme.border)),
                        child: decodedImg != null
                            ? ClipRRect(borderRadius: BorderRadius.circular(11), child: Image.memory(decodedImg, fit: BoxFit.contain))
                            : const Icon(Icons.broken_image_rounded, color: AppTheme.textSecondary),
                      ),
                      const SizedBox(width: 12),
                      ElevatedButton.icon(
                        style: ElevatedButton.styleFrom(backgroundColor: Colors.grey.shade200, foregroundColor: Colors.black87),
                        icon: const Icon(Icons.photo_library_outlined, size: 16),
                        label: Text(base64Img != null ? 'Gallery' : 'Pick Photo', style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold)),
                        onPressed: () async {
                          final xfile = await _picker.pickImage(source: ImageSource.gallery, maxWidth: 600, imageQuality: 85);
                          if (xfile != null) {
                            final bytes = await xfile.readAsBytes();
                            setM(() => base64Img = base64Encode(bytes));
                          }
                        },
                      ),
                      const SizedBox(width: 6),
                      OutlinedButton.icon(
                        icon: const Icon(Icons.camera_alt_outlined, size: 15),
                        label: const Text('Camera', style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold)),
                        onPressed: () async {
                          final xfile = await _picker.pickImage(source: ImageSource.camera, maxWidth: 600, imageQuality: 85);
                          if (xfile != null) {
                            final bytes = await xfile.readAsBytes();
                            setM(() => base64Img = base64Encode(bytes));
                          }
                        },
                      ),
                      const SizedBox(width: 6),
                      OutlinedButton.icon(
                        icon: const Icon(Icons.travel_explore_rounded, size: 15),
                        label: const Text('Crawl', style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold)),
                        onPressed: () => _openConditionImageCrawlPicker(
                          '${titleCtrl.text.trim()} ${step.name} mobile phone'.trim(),
                          (uri) => setM(() => base64Img = uri),
                        ),
                      ),
                      if (base64Img != null) ...[
                        const SizedBox(width: 8),
                        IconButton(
                          icon: const Icon(Icons.delete_outline, size: 20, color: Colors.red),
                          tooltip: 'Remove Photo',
                          onPressed: () => setM(() => base64Img = null),
                        ),
                      ],
                    ],
                  ),
                  const SizedBox(height: 16),
                  SizedBox(
                    width: double.infinity,
                    height: 50,
                    child: ElevatedButton(
                      style: ElevatedButton.styleFrom(backgroundColor: AppTheme.primaryGreen, foregroundColor: Colors.white, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14))),
                      onPressed: isSaving
                          ? null
                          : () async {
                              final title = titleCtrl.text.trim();
                              if (title.isEmpty) return;
                              final val = double.tryParse(valCtrl.text) ?? 0.0;
                              setM(() => isSaving = true);
                              try {
                                final payload = {
                                  'category': step.id,
                                  'title': title,
                                  'description': descCtrl.text.trim(),
                                  'deduction_type': dedType,
                                  'default_deduction_value': val,
                                  'exclusive_group': groupCtrl.text.trim(),
                                  'is_rejection': isRejection,
                                  'is_accessory_bonus': isBonus,
                                  'is_warranty': isWarranty,
                                  'image_base64': base64Img ?? '',
                                  'is_active': true,
                                };
                                if (existing == null) {
                                  await _api.createConditionOption(payload);
                                } else {
                                  await _api.updateConditionOption(existing.id, payload);
                                }
                                if (ctx.mounted) Navigator.pop(ctx);
                                _loadAllValuationData();
                              } catch (e) {
                                setM(() => isSaving = false);
                                if (ctx.mounted) AppToast.show(ctx, 'Error: $e');
                              }
                            },
                      child: isSaving
                          ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2))
                          : Text(existing == null ? 'Create Rule' : 'Save Changes', style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 15)),
                    ),
                  ),
                  const SizedBox(height: 20),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  void _confirmDeleteOption(ConditionOptionModel opt) {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Delete Rule: ${opt.title}?'),
        content: const Text('Remove this deduction option from valuation calculations?'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: Colors.red),
            onPressed: () async {
              Navigator.pop(ctx);
              try {
                await _api.deleteConditionOption(opt.id);
                _loadAllValuationData();
              } catch (e) {
                if (mounted) AppToast.show(context, 'Error: $e');
              }
            },
            child: const Text('Delete', style: TextStyle(color: Colors.white)),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        // TabBar Header
        Container(
          color: Colors.white,
          child: Column(
            children: [
              TabBar(
                controller: _tabController,
                labelColor: AppTheme.primaryGreen,
                unselectedLabelColor: AppTheme.textSecondary,
                indicatorColor: AppTheme.primaryGreen,
                indicatorWeight: 3,
                labelStyle: const TextStyle(fontWeight: FontWeight.w900, fontSize: 13),
                tabs: const [
                  Tab(text: 'Triage Gates'),
                  Tab(text: 'Questionnaire Steps'),
                  Tab(text: 'Deduction Rules'),
                ],
              ),
              // Brand Filter Bar for Steps and Deduction Rules
              Container(
                height: 44,
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Row(
                  children: [
                    const Text('Filter: ', style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: AppTheme.textSecondary)),
                    Expanded(
                      child: ListView(
                        scrollDirection: Axis.horizontal,
                        children: [
                          ChoiceChip(
                            label: const Text('All Brands'),
                            selected: _selectedBrandFilter == null,
                            selectedColor: AppTheme.lightGreen,
                            labelStyle: TextStyle(fontSize: 11, fontWeight: _selectedBrandFilter == null ? FontWeight.w900 : FontWeight.w600),
                            onSelected: (_) {
                              setState(() => _selectedBrandFilter = null);
                              _loadAllValuationData();
                            },
                          ),
                          ..._brands.map((b) => Padding(
                                padding: const EdgeInsets.only(left: 6),
                                child: ChoiceChip(
                                  label: Text(b.name),
                                  selected: _selectedBrandFilter?.id == b.id,
                                  selectedColor: AppTheme.lightGreen,
                                  labelStyle: TextStyle(fontSize: 11, fontWeight: _selectedBrandFilter?.id == b.id ? FontWeight.w900 : FontWeight.w600),
                                  onSelected: (_) {
                                    setState(() => _selectedBrandFilter = b);
                                    _loadAllValuationData();
                                  },
                                ),
                              )),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),

        // TabBarView Content
        Expanded(
          child: _isLoading
              ? const Center(child: CircularProgressIndicator(color: AppTheme.primaryGreen))
              : TabBarView(
                  controller: _tabController,
                  children: [
                    _buildTriageTab(),
                    _buildStepsTab(),
                    _buildDeductionsTab(),
                  ],
                ),
        ),
      ],
    );
  }

  // TAB 1: TRIAGE GATES
  Widget _buildTriageTab() {
    return Column(
      children: [
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
          color: Colors.white,
          child: Row(
            children: [
              const Text('Pre-Qualification Gates', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13, color: AppTheme.textPrimary)),
              const Spacer(),
              ElevatedButton.icon(
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppTheme.primaryGreen,
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                ),
                icon: const Icon(Icons.add, size: 16),
                label: const Text('Add Gate Question', style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold)),
                onPressed: () => _showTriageQuestionModal(),
              ),
            ],
          ),
        ),
        Expanded(
          child: _triageQuestions.isEmpty
              ? const Center(child: Text('No triage questions configured'))
              : ListView.builder(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 100),
                  itemCount: _triageQuestions.length,
                  itemBuilder: (ctx, idx) {
                    final q = _triageQuestions[idx];
                    return Container(
                      margin: const EdgeInsets.only(bottom: 12),
                      child: GlassContainer(
                        borderRadius: 18,
                        padding: const EdgeInsets.all(16),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                                  decoration: BoxDecoration(color: AppTheme.lightGreen, borderRadius: BorderRadius.circular(6)),
                                  child: Text('Gate #${q.displayOrder}', style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 10, color: AppTheme.darkGreen)),
                                ),
                                const SizedBox(width: 6),
                                Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                                  decoration: BoxDecoration(
                                    color: q.brand != null ? Colors.indigo.shade50 : Colors.grey.shade100,
                                    borderRadius: BorderRadius.circular(6),
                                  ),
                                  child: Text(
                                    q.brand != null ? '${q.brandName ?? "Brand"} (Web)' : 'Universal',
                                    style: TextStyle(
                                      fontWeight: FontWeight.w800,
                                      fontSize: 10,
                                      color: q.brand != null ? Colors.indigo.shade800 : AppTheme.textSecondary,
                                    ),
                                  ),
                                ),
                                const Spacer(),
                                Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                                  decoration: BoxDecoration(
                                    color: q.deductionValueOnNo > 30 ? Colors.red.shade50 : Colors.amber.shade50,
                                    borderRadius: BorderRadius.circular(6),
                                  ),
                                  child: Text(
                                    'Default: -${q.deductionValueOnNo.toStringAsFixed(0)}${q.deductionType == 'PERCENTAGE' ? '%' : '₹'}',
                                    style: TextStyle(fontWeight: FontWeight.w900, fontSize: 11, color: q.deductionValueOnNo > 30 ? Colors.red.shade700 : Colors.amber.shade900),
                                  ),
                                ),
                                IconButton(icon: const Icon(Icons.edit, size: 18, color: AppTheme.textSecondary), onPressed: () => _showTriageQuestionModal(q)),
                                IconButton(icon: const Icon(Icons.delete_outline, size: 18, color: Colors.red), onPressed: () => _confirmDeleteTriage(q)),
                              ],
                            ),
                            if (q.brandOverrides.isNotEmpty) ...[
                              const SizedBox(height: 6),
                              Wrap(
                                spacing: 6,
                                runSpacing: 4,
                                children: q.brandOverrides.map((bo) {
                                  final sym = bo['deduction_type'] == 'FLAT' ? '₹' : '%';
                                  return Container(
                                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                                    decoration: BoxDecoration(color: Colors.amber.shade100, borderRadius: BorderRadius.circular(6)),
                                    child: Text(
                                      '${bo['brand_name']}: -${bo['deduction_value']}$sym',
                                      style: TextStyle(fontSize: 10, fontWeight: FontWeight.w900, color: Colors.amber.shade900),
                                    ),
                                  );
                                }).toList(),
                              ),
                            ],
                            const SizedBox(height: 8),
                            Text(q.questionText, style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 14)),
                            if (q.subtitle.isNotEmpty)
                              Padding(
                                padding: const EdgeInsets.only(top: 4),
                                child: Text(q.subtitle, style: const TextStyle(fontSize: 12, color: AppTheme.textSecondary)),
                              ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
        ),
      ],
    );
  }

  Future<void> _showBrandOverridePicker() async {
    if (_brands.isEmpty) {
      AppToast.show(context, 'No brands loaded yet.');
      return;
    }
    showModalBottomSheet(
      context: context,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
      builder: (ctx) => Padding(
        padding: const EdgeInsets.fromLTRB(20, 16, 20, 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('Brand-Wise % Overrides', style: TextStyle(fontWeight: FontWeight.w900, fontSize: 16)),
            const Text('Select a brand to set % deductions for all its models (App + Web)',
                style: TextStyle(fontSize: 12, color: AppTheme.textSecondary)),
            const SizedBox(height: 12),
            ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 320),
              child: ListView.builder(
                shrinkWrap: true,
                itemCount: _brands.length,
                itemBuilder: (_, idx) {
                  final b = _brands[idx];
                  return ListTile(
                    dense: true,
                    leading: const Icon(Icons.tune_rounded, color: AppTheme.primaryGreen),
                    title: Text(b.name, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 13)),
                    trailing: const Icon(Icons.chevron_right, size: 18),
                    onTap: () {
                      Navigator.pop(ctx);
                      ModelOverridesSheet.showBrand(context, brandId: b.id, brandName: b.name);
                    },
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _pickAndSaveStepImage(ConditionCategoryModel step) async {
    final xfile = await _picker.pickImage(source: ImageSource.gallery, maxWidth: 600, imageQuality: 85);
    if (xfile == null) return;
    try {
      final bytes = await xfile.readAsBytes();
      await _api.updateConditionCategory(step.id, {'image_base64': base64Encode(bytes)});
      if (mounted) AppToast.show(context, 'Updated image for ${step.name}', backgroundColor: AppTheme.darkGreen);
      _loadAllValuationData();
    } catch (e) {
      if (mounted) AppToast.show(context, 'Failed to update image: $e');
    }
  }

  Future<void> _showModelOverridePicker() async {
    if (_brands.isEmpty) {
      AppToast.show(context, 'No brands loaded yet.');
      return;
    }
    BrandModel selBrand = _selectedBrandFilter ?? _brands.first;
    List<PhoneModelItem> models = [];
    bool loadingModels = true;
    bool triggered = false;
    PhoneModelItem? selModel;

    await showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setM) {
          if (!triggered) {
            triggered = true;
            _api.getModelsPaginated(brandId: selBrand.id, page: 1, pageSize: 100).then((res) {
              if (ctx.mounted) {
                setM(() {
                  models = (res['items'] as List<PhoneModelItem>);
                  selModel = models.isNotEmpty ? models.first : null;
                  loadingModels = false;
                });
              }
            }).catchError((_) {
              if (ctx.mounted) setM(() => loadingModels = false);
            });
          }
          return Padding(
            padding: EdgeInsets.only(bottom: MediaQuery.of(ctx).viewInsets.bottom, left: 20, right: 20, top: 20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('Select Model for Deduction Overrides', style: TextStyle(fontWeight: FontWeight.w900, fontSize: 16)),
                const SizedBox(height: 12),
                DropdownButtonFormField<int>(
                  initialValue: selBrand.id,
                  isExpanded: true,
                  decoration: InputDecoration(
                    labelText: 'Brand',
                    filled: true,
                    fillColor: Colors.grey.shade100,
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide.none),
                  ),
                  items: _brands.map((b) => DropdownMenuItem(value: b.id, child: Text(b.name))).toList(),
                  onChanged: (bid) {
                    if (bid == null) return;
                    final bObj = _brands.firstWhere((b) => b.id == bid);
                    setM(() {
                      selBrand = bObj;
                      loadingModels = true;
                      models = [];
                      selModel = null;
                    });
                    _api.getModelsPaginated(brandId: bid, page: 1, pageSize: 100).then((res) {
                      if (ctx.mounted) {
                        setM(() {
                          models = (res['items'] as List<PhoneModelItem>);
                          selModel = models.isNotEmpty ? models.first : null;
                          loadingModels = false;
                        });
                      }
                    }).catchError((_) {
                      if (ctx.mounted) setM(() => loadingModels = false);
                    });
                  },
                ),
                const SizedBox(height: 10),
                DropdownButtonFormField<int>(
                  initialValue: selModel?.id,
                  isExpanded: true,
                  decoration: InputDecoration(
                    labelText: loadingModels ? 'Loading models...' : 'Model',
                    filled: true,
                    fillColor: Colors.grey.shade100,
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide.none),
                  ),
                  items: models.map((m) => DropdownMenuItem(value: m.id, child: Text(m.name))).toList(),
                  onChanged: (mid) {
                    setM(() {
                      selModel = models.where((m) => m.id == mid).firstOrNull;
                    });
                  },
                ),
                const SizedBox(height: 16),
                SizedBox(
                  width: double.infinity,
                  height: 46,
                  child: ElevatedButton(
                    style: ElevatedButton.styleFrom(backgroundColor: AppTheme.primaryGreen, foregroundColor: Colors.white),
                    onPressed: selModel == null
                        ? null
                        : () {
                            final m = selModel!;
                            final bName = selBrand.name;
                            Navigator.pop(ctx);
                            ModelOverridesSheet.show(context, modelId: m.id, modelName: m.name, brandName: bName);
                          },
                    child: const Text('Open Model Overrides', style: TextStyle(fontWeight: FontWeight.w900)),
                  ),
                ),
                const SizedBox(height: 18),
              ],
            ),
          );
        },
      ),
    );
  }

  // TAB 2: QUESTIONNAIRE STEPS
  Widget _buildStepsTab() {
    final filteredSteps = _conditionSteps.where((s) {
      if (_stepsSearch.trim().isEmpty) return true;
      final q = _stepsSearch.trim().toLowerCase();
      return s.name.toLowerCase().contains(q) || (s.brandName ?? '').toLowerCase().contains(q);
    }).toList();
    final totalPages = (filteredSteps.length / 10).ceil().clamp(1, 999);
    final safePage = _stepsPage.clamp(1, totalPages);
    final pageSteps = filteredSteps.skip((safePage - 1) * 10).take(10).toList();

    return Column(
      children: [
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
          color: Colors.white,
          child: Column(
            children: [
              Row(
                children: [
                  ElevatedButton.icon(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: Colors.purple,
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                    ),
                    icon: const Icon(Icons.copy_rounded, size: 14),
                    label: const Text('Clone', style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold)),
                    onPressed: _showCloneModal,
                  ),
                  const SizedBox(width: 6),
                  OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(
                      foregroundColor: Colors.amber.shade900,
                      side: BorderSide(color: Colors.amber.shade700),
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                    ),
                    icon: const Icon(Icons.layers_rounded, size: 14),
                    label: const Text('Brand %', style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold)),
                    onPressed: _showBrandOverridePicker,
                  ),
                  const SizedBox(width: 6),
                  OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(
                      foregroundColor: AppTheme.darkGreen,
                      side: const BorderSide(color: AppTheme.primaryGreen),
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                    ),
                    icon: const Icon(Icons.tune_rounded, size: 14),
                    label: const Text('Model %', style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold)),
                    onPressed: _showModelOverridePicker,
                  ),
                  const Spacer(),
                  ElevatedButton.icon(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: AppTheme.primaryGreen,
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                    ),
                    icon: const Icon(Icons.add, size: 16),
                    label: const Text('Add Step', style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold)),
                    onPressed: () => _showConditionStepModal(),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              TextField(
                onChanged: (v) => setState(() {
                  _stepsSearch = v;
                  _stepsPage = 1;
                }),
                decoration: InputDecoration(
                  hintText: 'Search questionnaire steps...',
                  prefixIcon: const Icon(Icons.search, size: 18),
                  isDense: true,
                  filled: true,
                  fillColor: Colors.grey.shade100,
                  contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: BorderSide.none),
                ),
              ),
            ],
          ),
        ),
        Expanded(
          child: pageSteps.isEmpty
              ? const Center(child: Text('No matching questionnaire steps'))
              : ListView.builder(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 100),
                  itemCount: pageSteps.length + (totalPages > 1 ? 1 : 0),
                  itemBuilder: (ctx, idx) {
                    if (idx == pageSteps.length) {
                      return Padding(
                        padding: const EdgeInsets.only(top: 8),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            OutlinedButton(
                              onPressed: safePage > 1 ? () => setState(() => _stepsPage = safePage - 1) : null,
                              child: const Text('← Prev'),
                            ),
                            Text('Page $safePage / $totalPages (${filteredSteps.length} steps)',
                                style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w800)),
                            OutlinedButton(
                              onPressed: safePage < totalPages ? () => setState(() => _stepsPage = safePage + 1) : null,
                              child: const Text('Next →'),
                            ),
                          ],
                        ),
                      );
                    }
                    final s = pageSteps[idx];
                    return Container(
                      margin: const EdgeInsets.only(bottom: 12),
                      child: GlassContainer(
                        borderRadius: 18,
                        padding: const EdgeInsets.all(16),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                                  decoration: BoxDecoration(color: Colors.blue.shade50, borderRadius: BorderRadius.circular(6)),
                                  child: Text('Step #${s.stepNumber}', style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 10, color: Colors.blue)),
                                ),
                                const SizedBox(width: 8),
                                Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                                  decoration: BoxDecoration(color: Colors.grey.shade100, borderRadius: BorderRadius.circular(6)),
                                  child: Text(s.selectionType, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 10, color: AppTheme.textSecondary)),
                                ),
                                const SizedBox(width: 8),
                                Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                                  decoration: BoxDecoration(
                                    color: s.brandName != null ? AppTheme.lightGreen : Colors.grey.shade100,
                                    borderRadius: BorderRadius.circular(6),
                                  ),
                                  child: Text(
                                    s.brandName != null ? '${s.brandName!} Override' : 'Universal',
                                    style: TextStyle(
                                      fontWeight: FontWeight.w900,
                                      fontSize: 10,
                                      color: s.brandName != null ? AppTheme.darkGreen : AppTheme.textSecondary,
                                    ),
                                  ),
                                ),
                                const Spacer(),
                                IconButton(
                                  icon: const Icon(Icons.image_outlined, size: 18, color: Colors.indigo),
                                  tooltip: 'Change Step Image',
                                  onPressed: () => _pickAndSaveStepImage(s),
                                ),
                                IconButton(icon: const Icon(Icons.edit, size: 18, color: AppTheme.textSecondary), onPressed: () => _showConditionStepModal(s)),
                                IconButton(icon: const Icon(Icons.delete_outline, size: 18, color: Colors.red), onPressed: () => _confirmDeleteStep(s)),
                              ],
                            ),
                            const SizedBox(height: 8),
                            Text(s.name, style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 15)),
                            if (s.subtitle.isNotEmpty)
                              Padding(
                                padding: const EdgeInsets.only(top: 2),
                                child: Text(s.subtitle, style: const TextStyle(fontSize: 12, color: AppTheme.textSecondary)),
                              ),
                            const SizedBox(height: 8),
                            InkWell(
                              onTap: () {
                                setState(() {
                                  if (_expandedStepIds.contains(s.id)) {
                                    _expandedStepIds.remove(s.id);
                                  } else {
                                    _expandedStepIds.add(s.id);
                                  }
                                });
                              },
                              borderRadius: BorderRadius.circular(8),
                              child: Padding(
                                padding: const EdgeInsets.symmetric(vertical: 4),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Text(
                                      '${s.options.length} options / rules linked',
                                      style: const TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: AppTheme.primaryGreen),
                                    ),
                                    const SizedBox(width: 4),
                                    Icon(
                                      _expandedStepIds.contains(s.id) ? Icons.keyboard_arrow_up_rounded : Icons.keyboard_arrow_down_rounded,
                                      size: 16,
                                      color: AppTheme.primaryGreen,
                                    ),
                                  ],
                                ),
                              ),
                            ),
                            if (_expandedStepIds.contains(s.id)) ...[
                              const Divider(height: 16),
                              if (s.options.isEmpty)
                                const Padding(
                                  padding: EdgeInsets.only(bottom: 8),
                                  child: Text('No options inside this step yet.', style: TextStyle(fontSize: 11, color: AppTheme.textSecondary)),
                                )
                              else
                                ...s.options.map((opt) {
                                  final brandOv = _selectedBrandFilter != null ? _brandOptionOverrides[opt.id] : null;
                                  final effType = brandOv?['deduction_type']?.toString() ?? opt.deductionType;
                                  final effVal = brandOv != null
                                      ? (double.tryParse(brandOv['deduction_value']?.toString() ?? '') ?? opt.defaultDeductionValue)
                                      : opt.defaultDeductionValue;
                                  final valLabel = effType == 'PERCENTAGE'
                                      ? '${effVal.toStringAsFixed(effVal % 1 == 0 ? 0 : 1)}%'
                                      : '₹${effVal.toStringAsFixed(0)}';
                                  final badgeText = opt.isAccessoryBonus
                                      ? '+$valLabel Bonus'
                                      : (effVal > 0 ? (brandOv != null ? '${_selectedBrandFilter!.name}: -$valLabel' : '-$valLabel') : '₹0');
                                  final badgeColor = brandOv != null
                                      ? Colors.amber.shade900
                                      : (opt.isAccessoryBonus
                                          ? AppTheme.primaryGreen
                                          : (effVal > 0 ? Colors.red.shade700 : Colors.grey.shade600));
                                  return Container(
                                    margin: const EdgeInsets.only(bottom: 6),
                                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                                    decoration: BoxDecoration(
                                      color: Colors.grey.shade50,
                                      borderRadius: BorderRadius.circular(10),
                                      border: Border.all(color: Colors.grey.shade200),
                                    ),
                                    child: Row(
                                      children: [
                                        Expanded(
                                          child: Column(
                                            crossAxisAlignment: CrossAxisAlignment.start,
                                            children: [
                                              Text(opt.title, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700)),
                                              Text(
                                                badgeText + (opt.exclusiveGroup.isNotEmpty ? ' · ${opt.exclusiveGroup}' : ''),
                                                style: TextStyle(fontSize: 10, fontWeight: FontWeight.bold, color: badgeColor),
                                              ),
                                            ],
                                          ),
                                        ),
                                        IconButton(
                                          icon: const Icon(Icons.edit, size: 16, color: AppTheme.textSecondary),
                                          constraints: const BoxConstraints(),
                                          padding: const EdgeInsets.all(6),
                                          onPressed: () => _showOptionModal(s, opt),
                                        ),
                                        IconButton(
                                          icon: const Icon(Icons.delete_outline, size: 16, color: Colors.red),
                                          constraints: const BoxConstraints(),
                                          padding: const EdgeInsets.all(6),
                                          onPressed: () => _confirmDeleteOption(opt),
                                        ),
                                      ],
                                    ),
                                  );
                                }),
                              const SizedBox(height: 4),
                              SizedBox(
                                width: double.infinity,
                                child: OutlinedButton.icon(
                                  style: OutlinedButton.styleFrom(
                                    foregroundColor: AppTheme.primaryGreen,
                                    side: BorderSide(color: AppTheme.primaryGreen.withValues(alpha: 0.4)),
                                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                                    padding: const EdgeInsets.symmetric(vertical: 8),
                                  ),
                                  icon: const Icon(Icons.add_rounded, size: 16),
                                  label: const Text('Add Option to Step', style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold)),
                                  onPressed: () => _showOptionModal(s),
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                    );
                  },
                ),
        ),
      ],
    );
  }

  // TAB 3: DEDUCTION RULES
  Widget _buildDeductionsTab() {
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 100),
      children: [
        // 1. TOP SECTION: Initial Triage Gate Deductions
        if (_triageQuestions.isNotEmpty)
          Container(
            margin: const EdgeInsets.only(bottom: 14),
            child: GlassContainer(
              borderRadius: 18,
              padding: const EdgeInsets.all(12),
              child: ExpansionTile(
                initiallyExpanded: true,
                shape: const Border(),
                leading: Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: Colors.amber.shade50,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: Colors.amber.shade200),
                  ),
                  child: const Icon(Icons.bolt_rounded, color: Colors.amber, size: 20),
                ),
                title: const Text('Initial Triage Gate Deductions', style: TextStyle(fontWeight: FontWeight.w900, fontSize: 15)),
                subtitle: Text('${_triageQuestions.length} gate questions (auto-rejection & gate penalties)', style: const TextStyle(fontSize: 12, color: AppTheme.textSecondary)),
                children: [
                  const Divider(),
                  ..._triageQuestions.map((q) => ListTile(
                        dense: true,
                        title: Row(
                          children: [
                            Expanded(
                              child: Text(
                                q.questionText,
                                style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 13),
                              ),
                            ),
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                              decoration: BoxDecoration(
                                color: q.isPowerOnGate ? Colors.red.shade50 : Colors.orange.shade50,
                                borderRadius: BorderRadius.circular(6),
                                border: Border.all(color: q.isPowerOnGate ? Colors.red.shade200 : Colors.orange.shade200),
                              ),
                              child: Text(
                                q.isPowerOnGate
                                    ? 'REJECT IF NO'
                                    : (q.deductionType == 'PERCENTAGE'
                                        ? '-${q.deductionValueOnNo.toStringAsFixed(0)}% IF NO'
                                        : '-₹${q.deductionValueOnNo.toStringAsFixed(0)} IF NO'),
                                style: TextStyle(
                                  fontWeight: FontWeight.w900,
                                  fontSize: 11,
                                  color: q.isPowerOnGate ? Colors.red.shade700 : Colors.orange.shade800,
                                ),
                              ),
                            ),
                          ],
                        ),
                        subtitle: (q.subtitle.isNotEmpty || q.brandOverrides.isNotEmpty)
                            ? Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  if (q.subtitle.isNotEmpty)
                                    Text(q.subtitle, style: const TextStyle(fontSize: 11, color: AppTheme.textSecondary)),
                                  if (q.brandOverrides.isNotEmpty) ...[
                                    const SizedBox(height: 4),
                                    Wrap(
                                      spacing: 6,
                                      runSpacing: 4,
                                      children: q.brandOverrides.map((bo) {
                                        final sym = bo['deduction_type'] == 'FLAT' ? '₹' : '%';
                                        return Container(
                                          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                          decoration: BoxDecoration(color: Colors.amber.shade100, borderRadius: BorderRadius.circular(5)),
                                          child: Text(
                                            '${bo['brand_name']}: -${bo['deduction_value']}$sym',
                                            style: TextStyle(fontSize: 10, fontWeight: FontWeight.w900, color: Colors.amber.shade900),
                                          ),
                                        );
                                      }).toList(),
                                    ),
                                  ],
                                ],
                              )
                            : null,
                        trailing: IconButton(
                          icon: const Icon(Icons.edit, size: 18, color: AppTheme.textSecondary),
                          tooltip: 'Edit Gate Deduction',
                          onPressed: () => _showTriageQuestionModal(q),
                        ),
                      )),
                ],
              ),
            ),
          ),

        // 1.5 Warranty / Age of Device Tiers (Add / Edit / Delete)
        Builder(
          builder: (_) {
            ConditionCategoryModel? warrantyStep;
            for (final s in _conditionSteps) {
              final n = s.name.toLowerCase();
              if (n.contains('warranty') || n.contains('age of') || s.options.any((o) => o.isWarranty)) {
                warrantyStep = s;
                break;
              }
            }
            final warrantyOpts = <MapEntry<ConditionCategoryModel, ConditionOptionModel>>[];
            for (final s in _conditionSteps) {
              final isWStep = s.name.toLowerCase().contains('warranty') || s.name.toLowerCase().contains('age of');
              for (final o in s.options) {
                if (o.isWarranty || isWStep) {
                  warrantyOpts.add(MapEntry(s, o));
                }
              }
            }
            return Container(
              margin: const EdgeInsets.only(bottom: 12),
              child: GlassContainer(
                borderRadius: 18,
                padding: const EdgeInsets.all(12),
                child: ExpansionTile(
                  initiallyExpanded: true,
                  shape: const Border(),
                  leading: Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(color: const Color(0xFFF2FCE2), borderRadius: BorderRadius.circular(10)),
                    child: const Icon(Icons.verified_user_rounded, color: AppTheme.primaryGreen, size: 20),
                  ),
                  title: const Text('Warranty / Age of Device Tiers', style: TextStyle(fontWeight: FontWeight.w900, fontSize: 15)),
                  subtitle: Text('${warrantyOpts.length} warranty options · Shown if Warranty = Yes', style: const TextStyle(fontSize: 12, color: AppTheme.textSecondary)),
                  children: [
                    const Divider(),
                    if (warrantyOpts.isEmpty)
                      const Padding(
                        padding: EdgeInsets.symmetric(vertical: 10, horizontal: 12),
                        child: Text(
                          'No warranty age options yet. Tap below to add month tiers (e.g. Below 3 months, 3–6 months, 6–11 months, Above 11 months).',
                          style: TextStyle(fontSize: 11.5, color: AppTheme.textSecondary),
                        ),
                      )
                    else
                      ...warrantyOpts.map((entry) {
                        final step = entry.key;
                        final opt = entry.value;
                        return ListTile(
                          dense: true,
                          title: Row(
                            children: [
                              Expanded(child: Text(opt.title, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 13))),
                              Container(
                                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                                decoration: BoxDecoration(
                                  color: const Color(0xFFF2FCE2),
                                  borderRadius: BorderRadius.circular(6),
                                ),
                                child: Text(
                                  opt.deductionType == 'PERCENTAGE'
                                      ? '-${opt.defaultDeductionValue.toStringAsFixed(0)}%'
                                      : '-₹${opt.defaultDeductionValue.toStringAsFixed(0)}',
                                  style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 11, color: AppTheme.darkGreen),
                                ),
                              ),
                            ],
                          ),
                          subtitle: opt.description.isNotEmpty
                              ? Text(opt.description, style: const TextStyle(fontSize: 11, color: AppTheme.textSecondary))
                              : null,
                          trailing: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              IconButton(
                                constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
                                padding: EdgeInsets.zero,
                                visualDensity: VisualDensity.compact,
                                icon: const Icon(Icons.edit, size: 18, color: AppTheme.textSecondary),
                                onPressed: () => _showOptionModal(step, opt, true),
                              ),
                              IconButton(
                                constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
                                padding: EdgeInsets.zero,
                                visualDensity: VisualDensity.compact,
                                icon: const Icon(Icons.delete_outline, size: 18, color: Colors.redAccent),
                                onPressed: () => _confirmDeleteOption(opt),
                              ),
                            ],
                          ),
                        );
                      }),
                    Padding(
                      padding: const EdgeInsets.all(8.0),
                      child: SizedBox(
                        width: double.infinity,
                        child: OutlinedButton.icon(
                          icon: const Icon(Icons.add, size: 16),
                          label: const Text('Add Warranty Age Option', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12)),
                          onPressed: () async {
                            ConditionCategoryModel? targetStep = warrantyStep;
                            if (targetStep == null) {
                              try {
                                await _api.createConditionCategory({
                                  'name': 'Age of the mobile',
                                  'subtitle': 'Select device purchase age (shown when Warranty = Yes)',
                                  'selection_type': 'SINGLE',
                                  'step_number': _conditionSteps.length + 1,
                                  'display_order': 99,
                                  'is_mandatory': true,
                                  'is_active': true,
                                });
                                await _loadAllValuationData();
                                for (final s in _conditionSteps) {
                                  if (s.name.toLowerCase().contains('age of') || s.name.toLowerCase().contains('warranty')) {
                                    targetStep = s;
                                    break;
                                  }
                                }
                              } catch (e) {
                                if (mounted) {
                                  AppToast.show(context, 'Error creating warranty step: $e');
                                }
                                return;
                              }
                            }
                            if (targetStep != null && mounted) {
                              _showOptionModal(targetStep, null, true);
                            }
                          },
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
        ),

        // 2. Physical Condition Steps & Deduction Rules (Search + 10/page)
        TextField(
          onChanged: (v) => setState(() {
            _rulesSearch = v;
            _rulesPage = 1;
          }),
          decoration: InputDecoration(
            hintText: 'Search deduction rules or step name...',
            prefixIcon: const Icon(Icons.search, size: 18),
            isDense: true,
            filled: true,
            fillColor: Colors.white,
            contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide(color: AppTheme.border)),
          ),
        ),
        const SizedBox(height: 10),
        Builder(builder: (_) {
          final flatRules = <MapEntry<ConditionCategoryModel, ConditionOptionModel>>[];
          final q = _rulesSearch.trim().toLowerCase();
          for (final step in _conditionSteps) {
            for (final opt in step.options) {
              if (q.isEmpty ||
                  opt.title.toLowerCase().contains(q) ||
                  opt.code.toLowerCase().contains(q) ||
                  step.name.toLowerCase().contains(q)) {
                flatRules.add(MapEntry(step, opt));
              }
            }
          }
          if (flatRules.isEmpty) {
            return const Center(child: Padding(padding: EdgeInsets.all(32), child: Text('No matching deduction rules')));
          }
          final totalRulePages = (flatRules.length / 10).ceil().clamp(1, 999);
          final safeRulePage = _rulesPage.clamp(1, totalRulePages);
          final pageRules = flatRules.skip((safeRulePage - 1) * 10).take(10).toList();
          return Column(
            children: [
              ...pageRules.map((entry) {
                final step = entry.key;
                final opt = entry.value;
                return Container(
                  margin: const EdgeInsets.only(bottom: 8),
                  child: GlassContainer(
                    borderRadius: 14,
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                    child: ListTile(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      leading: opt.imageBase64 != null && opt.imageBase64!.isNotEmpty
                          ? Container(
                              width: 36,
                              height: 36,
                              decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(8), border: Border.all(color: AppTheme.border)),
                              child: ClipRRect(
                                borderRadius: BorderRadius.circular(7),
                                child: Image.memory(ImageHelper.decodeBase64(opt.imageBase64)!, fit: BoxFit.contain),
                              ),
                            )
                          : null,
                      title: Row(
                        children: [
                          Expanded(child: Text(opt.title, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 13))),
                          Builder(builder: (_) {
                            final brandOv = _selectedBrandFilter != null ? _brandOptionOverrides[opt.id] : null;
                            final effType = brandOv?['deduction_type']?.toString() ?? opt.deductionType;
                            final effVal = brandOv != null
                                ? (double.tryParse(brandOv['deduction_value']?.toString() ?? '') ?? opt.defaultDeductionValue)
                                : opt.defaultDeductionValue;
                            return Container(
                              padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                              decoration: BoxDecoration(
                                color: brandOv != null
                                    ? Colors.amber.shade100
                                    : (opt.isRejection ? Colors.red.shade50 : (opt.isAccessoryBonus ? AppTheme.lightGreen : Colors.grey.shade100)),
                                borderRadius: BorderRadius.circular(6),
                              ),
                              child: Text(
                                opt.isRejection
                                    ? 'REJECT'
                                    : (opt.isAccessoryBonus
                                        ? '+₹${effVal.toStringAsFixed(0)}'
                                        : (brandOv != null
                                            ? '${_selectedBrandFilter!.name}: -${effVal.toStringAsFixed(0)}${effType == 'PERCENTAGE' ? '%' : '₹'}'
                                            : (effType == 'PERCENTAGE'
                                                ? '-${effVal.toStringAsFixed(0)}%'
                                                : '-₹${effVal.toStringAsFixed(0)}'))),
                                style: TextStyle(
                                  fontWeight: FontWeight.w900,
                                  fontSize: 11,
                                  color: brandOv != null
                                      ? Colors.amber.shade900
                                      : (opt.isRejection ? Colors.red : (opt.isAccessoryBonus ? AppTheme.darkGreen : Colors.black87)),
                                ),
                              ),
                            );
                          }),
                        ],
                      ),
                      subtitle: Text('Step #${step.stepNumber}: ${step.name}', style: const TextStyle(fontSize: 11, color: AppTheme.textSecondary)),
                      trailing: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          IconButton(
                            constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
                            padding: EdgeInsets.zero,
                            visualDensity: VisualDensity.compact,
                            icon: const Icon(Icons.edit, size: 18, color: AppTheme.textSecondary),
                            onPressed: () => _showOptionModal(step, opt),
                          ),
                          IconButton(
                            constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
                            padding: EdgeInsets.zero,
                            visualDensity: VisualDensity.compact,
                            icon: const Icon(Icons.delete_outline, size: 18, color: Colors.red),
                            onPressed: () => _confirmDeleteOption(opt),
                          ),
                        ],
                      ),
                    ),
                  ),
                );
              }),
              if (totalRulePages > 1)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      OutlinedButton(
                        onPressed: safeRulePage > 1 ? () => setState(() => _rulesPage = safeRulePage - 1) : null,
                        child: const Text('← Prev'),
                      ),
                      Text('Page $safeRulePage / $totalRulePages (${flatRules.length} rules)',
                          style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w800)),
                      OutlinedButton(
                        onPressed: safeRulePage < totalRulePages ? () => setState(() => _rulesPage = safeRulePage + 1) : null,
                        child: const Text('Next →'),
                      ),
                    ],
                  ),
                ),
            ],
          );
        }),
      ],
    );
  }
}
