import 'dart:convert';
import 'dart:typed_data';
import 'dart:ui';
import 'package:flutter/material.dart';
import '../../config/theme.dart';
import '../../models/models.dart';
import '../../services/api_service.dart';
import '../../services/draft_sell_service.dart';
import '../../utils/app_toast.dart';
import '../../widgets/glass_container.dart';
import '../../widgets/brand_logo.dart';
import 'quote_and_booking_screen.dart';

class QuestionnaireScreen extends StatefulWidget {
  final DeviceCategoryModel? category;
  final BrandModel brand;
  final PhoneModelItem model;
  final StorageVariantModel variant;
  final bool isCustomDevice;
  final String? customDeviceName;
  final String? customDeviceCategory;
  final String? customDeviceSpecs;
  final double? customExpectedPrice;
  final int initialStepIndex;
  final List<String>? initialSelectedOptionCodes;
  final Map<String, String>? initialCustomStepNotes;
  final Map<String, String>? triageAnswers;

  const QuestionnaireScreen({
    super.key,
    this.category,
    required this.brand,
    required this.model,
    required this.variant,
    this.isCustomDevice = false,
    this.customDeviceName,
    this.customDeviceCategory,
    this.customDeviceSpecs,
    this.customExpectedPrice,
    this.initialStepIndex = 0,
    this.initialSelectedOptionCodes,
    this.initialCustomStepNotes,
    this.triageAnswers,
  });

  @override
  State<QuestionnaireScreen> createState() => _QuestionnaireScreenState();
}

class _QuestionnaireScreenState extends State<QuestionnaireScreen> {
  final ApiService _api = ApiService();
  bool _loading = true;

  List<ConditionCategoryModel> _steps = [];
  int _currentStepIndex = 0;
  final Set<String> _selectedOptionCodes = {};
  final Map<String, TextEditingController> _stepControllers = {};
  final Map<String, String> _stepCustomNotes = {};
  final Map<String, Uint8List?> _decodedImageCache = {};
  final ScrollController _scrollController = ScrollController();

  Uint8List? _decodeBase64Image(String? raw) {
    if (raw == null || raw.trim().isEmpty || raw.contains('svg')) return null;
    if (_decodedImageCache.containsKey(raw)) return _decodedImageCache[raw];
    try {
      final clean = raw.contains(',') ? raw.split(',').last : raw;
      final bytes = base64Decode(clean);
      _decodedImageCache[raw] = bytes;
      return bytes;
    } catch (_) {
      _decodedImageCache[raw] = null;
      return null;
    }
  }

  void _scrollToTop() {
    if (_scrollController.hasClients) {
      _scrollController.animateTo(
        0,
        duration: const Duration(milliseconds: 220),
        curve: Curves.easeOut,
      );
    }
  }

  TextEditingController _getController(String stepName) {
    if (!_stepControllers.containsKey(stepName)) {
      _stepControllers[stepName] = TextEditingController(text: _stepCustomNotes[stepName] ?? '');
    }
    return _stepControllers[stepName]!;
  }

  @override
  void dispose() {
    _scrollController.dispose();
    for (var c in _stepControllers.values) {
      c.dispose();
    }
    super.dispose();
  }

  @override
  void initState() {
    super.initState();
    _currentStepIndex = widget.initialStepIndex;
    if (widget.initialSelectedOptionCodes != null) {
      _selectedOptionCodes.addAll(widget.initialSelectedOptionCodes!);
    }
    if (widget.initialCustomStepNotes != null) {
      _stepCustomNotes.addAll(widget.initialCustomStepNotes!);
    }
    _loadQuestionnaire();
  }

  bool _isWarrantyStep(ConditionCategoryModel cat) {
    final name = cat.name.toLowerCase();
    return name.contains('warranty') ||
        name.contains('age of') ||
        cat.options.any((o) => o.isWarranty);
  }

  Future<void> _loadQuestionnaire() async {
    setState(() => _loading = true);
    try {
      var data = await _api.getConditionCategories(
        brandId: widget.brand.id,
        forceRefresh: true,
      );
      final anyTriageNo = (widget.triageAnswers ?? {}).values.any(
        (v) => v.toUpperCase() == 'NO',
      );
      final warrantyEntries = (widget.triageAnswers ?? {}).entries.where(
        (e) => e.key.toUpperCase().contains('WARRANTY'),
      );
      final hasWarrantyTriage = !anyTriageNo &&
          (warrantyEntries.isEmpty ||
              warrantyEntries.any((e) => e.value.toUpperCase() == 'YES'));
      final showWarrantyStep = hasWarrantyTriage;

      if (!showWarrantyStep) {
        // Collect warranty codes from DB options before hiding so stale selections are cleared
        final hiddenWarrantyCodes = <String>{};
        for (final cat in data) {
          final isWarrCat = _isWarrantyStep(cat);
          for (final o in cat.options) {
            if (isWarrCat || o.isWarranty) {
              hiddenWarrantyCodes.add(o.code);
            }
          }
        }
        _selectedOptionCodes.removeWhere((c) => hiddenWarrantyCodes.contains(c));

        // Model has warranty disabled or user answered No to warranty: hide warranty options & steps
        data = data
            .map<ConditionCategoryModel>((cat) {
              final filtered = cat.options.where((o) => !o.isWarranty).toList();
              return cat.copyWith(options: filtered);
            })
            .where((cat) => cat.options.isNotEmpty && !_isWarrantyStep(cat))
            .toList();
      } else {
        // Place Warranty / Device Age step as the final step before Finish
        final nonWarranty = data.where((cat) => !_isWarrantyStep(cat)).toList();
        final warrantySteps = data.where(_isWarrantyStep).toList();
        data = [...nonWarranty, ...warrantySteps];
      }

      // Deduplicate condition steps by name to prevent repeated questions
      final seenStepNames = <String>{};
      final uniqueSteps = <ConditionCategoryModel>[];
      for (var cat in data) {
        final key = cat.name.trim().toLowerCase();
        if (key.isNotEmpty && !seenStepNames.contains(key)) {
          seenStepNames.add(key);
          uniqueSteps.add(cat);
        }
      }
      data = uniqueSteps;

      setState(() {
        _steps = data;
        if (_currentStepIndex >= _steps.length) {
          _currentStepIndex = _steps.isNotEmpty ? _steps.length - 1 : 0;
        }
        _loading = false;
      });

      // Auto-select initial flawless/default options for single-selection steps
      if (data.isNotEmpty) {
        _ensureSingleSelectionDefaults(data);
      }
    } catch (_) {
      setState(() => _loading = false);
    }
  }

  void _ensureSingleSelectionDefaults(List<ConditionCategoryModel> steps) {
    for (var step in steps) {
      final isSingle = step.selectionType == 'SINGLE';
      if (isSingle && step.options.isNotEmpty) {
        final hasSelection = step.options.any((o) => _selectedOptionCodes.contains(o.code));
        if (!hasSelection) {
          // Prefer option with 0 deduction (Flawless / No defect)
          final defaultOpt = step.options.firstWhere(
            (o) => o.defaultDeductionValue == 0,
            orElse: () => step.options.first,
          );
          _selectedOptionCodes.add(defaultOpt.code);
        }
      }
    }
  }

  bool _isCleanOption(ConditionOptionModel opt) {
    return !opt.isRejection && !opt.isAccessoryBonus && !opt.isWarranty && opt.defaultDeductionValue == 0;
  }

  void _toggleOption(ConditionOptionModel opt, bool isMultiple) {
    setState(() {
      final currentStep = _steps[_currentStepIndex];
      final isZeroDeduction = _isCleanOption(opt);

      if (isMultiple) {
        if (_selectedOptionCodes.contains(opt.code)) {
          _selectedOptionCodes.remove(opt.code);
        } else {
          // If this option has an exclusive group, replace other options in the same group
          if (opt.exclusiveGroup.isNotEmpty) {
            for (var other in currentStep.options) {
              if (other.exclusiveGroup == opt.exclusiveGroup) {
                _selectedOptionCodes.remove(other.code);
              }
            }
          }

          // If user taps a zero-deduction non-defect option, deselect defect options in this step
          if (isZeroDeduction) {
            for (var other in currentStep.options) {
              _selectedOptionCodes.remove(other.code);
            }
          } else {
            // If user taps a defect, deselect any zero-deduction non-defect option in this step
            for (var other in currentStep.options) {
              if (_isCleanOption(other)) {
                _selectedOptionCodes.remove(other.code);
              }
            }
          }

          _selectedOptionCodes.add(opt.code);
        }
      } else {
        // Single selection: replace previous selection in this step
        for (var o in currentStep.options) {
          _selectedOptionCodes.remove(o.code);
        }
        _selectedOptionCodes.add(opt.code);
      }
    });
    _autoSaveDraft();
  }

  void _autoSaveDraft({bool isCompleted = false}) {
    DraftSellService.saveDraft(
      SellDraftData(
        isCustomDevice: widget.isCustomDevice,
        customDeviceName: widget.customDeviceName,
        customDeviceCategory: widget.customDeviceCategory,
        customDeviceSpecs: widget.customDeviceSpecs,
        customExpectedPrice: widget.customExpectedPrice,
        brand: widget.brand,
        model: widget.model,
        variant: widget.variant,
        selectedOptionCodes: _selectedOptionCodes.toList(),
        customStepNotes: Map<String, String>.from(_stepCustomNotes),
        otherDefectsNotes: _stepCustomNotes.values.where((v) => v.trim().isNotEmpty).join(', '),
        estimatedPrice: widget.customExpectedPrice ?? widget.variant.basePrice,
        currentStepIndex: _currentStepIndex,
        isQuestionnaireCompleted: isCompleted,
        savedAt: DateTime.now().toIso8601String(),
      ),
    );
  }

  void _showDefectPreviewDialog(ConditionOptionModel opt) {
    showDialog(
      context: context,
      builder: (ctx) => Dialog(
        backgroundColor: Colors.transparent,
        child: GlassContainer(
          padding: const EdgeInsets.all(22),
          borderRadius: BorderRadius.circular(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: AppTheme.primaryGreen.withOpacity(0.12),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: const Icon(Icons.search_rounded, color: AppTheme.primaryGreen, size: 20),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      opt.title,
                      style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 15, color: AppTheme.textPrimary),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              if (opt.imageBase64 != null && opt.imageBase64!.trim().isNotEmpty) ...[
                ClipRRect(
                  borderRadius: BorderRadius.circular(16),
                  child: Container(
                    height: 220,
                    width: double.infinity,
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      border: Border.all(color: AppTheme.border),
                      borderRadius: BorderRadius.circular(16),
                    ),
                    child: InteractiveViewer(
                      minScale: 1.0,
                      maxScale: 4.0,
                      child: Image.memory(
                        base64Decode(opt.imageBase64!.contains(',') ? opt.imageBase64!.split(',').last : opt.imageBase64!),
                        fit: BoxFit.contain,
                        errorBuilder: (_, __, ___) => const Center(
                          child: Icon(Icons.broken_image_rounded, size: 40, color: AppTheme.textSecondary),
                        ),
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 14),
              ],
              Text(
                opt.description.isNotEmpty ? opt.description : 'Physical condition inspection criteria used during doorstep verification.',
                style: const TextStyle(fontSize: 12, color: AppTheme.textSecondary, height: 1.4),
              ),
              const SizedBox(height: 12),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                decoration: BoxDecoration(
                  color: AppTheme.lightGreen,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: const Text(
                  'Doorstep Verification by Certified Agent',
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.bold,
                    color: AppTheme.darkGreen,
                  ),
                ),
              ),
              const SizedBox(height: 18),
              SizedBox(
                width: double.infinity,
                child: ElevatedButton(
                  style: ElevatedButton.styleFrom(backgroundColor: AppTheme.primaryGreen),
                  onPressed: () => Navigator.pop(ctx),
                  child: const Text('Understood'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _nextStep() {
    final currentStep = _steps[_currentStepIndex];
    final selType = currentStep.selectionType.toUpperCase();
    final isOptionalMulti = selType == 'MULTIPLE' || selType == 'ACCESSORY';

    if (!isOptionalMulti && currentStep.isMandatory && currentStep.options.isNotEmpty) {
      final hasSelected = currentStep.options.any((o) => _selectedOptionCodes.contains(o.code));
      if (!hasSelected) {
        AppToast.show(
          context,
          'Please complete: "${currentStep.name}" before proceeding.',
          backgroundColor: Colors.red.shade700,
        );
        return;
      }
    }

    if (_currentStepIndex < _steps.length - 1) {
      setState(() => _currentStepIndex++);
      _scrollToTop();
      _autoSaveDraft();
    } else {
      _autoSaveDraft(isCompleted: true);
      // Completed all steps -> Proceed to Quote
      final combinedNotes = _stepCustomNotes.entries
          .where((e) => e.value.trim().isNotEmpty)
          .map((e) => '${e.key}: "${e.value.trim()}"')
          .join('\n');

      Navigator.push(
        context,
        MaterialPageRoute(
          builder: (_) => QuoteAndBookingScreen(
            brand: widget.brand,
            model: widget.model,
            variant: widget.variant,
            selectedOptionCodes: _selectedOptionCodes.toList(),
            triageAnswers: widget.triageAnswers,
            isCustomDevice: widget.isCustomDevice,
            customDeviceName: widget.customDeviceName,
            customDeviceCategory: widget.customDeviceCategory,
            customDeviceSpecs: widget.customDeviceSpecs,
            customExpectedPrice: widget.customExpectedPrice,
            otherDefectsNotes: combinedNotes,
            customStepNotes: Map<String, String>.from(_stepCustomNotes),
          ),
        ),
      );
    }
  }

  void _previousStep() {
    if (_currentStepIndex > 0) {
      setState(() => _currentStepIndex--);
      _scrollToTop();
      _autoSaveDraft();
    } else {
      Navigator.pop(context);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return const Scaffold(
        backgroundColor: AppTheme.canvas,
        body: Center(
          child: RecellBrandLoader(message: 'Evaluating device condition checklist...'),
        ),
      );
    }

    if (_steps.isEmpty) {
      return Scaffold(
        appBar: AppBar(title: const Text('Device Evaluation')),
        body: Center(
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              const Text('No evaluation questions found.'),
              const SizedBox(height: 12),
              ElevatedButton(
                onPressed: () => Navigator.pop(context),
                child: const Text('Back'),
              ),
            ],
          ),
        ),
      );
    }

    final currentStep = _steps[_currentStepIndex];
    final selectionMode = currentStep.selectionType.toUpperCase();
    final isMultiple = selectionMode == 'MULTIPLE' || selectionMode == 'ACCESSORY';

    final progress = (_currentStepIndex + 1) / _steps.length;

    return Scaffold(
      backgroundColor: AppTheme.canvas,
      extendBody: true,
      appBar: PreferredSize(
        preferredSize: const Size.fromHeight(60),
        child: ClipRRect(
          child: BackdropFilter(
            filter: ImageFilter.blur(sigmaX: 16, sigmaY: 16),
            child: Container(
              decoration: BoxDecoration(
                color: Colors.white.withValues(alpha: 0.82),
                border: Border(
                  bottom: BorderSide(
                    color: Colors.white.withValues(alpha: 0.85),
                    width: 1.5,
                  ),
                ),
              ),
              child: AppBar(
                backgroundColor: Colors.transparent,
                title: Text('${widget.brand.name} · ${widget.model.name}'),
                leading: IconButton(
                  icon: const Icon(Icons.arrow_back),
                  onPressed: _previousStep,
                ),
                bottom: PreferredSize(
                  preferredSize: const Size.fromHeight(4),
                  child: LinearProgressIndicator(
                    value: progress,
                    backgroundColor: AppTheme.border.withValues(alpha: 0.5),
                    valueColor: const AlwaysStoppedAnimation<Color>(AppTheme.primaryGreen),
                    minHeight: 4,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
      body: PopScope(
        canPop: false,
        onPopInvokedWithResult: (didPop, result) {
          if (didPop) return;
          _previousStep();
        },
        child: GlassBackgroundMesh(
        child: SingleChildScrollView(
          controller: _scrollController,
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 100),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Step Pill
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                    decoration: BoxDecoration(
                      color: AppTheme.lightGreen.withValues(alpha: 0.9),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: AppTheme.primaryGreen.withValues(alpha: 0.2)),
                    ),
                    child: Text(
                      'Step ${_currentStepIndex + 1} of ${_steps.length}',
                      style: const TextStyle(
                        color: AppTheme.darkGreen,
                        fontWeight: FontWeight.w900,
                        fontSize: 11,
                      ),
                    ),
                  ),
                  Text(
                    isMultiple ? 'Multiple selections allowed' : 'Select one option',
                    style: const TextStyle(fontSize: 11, color: AppTheme.textSecondary, fontWeight: FontWeight.bold),
                  ),
                ],
              ),
              const SizedBox(height: 10),

              // Step Title, Subtitle & Optional Step Header Image
              Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  if (_decodeBase64Image(currentStep.imageBase64) case final stepBytes?) ...[
                    Container(
                      key: ValueKey('step_header_${currentStep.id}'),
                      width: 44,
                      height: 44,
                      margin: const EdgeInsets.only(right: 12),
                      padding: const EdgeInsets.all(4),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: AppTheme.border.withValues(alpha: 0.7)),
                      ),
                      child: Image.memory(
                        stepBytes,
                        key: ValueKey('step_header_img_${currentStep.id}'),
                        fit: BoxFit.contain,
                        gaplessPlayback: true,
                        errorBuilder: (_, _, _) => const SizedBox.shrink(),
                      ),
                    ),
                  ],
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          currentStep.name,
                          style: const TextStyle(
                            fontSize: 20,
                            fontWeight: FontWeight.w900,
                            color: AppTheme.textPrimary,
                          ),
                        ),
                        if (currentStep.subtitle.isNotEmpty) ...[
                          const SizedBox(height: 4),
                          Text(
                            currentStep.subtitle,
                            style: const TextStyle(fontSize: 12, color: AppTheme.textSecondary),
                          ),
                        ],
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),

              // Visual Option Cards Grid
              GridView.builder(
                key: ValueKey('step_grid_${currentStep.id}'),
                padding: EdgeInsets.zero,
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: 2,
                  crossAxisSpacing: 10,
                  mainAxisSpacing: 10,
                  childAspectRatio: 0.88,
                ),
                itemCount: currentStep.options.length,
                itemBuilder: (context, idx) {
                  final opt = currentStep.options[idx];
                  final isSelected = _selectedOptionCodes.contains(opt.code);

                  return GlassContainer(
                    key: ValueKey('opt_${currentStep.id}_${opt.id}'),
                    borderRadius: 20,
                    padding: const EdgeInsets.all(12),
                    border: Border.all(
                      color: isSelected
                          ? (opt.isRejection ? Colors.red : AppTheme.primaryGreen)
                          : Colors.white.withValues(alpha: 0.85),
                      width: isSelected ? 2.5 : 1.5,
                    ),
                    color: isSelected
                        ? (opt.isRejection
                            ? Colors.red.shade50.withValues(alpha: 0.85)
                            : AppTheme.lightGreen.withValues(alpha: 0.85))
                        : Colors.white.withValues(alpha: 0.85),
                    onTap: () => _toggleOption(opt, isMultiple),
                    child: Stack(
                      children: [
                        Positioned(
                          top: 0,
                          right: 0,
                          child: Icon(
                            isSelected ? Icons.check_circle_rounded : Icons.circle_outlined,
                            size: 20,
                            color: isSelected
                                ? (opt.isRejection ? Colors.red : AppTheme.primaryGreen)
                                : AppTheme.border,
                          ),
                        ),
                        Center(
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              _buildOptionVisual(opt, currentStep, isSelected),
                              const SizedBox(height: 8),
                              Text(
                                opt.title,
                                textAlign: TextAlign.center,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w900,
                                  color: isSelected
                                      ? (opt.isRejection ? Colors.red.shade900 : AppTheme.darkGreen)
                                      : AppTheme.textPrimary,
                                ),
                              ),
                              if (opt.description.trim().isNotEmpty) ...[
                                const SizedBox(height: 2),
                                Text(
                                  opt.description,
                                  textAlign: TextAlign.center,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    fontSize: 10,
                                    fontWeight: FontWeight.w600,
                                    color: AppTheme.textSecondary,
                                  ),
                                ),
                              ],
                              const SizedBox(height: 4),
                              Container(
                                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                decoration: BoxDecoration(
                                  color: opt.isRejection
                                      ? Colors.red.shade50
                                      : (isSelected ? AppTheme.lightGreen : AppTheme.canvas),
                                  borderRadius: BorderRadius.circular(6),
                                ),
                                child: Text(
                                  opt.isRejection
                                      ? 'Critical Check'
                                      : opt.isAccessoryBonus
                                          ? 'Accessory'
                                          : (isSelected ? 'Selected' : 'Doorstep QC'),
                                  style: TextStyle(
                                    fontSize: 9,
                                    fontWeight: FontWeight.bold,
                                    color: opt.isRejection
                                        ? Colors.red.shade900
                                        : (isSelected ? AppTheme.darkGreen : AppTheme.textSecondary),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  );
                },
              ),

              const SizedBox(height: 14),

              // Dynamic "Others (Specify Custom Defect/Detail)" Card
              GlassContainer(
                borderRadius: 18,
                padding: const EdgeInsets.all(14),
                border: Border.all(
                  color: (_stepCustomNotes[currentStep.name]?.isNotEmpty == true)
                      ? AppTheme.primaryGreen
                      : Colors.white.withOpacity(0.85),
                  width: (_stepCustomNotes[currentStep.name]?.isNotEmpty == true) ? 2 : 1.2,
                ),
                color: Colors.white.withOpacity(0.85),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Container(
                          padding: const EdgeInsets.all(6),
                          decoration: BoxDecoration(
                            color: AppTheme.primaryGreen.withOpacity(0.12),
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: const Icon(Icons.edit_note_rounded, color: AppTheme.primaryGreen, size: 20),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Other ${currentStep.name} Issue / Custom Note',
                                style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13, color: AppTheme.textPrimary),
                              ),
                              const Text(
                                'Specify any unlisted defect or special remark for this step',
                                style: TextStyle(fontSize: 10, color: AppTheme.textSecondary),
                              ),
                            ],
                          ),
                        ),
                        if (_stepCustomNotes[currentStep.name]?.isNotEmpty == true)
                          const Icon(Icons.check_circle_rounded, color: AppTheme.primaryGreen, size: 18),
                      ],
                    ),
                    const SizedBox(height: 10),
                    TextField(
                      controller: _getController(currentStep.name),
                      decoration: InputDecoration(
                        hintText: 'e.g. Minor scratch near camera, loose volume button, etc...',
                        hintStyle: TextStyle(fontSize: 11, color: AppTheme.textSecondary.withOpacity(0.7)),
                        filled: true,
                        fillColor: Colors.white.withOpacity(0.9),
                        contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                        border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide(color: AppTheme.border)),
                        enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide(color: AppTheme.border)),
                        focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: const BorderSide(color: AppTheme.primaryGreen, width: 1.5)),
                      ),
                      maxLines: 2,
                      onChanged: (val) {
                        setState(() {
                          _stepCustomNotes[currentStep.name] = val.trim();
                        });
                      },
                    ),
                  ],
                ),
              ),

              const SizedBox(height: 16),

              // Pro Tip Card
              if (currentStep.proTip.isNotEmpty)
                GlassContainer(
                  padding: const EdgeInsets.all(14),
                  borderRadius: 18,
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text('💡', style: TextStyle(fontSize: 16)),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text(
                              'Pro Tip',
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w900,
                                color: AppTheme.darkGreen,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              currentStep.proTip,
                              style: const TextStyle(
                                fontSize: 11,
                                color: AppTheme.textPrimary,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),

              const SizedBox(height: 30),
            ],
          ),
        ),
      ),
      ),
      bottomNavigationBar: Container(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        color: Colors.transparent,
        child: ClipRRect(
          borderRadius: BorderRadius.circular(26),
          child: BackdropFilter(
            filter: ImageFilter.blur(sigmaX: 20, sigmaY: 20),
            child: Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: Colors.white.withValues(alpha: 0.88),
                borderRadius: BorderRadius.circular(26),
                border: Border.all(color: Colors.white.withValues(alpha: 0.9), width: 1.5),
                boxShadow: [
                  BoxShadow(
                    color: AppTheme.primaryGreen.withValues(alpha: 0.12),
                    blurRadius: 20,
                    offset: const Offset(0, 8),
                  ),
                ],
              ),
              child: SafeArea(
                child: Row(
                  children: [
                    OutlinedButton(
                      onPressed: _previousStep,
                      style: OutlinedButton.styleFrom(
                        side: const BorderSide(color: AppTheme.border),
                        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                      ),
                      child: const Text('Previous', style: TextStyle(fontWeight: FontWeight.bold)),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: ElevatedButton(
                        onPressed: _nextStep,
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Text(
                              _currentStepIndex == _steps.length - 1
                                  ? 'Get Exact Quote'
                                  : 'Continue',
                              style: const TextStyle(fontWeight: FontWeight.w900),
                            ),
                            const SizedBox(width: 6),
                            const Icon(Icons.arrow_forward_rounded, size: 16),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildOptionVisual(ConditionOptionModel opt, ConditionCategoryModel step, bool isSelected) {
    final bytes = _decodeBase64Image(opt.imageBase64);
    if (bytes != null) {
      return Container(
        key: ValueKey('opt_img_${step.id}_${opt.id}'),
        height: 96,
        width: double.infinity,
        padding: const EdgeInsets.all(4),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: AppTheme.border.withValues(alpha: 0.6)),
        ),
        child: Image.memory(
          bytes,
          fit: BoxFit.contain,
          gaplessPlayback: true,
          errorBuilder: (_, _, _) => _buildDynamicCategoryIcon(opt, step.iconName, isSelected),
        ),
      );
    }
    return _buildDynamicCategoryIcon(opt, step.iconName, isSelected);
  }

  Widget _buildDynamicCategoryIcon(ConditionOptionModel opt, String iconName, bool isSelected) {
    final Color iconColor;
    final IconData iconData;

    if (opt.isRejection) {
      iconColor = Colors.redAccent;
      iconData = Icons.warning_amber_rounded;
    } else if (_isCleanOption(opt)) {
      iconColor = AppTheme.primaryGreen;
      iconData = Icons.verified_rounded;
    } else if (opt.isWarranty) {
      iconColor = opt.defaultDeductionValue == 0 ? AppTheme.primaryGreen : const Color(0xFFF59E0B);
      iconData = Icons.schedule_rounded;
    } else if (opt.isAccessoryBonus) {
      iconColor = AppTheme.primaryGreen;
      iconData = Icons.inventory_2_outlined;
    } else {
      iconColor = isSelected ? AppTheme.primaryGreen : AppTheme.textSecondary;
      iconData = _mapDbIconName(iconName);
    }

    return Icon(iconData, size: 42, color: iconColor);
  }

  IconData _mapDbIconName(String iconName) {
    switch (iconName.trim().toLowerCase()) {
      case 'clock':
        return Icons.schedule_rounded;
      case 'shieldalert':
      case 'shield':
      case 'shieldcheck':
        return Icons.shield_outlined;
      case 'layers':
        return Icons.layers_outlined;
      case 'maximize2':
        return Icons.crop_free_rounded;
      case 'wrench':
        return Icons.build_outlined;
      case 'packagecheck':
        return Icons.inventory_2_outlined;
      case 'battery':
        return Icons.battery_charging_full_outlined;
      case 'camera':
        return Icons.camera_alt_outlined;
      case 'smartphone':
      default:
        return Icons.smartphone_rounded;
    }
  }
}
