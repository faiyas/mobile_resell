import 'dart:async';
import 'dart:ui';
import 'package:flutter/material.dart';
import '../../config/theme.dart';
import '../../services/api_service.dart';
import '../../widgets/glass_container.dart';

class AuthModalSheet extends StatefulWidget {
  final VoidCallback onSuccess;

  const AuthModalSheet({super.key, required this.onSuccess});

  @override
  State<AuthModalSheet> createState() => _AuthModalSheetState();
}

class _AuthModalSheetState extends State<AuthModalSheet> {
  final ApiService _api = ApiService();

  // Mode: 'otp' | 'password'
  String _authMode = 'otp';
  bool _isRegister = false;
  bool _loading = false;
  bool _obscurePassword = true;
  String _error = '';
  String _infoMsg = '';

  // Controllers
  final _identifierCtrl = TextEditingController();
  final _fullNameCtrl = TextEditingController();
  final _passwordCtrl = TextEditingController();
  final _otpCtrl = TextEditingController();

  // OTP Step State
  bool _otpSent = false;
  String _otpChannel = 'SMS';
  String _maskedTarget = '';
  String _fallbackEmail = '';
  String _fallbackPhone = '';
  int _countdown = 0;
  Timer? _timer;

  @override
  void dispose() {
    _timer?.cancel();
    _identifierCtrl.dispose();
    _fullNameCtrl.dispose();
    _passwordCtrl.dispose();
    _otpCtrl.dispose();
    super.dispose();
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
    final isPhone = cleanDigits.length >= 10;
    final isEmail = input.contains('@');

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
        forceChannel: forceChannel,
      );

      if (!mounted) return;
      setState(() {
        _loading = false;
        _otpSent = true;
        _otpChannel = res['channel']?.toString() ?? 'SMS';
        _maskedTarget = res['masked_target']?.toString() ?? input;
        _fallbackEmail = res['fallback_email_masked']?.toString() ?? '';
        _fallbackPhone = res['fallback_phone_masked']?.toString() ?? '';
        if (res['is_fallback'] == true) {
          _infoMsg = 'SMS delayed. Code sent via Email to $_maskedTarget';
        } else {
          _infoMsg = res['message']?.toString() ?? 'Verification code sent to $_maskedTarget';
        }
      });
      _startTimer(res['cooldown_seconds'] is int ? res['cooldown_seconds'] : 45);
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
    if (code.length != 6) {
      setState(() => _error = 'Please enter the 6-digit verification code.');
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
                  children: [
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          _otpSent
                              ? 'Enter Verification Code'
                              : _authMode == 'otp'
                                  ? 'Fast Sign In with OTP'
                                  : _isRegister
                                      ? 'Create ZUNO Account'
                                      : 'Sign In with Password',
                          style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w900, color: AppTheme.textPrimary),
                        ),
                        const SizedBox(height: 3),
                        Text(
                          _otpSent
                              ? 'Dispatched to $_maskedTarget'
                              : 'Sign in with Mobile Number OR Email',
                          style: const TextStyle(fontSize: 11, color: AppTheme.textSecondary),
                        ),
                      ],
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                      decoration: BoxDecoration(
                        color: AppTheme.primaryGreen.withOpacity(0.12),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: AppTheme.primaryGreen.withOpacity(0.3)),
                      ),
                      child: const Text(
                        'ZUNO SECURE',
                        style: TextStyle(fontSize: 9, fontWeight: FontWeight.w900, color: AppTheme.primaryGreen, letterSpacing: 0.5),
                      ),
                    ),
                  ],
                ),

                const SizedBox(height: 14),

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
                      decoration: InputDecoration(
                        labelText: 'Mobile Number OR Email Address *',
                        hintText: 'e.g. 9025232453 or your@email.com',
                        prefixIcon: const Icon(Icons.account_circle_outlined, color: AppTheme.primaryGreen),
                        filled: true,
                        fillColor: Colors.white.withOpacity(0.85),
                      ),
                    ),
                    const SizedBox(height: 10),
                    TextField(
                      controller: _fullNameCtrl,
                      textCapitalization: TextCapitalization.words,
                      decoration: InputDecoration(
                        labelText: 'Full Name (Optional)',
                        hintText: 'e.g. Ramesh Patel',
                        prefixIcon: const Icon(Icons.person_outline_rounded, color: AppTheme.primaryGreen),
                        filled: true,
                        fillColor: Colors.white.withOpacity(0.85),
                      ),
                    ),
                    const SizedBox(height: 16),

                    SizedBox(
                      width: double.infinity,
                      child: ElevatedButton(
                        onPressed: _loading ? null : () => _sendOtp(),
                        style: ElevatedButton.styleFrom(
                          minimumSize: const Size.fromHeight(50),
                          backgroundColor: AppTheme.primaryGreen,
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                        ),
                        child: _loading
                            ? const SizedBox(height: 20, width: 20, child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2.5))
                            : const Text('Continue with OTP', style: TextStyle(fontWeight: FontWeight.w900, fontSize: 15, color: Colors.white)),
                      ),
                    ),
                  ] else ...[
                    // Step 2: OTP Entry
                    Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: Colors.grey.shade100,
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Row(
                            children: [
                              Icon(_otpChannel == 'EMAIL' ? Icons.mail_outline_rounded : Icons.sms_outlined, size: 16, color: AppTheme.primaryGreen),
                              const SizedBox(width: 6),
                              Text('Sent via $_otpChannel: $_maskedTarget', style: const TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: AppTheme.textPrimary)),
                            ],
                          ),
                          InkWell(
                            onTap: () => setState(() {
                              _otpSent = false;
                              _otpCtrl.clear();
                              _error = '';
                              _infoMsg = '';
                            }),
                            child: const Text('Change', style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: AppTheme.primaryGreen)),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 12),

                    TextField(
                      controller: _otpCtrl,
                      keyboardType: TextInputType.number,
                      maxLength: 6,
                      textAlign: TextAlign.center,
                      style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w900, letterSpacing: 8),
                      decoration: InputDecoration(
                        labelText: 'Enter 6-Digit OTP',
                        counterText: '',
                        filled: true,
                        fillColor: Colors.white.withOpacity(0.9),
                        border: OutlineInputBorder(borderRadius: BorderRadius.circular(16)),
                      ),
                    ),
                    const SizedBox(height: 14),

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

                    if (_otpChannel == 'SMS')
                      SizedBox(
                        width: double.infinity,
                        child: OutlinedButton(
                          onPressed: _loading ? null : () => _sendOtp(forceChannel: 'EMAIL'),
                          style: OutlinedButton.styleFrom(
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                          ),
                          child: Text(
                            _fallbackEmail.isNotEmpty ? '✉️ Send OTP to Email ($_fallbackEmail)' : '✉️ Send OTP to Email instead',
                            style: const TextStyle(fontSize: 11, fontWeight: FontWeight.bold),
                          ),
                        ),
                      ),

                    if (_otpChannel == 'EMAIL')
                      SizedBox(
                        width: double.infinity,
                        child: OutlinedButton(
                          onPressed: _loading ? null : () => _sendOtp(forceChannel: 'SMS'),
                          style: OutlinedButton.styleFrom(
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                          ),
                          child: Text(
                            _fallbackPhone.isNotEmpty ? '📱 Send OTP via SMS ($_fallbackPhone)' : '📱 Send OTP via SMS instead',
                            style: const TextStyle(fontSize: 11, fontWeight: FontWeight.bold),
                          ),
                        ),
                      ),
                  ],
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

                const SizedBox(height: 12),
                Center(
                  child: TextButton(
                    onPressed: () => setState(() {
                      _authMode = _authMode == 'otp' ? 'password' : 'otp';
                      _otpSent = false;
                      _error = '';
                      _infoMsg = '';
                    }),
                    child: Text(
                      _authMode == 'otp'
                          ? '🔑 Sign In with Password instead'
                          : '⚡ Fast Sign In with OTP instead',
                      style: const TextStyle(color: AppTheme.primaryGreen, fontWeight: FontWeight.bold, fontSize: 12),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
