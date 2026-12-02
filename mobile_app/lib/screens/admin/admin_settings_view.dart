import 'package:flutter/material.dart';
import '../../config/theme.dart';
import '../../services/api_service.dart';
import '../../services/app_notification_service.dart';
import '../../utils/contact_launcher.dart';
import '../../widgets/glass_container.dart';
import '../../utils/app_toast.dart';

class AdminSettingsView extends StatefulWidget {
  const AdminSettingsView({super.key});

  @override
  State<AdminSettingsView> createState() => _AdminSettingsViewState();
}

class _AdminSettingsViewState extends State<AdminSettingsView> {
  final ApiService _api = ApiService();

  // Pincode lookup tool
  final _pincodeCtrl = TextEditingController();
  bool _isCheckingPincode = false;
  String _pincodeResult = '';
  bool _pincodeServiceable = false;

  // Password change
  final _oldPassCtrl = TextEditingController();
  final _newPassCtrl = TextEditingController();
  bool _isSavingPass = false;

  // Audit Logs & Account Activity
  final _auditSearchCtrl = TextEditingController();
  List<Map<String, dynamic>> _auditLogs = [];
  bool _auditLoading = false;
  String _auditEventFilter = 'ALL';
  String _purgeMode = 'date'; // 'date' | 'month' | 'range'
  String _purgeDate = '';
  String _purgeMonth = '';
  String _purgeFrom = '';
  String _purgeTo = '';

  @override
  void initState() {
    super.initState();
    _loadAuditLogs();
  }

  Future<void> _loadAuditLogs() async {
    if (mounted) setState(() => _auditLoading = true);
    try {
      final res = await _api.getAuditLogs(
        search: _auditSearchCtrl.text.trim(),
        eventType: _auditEventFilter,
        pageSize: 50,
      );
      final raw = res['results'];
      if (mounted && raw is List) {
        setState(() {
          _auditLogs = raw.whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList();
        });
      }
    } catch (_) {
    } finally {
      if (mounted) setState(() => _auditLoading = false);
    }
  }

  Future<void> _pickDateFor(void Function(String) onPicked) async {
    final picked = await showDatePicker(
      context: context,
      initialDate: DateTime.now(),
      firstDate: DateTime(2024),
      lastDate: DateTime(2030),
    );
    if (picked != null && mounted) {
      final iso = '${picked.year.toString().padLeft(4, '0')}-${picked.month.toString().padLeft(2, '0')}-${picked.day.toString().padLeft(2, '0')}';
      setState(() => onPicked(iso));
    }
  }

  Future<void> _purgeAuditLogs() async {
    final payload = <String, dynamic>{'mode': _purgeMode};
    if (_purgeMode == 'date') {
      if (_purgeDate.isEmpty) {
        AppToast.show(context, 'Select a date first.', backgroundColor: Colors.red);
        return;
      }
      payload['date'] = _purgeDate;
    } else if (_purgeMode == 'month') {
      if (_purgeMonth.isEmpty) {
        AppToast.show(context, 'Select a month first.', backgroundColor: Colors.red);
        return;
      }
      payload['month'] = _purgeMonth;
    } else if (_purgeMode == 'range') {
      if (_purgeFrom.isEmpty || _purgeTo.isEmpty) {
        AppToast.show(context, 'Select both From and To dates.', backgroundColor: Colors.red);
        return;
      }
      payload['date_from'] = _purgeFrom;
      payload['date_to'] = _purgeTo;
    }
    try {
      final res = await _api.purgeAuditLogs(payload);
      if (mounted) {
        AppToast.show(context, res['message']?.toString() ?? 'Audit logs deleted.', backgroundColor: AppTheme.darkGreen);
      }
      await _loadAuditLogs();
    } catch (e) {
      if (mounted) {
        AppToast.show(context, e.toString().replaceFirst('Exception: ', ''), backgroundColor: Colors.red);
      }
    }
  }

  // Developer Option (PIN 9565 protected SMTP for nightly PDF reports & SMS Gateway)
  final _devPinCtrl = TextEditingController();
  final _devEmailCtrl = TextEditingController();
  final _devAppPassCtrl = TextEditingController();
  final _devHostCtrl = TextEditingController(text: 'smtp.gmail.com');
  final _devPortCtrl = TextEditingController(text: '587');
  bool _devUnlocked = false;
  bool _devLoading = false;
  bool _devSaving = false;
  bool _devTesting = false;
  bool _showDevAppPass = false;
  bool _devIsConfigured = false;
  String _devMaskedPass = '';
  String _devUnlockedPin = '';

  // SMS Gateway (NinzaSMS & Test OTP)
  final _devSmsApiKeyCtrl = TextEditingController();
  final _devSmsSenderIdCtrl = TextEditingController();
  final _devSmsPhoneCtrl = TextEditingController(text: '9025232453');
  bool _showDevSmsApiKey = false;
  bool _devSmsIsConfigured = false;
  String _devSmsMaskedKey = '';
  bool _devSmsSaving = false;
  bool _devSmsTesting = false;
  bool _devEmailOtpTesting = false;
  List<Map<String, dynamic>> _smtpAccounts = [];
  List<Map<String, dynamic>> _deliveryLogs = [];
  String? _testingAccountId;
  final Map<String, bool> _visibleSmtpPasses = {};
  bool _notificationsEnabled = true;
  bool _notifToggling = false;
  bool _billingEnabled = true;
  bool _billingToggling = false;

  Map<String, dynamic> _loadedSettings = {};

  // Operational Pricing & Serviceable Pincodes
  final _minFloorCtrl = TextEditingController();
  final _doorstepFeeCtrl = TextEditingController();
  final _pincodesCtrl = TextEditingController();
  bool _allowAllPincodes = false;
  bool _isSavingOps = false;

  // Support Contact Settings (Mail ID & Phone Number only)
  final _bizHelplineCtrl = TextEditingController();
  final _bizEmailCtrl = TextEditingController();
  bool _isSavingBiz = false;

  void _syncSmtpFromResponse(Map<String, dynamic> res) {
    final rawAccounts = res['smtp_accounts'];
    if (rawAccounts is List && rawAccounts.isNotEmpty) {
      _smtpAccounts = rawAccounts.whereType<Map>().map((a) {
        final m = Map<String, dynamic>.from(a);
        m['app_password'] = '';
        return m;
      }).toList();
    } else {
      _smtpAccounts = [
        {
          'id': 'primary',
          'sender_email': res['sender_email']?.toString() ?? '',
          'app_password': '',
          'smtp_host': res['smtp_host']?.toString() ?? 'smtp.gmail.com',
          'smtp_port': res['smtp_port'] ?? 587,
          'is_enabled': true,
          'is_configured': res['is_configured'] == true,
          'masked_password': res['masked_password']?.toString() ?? '',
          'last_status': 'UNTESTED',
          'last_error': '',
        }
      ];
    }
    final rawLogs = res['delivery_logs'];
    if (rawLogs is List) {
      _deliveryLogs = rawLogs.whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList();
    }
  }

  @override
  void initState() {
    super.initState();
    _loadSystemSettings();
    _loadBusinessSettings();
  }

  Future<void> _loadBusinessSettings() async {
    final b = await _api.getBusinessSettings();
    if (!mounted || b.isEmpty) return;
    setState(() {
      _bizHelplineCtrl.text = b['customer_helpline']?.toString() ?? '';
      _bizEmailCtrl.text = b['support_email']?.toString() ?? '';
    });
  }

  Future<void> _saveBusinessSettings() async {
    setState(() => _isSavingBiz = true);
    try {
      await _api.updateBusinessSettings({
        'customer_helpline': _bizHelplineCtrl.text.trim(),
        'support_email': _bizEmailCtrl.text.trim(),
      });
      await ContactLauncher.refreshFromServer();
      if (!mounted) return;
      AppToast.show(context, '\u2713 Support Mail ID & Phone Number updated across Web & Mobile!', backgroundColor: AppTheme.darkGreen);
    } catch (e) {
      if (mounted) {
        AppToast.show(context, 'Failed to save support contacts: $e', backgroundColor: Colors.red);
      }
    } finally {
      if (mounted) setState(() => _isSavingBiz = false);
    }
  }

  Future<void> _loadSystemSettings() async {
    final s = await _api.getSystemSettings();
    if (!mounted || s.isEmpty) return;
    setState(() {
      _loadedSettings = Map<String, dynamic>.from(s);
      _minFloorCtrl.text = (s['minPayoutFloor'] ?? 500).toString();
      _doorstepFeeCtrl.text = (s['doorstepFee'] ?? 0).toString();
      _allowAllPincodes = s['allowAllPincodes'] == true;
      _pincodesCtrl.text = s['pincodesServed']?.toString() ?? '';
    });
  }

  Future<void> _saveOperationalSettings() async {
    setState(() => _isSavingOps = true);
    try {
      final payload = Map<String, dynamic>.from(_loadedSettings);
      payload['minPayoutFloor'] = int.tryParse(_minFloorCtrl.text.trim()) ?? 500;
      payload['doorstepFee'] = int.tryParse(_doorstepFeeCtrl.text.trim()) ?? 0;
      payload['allowAllPincodes'] = _allowAllPincodes;
      payload['pincodesServed'] = _pincodesCtrl.text.trim();

      final updated = await _api.updateSystemSettings(payload);
      if (!mounted) return;
      setState(() => _loadedSettings = updated);
      AppToast.show(context, '\u2713 Serviceable pincodes & pricing safeguards saved!', backgroundColor: AppTheme.darkGreen);
    } catch (e) {
      if (mounted) {
        AppToast.show(context, 'Failed to save operational settings: $e', backgroundColor: Colors.red);
      }
    } finally {
      if (mounted) setState(() => _isSavingOps = false);
    }
  }

  @override
  void dispose() {
    _pincodeCtrl.dispose();
    _oldPassCtrl.dispose();
    _newPassCtrl.dispose();
    _minFloorCtrl.dispose();
    _doorstepFeeCtrl.dispose();
    _pincodesCtrl.dispose();
    _bizHelplineCtrl.dispose();
    _bizEmailCtrl.dispose();
    _devPinCtrl.dispose();
    _devEmailCtrl.dispose();
    _devAppPassCtrl.dispose();
    _devHostCtrl.dispose();
    _devPortCtrl.dispose();
    _devSmsApiKeyCtrl.dispose();
    _devSmsSenderIdCtrl.dispose();
    _devSmsPhoneCtrl.dispose();
    super.dispose();
  }

  Future<void> _checkPincode() async {
    final code = _pincodeCtrl.text.trim();
    if (code.length != 6) {
      setState(() => _pincodeResult = 'Please enter a 6-digit postal code');
      return;
    }

    setState(() {
      _isCheckingPincode = true;
      _pincodeResult = '';
    });

    try {
      final res = await _api.lookupPincode(code);
      if (!mounted) return;
      setState(() {
        _isCheckingPincode = false;
        if (res != null && res['serviceable'] == true) {
          _pincodeServiceable = true;
          _pincodeResult = '\u2713 Serviceable: ${res['city'] ?? "Covered zone"}, ${res['state'] ?? "India"}';
        } else {
          _pincodeServiceable = false;
          _pincodeResult = '\u2717 Out of direct pickup coverage area';
        }
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isCheckingPincode = false;
        _pincodeResult = 'Lookup error: $e';
      });
    }
  }

  Future<void> _changeAdminPassword() async {
    final oldPass = _oldPassCtrl.text;
    final newPass = _newPassCtrl.text;

    if (oldPass.isEmpty || newPass.length < 6) {
      AppToast.show(context, 'Please enter current password and a new password (min 6 chars)');
      return;
    }

    setState(() => _isSavingPass = true);
    try {
      await _api.changePassword(oldPassword: oldPass, newPassword: newPass);
      if (!mounted) return;
      _oldPassCtrl.clear();
      _newPassCtrl.clear();
      AppToast.show(context, '\u2713 Admin password updated successfully!', backgroundColor: AppTheme.darkGreen);
    } catch (e) {
      if (!mounted) return;
      AppToast.show(context, 'Password update failed: $e', backgroundColor: Colors.red);
    } finally {
      if (mounted) setState(() => _isSavingPass = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      children: [
        // Header
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: const [
            Text(
              'CONTROL & DIAGNOSTICS',
              style: TextStyle(
                color: AppTheme.primaryGreen,
                fontSize: 10,
                fontWeight: FontWeight.w900,
                letterSpacing: 0.8,
              ),
            ),
            SizedBox(height: 2),
            Text(
              'System Settings & Tools',
              style: TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.w900,
                color: AppTheme.textPrimary,
                letterSpacing: -0.5,
              ),
            ),
          ],
        ),

        const SizedBox(height: 14),

        // Support Contact Settings Card (Mail ID & Phone Number only)
        GlassContainer(
          borderRadius: 18,
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Row(
                children: [
                  Icon(Icons.support_agent_rounded, color: AppTheme.primaryGreen, size: 20),
                  SizedBox(width: 8),
                  Text('Support Contact Settings', style: TextStyle(fontWeight: FontWeight.w900, fontSize: 14, color: AppTheme.textPrimary)),
                ],
              ),
              const SizedBox(height: 4),
              const Text(
                'Update Mail ID & Phone Number shown across Web & Mobile:',
                style: TextStyle(fontSize: 11, color: AppTheme.textSecondary),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _bizEmailCtrl,
                keyboardType: TextInputType.emailAddress,
                decoration: InputDecoration(
                  labelText: 'Mail ID (Support Email)',
                  hintText: 'support@zuno.net.in',
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                  isDense: true,
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _bizHelplineCtrl,
                keyboardType: TextInputType.phone,
                decoration: InputDecoration(
                  labelText: 'Phone Number (Customer Helpline)',
                  hintText: '+91 90252 32453',
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                  isDense: true,
                ),
              ),
              const SizedBox(height: 12),
              SizedBox(
                width: double.infinity,
                child: ElevatedButton.icon(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppTheme.primaryGreen,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                  ),
                  onPressed: _isSavingBiz ? null : _saveBusinessSettings,
                  icon: _isSavingBiz
                      ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2))
                      : const Icon(Icons.save_rounded, size: 16, color: Colors.white),
                  label: Text(
                    _isSavingBiz ? 'Saving...' : 'Save Support Contacts',
                    style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold),
                  ),
                ),
              ),
            ],
          ),
        ),

        const SizedBox(height: 14),

        // Operations & Serviceable Pincodes Card
        GlassContainer(
          borderRadius: 18,
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Row(
                children: [
                  Icon(Icons.location_on_outlined, color: AppTheme.primaryGreen, size: 20),
                  SizedBox(width: 8),
                  Text('Operations & Serviceable Pincodes', style: TextStyle(fontWeight: FontWeight.w900, fontSize: 14, color: AppTheme.textPrimary)),
                ],
              ),
              const SizedBox(height: 4),
              const Text(
                'Configure allowed pickup pincodes, minimum payout floor, and doorstep fee:',
                style: TextStyle(fontSize: 11, color: AppTheme.textSecondary),
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _minFloorCtrl,
                      keyboardType: TextInputType.number,
                      decoration: InputDecoration(
                        labelText: 'Min Payout Floor (\u20B9)',
                        border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                        isDense: true,
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: TextField(
                      controller: _doorstepFeeCtrl,
                      keyboardType: TextInputType.number,
                      decoration: InputDecoration(
                        labelText: 'Doorstep Fee (\u20B9)',
                        border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                        isDense: true,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Container(
                decoration: BoxDecoration(
                  color: const Color(0xFFF2FCE2),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: const Color(0xFF65A30D).withValues(alpha: 0.3)),
                ),
                child: SwitchListTile(
                  dense: true,
                  contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 2),
                  title: const Text(
                    'Allow All Pincodes (No Pincode Restriction)',
                    style: TextStyle(fontWeight: FontWeight.w800, fontSize: 12.5),
                  ),
                  subtitle: const Text(
                    'Accept all valid 6-digit Indian pincodes for doorstep pickup',
                    style: TextStyle(fontSize: 11, color: AppTheme.textSecondary),
                  ),
                  value: _allowAllPincodes,
                  activeColor: AppTheme.primaryGreen,
                  onChanged: (val) => setState(() => _allowAllPincodes = val),
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _pincodesCtrl,
                enabled: !_allowAllPincodes,
                maxLines: 3,
                decoration: InputDecoration(
                  labelText: 'Active Operational Pincodes (Comma-separated)',
                  hintText: '605001, 605002, 605003...',
                  helperText: _allowAllPincodes
                      ? 'All valid 6-digit Indian pincodes are currently accepted (saved list preserved).'
                      : null,
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                  isDense: true,
                ),
              ),
              const SizedBox(height: 12),
              SizedBox(
                width: double.infinity,
                child: ElevatedButton.icon(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppTheme.primaryGreen,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                  ),
                  onPressed: _isSavingOps ? null : _saveOperationalSettings,
                  icon: _isSavingOps
                      ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2))
                      : const Icon(Icons.save_rounded, size: 16, color: Colors.white),
                  label: Text(
                    _isSavingOps ? 'Saving...' : 'Save Pincodes & Pricing',
                    style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold),
                  ),
                ),
              ),
            ],
          ),
        ),

        const SizedBox(height: 14),

        const SizedBox(height: 14),

        // Diagnostics Card
        GlassContainer(
          borderRadius: BorderRadius.circular(18),
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    width: 10,
                    height: 10,
                    decoration: const BoxDecoration(color: Color(0xFF10B981), shape: BoxShape.circle),
                  ),
                  const SizedBox(width: 8),
                  const Text(
                    'Engine Online \u00B7 ZUNO BuyBack v1.0.0',
                    style: TextStyle(fontWeight: FontWeight.w900, fontSize: 13, color: AppTheme.textPrimary),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              _buildDiagRow('API Environment', 'AWS / Instabox Production'),
              _buildDiagRow('Database Cluster', 'PostgreSQL 16 (SSL Enforced)'),
              _buildDiagRow('Image Processing Gate', 'Valid Aspect 0.4-2.5, Res >120px'),
              _buildDiagRow('Role Access', 'Super Admin (Full Administrative Gate)'),
            ],
          ),
        ),

        const SizedBox(height: 14),

        // Pincode Serviceability Tester
        GlassContainer(
          borderRadius: BorderRadius.circular(18),
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text('Pincode Serviceability Checker', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14, color: AppTheme.textPrimary)),
              const SizedBox(height: 4),
              const Text('Test whether doorstep pickup is currently serviceable for a zip code:', style: TextStyle(fontSize: 11, color: AppTheme.textSecondary)),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _pincodeCtrl,
                      keyboardType: TextInputType.number,
                      maxLength: 6,
                      decoration: InputDecoration(
                        hintText: 'Enter 6-digit Pincode (e.g. 600001)',
                        hintStyle: const TextStyle(fontSize: 12),
                        counterText: '',
                        border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                        isDense: true,
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  ElevatedButton(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: AppTheme.primaryGreen,
                      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                    ),
                    onPressed: _isCheckingPincode ? null : _checkPincode,
                    child: _isCheckingPincode
                        ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2))
                        : const Text('Verify', style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
                  ),
                ],
              ),
              if (_pincodeResult.isNotEmpty) ...[
                const SizedBox(height: 10),
                Text(
                  _pincodeResult,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.bold,
                    color: _pincodeServiceable ? Colors.green.shade800 : Colors.red.shade700,
                  ),
                ),
              ],
            ],
          ),
        ),

        const SizedBox(height: 14),

        // Admin Security & Password Change
        GlassContainer(
          borderRadius: BorderRadius.circular(18),
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text('Admin Password Management', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14, color: AppTheme.textPrimary)),
              const SizedBox(height: 4),
              const Text('Update your administrative login credentials:', style: TextStyle(fontSize: 11, color: AppTheme.textSecondary)),
              const SizedBox(height: 12),
              TextField(
                controller: _oldPassCtrl,
                obscureText: true,
                decoration: InputDecoration(
                  labelText: 'Current Password *',
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                  isDense: true,
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _newPassCtrl,
                obscureText: true,
                decoration: InputDecoration(
                  labelText: 'New Password * (Min 6 chars)',
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                  isDense: true,
                ),
              ),
              const SizedBox(height: 14),
              SizedBox(
                width: double.infinity,
                child: ElevatedButton(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppTheme.primaryGreen,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                  ),
                  onPressed: _isSavingPass ? null : _changeAdminPassword,
                  child: _isSavingPass
                      ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2))
                      : const Text('Save New Password', style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
                ),
              ),
            ],
          ),
        ),

        const SizedBox(height: 14),

        // Developer Option (PIN Protected SMTP for Nightly PDF Reports & DB Backup)
        GlassContainer(
          borderRadius: BorderRadius.circular(18),
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const Icon(Icons.developer_mode_rounded, size: 18, color: AppTheme.primaryGreen),
                  const SizedBox(width: 8),
                  const Expanded(
                    child: Text('Developer Option (Nightly Report SMTP & SMS Gateway)', style: TextStyle(fontWeight: FontWeight.w900, fontSize: 13, color: AppTheme.textPrimary)),
                  ),
                  if (_devUnlocked) ...[
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                      decoration: BoxDecoration(
                        color: const Color(0xFFF2FCE2),
                        borderRadius: BorderRadius.circular(20),
                      ),
                      child: const Text('UNLOCKED', style: TextStyle(fontSize: 9.5, fontWeight: FontWeight.w900, color: AppTheme.darkGreen)),
                    ),
                    const SizedBox(width: 6),
                    InkWell(
                      borderRadius: BorderRadius.circular(12),
                      onTap: () {
                        setState(() {
                          _devUnlocked = false;
                          _devUnlockedPin = '';
                          _showDevAppPass = false;
                          _showDevSmsApiKey = false;
                          _devPinCtrl.clear();
                          _devAppPassCtrl.clear();
                          _devSmsApiKeyCtrl.clear();
                        });
                      },
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                        decoration: BoxDecoration(
                          color: Colors.grey.shade200,
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: const Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(Icons.lock_outline_rounded, size: 12, color: AppTheme.textPrimary),
                            SizedBox(width: 4),
                            Text('Lock', style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w800, color: AppTheme.textPrimary)),
                          ],
                        ),
                      ),
                    ),
                  ],
                ],
              ),
              const SizedBox(height: 4),
              const Text(
                'Configure sender email & Google App Password for automated 12:00 AM PDF reports & PostgreSQL backups.',
                style: TextStyle(fontSize: 11, color: AppTheme.textSecondary),
              ),
              const SizedBox(height: 12),
              if (!_devUnlocked) ...[
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _devPinCtrl,
                        keyboardType: TextInputType.number,
                        obscureText: true,
                        decoration: InputDecoration(
                          labelText: 'Developer PIN',
                          hintText: 'Enter PIN',
                          border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                          isDense: true,
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    ElevatedButton(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFF111315),
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                      ),
                      onPressed: _devLoading
                          ? null
                          : () async {
                              final pin = _devPinCtrl.text.trim();
                              if (pin.isEmpty) return;
                              setState(() => _devLoading = true);
                              try {
                                final res = await _api.unlockDevSmtp(pin);
                                if (!mounted) return;
                                setState(() {
                                  _devUnlocked = true;
                                  _devUnlockedPin = pin;
                                  _devEmailCtrl.text = res['sender_email']?.toString() ?? '';
                                  _devHostCtrl.text = res['smtp_host']?.toString() ?? 'smtp.gmail.com';
                                  _devPortCtrl.text = (res['smtp_port'] ?? 587).toString();
                                  _devIsConfigured = res['is_configured'] == true;
                                  _devMaskedPass = res['masked_password']?.toString() ?? '';
                                  _devAppPassCtrl.clear();
                                  _syncSmtpFromResponse(res);

                                  final sms = res['sms'] as Map<String, dynamic>? ?? {};
                                  _devSmsIsConfigured = sms['is_configured'] == true;
                                  _devSmsMaskedKey = sms['masked_api_key']?.toString() ?? '';
                                  _devSmsSenderIdCtrl.text = sms['sender_id']?.toString() ?? '';
                                  _devSmsPhoneCtrl.text = sms['default_test_phone']?.toString() ?? _devSmsPhoneCtrl.text;
                                  _devSmsApiKeyCtrl.clear();
                                  _notificationsEnabled = res['notifications_enabled'] != false;
                                  _billingEnabled = res['billing_enabled'] != false;

                                  _devLoading = false;
                                });
                              } catch (e) {
                                if (!mounted) return;
                                setState(() => _devLoading = false);
                                AppToast.show(context, e.toString().replaceFirst('Exception: ', ''), backgroundColor: Colors.red);
                              }
                            },
                      child: _devLoading
                          ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2))
                          : const Text('Unlock', style: TextStyle(fontWeight: FontWeight.bold)),
                    ),
                  ],
                ),
              ] else ...[
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    const Expanded(
                      child: Text(
                        'SMTP Senders (Tick active mails)',
                        style: TextStyle(fontWeight: FontWeight.w900, fontSize: 12.5, color: AppTheme.textPrimary),
                      ),
                    ),
                    TextButton.icon(
                      onPressed: () {
                        setState(() {
                          _smtpAccounts.add({
                            'id': 'smtp_${DateTime.now().millisecondsSinceEpoch}',
                            'sender_email': '',
                            'app_password': '',
                            'smtp_host': 'smtp.gmail.com',
                            'smtp_port': 587,
                            'is_enabled': true,
                            'is_configured': false,
                            'masked_password': '',
                            'last_status': 'UNTESTED',
                            'last_error': '',
                          });
                        });
                      },
                      icon: const Icon(Icons.add_circle_outline_rounded, size: 16, color: AppTheme.primaryGreen),
                      label: const Text('Add Mail', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: AppTheme.primaryGreen)),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                ..._smtpAccounts.asMap().entries.map((entry) {
                  final idx = entry.key;
                  final acc = entry.value;
                  final accId = acc['id']?.toString() ?? 'acc_$idx';
                  final isEnabled = acc['is_enabled'] != false;
                  final isConfigured = acc['is_configured'] == true;
                  final maskedPw = acc['masked_password']?.toString() ?? '';
                  final lastStatus = acc['last_status']?.toString() ?? 'UNTESTED';
                  final lastError = acc['last_error']?.toString() ?? '';
                  final showPw = _visibleSmtpPasses[accId] == true;

                  return Container(
                    key: ValueKey(accId),
                    margin: const EdgeInsets.only(bottom: 10),
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: isEnabled ? AppTheme.lightGreen.withValues(alpha: 0.35) : Colors.grey.shade50,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: isEnabled ? AppTheme.primaryGreen.withValues(alpha: 0.5) : Colors.grey.shade300),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            InkWell(
                              onTap: () => setState(() => acc['is_enabled'] = !isEnabled),
                              borderRadius: BorderRadius.circular(8),
                              child: Container(
                                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                                decoration: BoxDecoration(
                                  color: isEnabled ? AppTheme.primaryGreen : Colors.white,
                                  borderRadius: BorderRadius.circular(8),
                                  border: Border.all(color: isEnabled ? AppTheme.primaryGreen : Colors.grey.shade400),
                                ),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Icon(Icons.check_rounded, size: 13, color: isEnabled ? Colors.white : Colors.grey),
                                    const SizedBox(width: 4),
                                    Text(
                                      isEnabled ? 'Active' : 'Off',
                                      style: TextStyle(fontSize: 10, fontWeight: FontWeight.w900, color: isEnabled ? Colors.white : Colors.grey.shade700),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Text('Sender #${idx + 1}', style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 12)),
                            const SizedBox(width: 6),
                            if (lastStatus == 'OK')
                              const Text('\u2713 Delivered', style: TextStyle(fontSize: 10, fontWeight: FontWeight.w800, color: Colors.green)),
                            if (lastStatus == 'FAILED')
                              const Text('\u2717 Failed', style: TextStyle(fontSize: 10, fontWeight: FontWeight.w800, color: Colors.red)),
                            const Spacer(),
                            IconButton(
                              padding: EdgeInsets.zero,
                              constraints: const BoxConstraints(),
                              icon: _testingAccountId == accId
                                  ? const SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2))
                                  : const Icon(Icons.send_rounded, size: 16, color: AppTheme.primaryGreen),
                              tooltip: 'Monitor OTP',
                              onPressed: (_devEmailOtpTesting || (acc['sender_email']?.toString().trim().isEmpty ?? true))
                                  ? null
                                  : () async {
                                      setState(() {
                                        _devEmailOtpTesting = true;
                                        _testingAccountId = accId;
                                      });
                                      try {
                                        final res = await _api.testDevSms({
                                          'pin': _devUnlockedPin,
                                          'type': 'email',
                                          'account_id': accId,
                                        });
                                        if (mounted) {
                                          if (res['smtp'] is Map) {
                                            setState(() => _syncSmtpFromResponse(Map<String, dynamic>.from(res['smtp'])));
                                          }
                                          AppToast.show(context, '\u2713 ${res['message']}', backgroundColor: AppTheme.darkGreen);
                                        }
                                      } catch (e) {
                                        if (mounted) {
                                          AppToast.show(context, e.toString().replaceFirst('Exception: ', ''), backgroundColor: Colors.red);
                                        }
                                      } finally {
                                        if (mounted) {
                                          setState(() {
                                            _devEmailOtpTesting = false;
                                            _testingAccountId = null;
                                          });
                                        }
                                      }
                                    },
                            ),
                            if (_smtpAccounts.length > 1) ...[
                              const SizedBox(width: 8),
                              IconButton(
                                padding: EdgeInsets.zero,
                                constraints: const BoxConstraints(),
                                icon: const Icon(Icons.delete_outline_rounded, size: 18, color: Colors.red),
                                tooltip: 'Delete sender',
                                onPressed: () => setState(() => _smtpAccounts.removeAt(idx)),
                              ),
                            ],
                          ],
                        ),
                        const SizedBox(height: 10),
                        TextFormField(
                          initialValue: acc['sender_email']?.toString() ?? '',
                          keyboardType: TextInputType.emailAddress,
                          onChanged: (v) => acc['sender_email'] = v,
                          decoration: InputDecoration(
                            labelText: 'Sender Email ID *',
                            hintText: 'yourgmail@gmail.com',
                            filled: true,
                            fillColor: Colors.white,
                            border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                            isDense: true,
                          ),
                        ),
                        const SizedBox(height: 8),
                        TextFormField(
                          initialValue: acc['app_password']?.toString() ?? '',
                          obscureText: !showPw,
                          onChanged: (v) => acc['app_password'] = v,
                          decoration: InputDecoration(
                            labelText: isConfigured ? 'App Password (blank keeps $maskedPw)' : 'SMTP App Password *',
                            hintText: '16-char Google App Password',
                            filled: true,
                            fillColor: Colors.white,
                            border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                            isDense: true,
                            suffixIcon: IconButton(
                              icon: Icon(showPw ? Icons.visibility_off : Icons.visibility, size: 16),
                              onPressed: () => setState(() => _visibleSmtpPasses[accId] = !showPw),
                            ),
                          ),
                        ),
                        const SizedBox(height: 8),
                        Row(
                          children: [
                            Expanded(
                              flex: 2,
                              child: TextFormField(
                                initialValue: acc['smtp_host']?.toString() ?? 'smtp.gmail.com',
                                onChanged: (v) => acc['smtp_host'] = v,
                                decoration: InputDecoration(
                                  labelText: 'SMTP Host',
                                  filled: true,
                                  fillColor: Colors.white,
                                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                                  isDense: true,
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: TextFormField(
                                initialValue: (acc['smtp_port'] ?? 587).toString(),
                                keyboardType: TextInputType.number,
                                onChanged: (v) => acc['smtp_port'] = int.tryParse(v.trim()) ?? 587,
                                decoration: InputDecoration(
                                  labelText: 'Port',
                                  filled: true,
                                  fillColor: Colors.white,
                                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                                  isDense: true,
                                ),
                              ),
                            ),
                          ],
                        ),
                        if (lastStatus == 'FAILED' && lastError.isNotEmpty) ...[
                          const SizedBox(height: 6),
                          Text('Error: $lastError', style: const TextStyle(fontSize: 10, color: Colors.red, fontWeight: FontWeight.w600)),
                        ],
                      ],
                    ),
                  );
                }),
                const SizedBox(height: 8),
                SizedBox(
                  width: double.infinity,
                  child: ElevatedButton.icon(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: AppTheme.primaryGreen,
                      foregroundColor: Colors.white,
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                    ),
                    onPressed: _devSaving
                        ? null
                        : () async {
                            final valid = _smtpAccounts.where((a) => (a['sender_email']?.toString().trim().isNotEmpty ?? false)).toList();
                            if (valid.isEmpty) {
                              AppToast.show(context, 'Add at least one Sender Email ID.', backgroundColor: Colors.red);
                              return;
                            }
                            setState(() => _devSaving = true);
                            try {
                              final res = await _api.saveDevSmtp({
                                'pin': _devUnlockedPin,
                                'smtp_accounts': valid.map((a) => {
                                  'id': a['id'],
                                  'sender_email': a['sender_email'].toString().trim(),
                                  'app_password': a['app_password']?.toString().trim() ?? '',
                                  'smtp_host': a['smtp_host']?.toString().trim() ?? 'smtp.gmail.com',
                                  'smtp_port': int.tryParse('${a['smtp_port'] ?? 587}') ?? 587,
                                  'is_enabled': a['is_enabled'] != false,
                                }).toList(),
                              });
                              if (!mounted) return;
                              setState(() {
                                _syncSmtpFromResponse(res);
                                _devSaving = false;
                              });
                              AppToast.show(context, res['message']?.toString() ?? 'SMTP accounts saved!', backgroundColor: AppTheme.darkGreen);
                            } catch (e) {
                              if (!mounted) return;
                              setState(() => _devSaving = false);
                              AppToast.show(context, e.toString().replaceFirst('Exception: ', ''), backgroundColor: Colors.red);
                            }
                          },
                    icon: _devSaving
                        ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2))
                        : const Icon(Icons.save_rounded, size: 16),
                    label: Text(_devSaving ? 'Saving...' : 'Save SMTP Accounts', style: const TextStyle(fontWeight: FontWeight.bold)),
                  ),
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton(
                        onPressed: _devTesting
                            ? null
                            : () async {
                                setState(() => _devTesting = true);
                                try {
                                  final res = await _api.testDevSmtp({'pin': _devUnlockedPin, 'run_report': false});
                                  if (mounted) {
                                    AppToast.show(context, res['message']?.toString() ?? 'Test email sent!', backgroundColor: AppTheme.darkGreen);
                                  }
                                } catch (e) {
                                  if (mounted) {
                                    AppToast.show(context, e.toString().replaceFirst('Exception: ', ''), backgroundColor: Colors.red);
                                  }
                                } finally {
                                  if (mounted) setState(() => _devTesting = false);
                                }
                              },
                        child: const Text('Send Test Email', style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold)),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: OutlinedButton(
                        onPressed: _devTesting
                            ? null
                            : () async {
                                setState(() => _devTesting = true);
                                try {
                                  final res = await _api.testDevSmtp({'pin': _devUnlockedPin, 'run_report': true});
                                  if (mounted) {
                                    AppToast.show(context, res['message']?.toString() ?? 'Daily report sent!', backgroundColor: AppTheme.darkGreen);
                                  }
                                } catch (e) {
                                  if (mounted) {
                                    AppToast.show(context, e.toString().replaceFirst('Exception: ', ''), backgroundColor: Colors.red);
                                  }
                                } finally {
                                  if (mounted) setState(() => _devTesting = false);
                                }
                              },
                        child: const Text('Send Report Now', style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold)),
                      ),
                    ),
                  ],
                ),
                const Divider(height: 28),
                Row(
                  children: [
                    const Icon(Icons.sms_rounded, size: 16, color: AppTheme.primaryGreen),
                    const SizedBox(width: 6),
                    const Expanded(
                      child: Text('SMS Gateway (NizoraSMS & Test OTP)', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13, color: AppTheme.textPrimary)),
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                      decoration: BoxDecoration(
                        color: _devSmsIsConfigured ? const Color(0xFFF2FCE2) : Colors.amber.shade50,
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Text(
                        _devSmsIsConfigured ? 'ACTIVE' : 'KEY NOT SET',
                        style: TextStyle(
                          fontSize: 9,
                          fontWeight: FontWeight.bold,
                          color: _devSmsIsConfigured ? AppTheme.darkGreen : Colors.amber.shade900,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                const Text(
                  'NizoraSMS Live API key for customer login & order handover verification OTPs.',
                  style: TextStyle(fontSize: 11, color: AppTheme.textSecondary),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: _devSmsApiKeyCtrl,
                  obscureText: !_showDevSmsApiKey,
                  decoration: InputDecoration(
                    labelText: _devSmsIsConfigured ? 'NizoraSMS API Key (leave blank to keep $_devSmsMaskedKey)' : 'NizoraSMS API Key *',
                    hintText: 'nzs_live_...',
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                    isDense: true,
                    suffixIcon: IconButton(
                      icon: Icon(_showDevSmsApiKey ? Icons.visibility_off : Icons.visibility, size: 18),
                      onPressed: () => setState(() => _showDevSmsApiKey = !_showDevSmsApiKey),
                    ),
                  ),
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      flex: 2,
                      child: TextField(
                        controller: _devSmsPhoneCtrl,
                        keyboardType: TextInputType.phone,
                        decoration: InputDecoration(
                          labelText: 'Test Mobile No *',
                          hintText: '9025232453',
                          border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                          isDense: true,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: TextField(
                        controller: _devSmsSenderIdCtrl,
                        decoration: InputDecoration(
                          labelText: 'Template ID',
                          hintText: 'default',
                          border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                          isDense: true,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                SizedBox(
                  width: double.infinity,
                  child: ElevatedButton.icon(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: AppTheme.textPrimary,
                      foregroundColor: Colors.white,
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                    ),
                    onPressed: _devSmsSaving
                        ? null
                        : () async {
                            setState(() => _devSmsSaving = true);
                            try {
                              final res = await _api.saveDevSms({
                                'pin': _devUnlockedPin,
                                'api_key': _devSmsApiKeyCtrl.text.trim(),
                                'sender_id': _devSmsSenderIdCtrl.text.trim(),
                              });
                              if (!mounted) return;
                              setState(() {
                                _devSmsIsConfigured = res['is_configured'] == true;
                                _devSmsMaskedKey = res['masked_api_key']?.toString() ?? _devSmsMaskedKey;
                                _devSmsApiKeyCtrl.clear();
                                _devSmsSaving = false;
                              });
                              AppToast.show(context, res['message']?.toString() ?? 'SMS Settings saved!', backgroundColor: AppTheme.darkGreen);
                            } catch (e) {
                              if (!mounted) return;
                              setState(() => _devSmsSaving = false);
                              AppToast.show(context, e.toString().replaceFirst('Exception: ', ''), backgroundColor: Colors.red);
                            }
                          },
                    icon: _devSmsSaving
                        ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2))
                        : const Icon(Icons.save_rounded, size: 16),
                    label: Text(_devSmsSaving ? 'Saving...' : 'Save SMS Settings', style: const TextStyle(fontWeight: FontWeight.bold)),
                  ),
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: ElevatedButton.icon(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: AppTheme.primaryGreen,
                          foregroundColor: Colors.white,
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                        ),
                        onPressed: (_devSmsTesting || _devSmsPhoneCtrl.text.trim().isEmpty)
                            ? null
                            : () async {
                                setState(() => _devSmsTesting = true);
                                try {
                                  final res = await _api.testDevSms({
                                    'pin': _devUnlockedPin,
                                    'phone': _devSmsPhoneCtrl.text.trim(),
                                    'sender_id': _devSmsSenderIdCtrl.text.trim(),
                                    'type': 'sms',
                                  });
                                  if (mounted) {
                                    AppToast.show(context, '\u2713 ${res['message']} (Code: ${res['otp_code']})', backgroundColor: AppTheme.darkGreen);
                                  }
                                } catch (e) {
                                  if (mounted) {
                                    AppToast.show(context, e.toString().replaceFirst('Exception: ', ''), backgroundColor: Colors.red);
                                  }
                                } finally {
                                  if (mounted) setState(() => _devSmsTesting = false);
                                }
                              },
                        icon: _devSmsTesting
                            ? const SizedBox(width: 14, height: 14, child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2))
                            : const Icon(Icons.smartphone_rounded, size: 14),
                        label: Text(_devSmsTesting ? 'Sending...' : 'Send Test OTP SMS', style: const TextStyle(fontSize: 11, fontWeight: FontWeight.bold)),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: _devEmailOtpTesting
                            ? null
                            : () async {
                                setState(() => _devEmailOtpTesting = true);
                                try {
                                  final res = await _api.testDevSms({
                                    'pin': _devUnlockedPin,
                                    'type': 'email',
                                  });
                                  if (mounted) {
                                    if (res['smtp'] is Map) {
                                      setState(() => _syncSmtpFromResponse(Map<String, dynamic>.from(res['smtp'])));
                                    }
                                    AppToast.show(context, '\u2713 ${res['message']} (Code: ${res['otp_code']})', backgroundColor: AppTheme.darkGreen);
                                  }
                                } catch (e) {
                                  if (mounted) {
                                    AppToast.show(context, e.toString().replaceFirst('Exception: ', ''), backgroundColor: Colors.red);
                                  }
                                } finally {
                                  if (mounted) setState(() => _devEmailOtpTesting = false);
                                }
                              },
                        icon: _devEmailOtpTesting
                            ? const SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2))
                            : const Icon(Icons.mail_outline_rounded, size: 14),
                        label: Text(_devEmailOtpTesting ? 'Sending...' : 'Send Test OTP Email', style: const TextStyle(fontSize: 11, fontWeight: FontWeight.bold)),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                if (_deliveryLogs.isNotEmpty) ...[
                  const Divider(),
                  const Text('Live Email OTP Delivery Monitor', style: TextStyle(fontWeight: FontWeight.w900, fontSize: 12, color: AppTheme.textPrimary)),
                  const SizedBox(height: 6),
                  ..._deliveryLogs.take(8).map((log) {
                    final ok = log['status'] == 'DELIVERED';
                    return Container(
                      margin: const EdgeInsets.only(bottom: 6),
                      padding: const EdgeInsets.all(8),
                      decoration: BoxDecoration(
                        color: ok ? Colors.green.shade50 : Colors.red.shade50,
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: ok ? Colors.green.shade200 : Colors.red.shade200),
                      ),
                      child: Row(
                        children: [
                          Text(ok ? '\u2713' : '\u2717', style: TextStyle(fontWeight: FontWeight.w900, color: ok ? Colors.green : Colors.red)),
                          const SizedBox(width: 6),
                          Expanded(
                            child: Text(
                              '${log['sender']} \u2192 ${log['recipients']}',
                              style: const TextStyle(fontSize: 10.5, fontWeight: FontWeight.w600),
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          if (log['latency_ms'] != null)
                            Text('${log['latency_ms']}ms', style: const TextStyle(fontSize: 10, color: AppTheme.textSecondary)),
                        ],
                      ),
                    );
                  }),
                ],
                const Divider(),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  activeThumbColor: AppTheme.primaryGreen,
                  title: const Text(
                    'Enable Notifications Across App & Web',
                    style: TextStyle(fontWeight: FontWeight.w800, fontSize: 12.5, color: AppTheme.textPrimary),
                  ),
                  subtitle: const Text(
                    'Master switch for Customer, Agent, and Admin notifications (in-app & background alerts).',
                    style: TextStyle(fontSize: 11, color: AppTheme.textSecondary),
                  ),
                  value: _notificationsEnabled,
                  onChanged: _notifToggling
                      ? null
                      : (val) async {
                          setState(() => _notifToggling = true);
                          try {
                            final res = await _api.toggleDevNotifications({
                              'pin': _devUnlockedPin,
                              'notifications_enabled': val,
                            });
                            if (!mounted) return;
                            final nextEnabled = res['notifications_enabled'] != false;
                            setState(() {
                              _notificationsEnabled = nextEnabled;
                            });
                            await AppNotificationService().setNotificationsEnabled(nextEnabled);
                            AppToast.show(context, res['message']?.toString() ?? 'Notification setting updated', backgroundColor: AppTheme.darkGreen);
                          } catch (e) {
                            if (mounted) {
                              AppToast.show(context, e.toString().replaceFirst('Exception: ', ''), backgroundColor: Colors.red);
                            }
                          } finally {
                            if (mounted) setState(() => _notifToggling = false);
                          }
                        },
                ),
                const Divider(),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  activeThumbColor: AppTheme.primaryGreen,
                  title: const Text(
                    'Enable Billing & Invoices Across App & Web',
                    style: TextStyle(fontWeight: FontWeight.w800, fontSize: 12.5, color: AppTheme.textPrimary),
                  ),
                  subtitle: const Text(
                    'Master switch for Customer & Admin bill downloads, vouchers, and automated invoice emails.',
                    style: TextStyle(fontSize: 11, color: AppTheme.textSecondary),
                  ),
                  value: _billingEnabled,
                  onChanged: _billingToggling
                      ? null
                      : (val) async {
                          setState(() => _billingToggling = true);
                          try {
                            final res = await _api.toggleDevBilling({
                              'pin': _devUnlockedPin,
                              'billing_enabled': val,
                            });
                            if (!mounted) return;
                            final nextEnabled = res['billing_enabled'] != false;
                            setState(() {
                              _billingEnabled = nextEnabled;
                            });
                            await ApiService.setBillingEnabled(nextEnabled);
                            if (mounted) {
                              AppToast.show(context, res['message']?.toString() ?? 'Billing setting updated', backgroundColor: AppTheme.darkGreen);
                            }
                          } catch (e) {
                            if (mounted) {
                              AppToast.show(context, e.toString().replaceFirst('Exception: ', ''), backgroundColor: Colors.red);
                            }
                          } finally {
                            if (mounted) setState(() => _billingToggling = false);
                          }
                        },
                ),
              ],
            ],
          ),
        ),

        const SizedBox(height: 18),

        // Audit Logs & Account Activity
        GlassContainer(
          borderRadius: BorderRadius.circular(20),
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const Expanded(
                    child: Text(
                      'Audit Logs & Account Activity',
                      style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: AppTheme.textPrimary),
                    ),
                  ),
                  IconButton(
                    icon: _auditLoading
                        ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                        : const Icon(Icons.refresh_rounded, color: AppTheme.primaryGreen),
                    onPressed: _auditLoading ? null : _loadAuditLogs,
                  ),
                ],
              ),
              const Text(
                'Tracks user creations, deleted accounts (with mobile & order snapshot), payouts & reports.',
                style: TextStyle(fontSize: 11.5, color: AppTheme.textSecondary),
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _auditSearchCtrl,
                      onSubmitted: (_) => _loadAuditLogs(),
                      decoration: const InputDecoration(
                        hintText: 'Search mobile, name, email...',
                        isDense: true,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  ElevatedButton(
                    onPressed: _loadAuditLogs,
                    style: ElevatedButton.styleFrom(padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12)),
                    child: const Text('Go'),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              DropdownButtonFormField<String>(
                value: _auditEventFilter,
                decoration: const InputDecoration(labelText: 'Event Filter', isDense: true),
                items: const [
                  DropdownMenuItem(value: 'ALL', child: Text('All Events')),
                  DropdownMenuItem(value: 'ACCOUNT_DELETED', child: Text('Account Deleted')),
                  DropdownMenuItem(value: 'USER_CREATED', child: Text('User Created')),
                  DropdownMenuItem(value: 'USER_UPDATED', child: Text('Profile Updated')),
                  DropdownMenuItem(value: 'AGENT_CREATED', child: Text('Agent Created')),
                  DropdownMenuItem(value: 'AGENT_DELETED', child: Text('Agent Deleted')),
                  DropdownMenuItem(value: 'ORDER_CREATED', child: Text('Order Created')),
                  DropdownMenuItem(value: 'PAYOUT_COMPLETED', child: Text('Payout Completed')),
                  DropdownMenuItem(value: 'REPORT_GENERATED', child: Text('Report Sent')),
                ],
                onChanged: (val) {
                  if (val != null) {
                    setState(() => _auditEventFilter = val);
                    _loadAuditLogs();
                  }
                },
              ),
              const SizedBox(height: 12),
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: Colors.grey.shade50,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: Colors.grey.shade200),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text('Delete Logs By:', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700)),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 6,
                      children: [
                        ChoiceChip(
                          label: const Text('Single Date', style: TextStyle(fontSize: 11)),
                          selected: _purgeMode == 'date',
                          onSelected: (_) => setState(() => _purgeMode = 'date'),
                        ),
                        ChoiceChip(
                          label: const Text('Month', style: TextStyle(fontSize: 11)),
                          selected: _purgeMode == 'month',
                          onSelected: (_) => setState(() => _purgeMode = 'month'),
                        ),
                        ChoiceChip(
                          label: const Text('Date Range', style: TextStyle(fontSize: 11)),
                          selected: _purgeMode == 'range',
                          onSelected: (_) => setState(() => _purgeMode = 'range'),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    if (_purgeMode == 'date')
                      OutlinedButton.icon(
                        onPressed: () => _pickDateFor((iso) => _purgeDate = iso),
                        icon: const Icon(Icons.calendar_today_rounded, size: 14),
                        label: Text(_purgeDate.isEmpty ? 'Pick Date' : _purgeDate),
                      ),
                    if (_purgeMode == 'month')
                      OutlinedButton.icon(
                        onPressed: () => _pickDateFor((iso) => _purgeMonth = iso.substring(0, 7)),
                        icon: const Icon(Icons.calendar_month_rounded, size: 14),
                        label: Text(_purgeMonth.isEmpty ? 'Pick Month' : _purgeMonth),
                      ),
                    if (_purgeMode == 'range')
                      Row(
                        children: [
                          Expanded(
                            child: OutlinedButton(
                              onPressed: () => _pickDateFor((iso) => _purgeFrom = iso),
                              child: Text(_purgeFrom.isEmpty ? 'From Date' : _purgeFrom, style: const TextStyle(fontSize: 11)),
                            ),
                          ),
                          const SizedBox(width: 6),
                          Expanded(
                            child: OutlinedButton(
                              onPressed: () => _pickDateFor((iso) => _purgeTo = iso),
                              child: Text(_purgeTo.isEmpty ? 'To Date' : _purgeTo, style: const TextStyle(fontSize: 11)),
                            ),
                          ),
                        ],
                      ),
                    const SizedBox(height: 8),
                    SizedBox(
                      width: double.infinity,
                      child: ElevatedButton.icon(
                        onPressed: _purgeAuditLogs,
                        style: ElevatedButton.styleFrom(backgroundColor: Colors.red.shade600, foregroundColor: Colors.white),
                        icon: const Icon(Icons.delete_outline_rounded, size: 16),
                        label: const Text('Delete Matching Logs', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700)),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              if (_auditLogs.isEmpty)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 16),
                  child: Center(
                    child: Text(
                      _auditLoading ? 'Loading audit logs...' : 'No audit logs found.',
                      style: const TextStyle(fontSize: 12, color: AppTheme.textSecondary),
                    ),
                  ),
                )
              else
                ..._auditLogs.take(25).map((log) {
                  final eventType = log['event_type']?.toString() ?? '';
                  final isDel = eventType.contains('DELETED');
                  return Container(
                    margin: const EdgeInsets.only(bottom: 8),
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: Colors.grey.shade200),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                              decoration: BoxDecoration(
                                color: isDel ? Colors.red.shade50 : Colors.green.shade50,
                                borderRadius: BorderRadius.circular(8),
                              ),
                              child: Text(
                                eventType,
                                style: TextStyle(
                                  fontSize: 10,
                                  fontWeight: FontWeight.w700,
                                  color: isDel ? Colors.red.shade800 : AppTheme.darkGreen,
                                ),
                              ),
                            ),
                            Text(
                              log['source']?.toString() ?? '',
                              style: const TextStyle(fontSize: 10, color: AppTheme.textSecondary),
                            ),
                          ],
                        ),
                        const SizedBox(height: 4),
                        Text(
                          log['summary']?.toString() ?? '',
                          style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: AppTheme.textPrimary),
                        ),
                        if ((log['target_phone']?.toString() ?? '').isNotEmpty ||
                            (log['target_email']?.toString() ?? '').isNotEmpty)
                          Padding(
                            padding: const EdgeInsets.only(top: 3),
                            child: Text(
                              'Mobile: ${log['target_phone'] ?? '-'} \u00B7 Email: ${log['target_email'] ?? '-'}',
                              style: const TextStyle(fontSize: 11, color: AppTheme.textSecondary),
                            ),
                          ),
                      ],
                    ),
                  );
                }),
            ],
          ),
        ),

        const SizedBox(height: 24),
      ],
    );
  }

  Widget _buildDiagRow(String label, String value) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(label, style: const TextStyle(fontSize: 11, color: AppTheme.textSecondary)),
          Text(value, style: const TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: AppTheme.textPrimary)),
        ],
      ),
    );
  }
}
