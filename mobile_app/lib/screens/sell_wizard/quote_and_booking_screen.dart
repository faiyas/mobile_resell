import 'dart:ui';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../config/theme.dart';
import '../../config/typography.dart';
import '../../models/models.dart';
import '../../services/api_service.dart';
import '../../services/draft_sell_service.dart';
import '../../widgets/glass_container.dart';
import '../../widgets/brand_logo.dart';
import '../../utils/image_helper.dart';
import '../auth/auth_modal_sheet.dart';
import '../orders/track_order_screen.dart';
import '../../utils/app_toast.dart';

class QuoteAndBookingScreen extends StatefulWidget {
  final BrandModel brand;
  final PhoneModelItem model;
  final StorageVariantModel variant;
  final List<String> selectedOptionCodes;
  final bool isCustomDevice;
  final String? customDeviceName;
  final String? customDeviceCategory;
  final String? customDeviceSpecs;
  final double? customExpectedPrice;
  final String? otherDefectsNotes;
  final Map<String, String>? customStepNotes;
  final Map<String, String>? triageAnswers;

  const QuoteAndBookingScreen({
    super.key,
    required this.brand,
    required this.model,
    required this.variant,
    required this.selectedOptionCodes,
    this.isCustomDevice = false,
    this.customDeviceName,
    this.customDeviceCategory,
    this.customDeviceSpecs,
    this.customExpectedPrice,
    this.otherDefectsNotes,
    this.customStepNotes,
    this.triageAnswers,
  });

  @override
  State<QuoteAndBookingScreen> createState() => _QuoteAndBookingScreenState();
}

class _QuoteAndBookingScreenState extends State<QuoteAndBookingScreen> {
  final ApiService _api = ApiService();
  final _formKey = GlobalKey<FormState>();

  bool _calculating = true;
  bool _submitting = false;

  double _estimatedPrice = 0.0;
  double _doorstepFee = 0.0;
  double _totalDeduction = 0.0;
  double _accessoryBonus = 0.0;
  List<Map<String, dynamic>> _breakdown = [];
  bool _isRejection = false;
  String _rejectionReason = '';
  String? _calcError;

  // Form Fields
  final _nameController = TextEditingController();
  final _phoneController = TextEditingController();
  final _altPhoneController = TextEditingController();
  final _addressController = TextEditingController();
  final _cityController = TextEditingController();
  final _pincodeController = TextEditingController();
  final _upiController = TextEditingController();

  String _payoutType = 'UPI';
  String _upiMode = 'NUMBER'; // 'NUMBER' | 'ID'
  String _pickupSlot = 'Morning (10:00 AM - 1:00 PM)';
  late DateTime _pickupDate;
  bool _pincodeLoading = false;
  Map<String, dynamic>? _pincodeInfo;
  bool _isEditingAddress = false;

  static DateTime _getEarliestPickupDate() {
    final now = DateTime.now();
    // 8:00 PM (20:00) cutoff rule:
    final leadDays = now.hour >= 20 ? 2 : 1;
    return now.add(Duration(days: leadDays));
  }

  void _verifyPincode(String pin) async {
    final clean = pin.trim().replaceAll(RegExp(r'\D'), '');
    if (clean.length != 6) {
      if (mounted) setState(() => _pincodeInfo = null);
      return;
    }
    setState(() => _pincodeLoading = true);
    final res = await _api.lookupPincode(clean);
    if (!mounted) return;
    setState(() {
      _pincodeLoading = false;
      _pincodeInfo = res;
      if (res != null && res['city'] != null) {
        _cityController.text = res['city'].toString();
      }
    });
  }

  String _formatPickupDate(DateTime dt) {
    final tomorrow = DateTime.now().add(const Duration(days: 1));
    final isTomorrow = dt.year == tomorrow.year && dt.month == tomorrow.month && dt.day == tomorrow.day;
    final months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
    final days = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
    final dayName = days[dt.weekday - 1];
    final mName = months[dt.month - 1];
    if (isTomorrow) {
      return 'Tomorrow ($dayName, ${dt.day} $mName)';
    }
    return '$dayName, ${dt.day} $mName ${dt.year}';
  }

  @override
  void initState() {
    super.initState();
    _pickupDate = _getEarliestPickupDate();
    _prefillFromUser();
    _fetchCalculation();
    if (_pincodeController.text.trim().length == 6) {
      _verifyPincode(_pincodeController.text);
    }
  }

  void _prefillFromUser() {
    final user = _api.currentUser;
    if (user != null) {
      if (_nameController.text.isEmpty && user.fullName.isNotEmpty) _nameController.text = user.fullName;
      if (_phoneController.text.isEmpty && user.phone.isNotEmpty) _phoneController.text = user.phone;
      if (_addressController.text.isEmpty && user.defaultAddress.isNotEmpty) _addressController.text = user.defaultAddress;
      if (_cityController.text.isEmpty && user.city.isNotEmpty) _cityController.text = user.city;
      if (_pincodeController.text.isEmpty && user.pincode.isNotEmpty) _pincodeController.text = user.pincode;
      if (_upiController.text.isEmpty) {
        if (user.defaultUpiId.isNotEmpty) {
          _upiController.text = user.defaultUpiId;
          if (user.defaultUpiId.contains('@')) {
            _upiMode = 'ID';
          }
        } else {
          final regDigits = (_phoneController.text.isNotEmpty ? _phoneController.text : user.phone).replaceAll(RegExp(r'\D'), '');
          if (regDigits.length >= 10) {
            _upiController.text = regDigits.substring(regDigits.length - 10);
            _upiMode = 'NUMBER';
          }
        }
      }

      if (_addressController.text.trim().isEmpty ||
          _phoneController.text.replaceAll(RegExp(r'\D'), '').length < 10) {
        _isEditingAddress = true;
      }
    }
  }

  @override
  void dispose() {
    _nameController.dispose();
    _phoneController.dispose();
    _altPhoneController.dispose();
    _addressController.dispose();
    _cityController.dispose();
    _pincodeController.dispose();
    _upiController.dispose();
    super.dispose();
  }

  Future<void> _fetchCalculation() async {
    setState(() {
      _calculating = true;
      _calcError = null;
    });
    try {
      final res = await _api.calculateEstimate(
        widget.variant.id,
        widget.selectedOptionCodes,
        triageAnswers: widget.triageAnswers,
      );

      final isRejected = res['is_rejected'] == true || res['rejected'] == true;
      if (isRejected) {
        setState(() {
          _isRejection = true;
          _rejectionReason = res['message'] ?? res['reason'] ?? 'Device condition does not meet buyback criteria.';
          _calculating = false;
        });
        return;
      }

      final rawEst = double.tryParse(res['estimated_price']?.toString() ?? '') ?? widget.variant.basePrice;
      final fee = double.tryParse(res['doorstep_fee']?.toString() ?? '') ?? 0.0;
      final ded = double.tryParse(res['total_deduction']?.toString() ?? '') ?? (widget.variant.basePrice - rawEst);
      final bonus = double.tryParse(res['accessory_bonus']?.toString() ?? '') ?? 0.0;
      final List bList = res['breakdown'] ?? res['deductions'] ?? [];

      setState(() {
        _estimatedPrice = rawEst;
        _doorstepFee = fee;
        _totalDeduction = ded > 0 ? ded : 0.0;
        _accessoryBonus = bonus > 0 ? bonus : 0.0;
        _breakdown = bList.map((e) => Map<String, dynamic>.from(e as Map)).toList();
        _calculating = false;
      });
      _saveDraft(rawEst);
    } catch (e) {
      setState(() {
        _calcError = 'Unable to calculate exact quote right now. Please tap Retry.';
        _calculating = false;
      });
    }
  }

  void _saveDraft(double est) {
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
        selectedOptionCodes: widget.selectedOptionCodes,
        customStepNotes: widget.customStepNotes ?? {},
        otherDefectsNotes: widget.otherDefectsNotes ?? '',
        estimatedPrice: est,
        currentStepIndex: 18,
        isQuestionnaireCompleted: true,
        savedAt: DateTime.now().toIso8601String(),
      ),
    );
  }

  Future<void> _submitBooking() async {
    // 1. Validate Doorstep Address & Pincode
    if (_addressController.text.trim().isEmpty) {
      setState(() => _isEditingAddress = true);
      AppToast.show(context, 'Please enter your doorstep pickup address to book pickup.', backgroundColor: Colors.orange);
      return;
    }

    final cleanPin = _pincodeController.text.trim().replaceAll(RegExp(r'\D'), '');
    if (cleanPin.length != 6) {
      setState(() => _isEditingAddress = true);
      AppToast.show(context, 'Please enter a valid 6-digit doorstep pincode.', backgroundColor: Colors.orange);
      return;
    }

    if (_pincodeInfo == null) {
      final pinRes = await _api.lookupPincode(cleanPin);
      if (!mounted) return;
      setState(() => _pincodeInfo = pinRes);
    }

    if (_pincodeInfo != null && (_pincodeInfo!['valid'] == false || _pincodeInfo!['serviceable'] == false)) {
      setState(() => _isEditingAddress = true);
      AppToast.show(context, _pincodeInfo!['message']?.toString() ?? 'Not deliverable: Doorstep pickup is not available for pincode $cleanPin.', backgroundColor: Colors.red.shade700);
      return;
    }

    if (_cityController.text.trim().isNotEmpty &&
        !RegExp(r'^[A-Za-z\s.\-]+$').hasMatch(_cityController.text.trim())) {
      AppToast.show(context, 'City must contain only letters and spaces (no numbers).', backgroundColor: Colors.red);
      return;
    }

    if (_payoutType == 'UPI') {
      final upiVal = _upiController.text.trim();
      if (_upiMode == 'NUMBER') {
        final digits = upiVal.replaceAll(RegExp(r'\D'), '');
        if (digits.length != 10) {
          AppToast.show(context, 'Please enter a valid 10-digit UPI mobile number.', backgroundColor: Colors.red);
          return;
        }
      } else if (upiVal.isEmpty) {
        AppToast.show(context, 'Please enter your UPI ID.', backgroundColor: Colors.red);
        return;
      }
    }

    if (_formKey.currentState != null && !_formKey.currentState!.validate()) return;

    // Check if user is authenticated (End-of-Funnel Login)
    if (_api.currentUser == null) {
      showModalBottomSheet(
        context: context,
        isScrollControlled: true,
        backgroundColor: Colors.transparent,
        builder: (ctx) => AuthModalSheet(
          onSuccess: () {
            setState(() {
              _prefillFromUser();
            });
            _proceedWithBooking();
          },
        ),
      );
      return;
    }

    _proceedWithBooking();
  }

  Future<void> _proceedWithBooking() async {
    setState(() => _submitting = true);
    try {
      final cityVal = _cityController.text.trim().isNotEmpty ? _cityController.text.trim() : 'Doorstep Pickup';
      final dateStr = '${_pickupDate.year.toString().padLeft(4, '0')}-${_pickupDate.month.toString().padLeft(2, '0')}-${_pickupDate.day.toString().padLeft(2, '0')}';
      final payload = {
        'variant_id': widget.variant.id,
        'customer_name': _nameController.text.trim(),
        'customer_phone': _phoneController.text.trim(),
        'alternate_phone': _altPhoneController.text.trim(),
        'pickup_address': _addressController.text.trim(),
        'pickup_city': cityVal,
        'pickup_pincode': _pincodeController.text.trim(),
        'pickup_date': dateStr,
        'pickup_slot': _pickupSlot,
        'beneficiary_type': _payoutType,
        'beneficiary_name': _nameController.text.trim(),
        'beneficiary_upi_id': _upiController.text.trim(),
        'selected_option_codes': widget.selectedOptionCodes,
        'triage_answers': widget.triageAnswers ?? {},
        'is_custom_device': widget.isCustomDevice,
        'custom_device_name': widget.customDeviceName ?? (widget.isCustomDevice ? widget.model.name : ''),
        'custom_device_category': widget.customDeviceCategory ?? (widget.isCustomDevice ? widget.brand.name : 'Others'),
        'custom_device_specs': widget.customDeviceSpecs ?? widget.variant.storage,
        'custom_expected_price': widget.customExpectedPrice ?? widget.variant.basePrice,
        'other_defects_notes': widget.otherDefectsNotes ?? '',
        'custom_step_notes': widget.customStepNotes ?? {},
      };

      final order = await _api.createSale(payload);

      // Auto-save doorstep details & UPI ID to DB so user is NEVER asked again
      if (_api.currentUser != null) {
        try {
          await _api.updateProfile({
            'full_name': _nameController.text.trim(),
            'phone': _phoneController.text.trim(),
            'default_address': _addressController.text.trim(),
            'city': cityVal,
            'pincode': _pincodeController.text.trim(),
            'default_upi_id': _upiController.text.trim(),
          });
        } catch (_) {}
      }

      // Successfully booked: clear incomplete local draft
      await DraftSellService.clearDraft();

      if (mounted) {
        AppToast.show(context, '\u2713 Free Doorstep Pickup Confirmed! ID: ${order.saleCode}', backgroundColor: AppTheme.primaryGreen);

        // Open live order tracking screen clearing the entire wizard stack completely
        Navigator.pushAndRemoveUntil(
          context,
          MaterialPageRoute(
            builder: (_) => TrackOrderScreen(
              initialSaleCode: order.saleCode,
              isFromBooking: true,
            ),
          ),
          (route) => false,
        );
      }
    } catch (err) {
      if (mounted) {
        final cleanMsg = err.toString().replaceFirst('Exception: ', '').trim();
        AppToast.show(context, cleanMsg, backgroundColor: Colors.red.shade800);
      }
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_calculating) {
      return const Scaffold(
        body: GlassBackgroundMesh(
          child: Center(
            child: RecellBrandLoader(
              message: 'Calculating highest fair market offer...\nZUNO Dynamic Valuation Engine',
            ),
          ),
        ),
      );
    }

    if (_isRejection) {
      return Scaffold(
        extendBodyBehindAppBar: true,
        appBar: AppBar(
          backgroundColor: Colors.white.withOpacity(0.65),
          elevation: 0,
          title: const Text('Evaluation Result'),
        ),
        body: GlassBackgroundMesh(
          child: Center(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: GlassContainer(
                padding: const EdgeInsets.all(28),
                borderRadius: BorderRadius.circular(28),
                border: Border.all(color: Colors.red.withOpacity(0.3)),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      padding: const EdgeInsets.all(16),
                      decoration: BoxDecoration(
                        color: Colors.red.withOpacity(0.12),
                        shape: BoxShape.circle,
                      ),
                      child: const Icon(Icons.cancel_outlined, size: 48, color: Colors.red),
                    ),
                    const SizedBox(height: 18),
                    const Text(
                      'Device Ineligible for Doorstep Buyback',
                      textAlign: TextAlign.center,
                      style: TextStyle(fontSize: 18, fontWeight: FontWeight.w900, color: AppTheme.textPrimary),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      _rejectionReason,
                      textAlign: TextAlign.center,
                      style: const TextStyle(fontSize: 12, color: AppTheme.textSecondary, height: 1.4),
                    ),
                    const SizedBox(height: 24),
                    ElevatedButton(
                      onPressed: () => Navigator.pop(context),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: AppTheme.primaryGreen,
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                        padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 12),
                      ),
                      child: const Text('Back to Questionnaire', style: TextStyle(fontWeight: FontWeight.bold)),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
    }

    return Scaffold(
      extendBodyBehindAppBar: true,
      appBar: AppBar(
        backgroundColor: Colors.white.withOpacity(0.70),
        elevation: 0,
        flexibleSpace: ClipRRect(
          child: BackdropFilter(
            filter: ImageFilter.blur(sigmaX: 16, sigmaY: 16),
            child: Container(
              decoration: BoxDecoration(
                border: Border(bottom: BorderSide(color: AppTheme.glassBorder.withOpacity(0.5))),
              ),
            ),
          ),
        ),
        title: const Text('Doorstep Buyback Valuation', style: TextStyle(fontWeight: FontWeight.w900)),
      ),
      body: GlassBackgroundMesh(
        child: SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
            child: Form(
              key: _formKey,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // ================= 1. TOP SECTION: DOORSTEP ADDRESS & PICKUP BOOKING =================
                  if (_api.currentUser != null) ...[
                    // Saved Address Card
                    GlassContainer(
                      padding: const EdgeInsets.all(16),
                      borderRadius: BorderRadius.circular(22),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Expanded(
                                child: Row(
                                  children: [
                                    Text(
                                      _nameController.text.isNotEmpty ? _nameController.text : _api.currentUser!.fullName,
                                      style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 14, color: AppTheme.textPrimary),
                                    ),
                                    const Padding(
                                      padding: EdgeInsets.symmetric(horizontal: 6),
                                      child: Text('|', style: TextStyle(color: Colors.grey)),
                                    ),
                                    Text(
                                      _phoneController.text.isNotEmpty ? _phoneController.text : _api.currentUser!.phone,
                                      style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13, color: AppTheme.textSecondary),
                                    ),
                                  ],
                                ),
                              ),
                              TextButton(
                                onPressed: () => setState(() => _isEditingAddress = !_isEditingAddress),
                                style: TextButton.styleFrom(
                                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                                  minimumSize: Size.zero,
                                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                                ),
                                child: Text(
                                  _isEditingAddress ? 'Done' : 'Change',
                                  style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: AppTheme.primaryGreen),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 6),
                          if (!_isEditingAddress) ...[
                            Text(
                              _addressController.text.isNotEmpty
                                  ? '${_addressController.text}, ${_cityController.text} ${_pincodeController.text}'
                                  : (_api.currentUser!.defaultAddress.isNotEmpty
                                      ? '${_api.currentUser!.defaultAddress}, ${_api.currentUser!.city} ${_api.currentUser!.pincode}'
                                      : 'No saved address. Tap Change to enter address.'),
                              style: const TextStyle(fontSize: 12, color: AppTheme.textSecondary, height: 1.3),
                            ),
                            if (_altPhoneController.text.trim().isNotEmpty) ...[
                              const SizedBox(height: 4),
                              Text(
                                'Alt. Contact: ${_altPhoneController.text.trim()}',
                                style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600, color: AppTheme.textSecondary),
                              ),
                            ],
                          ],
                          if (_isEditingAddress) ...[
                            const SizedBox(height: 8),
                            Row(
                              children: [
                                Expanded(
                                  child: TextFormField(
                                    controller: _phoneController,
                                    keyboardType: TextInputType.phone,
                                    maxLength: 10,
                                    decoration: const InputDecoration(
                                      labelText: 'Mobile Number *',
                                      hintText: '10-digit mobile',
                                      counterText: '',
                                      isDense: true,
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: TextFormField(
                                    controller: _altPhoneController,
                                    keyboardType: TextInputType.phone,
                                    maxLength: 10,
                                    decoration: const InputDecoration(
                                      labelText: 'Alt. Contact (Optional)',
                                      hintText: 'Optional 10-digit',
                                      counterText: '',
                                      isDense: true,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 8),
                            TextFormField(
                              controller: _addressController,
                              maxLines: 2,
                              decoration: const InputDecoration(labelText: 'Doorstep Address *', isDense: true),
                            ),
                            const SizedBox(height: 8),
                            Row(
                              children: [
                                Expanded(
                                  child: TextFormField(
                                    controller: _cityController,
                                    inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[a-zA-Z\s.\-]'))],
                                    decoration: const InputDecoration(labelText: 'City *', hintText: 'Letters only', isDense: true),
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: TextFormField(
                                    controller: _pincodeController,
                                    keyboardType: TextInputType.number,
                                    maxLength: 6,
                                    onChanged: (val) => _verifyPincode(val),
                                    decoration: const InputDecoration(labelText: 'Pincode *', counterText: '', isDense: true),
                                  ),
                                ),
                              ],
                            ),
                          ],
                          if (_pincodeLoading) ...[
                            const SizedBox(height: 8),
                            const Row(
                              children: [
                                SizedBox(width: 12, height: 12, child: CircularProgressIndicator(strokeWidth: 2, color: AppTheme.primaryGreen)),
                                SizedBox(width: 8),
                                Text('Checking pincode serviceability...', style: TextStyle(fontSize: 11, color: AppTheme.textSecondary)),
                              ],
                            ),
                          ] else if (_pincodeInfo != null) ...[
                            const SizedBox(height: 8),
                            Container(
                              width: double.infinity,
                              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                              decoration: BoxDecoration(
                                color: (_pincodeInfo!['serviceable'] == true && _pincodeInfo!['valid'] == true)
                                    ? Colors.green.shade50
                                    : Colors.red.shade50,
                                borderRadius: BorderRadius.circular(10),
                                border: Border.all(
                                  color: (_pincodeInfo!['serviceable'] == true && _pincodeInfo!['valid'] == true)
                                      ? Colors.green.shade200
                                      : Colors.red.shade300,
                                ),
                              ),
                              child: Row(
                                children: [
                                  Icon(
                                    (_pincodeInfo!['serviceable'] == true && _pincodeInfo!['valid'] == true)
                                        ? Icons.check_circle_rounded
                                        : Icons.cancel_rounded,
                                    size: 15,
                                    color: (_pincodeInfo!['serviceable'] == true && _pincodeInfo!['valid'] == true)
                                        ? AppTheme.darkGreen
                                        : Colors.red.shade700,
                                  ),
                                  const SizedBox(width: 6),
                                  Expanded(
                                    child: Text(
                                      _pincodeInfo!['message']?.toString() ??
                                          (_pincodeInfo!['serviceable'] == true
                                              ? 'Doorstep pickup available'
                                              : 'Not deliverable in this pincode'),
                                      style: TextStyle(
                                        fontSize: 11,
                                        fontWeight: FontWeight.w800,
                                        color: (_pincodeInfo!['serviceable'] == true && _pincodeInfo!['valid'] == true)
                                            ? AppTheme.darkGreen
                                            : Colors.red.shade800,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                    const SizedBox(height: 16),

                    // Pickup Booking Section (Date & Slot)
                    GlassContainer(
                      padding: const EdgeInsets.all(16),
                      borderRadius: BorderRadius.circular(22),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            'Pickup Booking',
                            style: TextStyle(fontWeight: FontWeight.w900, fontSize: 15, color: AppTheme.textPrimary),
                          ),
                          const SizedBox(height: 2),
                          const Text(
                            'Choose a pickup date',
                            style: TextStyle(fontSize: 12, color: AppTheme.textSecondary, fontWeight: FontWeight.bold),
                          ),
                          const SizedBox(height: 10),

                          // Horizontal Scrolling Date Cards
                          SizedBox(
                            height: 82,
                            child: ListView.separated(
                              scrollDirection: Axis.horizontal,
                              itemCount: 7,
                              separatorBuilder: (_, __) => const SizedBox(width: 8),
                              itemBuilder: (ctx, idx) {
                                final date = _getEarliestPickupDate().add(Duration(days: idx));
                                final isSelected = date.year == _pickupDate.year &&
                                    date.month == _pickupDate.month &&
                                    date.day == _pickupDate.day;
                                final months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
                                final days = ['SUN', 'MON', 'TUE', 'WED', 'THU', 'FRI', 'SAT'];

                                return GestureDetector(
                                  onTap: () => setState(() => _pickupDate = date),
                                  child: Container(
                                    width: 72,
                                    padding: const EdgeInsets.symmetric(vertical: 8),
                                    decoration: BoxDecoration(
                                      color: isSelected ? const Color(0xFF17251C) : Colors.white,
                                      borderRadius: BorderRadius.circular(16),
                                      border: Border.all(
                                        color: isSelected ? const Color(0xFF17251C) : AppTheme.glassBorder,
                                        width: 1.5,
                                      ),
                                      boxShadow: isSelected
                                          ? [BoxShadow(color: Colors.black.withOpacity(0.15), blurRadius: 8, offset: const Offset(0, 4))]
                                          : null,
                                    ),
                                    child: Column(
                                      mainAxisAlignment: MainAxisAlignment.center,
                                      children: [
                                        Text(
                                          months[date.month - 1],
                                          style: TextStyle(
                                            fontSize: 10,
                                            fontWeight: FontWeight.bold,
                                            color: isSelected ? AppTheme.primaryGreen : AppTheme.textSecondary,
                                          ),
                                        ),
                                        const SizedBox(height: 2),
                                        Text(
                                          date.day.toString().padLeft(2, '0'),
                                          style: TextStyle(
                                            fontSize: 18,
                                            fontWeight: FontWeight.w900,
                                            color: isSelected ? Colors.white : AppTheme.textPrimary,
                                            height: 1.0,
                                          ),
                                        ),
                                        const SizedBox(height: 2),
                                        Text(
                                          days[date.weekday % 7],
                                          style: TextStyle(
                                            fontSize: 10,
                                            fontWeight: FontWeight.w800,
                                            color: isSelected ? Colors.grey.shade300 : AppTheme.textSecondary,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                );
                              },
                            ),
                          ),

                          const SizedBox(height: 14),
                          const Text(
                            'Choose a pickup slot',
                            style: TextStyle(fontSize: 12, color: AppTheme.textSecondary, fontWeight: FontWeight.bold),
                          ),
                          const SizedBox(height: 8),

                          // Slot Selector Chips
                          Row(
                            children: [
                              _buildSlotChip('Morning (10:00 AM - 1:00 PM)', 'Morning\n10AM - 1PM'),
                              const SizedBox(width: 6),
                              _buildSlotChip('Afternoon (1:00 PM - 5:00 PM)', 'Afternoon\n1PM - 5PM'),
                              const SizedBox(width: 6),
                              _buildSlotChip('Evening (5:00 PM - 8:00 PM)', 'Evening\n5PM - 8PM'),
                            ],
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 16),

                    // Dedicated Payment Mode Selection (Always Visible during slot booking)
                    GlassContainer(
                      padding: const EdgeInsets.all(16),
                      borderRadius: BorderRadius.circular(22),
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
                                child: const Icon(Icons.payment_rounded, color: AppTheme.primaryGreen, size: 18),
                              ),
                              const SizedBox(width: 8),
                              const Text(
                                'Payment Mode / Payout Preference',
                                style: TextStyle(fontWeight: FontWeight.w900, fontSize: 14, color: AppTheme.textPrimary),
                              ),
                            ],
                          ),
                          const SizedBox(height: 4),
                          const Text(
                            'Select how you wish to receive payment:',
                            style: TextStyle(fontSize: 11.5, color: AppTheme.textSecondary),
                          ),
                          const SizedBox(height: 12),

                          // 3 Choice Cards: CASH / UPI / BANK
                          Row(
                            children: [
                              Expanded(
                                child: _buildPayoutChoice(
                                  label: 'Cash on Pickup',
                                  sub: 'Doorstep COD',
                                  value: 'CASH',
                                ),
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: _buildPayoutChoice(
                                  label: 'Instant UPI',
                                  sub: 'GPay/PhonePe',
                                  value: 'UPI',
                                ),
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: _buildPayoutChoice(
                                  label: 'Bank Transfer',
                                  sub: 'IMPS/NEFT',
                                  value: 'BANK',
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 12),

                          if (_payoutType == 'CASH') ...[
                            Container(
                              padding: const EdgeInsets.all(12),
                              decoration: BoxDecoration(
                                color: Colors.amber.shade50,
                                borderRadius: BorderRadius.circular(14),
                                border: Border.all(color: Colors.amber.shade300),
                              ),
                              child: Row(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Icon(Icons.payments_rounded, color: Colors.amber.shade900, size: 22),
                                  const SizedBox(width: 10),
                                  const Expanded(
                                    child: Column(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          'Cash on Delivery (COD) Selected',
                                          style: TextStyle(fontWeight: FontWeight.w900, fontSize: 12, color: Colors.brown),
                                        ),
                                        SizedBox(height: 2),
                                        Text(
                                          'Field agent will count and hand over physical cash at doorstep. A 4-digit verification code will be generated on your order screen to share after receiving the cash.',
                                          style: TextStyle(fontSize: 11, color: Colors.brown, height: 1.35),
                                        ),
                                      ],
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ] else if (_payoutType == 'UPI') ...[
                            Row(
                              children: [
                                Expanded(
                                  child: GestureDetector(
                                    onTap: () => setState(() {
                                      _upiMode = 'NUMBER';
                                      final cur = _upiController.text.trim();
                                      if (cur.isEmpty || cur.contains('@')) {
                                        final regDigits = (_phoneController.text.isNotEmpty ? _phoneController.text : (_api.currentUser?.phone ?? '')).replaceAll(RegExp(r'\D'), '');
                                        if (regDigits.length >= 10) {
                                          _upiController.text = regDigits.substring(regDigits.length - 10);
                                        }
                                      }
                                    }),
                                    child: Container(
                                      padding: const EdgeInsets.symmetric(vertical: 8),
                                      decoration: BoxDecoration(
                                        color: _upiMode == 'NUMBER' ? AppTheme.primaryGreen.withValues(alpha: 0.14) : Colors.grey.shade100,
                                        borderRadius: BorderRadius.circular(10),
                                        border: Border.all(color: _upiMode == 'NUMBER' ? AppTheme.primaryGreen : Colors.grey.shade300),
                                      ),
                                      child: Center(
                                        child: Text(
                                          'UPI Number',
                                          style: TextStyle(
                                            fontSize: 12,
                                            fontWeight: FontWeight.w700,
                                            color: _upiMode == 'NUMBER' ? AppTheme.darkGreen : AppTheme.textSecondary,
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: GestureDetector(
                                    onTap: () => setState(() {
                                      _upiMode = 'ID';
                                      final saved = _api.currentUser?.defaultUpiId ?? '';
                                      if (saved.contains('@')) {
                                        _upiController.text = saved;
                                      } else if (!_upiController.text.contains('@')) {
                                        _upiController.clear();
                                      }
                                    }),
                                    child: Container(
                                      padding: const EdgeInsets.symmetric(vertical: 8),
                                      decoration: BoxDecoration(
                                        color: _upiMode == 'ID' ? AppTheme.primaryGreen.withValues(alpha: 0.14) : Colors.grey.shade100,
                                        borderRadius: BorderRadius.circular(10),
                                        border: Border.all(color: _upiMode == 'ID' ? AppTheme.primaryGreen : Colors.grey.shade300),
                                      ),
                                      child: Center(
                                        child: Text(
                                          'UPI ID',
                                          style: TextStyle(
                                            fontSize: 12,
                                            fontWeight: FontWeight.w700,
                                            color: _upiMode == 'ID' ? AppTheme.darkGreen : AppTheme.textSecondary,
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 10),
                            TextFormField(
                              controller: _upiController,
                              keyboardType: _upiMode == 'NUMBER' ? TextInputType.phone : TextInputType.emailAddress,
                              maxLength: _upiMode == 'NUMBER' ? 10 : null,
                              inputFormatters: _upiMode == 'NUMBER' ? [FilteringTextInputFormatter.digitsOnly] : null,
                              decoration: InputDecoration(
                                labelText: _upiMode == 'NUMBER'
                                    ? 'UPI Mobile Number (GPay / PhonePe / Paytm) *'
                                    : 'Instant UPI ID for Transfer *',
                                hintText: _upiMode == 'NUMBER'
                                    ? 'e.g. 9876543210'
                                    : 'e.g. name@okaxis',
                                counterText: '',
                                prefixIcon: Icon(
                                  _upiMode == 'NUMBER' ? Icons.dialpad_rounded : Icons.bolt_rounded,
                                  color: AppTheme.primaryGreen,
                                ),
                                isDense: true,
                              ),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              _upiMode == 'NUMBER'
                                  ? '* Payout will be disbursed by Super Admin to this UPI Mobile Number after inspection.'
                                  : '* Payout will be disbursed by Super Admin to this UPI ID after doorstep inspection.',
                              style: const TextStyle(fontSize: 10.5, color: AppTheme.textSecondary),
                            ),
                          ] else if (_payoutType == 'BANK') ...[
                            TextFormField(
                              controller: _upiController,
                              decoration: const InputDecoration(
                                labelText: 'Bank Account & IFSC *',
                                hintText: 'e.g. Account No: 123456789, IFSC: SBIN0001234',
                                prefixIcon: Icon(Icons.account_balance_rounded, color: AppTheme.primaryGreen),
                                isDense: true,
                              ),
                            ),
                            const SizedBox(height: 4),
                            const Text(
                              '* Payout will be disbursed by Super Admin via IMPS/NEFT to this bank account.',
                              style: TextStyle(fontSize: 10.5, color: AppTheme.textSecondary),
                            ),
                          ],
                        ],
                      ),
                    ),
                    const SizedBox(height: 16),

                    // Book Pickup Button (Placed below Payment Mode)
                    SizedBox(
                      width: double.infinity,
                      height: 52,
                      child: ElevatedButton(
                        onPressed: _submitting ? null : _submitBooking,
                        style: ElevatedButton.styleFrom(
                          backgroundColor: AppTheme.primaryGreen,
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                          elevation: 0,
                        ),
                        child: _submitting
                            ? const SizedBox(
                                height: 22,
                                width: 22,
                                child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2),
                              )
                            : const Text(
                                'Book Pickup',
                                style: TextStyle(fontSize: 16, fontWeight: FontWeight.w900, color: Colors.white),
                              ),
                      ),
                    ),
                  ] else ...[
                    // Guest / Not Logged In View
                    GlassContainer(
                      padding: const EdgeInsets.all(20),
                      borderRadius: BorderRadius.circular(24),
                      child: Column(
                        children: [
                          Container(
                            padding: const EdgeInsets.all(12),
                            decoration: const BoxDecoration(
                              color: AppTheme.lightGreen,
                              shape: BoxShape.circle,
                            ),
                            child: const Icon(Icons.local_shipping_outlined, color: AppTheme.primaryGreen, size: 28),
                          ),
                          const SizedBox(height: 10),
                          const Text(
                            'Doorstep Pickup & Instant Payout',
                            style: TextStyle(fontWeight: FontWeight.w900, fontSize: 16, color: AppTheme.textPrimary),
                          ),
                          const SizedBox(height: 4),
                          const Text(
                            'Sign in to book doorstep pickup slot and receive instant cash / UPI payout.',
                            textAlign: TextAlign.center,
                            style: TextStyle(fontSize: 12, color: AppTheme.textSecondary),
                          ),
                          const SizedBox(height: 14),
                          SizedBox(
                            width: double.infinity,
                            height: 48,
                            child: ElevatedButton(
                              onPressed: () {
                                showModalBottomSheet(
                                  context: context,
                                  isScrollControlled: true,
                                  backgroundColor: Colors.transparent,
                                  builder: (ctx) => AuthModalSheet(
                                    onSuccess: () {
                                      setState(() {
                                        _prefillFromUser();
                                      });
                                    },
                                  ),
                                );
                              },
                              style: ElevatedButton.styleFrom(
                                backgroundColor: AppTheme.primaryGreen,
                                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                              ),
                              child: const Row(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  Text('Login to Proceed / Book Pickup', style: TextStyle(fontWeight: FontWeight.w900, color: Colors.white)),
                                  SizedBox(width: 6),
                                  Icon(Icons.arrow_forward_rounded, size: 18, color: Colors.white),
                                ],
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],

                  const SizedBox(height: 20),

                  // ================= 2. LOWER SECTION: SELL NOW FOR AMAZING PRICE =================
                  Center(
                    child: Text(
                      'Sell Now For Amazing price',
                      style: TextStyle(fontSize: 16, fontWeight: FontWeight.w900, color: Colors.grey.shade900),
                    ),
                  ),
                  const SizedBox(height: 10),

                  // White Card with Phone image, name, price, note, and assurances
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(20),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(24),
                      border: Border.all(color: Colors.grey.shade200),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withOpacity(0.04),
                          blurRadius: 10,
                          offset: const Offset(0, 4),
                        ),
                      ],
                    ),
                    child: Column(
                      children: [
                        // Centered Device Image
                        SizedBox(
                          height: 90,
                          child: Builder(
                            builder: (context) {
                              if (widget.model.imageBase64 != null && widget.model.imageBase64!.trim().isNotEmpty) {
                                final bytes = ImageHelper.decodeBase64(widget.model.imageBase64);
                                if (bytes != null) {
                                  return Image.memory(bytes, fit: BoxFit.contain);
                                }
                              }
                              return const Icon(Icons.phone_iphone_rounded, size: 64, color: Colors.grey);
                            },
                          ),
                        ),
                        const SizedBox(height: 10),

                        Text(
                          '${widget.brand.name} ${widget.model.name} (${widget.variant.storage})',
                          style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 16, color: AppTheme.textPrimary),
                        ),
                        const SizedBox(height: 4),
                        const Text(
                          'Instantly Sell And Get',
                          style: TextStyle(fontSize: 12, color: AppTheme.textSecondary, fontWeight: FontWeight.bold),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          '\u20B9 ${_estimatedPrice.toStringAsFixed(0)}',
                          style: AppTypography.priceDisplay(context, color: AppTheme.textPrimary),
                        ),
                        const SizedBox(height: 6),

                        // Thin readable disclaimer text
                        const Text(
                          '* Note: Final buyback price may vary during doorstep physical evaluation based on actual device inspection.',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            fontSize: 10,
                            fontWeight: FontWeight.w400,
                            color: Colors.grey,
                            height: 1.3,
                          ),
                        ),

                        const SizedBox(height: 16),
                        const Divider(height: 1),
                        const SizedBox(height: 12),

                        // BEST PRICE Section
                        Align(
                          alignment: Alignment.centerLeft,
                          child: Text(
                            'BEST PRICE',
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w900,
                              color: Colors.pink.shade700,
                              letterSpacing: 0.8,
                            ),
                          ),
                        ),
                        const SizedBox(height: 8),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Expanded(
                              child: Text('Get Value', style: AppTypography.secondaryDescription(context, color: AppTheme.textSecondary)),
                            ),
                            const SizedBox(width: 12),
                            Flexible(
                              child: Text(
                                '\u20B9 ${_estimatedPrice.toStringAsFixed(0)}',
                                textAlign: TextAlign.right,
                                style: AppTypography.cardTitle(context, color: AppTheme.textPrimary).copyWith(
                                  fontFamilyFallback: <String>['Roboto', ...AppTypography.fallbackFamilies],
                                ),
                              ),
                            ),
                          ],
                        ),

                        const SizedBox(height: 14),

                        // View Evaluation Summary Button
                        OutlinedButton(
                          onPressed: () => _showEvaluationSummaryModal(context),
                          style: OutlinedButton.styleFrom(
                            minimumSize: const Size.fromHeight(42),
                            side: BorderSide(color: Colors.grey.shade300),
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                          ),
                          child: const Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Text('View Evaluation Summary', style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: AppTheme.textPrimary)),
                              SizedBox(width: 4),
                              Icon(Icons.chevron_right_rounded, size: 18, color: Colors.grey),
                            ],
                          ),
                        ),

                        const SizedBox(height: 18),

                        // Our assurance win your trust
                        const Text(
                          'Our assurance win your trust',
                          style: TextStyle(fontWeight: FontWeight.w900, fontSize: 13, color: AppTheme.textPrimary),
                        ),
                        const SizedBox(height: 12),

                        Row(
                          children: [
                            Expanded(child: _buildAssuranceCard(Icons.local_shipping_outlined, 'Hassle-Less\nDoorstep Free Pickup')),
                            const SizedBox(width: 8),
                            Expanded(child: _buildAssuranceCard(Icons.support_agent_rounded, 'Services\noffered across India')),
                          ],
                        ),
                        const SizedBox(height: 8),
                        Row(
                          children: [
                            Expanded(child: _buildAssuranceCard(Icons.trending_up_rounded, 'Unbeatable\nMarket Value')),
                            const SizedBox(width: 8),
                            Expanded(child: _buildAssuranceCard(Icons.payments_outlined, 'Instant Cash\nin Hand')),
                          ],
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildPayoutChoice({required String label, required String sub, required String value}) {
    final isSel = _payoutType == value;
    return InkWell(
      onTap: () => setState(() => _payoutType = value),
      borderRadius: BorderRadius.circular(12),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 150),
        padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 4),
        decoration: BoxDecoration(
          color: isSel ? AppTheme.lightGreen : Colors.white,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: isSel ? AppTheme.primaryGreen : Colors.grey.shade300,
            width: isSel ? 1.6 : 1,
          ),
        ),
        child: Column(
          children: [
            Text(
              label,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 10.5,
                fontWeight: isSel ? FontWeight.w900 : FontWeight.bold,
                color: isSel ? AppTheme.darkGreen : AppTheme.textPrimary,
              ),
            ),
            const SizedBox(height: 2),
            Text(
              sub,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 8.5,
                fontWeight: FontWeight.w600,
                color: isSel ? AppTheme.primaryGreen : Colors.grey.shade500,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildSlotChip(String slotValue, String label) {
    final isSelected = _pickupSlot == slotValue;
    return Expanded(
      child: GestureDetector(
        onTap: () => setState(() => _pickupSlot = slotValue),
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 8),
          decoration: BoxDecoration(
            color: isSelected ? AppTheme.lightGreen : Colors.white,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: isSelected ? AppTheme.primaryGreen : AppTheme.glassBorder,
              width: isSelected ? 1.5 : 1,
            ),
          ),
          child: Center(
            child: Text(
              label,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 10,
                fontWeight: isSelected ? FontWeight.w900 : FontWeight.w600,
                color: isSelected ? AppTheme.darkGreen : AppTheme.textSecondary,
                height: 1.2,
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildAssuranceCard(IconData icon, String text) {
    return Container(
      padding: const EdgeInsets.all(8),
      decoration: BoxDecoration(
        color: Colors.grey.shade50,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: Colors.grey.shade200),
      ),
      child: Row(
        children: [
          Icon(icon, size: 22, color: Colors.grey.shade800),
          const SizedBox(width: 6),
          Expanded(
            child: Text(
              text,
              style: const TextStyle(fontSize: 10, fontWeight: FontWeight.bold, color: AppTheme.textPrimary, height: 1.2),
            ),
          ),
        ],
      ),
    );
  }

  void _showEvaluationSummaryModal(BuildContext context) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => Container(
        padding: const EdgeInsets.all(20),
        decoration: const BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                const Text('Evaluation Summary', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w900)),
                IconButton(
                  onPressed: () => Navigator.pop(ctx),
                  icon: const Icon(Icons.close_rounded),
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints(),
                ),
              ],
            ),
            const SizedBox(height: 14),
            _buildPriceRow('Base Catalog Value (Mint)', '\u20B9${widget.variant.basePrice.toStringAsFixed(0)}'),
            _buildPriceRow(
              'Condition Deductions',
              _totalDeduction > 0
                  ? '-\u20B9${_totalDeduction.toStringAsFixed(0)}'
                  : '\u20B90 (Flawless)',
              isNegative: _totalDeduction > 0,
            ),
            if (_accessoryBonus > 0)
              _buildPriceRow(
                'Accessory Bonus',
                '+\u20B9${_accessoryBonus.toStringAsFixed(0)}',
                isPositive: true,
              ),
            _buildPriceRow(
              'Doorstep Pickup Fee',
              _doorstepFee > 0 ? '-\u20B9${_doorstepFee.toStringAsFixed(0)}' : 'FREE',
              isNegative: _doorstepFee > 0,
            ),
            const Divider(height: 20),
            _buildPriceRow('Calculated Net Offer', '\u20B9${_estimatedPrice.toStringAsFixed(0)}', isBold: true),
            if (_calcError != null) ...[
              const SizedBox(height: 10),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: Colors.red.shade50,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: Colors.red.shade200),
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        _calcError!,
                        style: TextStyle(fontSize: 11, color: Colors.red.shade800, fontWeight: FontWeight.w600),
                      ),
                    ),
                    TextButton(
                      onPressed: () {
                        Navigator.pop(ctx);
                        _fetchCalculation();
                      },
                      child: const Text('Retry', style: TextStyle(fontWeight: FontWeight.w900)),
                    ),
                  ],
                ),
              ),
            ],
            if (_breakdown.isNotEmpty) ...[
              const SizedBox(height: 12),
              const Text(
                'Applied Condition Deductions',
                style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: AppTheme.textPrimary),
              ),
              const SizedBox(height: 6),
              ConstrainedBox(
                constraints: const BoxConstraints(maxHeight: 160),
                child: ListView.separated(
                  shrinkWrap: true,
                  itemCount: _breakdown.length,
                  separatorBuilder: (_, __) => const SizedBox(height: 6),
                  itemBuilder: (_, idx) {
                    final item = _breakdown[idx];
                    final title = item['title']?.toString() ?? 'Deduction';
                    final cat = item['category']?.toString() ?? '';
                    final rule = item['rule_type']?.toString() ?? '';
                    final amt = double.tryParse(item['deduction_amount']?.toString() ?? '') ?? 0.0;
                    return Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                      decoration: BoxDecoration(
                        color: Colors.red.shade50.withValues(alpha: 0.65),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: Colors.red.shade100),
                      ),
                      child: Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(title, style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700)),
                                if (cat.isNotEmpty || rule.isNotEmpty)
                                  Text(
                                    [cat, rule].where((s) => s.isNotEmpty).join(' · '),
                                    style: const TextStyle(fontSize: 9.5, color: AppTheme.textSecondary),
                                  ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 8),
                          Text(
                            '-\u20B9${amt.toStringAsFixed(0)}',
                            style: TextStyle(fontSize: 12, fontWeight: FontWeight.w900, color: Colors.red.shade700),
                          ),
                        ],
                      ),
                    );
                  },
                ),
              ),
            ],
            const SizedBox(height: 12),
            const Text(
              '* Verified at doorstep by certified technician before instant payment.',
              style: TextStyle(fontSize: 11, fontStyle: FontStyle.italic, color: Colors.grey),
            ),
            const SizedBox(height: 18),
            SizedBox(
              width: double.infinity,
              child: ElevatedButton(
                onPressed: () => Navigator.pop(ctx),
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppTheme.primaryGreen,
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                ),
                child: const Text('Close', style: TextStyle(fontWeight: FontWeight.bold, color: Colors.white)),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildPriceRow(String label, String value, {bool isPositive = false, bool isNegative = false, bool isBold = false}) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(
            label,
            style: TextStyle(
              fontSize: isBold ? 14 : 12,
              fontWeight: isBold ? FontWeight.w900 : FontWeight.w600,
              color: isBold ? AppTheme.textPrimary : AppTheme.textSecondary,
            ),
          ),
          Text(
            value,
            style: TextStyle(
              fontSize: isBold ? 16 : 13,
              fontWeight: FontWeight.w900,
              color: isNegative
                  ? Colors.red.shade700
                  : isBold
                      ? AppTheme.primaryGreen
                      : AppTheme.textPrimary,
            ),
          ),
        ],
      ),
    );
  }
}
