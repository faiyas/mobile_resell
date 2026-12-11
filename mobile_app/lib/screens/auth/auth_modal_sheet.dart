import 'dart:async';
import 'dart:ui';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../config/theme.dart';
import '../../config/typography.dart';
import '../../services/api_service.dart';
import '../../widgets/glass_container.dart';
import 'profile_onboarding_screen.dart';

class AuthModalSheet extends StatefulWidget {
  final VoidCallback onSuccess;

  const AuthModalSheet({super.key, required this.onSuccess});

  @override
  State<AuthModalSheet> createState() => _AuthModalSheetState();
}

class _AuthModalSheetState extends State<AuthModalSheet> {
  final ApiService _api = ApiService();

  // Mode: 'otp' | 'password' | 'onboarding'
  String _authMode = 'otp';
  bool _isRegister = false;
  bool _loading = false;
  bool _obscurePassword = true;
  bool _signedUpWithEmail = false;
  bool _onboardPinLoading = false;
  Map<String, dynamic>? _onboardPinInfo;
  String _error = '';
  String _infoMsg = '';

  // Controllers
  final _identifierCtrl = TextEditingController();
  final _fullNameCtrl = TextEditingController();
  final _passwordCtrl = TextEditingController();
  final _confirmPasswordCtrl = TextEditingController();
  final _onboardPhoneCtrl = TextEditingController();
  final _onboardEmailCtrl = TextEditingController();
  final _onboardAddressCtrl = TextEditingController();
  final _onboardCityCtrl = TextEditingController();
  final _onboardPincodeCtrl = TextEditingController();
  final _otpCtrl = TextEditingController();
  final List<TextEditingController> _otpBoxCtrls = List.generate(6, (_) => TextEditingController());
  final List<FocusNode> _otpFocusNodes = List.generate(6, (_) => FocusNode());

  // OTP Step State
  bool _otpSent = false;
  String _otpChannel = 'SMS';
  String _maskedTarget = '';
  int _countdown = 0;
  Timer? _timer;

  @override
  void dispose() {
    _timer?.cancel();
    _identifierCtrl.dispose();
    _fullNameCtrl.dispose();
    _passwordCtrl.dispose();
    _confirmPasswordCtrl.dispose();
    _onboardPhoneCtrl.dispose();
    _onboardEmailCtrl.dispose();
    _onboardAddressCtrl.dispose();
    _onboardCityCtrl.dispose();
    _onboardPincodeCtrl.dispose();
    _otpCtrl.dispose();
    for (final c in _otpBoxCtrls) {
      c.dispose();
    }
    for (final f in _otpFocusNodes) {
      f.dispose();
    }
    super.dispose();
  }

  void _clearOtpBoxes() {
    _otpCtrl.clear();
    for (final c in _otpBoxCtrls) {
      c.clear();
    }
  }

  Widget _buildSegmentedOtpBoxes() {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: List.generate(6, (idx) {
        final hasVal = _otpBoxCtrls[idx].text.isNotEmpty;
        final isFocused = _otpFocusNodes[idx].hasFocus;
        return Expanded(
          child: Container(
            height: 52,
            margin: EdgeInsets.only(right: idx < 5 ? 8 : 0),
            decoration: BoxDecoration(
              color: hasVal ? AppTheme.lightGreen.withValues(alpha: 0.75) : Colors.white.withValues(alpha: 0.92),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(
                color: _error.isNotEmpty
                    ? Colors.red.shade400
                    : isFocused
                        ? AppTheme.primaryGreen
                        : hasVal
                            ? AppTheme.primaryGreen.withValues(alpha: 0.55)
                            : AppTheme.border,
                width: isFocused ? 2 : 1.4,
              ),
              boxShadow: isFocused
                  ? [
                      BoxShadow(
                        color: AppTheme.primaryGreen.withValues(alpha: 0.16),
                        blurRadius: 10,
                        offset: const Offset(0, 3),
                      ),
                    ]
                  : null,
            ),
            child: Center(
              child: TextField(
                controller: _otpBoxCtrls[idx],
                focusNode: _otpFocusNodes[idx],
                keyboardType: TextInputType.number,
                textAlign: TextAlign.center,
                autofillHints: idx == 0 ? const [AutofillHints.oneTimeCode] : null,
                inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                style: TextStyle(
                  fontSize: 20,
                  fontWeight: FontWeight.w900,
                  color: AppTheme.carbonDark,
                ),
                decoration: const InputDecoration(
                  border: InputBorder.none,
                  counterText: '',
                  contentPadding: EdgeInsets.zero,
                ),
                onChanged: (val) {
                  final digits = val.replaceAll(RegExp(r'\D'), '');
                  if (digits.length > 1) {
                    // Handle paste or OS autofill across all 6 boxes
                    for (int i = 0; i < 6; i++) {
                      _otpBoxCtrls[i].text = i < digits.length ? digits[i] : '';
                    }
                    _otpCtrl.text = _otpBoxCtrls.map((c) => c.text).join();
                    final nextFocus = digits.length >= 6 ? 5 : digits.length;
                    _otpFocusNodes[nextFocus].requestFocus();
                    setState(() => _error = '');
                    if (_otpCtrl.text.length == 6) {
                      _verifyOtp();
                    }
                    return;
                  }
                  if (digits.isNotEmpty) {
                    _otpBoxCtrls[idx].text = digits;
                    _otpBoxCtrls[idx].selection = const TextSelection.collapsed(offset: 1);
                    if (idx < 5) {
                      _otpFocusNodes[idx + 1].requestFocus();
                    } else {
                      _otpFocusNodes[idx].unfocus();
                    }
                  } else if (idx > 0) {
                    _otpFocusNodes[idx - 1].requestFocus();
                  }
                  _otpCtrl.text = _otpBoxCtrls.map((c) => c.text).join();
                  setState(() => _error = '');
                  if (_otpCtrl.text.length == 6) {
                    _verifyOtp();
                  }
                },
              ),
            ),
          ),
        );
      }),
    );
  }

  void _startTimer(int seconds) {
    _timer?.cancel();
    setState(() => _countdown = seconds);
    _timer = Timer.periodic(const Duration(seconds: 1), (t) {
      if (!mounted) return;
      if (_countdown > 1) {
        setState(() => _countdown--);
      } else {
        setState(() => _countdown = 0);
        t.cancel();
      }
    });
  }

  Future<void> _sendOtp({String? forceChannel}) async {
    final input = _identifierCtrl.text.trim();
    if (input.isEmpty) {
      setState(() => _error = 'Please enter your mobile number or email.');
      return;
    }

    final cleanDigits = input.replaceAll(RegExp(r'\D'), '');
    final isPhone = cleanDigits.length >= 10 && !input.contains('@');
    final isEmail = input.contains('@') && input.contains('.');

    if (!isPhone && !isEmail) {
      setState(() => _error = 'Please enter a valid 10-digit mobile number or email address.');
      return;
    }

    setState(() {
      _loading = true;
      _error = '';
      _infoMsg = '';
    });

    try {
      final res = await _api.sendAuthOtp(
        identifier: input,
        forceChannel: forceChannel ?? (isEmail ? 'EMAIL' : 'SMS'),
      );

      if (!mounted) return;
      setState(() {
        _loading = false;
        _otpSent = true;
        _otpChannel = res['channel']?.toString() ?? 'SMS';
        _maskedTarget = res['masked_target']?.toString() ?? input;
        _infoMsg = forceChannel != null ? 'A fresh 6-digit code has been sent.' : '';
      });
      _startTimer(res['cooldown_seconds'] is int ? res['cooldown_seconds'] : 45);
      Future.delayed(const Duration(milliseconds: 120), () {
        if (mounted) _otpFocusNodes[0].requestFocus();
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = e.toString().replaceFirst('Exception: ', '');
      });
    }
  }

  Future<void> _verifyOtp() async {
    final code = _otpCtrl.text.trim();
    if (code.length != 6 || !RegExp(r'^\d{6}$').hasMatch(code)) {
      setState(() => _error = 'OTP is not valid. Please enter a 6-digit numeric code.');
      return;
    }

    setState(() {
      _loading = true;
      _error = '';
    });

    try {
      final res = await _api.verifyAuthOtp(
        identifier: _identifierCtrl.text.trim(),
        otp: code,
        fullName: _fullNameCtrl.text.trim(),
      );

      if (!mounted) return;
      if (res['success'] == true) {
        if (res['is_new_user'] == true || ProfileOnboardingScreen.isProfileIncomplete(_api.currentUser)) {
          final nav = Navigator.of(context);
          nav.pop();
          await nav.push(
            MaterialPageRoute(
              builder: (_) => ProfileOnboardingScreen(onCompleted: widget.onSuccess),
            ),
          );
          return;
        }
        widget.onSuccess();
        Navigator.pop(context);
      } else {
        setState(() {
          _loading = false;
          _error = res['detail']?.toString() ?? 'Verification failed';
        });
      }
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = e.toString().replaceFirst('Exception: ', '');
      });
    }
  }

  Future<void> _verifyOnboardingPincode(String pin) async {
    final clean = pin.trim().replaceAll(RegExp(r'\D'), '');
    if (clean.length != 6) {
      if (mounted) setState(() => _onboardPinInfo = null);
      return;
    }
    setState(() => _onboardPinLoading = true);
    final res = await _api.lookupPincode(clean);
    if (!mounted) return;
    setState(() {
      _onboardPinLoading = false;
      _onboardPinInfo = res;
      if (res != null && res['valid'] == true && res['city'] != null) {
        _onboardCityCtrl.text = res['city'].toString();
      }
    });
  }

  Future<void> _submitOnboarding() async {
    final fullName = _fullNameCtrl.text.trim();
    final pass = _passwordCtrl.text;
    final confirmPass = _confirmPasswordCtrl.text;
    final address = _onboardAddressCtrl.text.trim();
    final city = _onboardCityCtrl.text.trim();
    final pincode = _onboardPincodeCtrl.text.replaceAll(RegExp(r'\D'), '');

    if (fullName.isEmpty) {
      setState(() => _error = 'Please enter your full name.');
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
    if (_signedUpWithEmail) {
      final ph = _onboardPhoneCtrl.text.replaceAll(RegExp(r'\D'), '');
      if (ph.length != 10) {
        setState(() => _error = 'Please enter a valid 10-digit mobile number.');
        return;
      }
    } else {
      final em = _onboardEmailCtrl.text.trim();
      if (!em.contains('@') || !em.contains('.')) {
        setState(() => _error = 'Please enter a valid email address.');
        return;
      }
    }
    if (address.isEmpty) {
      setState(() => _error = 'Please enter your doorstep address.');
      return;
    }
    if (city.isEmpty || !RegExp(r'^[A-Za-z\s.\-]+$').hasMatch(city)) {
      setState(() => _error = 'City must contain only letters and spaces (no numbers).');
      return;
    }
    if (pincode.length != 6) {
      setState(() => _error = 'Please enter a valid 6-digit PIN code.');
      return;
    }
    if (_onboardPinInfo == null || _onboardPinInfo!['pincode'] != pincode) {
      final res = await _api.lookupPincode(pincode);
      if (!mounted) return;
      setState(() {
        _onboardPinInfo = res;
        if (res != null && res['valid'] == true && res['city'] != null && _onboardCityCtrl.text.trim().isEmpty) {
          _onboardCityCtrl.text = res['city'].toString();
        }
      });
    }
    if (_onboardPinInfo != null && (_onboardPinInfo!['valid'] == false || _onboardPinInfo!['serviceable'] == false)) {
      setState(() => _error = _onboardPinInfo!['message']?.toString() ?? 'Not a valid Indian PIN code.');
      return;
    }

    setState(() {
      _loading = true;
      _error = '';
    });

    try {
      final payload = <String, dynamic>{
        'full_name': fullName,
        'password': pass,
        'default_address': address,
        'city': city,
        'pincode': pincode,
      };
      if (_signedUpWithEmail) {
        payload['phone'] = _onboardPhoneCtrl.text.replaceAll(RegExp(r'\D'), '');
      } else {
        payload['email'] = _onboardEmailCtrl.text.trim().toLowerCase();
      }
      await _api.updateProfile(payload);
      if (!mounted) return;
      widget.onSuccess();
      Navigator.pop(context);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = e.toString().replaceFirst('Exception: ', '');
      });
    }
  }

  Future<void> _submitPassword() async {
    final identifier = _identifierCtrl.text.trim();
    final pass = _passwordCtrl.text;
    if (identifier.isEmpty || pass.isEmpty) {
      setState(() => _error = 'Please fill all required fields');
      return;
    }

    setState(() {
      _loading = true;
      _error = '';
    });

    try {
      if (_isRegister) {
        final cleanDigits = identifier.replaceAll(RegExp(r'\D'), '');
        await _api.register({
          'email': identifier,
          'password': pass,
          'full_name': _fullNameCtrl.text.trim(),
          'phone': cleanDigits,
          'role': 'CUSTOMER',
        });
      } else {
        final res = await _api.login(identifier, pass);
        if (res['success'] != true) {
          throw Exception(res['message'] ?? 'Login failed');
        }
      }

      if (!mounted) return;
      widget.onSuccess();
      Navigator.pop(context);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = e.toString().replaceFirst('Exception: ', '');
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: const BorderRadius.vertical(top: Radius.circular(32)),
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 20, sigmaY: 20),
        child: Container(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              colors: [
                Colors.white.withOpacity(0.97),
                const Color(0xFFF0FDF4).withOpacity(0.94),
              ],
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
            ),
            borderRadius: const BorderRadius.vertical(top: Radius.circular(32)),
            border: Border.all(color: AppTheme.glassBorder, width: 1.5),
            boxShadow: [
              BoxShadow(
                color: AppTheme.primaryGreen.withOpacity(0.12),
                blurRadius: 30,
                offset: const Offset(0, -10),
              ),
            ],
          ),
          padding: EdgeInsets.only(
            left: 20,
            right: 20,
            top: 14,
            bottom: MediaQuery.of(context).viewInsets.bottom + 24,
          ),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Center(
                  child: Container(
                    width: 44,
                    height: 5,
                    decoration: BoxDecoration(
                      color: AppTheme.border,
                      borderRadius: BorderRadius.circular(10),
                    ),
                  ),
                ),
                const SizedBox(height: 16),

                // Header
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            _authMode == 'onboarding'
                                ? 'Complete Your Profile'
                                : _otpSent
                                    ? 'Enter Verification Code'
                                    : _authMode == 'otp'
                                        ? 'Welcome to ZUNO'
                                        : _isRegister
                                            ? 'Create Account'
                                            : 'Sign In',
                            style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w900, color: AppTheme.textPrimary, letterSpacing: -0.3),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            _authMode == 'onboarding'
                                ? 'Set your password, contact & pickup address'
                                : _otpSent
                                    ? 'Enter the 6-digit verification code'
                                    : _authMode == 'otp'
                                    ? 'Enter your mobile number or email to continue'
                                    : _isRegister
                                        ? 'Fill in your details to get started'
                                        : 'Sign in using your registered credentials',
                            style: const TextStyle(fontSize: 12, color: AppTheme.textSecondary, height: 1.3),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 10),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                      decoration: BoxDecoration(
                        color: AppTheme.primaryGreen.withOpacity(0.10),
                        borderRadius: BorderRadius.circular(20),
                        border: Border.all(color: AppTheme.primaryGreen.withOpacity(0.28)),
                      ),
                      child: const Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(Icons.verified_user_outlined, size: 11, color: AppTheme.darkGreen),
                          SizedBox(width: 4),
                          Text(
                            'ZUNO SECURE',
                            style: TextStyle(fontSize: 9, fontWeight: FontWeight.w900, color: AppTheme.darkGreen, letterSpacing: 0.6),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),

                const SizedBox(height: 18),

                if (_error.isNotEmpty)
                  GlassContainer(
                    padding: const EdgeInsets.all(10),
                    margin: const EdgeInsets.only(bottom: 12),
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: Colors.red.withOpacity(0.4)),
                    child: Row(
                      children: [
                        const Icon(Icons.error_outline_rounded, size: 16, color: Colors.red),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(_error, style: TextStyle(color: Colors.red.shade900, fontSize: 11, fontWeight: FontWeight.bold)),
                        ),
                      ],
                    ),
                  ),

                if (_infoMsg.isNotEmpty)
                  Container(
                    padding: const EdgeInsets.all(10),
                    margin: const EdgeInsets.only(bottom: 12),
                    decoration: BoxDecoration(
                      color: const Color(0xFFF2FCE2),
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: AppTheme.primaryGreen.withOpacity(0.3)),
                    ),
                    child: Row(
                      children: [
                        const Icon(Icons.check_circle_rounded, size: 16, color: AppTheme.darkGreen),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(_infoMsg, style: const TextStyle(color: AppTheme.darkGreen, fontSize: 11, fontWeight: FontWeight.bold)),
                        ),
                      ],
                    ),
                  ),

                // MODE A: OTP FLOW
                if (_authMode == 'otp') ...[
                  if (!_otpSent) ...[
                    // Step 1: Identifier Input
                    TextField(
                      controller: _identifierCtrl,
                      keyboardType: TextInputType.emailAddress,
                      style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: AppTheme.textPrimary),
                      decoration: InputDecoration(
                        labelText: 'Mobile Number or Email',
                        hintText: 'e.g. 9876543210 or name@example.com',
                        prefixIcon: const Icon(Icons.alternate_email_rounded, size: 19, color: AppTheme.primaryGreen),
                        filled: true,
                        fillColor: Colors.white,
                        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 15),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(14),
                          borderSide: BorderSide(color: Colors.grey.shade300),
                        ),
                        enabledBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(14),
                          borderSide: BorderSide(color: Colors.grey.shade300),
                        ),
                        focusedBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(14),
                          borderSide: const BorderSide(color: AppTheme.primaryGreen, width: 1.6),
                        ),
                      ),
                    ),
                    const SizedBox(height: 18),

                    SizedBox(
                      width: double.infinity,
                      child: ElevatedButton(
                        onPressed: _loading ? null : () => _sendOtp(),
                        style: ElevatedButton.styleFrom(
                          minimumSize: const Size.fromHeight(52),
                          backgroundColor: AppTheme.textPrimary,
                          elevation: 0,
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                        ),
                        child: _loading
                            ? const SizedBox(height: 20, width: 20, child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2.5))
                            : const Text('Continue with OTP', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 15, color: Colors.white, letterSpacing: 0.2)),
                      ),
                    ),
                  ] else ...[
                    // Step 2: OTP Entry
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                      decoration: BoxDecoration(
                        color: Colors.grey.shade100,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: AppTheme.border),
                      ),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Expanded(
                            child: Text(
                              'Sent to $_maskedTarget',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: AppTheme.textPrimary),
                            ),
                          ),
                          const SizedBox(width: 8),
                          InkWell(
                            onTap: () => setState(() {
                              _otpSent = false;
                              _clearOtpBoxes();
                              _error = '';
                              _infoMsg = '';
                            }),
                            child: const Text('Change', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: AppTheme.primaryGreen)),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 16),

                    _buildSegmentedOtpBoxes(),
                    const SizedBox(height: 16),

                    SizedBox(
                      width: double.infinity,
                      child: ElevatedButton(
                        onPressed: _loading ? null : _verifyOtp,
                        style: ElevatedButton.styleFrom(
                          minimumSize: const Size.fromHeight(50),
                          backgroundColor: AppTheme.textPrimary,
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                        ),
                        child: _loading
                            ? const SizedBox(height: 20, width: 20, child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2.5))
                            : const Text('Verify & Continue', style: TextStyle(fontWeight: FontWeight.w900, fontSize: 15, color: Colors.white)),
                      ),
                    ),
                    const SizedBox(height: 10),

                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        const Text("Didn't receive code?", style: TextStyle(fontSize: 11, color: AppTheme.textSecondary)),
                        _countdown > 0
                            ? Text('Resend in ${_countdown}s', style: const TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: AppTheme.textSecondary))
                            : TextButton(
                                onPressed: _loading ? null : () => _sendOtp(forceChannel: _otpChannel),
                                child: const Text('Resend OTP', style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: AppTheme.primaryGreen)),
                              ),
                      ],
                    ),
                  ],
                ] else if (_authMode == 'onboarding') ...[
                  TextField(
                    controller: _fullNameCtrl,
                    textCapitalization: TextCapitalization.words,
                    decoration: InputDecoration(
                      labelText: 'Full Name *',
                      prefixIcon: const Icon(Icons.person_outline_rounded, color: AppTheme.primaryGreen),
                      filled: true,
                      fillColor: Colors.white.withOpacity(0.9),
                    ),
                  ),
                  const SizedBox(height: 10),
                  if (_signedUpWithEmail)
                    TextField(
                      controller: _onboardPhoneCtrl,
                      keyboardType: TextInputType.phone,
                      maxLength: 10,
                      inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                      decoration: InputDecoration(
                        labelText: 'Mobile Number *',
                        hintText: '10-digit mobile number',
                        counterText: '',
                        prefixIcon: const Icon(Icons.dialpad_rounded, color: AppTheme.primaryGreen),
                        filled: true,
                        fillColor: Colors.white.withOpacity(0.9),
                      ),
                    )
                  else
                    TextField(
                      controller: _onboardEmailCtrl,
                      keyboardType: TextInputType.emailAddress,
                      decoration: InputDecoration(
                        labelText: 'Email Address *',
                        hintText: 'name@example.com',
                        prefixIcon: const Icon(Icons.mail_outline_rounded, color: AppTheme.primaryGreen),
                        filled: true,
                        fillColor: Colors.white.withOpacity(0.9),
                      ),
                    ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: _passwordCtrl,
                    obscureText: _obscurePassword,
                    decoration: InputDecoration(
                      labelText: 'Create Password *',
                      prefixIcon: const Icon(Icons.lock_outline_rounded, color: AppTheme.primaryGreen),
                      suffixIcon: IconButton(
                        icon: Icon(
                          _obscurePassword ? Icons.visibility_off_outlined : Icons.visibility_outlined,
                          color: AppTheme.textSecondary,
                        ),
                        onPressed: () => setState(() => _obscurePassword = !_obscurePassword),
                      ),
                      filled: true,
                      fillColor: Colors.white.withOpacity(0.9),
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: _confirmPasswordCtrl,
                    obscureText: _obscurePassword,
                    decoration: InputDecoration(
                      labelText: 'Retype Password *',
                      prefixIcon: const Icon(Icons.lock_outline_rounded, color: AppTheme.primaryGreen),
                      filled: true,
                      fillColor: Colors.white.withOpacity(0.9),
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: _onboardAddressCtrl,
                    maxLines: 2,
                    decoration: InputDecoration(
                      labelText: 'Doorstep Address *',
                      prefixIcon: const Icon(Icons.location_on_outlined, color: AppTheme.primaryGreen),
                      filled: true,
                      fillColor: Colors.white.withOpacity(0.9),
                    ),
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: _onboardCityCtrl,
                          inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[a-zA-Z\s.\-]'))],
                          decoration: InputDecoration(
                            labelText: 'City *',
                            hintText: 'Letters only',
                            filled: true,
                            fillColor: Colors.white.withOpacity(0.9),
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: TextField(
                          controller: _onboardPincodeCtrl,
                          keyboardType: TextInputType.number,
                          maxLength: 6,
                          inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                          onChanged: _verifyOnboardingPincode,
                          decoration: InputDecoration(
                            labelText: 'Pincode *',
                            counterText: '',
                            filled: true,
                            fillColor: Colors.white.withOpacity(0.9),
                          ),
                        ),
                      ),
                    ],
                  ),
                  if (_onboardPinLoading) ...[
                    const SizedBox(height: 6),
                    const Row(
                      children: [
                        SizedBox(width: 12, height: 12, child: CircularProgressIndicator(strokeWidth: 2, color: AppTheme.primaryGreen)),
                        SizedBox(width: 8),
                        Text('Checking pincode...', style: TextStyle(fontSize: 11, color: AppTheme.textSecondary)),
                      ],
                    ),
                  ] else if (_onboardPinInfo != null) ...[
                    const SizedBox(height: 6),
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                      decoration: BoxDecoration(
                        color: (_onboardPinInfo!['valid'] == true && _onboardPinInfo!['serviceable'] == true)
                            ? Colors.green.shade50
                            : Colors.red.shade50,
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(
                          color: (_onboardPinInfo!['valid'] == true && _onboardPinInfo!['serviceable'] == true)
                              ? Colors.green.shade300
                              : Colors.red.shade300,
                        ),
                      ),
                      child: Text(
                        _onboardPinInfo!['message']?.toString() ?? '',
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                          color: (_onboardPinInfo!['valid'] == true && _onboardPinInfo!['serviceable'] == true)
                              ? Colors.green.shade900
                              : Colors.red.shade900,
                        ),
                      ),
                    ),
                  ],
                  const SizedBox(height: 16),
                  SizedBox(
                    width: double.infinity,
                    child: ElevatedButton(
                      onPressed: _loading ? null : _submitOnboarding,
                      style: ElevatedButton.styleFrom(
                        minimumSize: const Size.fromHeight(50),
                        backgroundColor: AppTheme.textPrimary,
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                      ),
                      child: _loading
                          ? const SizedBox(height: 20, width: 20, child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2.5))
                          : const Text('Save & Continue', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 15, color: Colors.white)),
                    ),
                  ),
                ] else ...[
                  // MODE B: PASSWORD FLOW
                  if (_isRegister) ...[
                    TextField(
                      controller: _fullNameCtrl,
                      decoration: InputDecoration(
                        labelText: 'Full Name *',
                        prefixIcon: const Icon(Icons.person_outline_rounded, color: AppTheme.primaryGreen),
                        filled: true,
                        fillColor: Colors.white.withOpacity(0.85),
                      ),
                    ),
                    const SizedBox(height: 10),
                  ],

                  TextField(
                    controller: _identifierCtrl,
                    decoration: InputDecoration(
                      labelText: 'Mobile Number or Email *',
                      prefixIcon: const Icon(Icons.account_circle_outlined, color: AppTheme.primaryGreen),
                      filled: true,
                      fillColor: Colors.white.withOpacity(0.85),
                    ),
                  ),
                  const SizedBox(height: 10),

                  TextField(
                    controller: _passwordCtrl,
                    obscureText: _obscurePassword,
                    decoration: InputDecoration(
                      labelText: 'Password *',
                      prefixIcon: const Icon(Icons.lock_outline_rounded, color: AppTheme.primaryGreen),
                      suffixIcon: IconButton(
                        icon: Icon(
                          _obscurePassword ? Icons.visibility_off_outlined : Icons.visibility_outlined,
                          color: AppTheme.textSecondary,
                        ),
                        onPressed: () => setState(() => _obscurePassword = !_obscurePassword),
                      ),
                      filled: true,
                      fillColor: Colors.white.withOpacity(0.85),
                    ),
                  ),
                  const SizedBox(height: 16),

                  SizedBox(
                    width: double.infinity,
                    child: ElevatedButton(
                      onPressed: _loading ? null : _submitPassword,
                      style: ElevatedButton.styleFrom(
                        minimumSize: const Size.fromHeight(50),
                        backgroundColor: AppTheme.primaryGreen,
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                      ),
                      child: _loading
                          ? const SizedBox(height: 20, width: 20, child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2.5))
                          : Text(_isRegister ? 'Create Account' : 'Sign In', style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 15, color: Colors.white)),
                    ),
                  ),
                ],

                if (_authMode != 'onboarding') ...[
                  const SizedBox(height: 14),
                  Center(
                    child: TextButton(
                      onPressed: () => setState(() {
                        _authMode = _authMode == 'otp' ? 'password' : 'otp';
                        _otpSent = false;
                        _error = '';
                        _infoMsg = '';
                      }),
                      style: TextButton.styleFrom(
                        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                      ),
                      child: Text(
                        _authMode == 'otp'
                            ? 'Sign in with Password instead'
                            : 'Sign in with OTP instead',
                        style: const TextStyle(color: AppTheme.darkGreen, fontWeight: FontWeight.w700, fontSize: 12.5),
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}
