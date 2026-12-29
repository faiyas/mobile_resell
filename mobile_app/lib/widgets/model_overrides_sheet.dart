import 'package:flutter/material.dart';
import '../config/theme.dart';
import '../services/api_service.dart';
import '../utils/app_toast.dart';

class ModelOverridesSheet {
  static Future<void> show(
    BuildContext context, {
    required int modelId,
    required String modelName,
    String brandName = '',
  }) async {
    await showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => _ModelOverridesSheetBody(
        modelId: modelId,
        modelName: modelName,
        brandName: brandName,
      ),
    );
  }

  static Future<void> showBrand(
    BuildContext context, {
    required int brandId,
    required String brandName,
  }) async {
    await showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => _ModelOverridesSheetBody(
        brandId: brandId,
        modelName: '',
        brandName: brandName,
      ),
    );
  }
}

class _ModelOverridesSheetBody extends StatefulWidget {
  final int? modelId;
  final int? brandId;
  final String modelName;
  final String brandName;

  const _ModelOverridesSheetBody({
    this.modelId,
    this.brandId,
    required this.modelName,
    required this.brandName,
  });

  bool get isBrandScope => brandId != null;

  @override
  State<_ModelOverridesSheetBody> createState() => _ModelOverridesSheetBodyState();
}

class _ModelOverridesSheetBodyState extends State<_ModelOverridesSheetBody> {
  final ApiService _api = ApiService();
  bool _loading = true;
  bool _saving = false;
  String? _error;
  int _tabIdx = 0; // 0: Triage, 1: Steps, 2: Age/Warranty

  List<Map<String, dynamic>> _triage = [];
  List<Map<String, dynamic>> _categories = [];

  final Map<int, String> _triageTypes = {};
  final Map<int, TextEditingController> _triageCtrls = {};
  final Map<int, String> _optTypes = {};
  final Map<int, TextEditingController> _optCtrls = {};

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    for (final c in _triageCtrls.values) {
      c.dispose();
    }
    for (final c in _optCtrls.values) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final res = widget.isBrandScope
          ? await _api.getBrandOverrides(widget.brandId!)
          : await _api.getModelOverrides(widget.modelId!);
      final tList = (res['triage_questions'] as List? ?? [])
          .map((e) => Map<String, dynamic>.from(e as Map))
          .toList();
      final cList = (res['categories'] as List? ?? [])
          .map((e) => Map<String, dynamic>.from(e as Map))
          .toList();

      for (final tq in tList) {
        final id = int.parse(tq['id'].toString());
        final ov = tq['override'] as Map?;
        _triageTypes[id] = (ov?['deduction_type'] ?? tq['default_type'] ?? 'PERCENTAGE').toString();
        _triageCtrls[id] = TextEditingController(
          text: ov != null && ov['deduction_value'] != null ? ov['deduction_value'].toString() : '',
        );
      }

      for (final cat in cList) {
        for (final rawOpt in (cat['options'] as List? ?? [])) {
          final opt = Map<String, dynamic>.from(rawOpt as Map);
          final id = int.parse(opt['id'].toString());
          final ov = opt['override'] as Map?;
          _optTypes[id] = (ov?['deduction_type'] ?? opt['default_type'] ?? 'PERCENTAGE').toString();
          _optCtrls[id] = TextEditingController(
            text: ov != null && ov['deduction_value'] != null ? ov['deduction_value'].toString() : '',
          );
        }
      }

      if (mounted) {
        setState(() {
          _triage = tList;
          _categories = cList;
          _loading = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _loading = false;
          _error = e.toString().replaceFirst('Exception: ', '');
        });
      }
    }
  }

  Future<void> _save() async {
    setState(() => _saving = true);
    try {
      final triageOverrides = _triageCtrls.entries.map((e) {
        final raw = e.value.text.trim();
        return {
          'triage_id': e.key,
          'deduction_type': _triageTypes[e.key] ?? 'PERCENTAGE',
          'deduction_value': raw.isEmpty ? null : double.tryParse(raw),
        };
      }).toList();

      final optionOverrides = _optCtrls.entries.map((e) {
        final raw = e.value.text.trim();
        return {
          'option_id': e.key,
          'deduction_type': _optTypes[e.key] ?? 'PERCENTAGE',
          'deduction_value': raw.isEmpty ? null : double.tryParse(raw),
        };
      }).toList();

      if (widget.isBrandScope) {
        await _api.saveBrandOverrides({
          'brand_id': widget.brandId,
          'triage_overrides': triageOverrides,
          'option_overrides': optionOverrides,
        });
      } else {
        await _api.saveModelOverrides({
          'model_id': widget.modelId,
          'triage_overrides': triageOverrides,
          'option_overrides': optionOverrides,
        });
      }

      if (mounted) {
        Navigator.pop(context);
        AppToast.show(
          context,
          widget.isBrandScope
              ? 'Saved brand deductions for ${widget.brandName} (all models)'
              : 'Saved model deductions for ${widget.modelName}',
          backgroundColor: AppTheme.darkGreen,
        );
      }
    } catch (e) {
      if (mounted) {
        setState(() => _saving = false);
        AppToast.show(context, 'Failed to save: $e', backgroundColor: Colors.red.shade700);
      }
    }
  }

  Widget _buildRowEditor({
    required String title,
    required String defaultText,
    Map? brandOverride,
    required String typeValue,
    required TextEditingController ctrl,
    required ValueChanged<String> onTypeChanged,
  }) {
    final brandText = brandOverride != null
        ? (brandOverride['deduction_type'] == 'PERCENTAGE'
            ? '${brandOverride['deduction_value']}%'
            : '₹${brandOverride['deduction_value']}')
        : null;
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: Colors.grey.shade50,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppTheme.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 12.5)),
          const SizedBox(height: 2),
          Wrap(
            spacing: 8,
            runSpacing: 4,
            children: [
              Text('Global: $defaultText', style: const TextStyle(fontSize: 11, color: AppTheme.textSecondary)),
              if (brandText != null && !widget.isBrandScope)
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                  decoration: BoxDecoration(color: Colors.amber.shade100, borderRadius: BorderRadius.circular(5)),
                  child: Text(
                    '${widget.brandName.isNotEmpty ? widget.brandName : "Brand"}: $brandText',
                    style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w900, color: Colors.amber.shade900),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              DropdownButton<String>(
                value: typeValue == 'FLAT' ? 'FLAT' : 'PERCENTAGE',
                underline: const SizedBox.shrink(),
                items: const [
                  DropdownMenuItem(value: 'PERCENTAGE', child: Text('%', style: TextStyle(fontWeight: FontWeight.w900))),
                  DropdownMenuItem(value: 'FLAT', child: Text('₹', style: TextStyle(fontWeight: FontWeight.w900))),
                ],
                onChanged: (v) {
                  if (v != null) onTypeChanged(v);
                },
              ),
              const SizedBox(width: 8),
              Expanded(
                child: TextField(
                  controller: ctrl,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  decoration: InputDecoration(
                    hintText: 'Leave blank for default',
                    isDense: true,
                    filled: true,
                    fillColor: Colors.white,
                    contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: BorderSide(color: Colors.grey.shade300)),
                  ),
                ),
              ),
              if (ctrl.text.isNotEmpty)
                IconButton(
                  icon: const Icon(Icons.restart_alt_rounded, size: 18, color: Colors.red),
                  tooltip: 'Reset to Default',
                  onPressed: () => setState(() => ctrl.clear()),
                ),
            ],
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final maxH = MediaQuery.of(context).size.height * 0.85;
    return Container(
      constraints: BoxConstraints(maxHeight: maxH),
      padding: EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
      decoration: const BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      child: Column(
        children: [
          const SizedBox(height: 10),
          Container(width: 42, height: 4, decoration: BoxDecoration(color: Colors.grey.shade300, borderRadius: BorderRadius.circular(10))),
          Padding(
            padding: const EdgeInsets.fromLTRB(18, 12, 18, 8),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        widget.isBrandScope
                            ? 'Brand Deductions · ${widget.brandName} (All Models)'
                            : 'Model Deductions · ${widget.brandName} ${widget.modelName}'.trim(),
                        style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 15),
                      ),
                      Text(
                        widget.isBrandScope
                            ? 'Applies to all ${widget.brandName} models on App & Web'
                            : 'Override % or ₹ rate for this model only',
                        style: const TextStyle(fontSize: 11.5, color: AppTheme.textSecondary),
                      ),
                    ],
                  ),
                ),
                IconButton(icon: const Icon(Icons.close), onPressed: () => Navigator.pop(context)),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Row(
              children: [
                for (final item in const [(0, 'Triage'), (1, 'Steps'), (2, 'Age / Warranty')])
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 3),
                      child: ChoiceChip(
                        label: Center(child: Text(item.$2, style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800))),
                        selected: _tabIdx == item.$1,
                        selectedColor: AppTheme.lightGreen,
                        onSelected: (_) => setState(() => _tabIdx = item.$1),
                      ),
                    ),
                  ),
              ],
            ),
          ),
          const Divider(height: 16),
          Expanded(
            child: _loading
                ? const Center(child: CircularProgressIndicator())
                : _error != null
                    ? Center(child: Text(_error!, style: const TextStyle(color: Colors.red)))
                    : ListView(
                        padding: const EdgeInsets.symmetric(horizontal: 16),
                        children: [
                          if (_tabIdx == 0)
                            ..._triage.map((tq) {
                              final id = int.parse(tq['id'].toString());
                              final defText = tq['default_type'] == 'PERCENTAGE'
                                  ? '${tq['default_value']}%'
                                  : '₹${tq['default_value']}';
                              return _buildRowEditor(
                                title: tq['question_text'].toString(),
                                defaultText: defText,
                                brandOverride: tq['brand_override'] as Map?,
                                typeValue: _triageTypes[id] ?? 'PERCENTAGE',
                                ctrl: _triageCtrls[id]!,
                                onTypeChanged: (v) => setState(() => _triageTypes[id] = v),
                              );
                            }),
                          if (_tabIdx != 0)
                            ..._categories.where((cat) {
                              final name = (cat['name'] ?? '').toString().toLowerCase();
                              final opts = (cat['options'] as List? ?? []);
                              final isWarr = name.contains('warranty') ||
                                  name.contains('age of') ||
                                  opts.any((o) => o is Map && o['is_warranty'] == true);
                              return _tabIdx == 2 ? isWarr : !isWarr;
                            }).map((cat) {
                              final opts = (cat['options'] as List? ?? [])
                                  .map((o) => Map<String, dynamic>.from(o as Map))
                                  .toList();
                              return Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Padding(
                                    padding: const EdgeInsets.only(top: 6, bottom: 6),
                                    child: Text(
                                      'Step ${cat['step_number']}: ${cat['name']}',
                                      style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 13, color: AppTheme.darkGreen),
                                    ),
                                  ),
                                  ...opts.map((opt) {
                                    final id = int.parse(opt['id'].toString());
                                    final defText = opt['default_type'] == 'PERCENTAGE'
                                        ? '${opt['default_value']}%'
                                        : '₹${opt['default_value']}';
                                    return _buildRowEditor(
                                      title: opt['title'].toString(),
                                      defaultText: defText,
                                      brandOverride: opt['brand_override'] as Map?,
                                      typeValue: _optTypes[id] ?? 'PERCENTAGE',
                                      ctrl: _optCtrls[id]!,
                                      onTypeChanged: (v) => setState(() => _optTypes[id] = v),
                                    );
                                  }),
                                ],
                              );
                            }),
                        ],
                      ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 18),
            child: SizedBox(
              width: double.infinity,
              height: 48,
              child: ElevatedButton(
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppTheme.primaryGreen,
                  foregroundColor: Colors.white,
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                ),
                onPressed: (_loading || _saving) ? null : _save,
                child: _saving
                    ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2))
                    : const Text('Save Model Overrides', style: TextStyle(fontWeight: FontWeight.w900, fontSize: 14)),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
