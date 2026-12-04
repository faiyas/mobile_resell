import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../config/theme.dart';
import '../../models/models.dart';
import '../../services/api_service.dart';
import '../../widgets/glass_container.dart';

class ProfileOnboardingScreen extends StatefulWidget {
  final VoidCallback? onCompleted;

  const ProfileOnboardingScreen({super.key, this.onCompleted});

  static bool isProfileIncomplete(UserModel? user) {
    if (user == null) return false;
    final role = user.role.toUpperCase();
    if (role == 'ADMIN' || role == 'SUPER_ADMIN' || role == 'COLLECTION_AGENT' || role == 'AGENT') {
      return false;
    }
    final phoneDigits = user.phone.replaceAll(RegExp(r'\D'), '');
    final pinDigits = user.pincode.replaceAll(RegExp(r'\D'), '');
    final lowerEmail = user.email.trim().toLowerCase();
    final hasRealEmail = lowerEmail.contains('@') &&
        lowerEmail.contains('.') &&
        !lowerEmail.endsWith('@zunobuyback.com') &&
        !lowerEmail.endsWith('@dollyresell.com');

    return user.fullName.trim().isEmpty ||
        phoneDigits.length != 10 ||
        !hasRealEmail ||
        pinDigits.length != 6 ||
        user.defaultAddress.trim().isEmpty ||
        user.city.trim().isEmpty;
  }

  @override
  State<ProfileOnboardingScreen> createState() => _ProfileOnboardingScreenState();
}

class _ProfileOnboardingScreenState extends State<ProfileOnboardingScreen> {
  final ApiService _api = ApiService();

  late final TextEditingController _nameCtrl;
  late final TextEditingController _phoneCtrl;
  late final TextEditingController _emailCtrl;
  final _passwordCtrl = TextEditingController();
  final _confirmPasswordCtrl = TextEditingController();
  late final TextEditingController _addressCtrl;
  late final TextEditingController _cityCtrl;
  late final TextEditingController _pincodeCtrl;

  bool _loading = false;
  bool _obscurePassword = true;
  bool _pinLoading = false;
  Map<String, dynamic>? _pinInfo;
  String _error = '';

  @override
  void initState() {
    super.initState();
    final u = _api.currentUser;
    final lowerEmail = (u?.email ?? '').trim().toLowerCase();
    final isSynthetic = lowerEmail.endsWith('@zunobuyback.com') || lowerEmail.endsWith('@dollyresell.com');

    _nameCtrl = TextEditingController(text: u?.fullName ?? '');
    _phoneCtrl = TextEditingController(text: u?.phone ?? '');
    _emailCtrl = TextEditingController(text: isSynthetic ? '' : (u?.email ?? ''));
    _addressCtrl = TextEditingController(text: u?.defaultAddress ?? '');
    _cityCtrl = TextEditingController(text: u?.city ?? '');
    _pincodeCtrl = TextEditingController(text: u?.pincode ?? '');

    if (_pincodeCtrl.text.replaceAll(RegExp(r'\D'), '').length == 6) {
      _verifyPincode(_pincodeCtrl.text);
    }
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _phoneCtrl.dispose();
    _emailCtrl.dispose();
    _passwordCtrl.dispose();
    _confirmPasswordCtrl.dispose();
    _addressCtrl.dispose();
    _cityCtrl.dispose();
    _pincodeCtrl.dispose();
    super.dispose();
  }

  Future<void> _verifyPincode(String pin) async {
    final clean = pin.trim().replaceAll(RegExp(r'\D'), '');
    if (clean.length != 6) {
      if (mounted) setState(() => _pinInfo = null);
      return;
    }
    setState(() => _pinLoading = true);
    final res = await _api.lookupPincode(clean);
    if (!mounted) return;
    setState(() {
      _pinLoading = false;
      _pinInfo = res;
      if (res != null && res['valid'] == true && res['city'] != null) {
        _cityCtrl.text = res['city'].toString();
      }
    });
  }

  Future<void> _submit() async {
    final fullName = _nameCtrl.text.trim();
    final phone = _phoneCtrl.text.replaceAll(RegExp(r'\D'), '');
    final email = _emailCtrl.text.trim().toLowerCase();
    final pass = _passwordCtrl.text;
    final confirmPass = _confirmPasswordCtrl.text;
    final address = _addressCtrl.text.trim();
    final city = _cityCtrl.text.trim();
    final pincode = _pincodeCtrl.text.replaceAll(RegExp(r'\D'), '');

    if (fullName.isEmpty) {
      setState(() => _error = 'Please enter your full name.');
      return;
    }
    if (phone.length != 10) {
      setState(() => _error = 'Please enter a valid 10-digit mobile number.');
      return;
    }
    if (!email.contains('@') || !email.contains('.')) {
      setState(() => _error = 'Please enter a valid email address.');
      return;
    }
    if (pass.length < 6) {
      setState(() => _error = 'Password must be at least 6 characters.');
      return;
    }
    if (pass != confirmPass) {
      setState(() => _error = 'Passwords do not match.');
      return;
    }
    if (address.isEmpty) {
      setState(() => _error = 'Please enter your doorstep address.');
      return;
    }
    if (city.isEmpty || !RegExp(r'^[A-Za-z\s.\-]+$').hasMatch(city)) {
      setState(() => _error = 'City must contain only letters and spaces.');
      return;
    }
    if (pincode.length != 6) {
      setState(() => _error = 'Please enter a valid 6-digit PIN code.');
      return;
    }

    if (_pinInfo == null || _pinInfo!['pincode'] != pincode) {
      setState(() => _pinLoading = true);
      final res = await _api.lookupPincode(pincode);
      if (!mounted) return;
      setState(() {
        _pinLoading = false;
        _pinInfo = res;
        if (res != null && res['valid'] == true && res['city'] != null && _cityCtrl.text.trim().isEmpty) {
          _cityCtrl.text = res['city'].toString();
        }
      });
    }

    if (_pinInfo != null && (_pinInfo!['valid'] == false || _pinInfo!['serviceable'] == false)) {
      setState(() => _error = _pinInfo!['message']?.toString() ?? 'Doorstep pickup is not available for PIN $pincode.');
      return;
    }

    setState(() {
      _loading = true;
      _error = '';
    });

    try {
      await _api.updateProfile({
        'full_name': fullName,
        'phone': phone,
        'email': email,
        'password': pass,
        'default_address': address,
        'city': _cityCtrl.text.trim(),
        'pincode': pincode,
      });
      if (!mounted) return;
      widget.onCompleted?.call();
      Navigator.of(context).pop(true);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = e.toString().replaceFirst('Exception: ', '');
      });
    }
  }

  Future<void> _signOut() async {
    await _api.logout();
    if (!mounted) return;
    widget.onCompleted?.call();
    Navigator.of(context).pop(false);
  }

  @override
  Widget build(BuildContext context) {
    final pinValid = _pinInfo != null && _pinInfo!['valid'] == true && _pinInfo!['serviceable'] == true;
    return PopScope(
      canPop: false,
      child: Scaffold(
        backgroundColor: AppTheme.canvasBg,
        appBar: AppBar(
          automaticallyImplyLeading: false,
          backgroundColor: AppTheme.textPrimary,
          foregroundColor: Colors.white,
          title: const Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Complete Your Profile', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w900)),
              Text('Required once before continuing', style: TextStyle(fontSize: 11, color: Colors.white70)),
            ],
          ),
          actions: [
            TextButton.icon(
              onPressed: _loading ? null : _signOut,
              icon: const Icon(Icons.logout_rounded, size: 16, color: Colors.white70),
              label: const Text('Switch', style: TextStyle(color: Colors.white70, fontSize: 12, fontWeight: FontWeight.w700)),
            ),
          ],
        ),
        body: SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(16),
            child: GlassContainer(
              padding: const EdgeInsets.all(18),
              borderRadius: BorderRadius.circular(22),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: AppTheme.primaryGreen.withOpacity(0.1),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: AppTheme.primaryGreen.withOpacity(0.3)),
                    ),
                    child: const Row(
                      children: [
                        Icon(Icons.verified_user_rounded, color: AppTheme.darkGreen, size: 20),
                        SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            'Please fill your general info & pickup pincode once to unlock all ZUNO features.',
                            style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: AppTheme.textPrimary),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 16),
                  TextField(
                    controller: _nameCtrl,
                    textCapitalization: TextCapitalization.words,
                    decoration: const InputDecoration(
                      labelText: 'Full Name *',
                      prefixIcon: Icon(Icons.person_outline_rounded, color: AppTheme.primaryGreen),
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: _phoneCtrl,
                    keyboardType: TextInputType.phone,
                    maxLength: 10,
                    inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                    decoration: const InputDecoration(
                      labelText: 'Mobile Number *',
                      counterText: '',
                      prefixIcon: Icon(Icons.phone_android_rounded, color: AppTheme.primaryGreen),
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: _emailCtrl,
                    keyboardType: TextInputType.emailAddress,
                    decoration: const InputDecoration(
                      labelText: 'Email Address *',
                      prefixIcon: Icon(Icons.email_outlined, color: AppTheme.primaryGreen),
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: _passwordCtrl,
                    obscureText: _obscurePassword,
                    decoration: InputDecoration(
                      labelText: 'Set Password *',
                      prefixIcon: const Icon(Icons.lock_outline_rounded, color: AppTheme.primaryGreen),
                      suffixIcon: IconButton(
                        icon: Icon(_obscurePassword ? Icons.visibility_off : Icons.visibility, size: 18),
                        onPressed: () => setState(() => _obscurePassword = !_obscurePassword),
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: _confirmPasswordCtrl,
                    obscureText: _obscurePassword,
                    decoration: const InputDecoration(
                      labelText: 'Confirm Password *',
                      prefixIcon: Icon(Icons.lock_reset_rounded, color: AppTheme.primaryGreen),
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: _addressCtrl,
                    maxLines: 2,
                    decoration: const InputDecoration(
                      labelText: 'Doorstep Pickup Address *',
                      prefixIcon: Icon(Icons.home_work_outlined, color: AppTheme.primaryGreen),
                    ),
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        flex: 3,
                        child: TextField(
                          controller: _cityCtrl,
                          decoration: const InputDecoration(
                            labelText: 'City *',
                            prefixIcon: Icon(Icons.location_city_rounded, color: AppTheme.primaryGreen),
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        flex: 2,
                        child: TextField(
                          controller: _pincodeCtrl,
                          keyboardType: TextInputType.number,
                          maxLength: 6,
                          inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                          onChanged: _verifyPincode,
                          decoration: const InputDecoration(
                            labelText: 'Pincode *',
                            counterText: '',
                            prefixIcon: Icon(Icons.pin_drop_outlined, color: AppTheme.primaryGreen),
                          ),
                        ),
                      ),
                    ],
                  ),
                  if (_pinLoading) ...[
                    const SizedBox(height: 8),
                    const Row(
                      children: [
                        SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2)),
                        SizedBox(width: 8),
                        Text('Verifying pincode serviceability...', style: TextStyle(fontSize: 11, color: AppTheme.textSecondary)),
                      ],
                    ),
                  ] else if (_pinInfo != null) ...[
                    const SizedBox(height: 8),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                      decoration: BoxDecoration(
                        color: pinValid ? AppTheme.primaryGreen.withOpacity(0.1) : Colors.red.shade50,
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: pinValid ? AppTheme.primaryGreen : Colors.red.shade300),
                      ),
                      child: Row(
                        children: [
                          Icon(
                            pinValid ? Icons.check_circle_rounded : Icons.error_outline_rounded,
                            size: 16,
                            color: pinValid ? AppTheme.darkGreen : Colors.red.shade700,
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              _pinInfo!['message']?.toString() ??
                                  (pinValid ? 'Serviceable: ${_pinInfo!['city']}, ${_pinInfo!['state']}' : 'Not serviceable'),
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w700,
                                color: pinValid ? AppTheme.darkGreen : Colors.red.shade700,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                  if (_error.isNotEmpty) ...[
                    const SizedBox(height: 12),
                    Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: Colors.red.shade50,
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: Colors.red.shade200),
                      ),
                      child: Row(
                        children: [
                          Icon(Icons.error_outline_rounded, color: Colors.red.shade700, size: 16),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(_error, style: TextStyle(fontSize: 12, color: Colors.red.shade800, fontWeight: FontWeight.w600)),
                          ),
                        ],
                      ),
                    ),
                  ],
                  const SizedBox(height: 18),
                  SizedBox(
                    width: double.infinity,
                    child: ElevatedButton(
                      onPressed: _loading ? null : _submit,
                      style: ElevatedButton.styleFrom(
                        minimumSize: const Size.fromHeight(50),
                        backgroundColor: AppTheme.textPrimary,
                        foregroundColor: Colors.white,
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                      ),
                      child: _loading
                          ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2))
                          : const Text('Save & Continue', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800)),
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
}
