import 'dart:async';
import 'dart:math';
import 'package:flutter/widgets.dart';
import 'api_service.dart';

/// Singleton 15-second silent live sync coordinator for Customer, Agent & Admin.
/// Checks `/auth/sync-stamp/` only while the app is in foreground and emits
/// changed domain keys ('orders', 'inspections', 'payouts', 'profile', 'catalog', 'notif').
class LiveSyncService with WidgetsBindingObserver {
  static final LiveSyncService _instance = LiveSyncService._internal();
  factory LiveSyncService() => _instance;
  LiveSyncService._internal();

  final ApiService _api = ApiService();
  final StreamController<Set<String>> _controller = StreamController<Set<String>>.broadcast();
  final Random _rng = Random();

  Stream<Set<String>> get stream => _controller.stream;

  Timer? _timer;
  bool _started = false;
  bool _inFlight = false;
  bool _isForeground = true;
  Map<String, dynamic>? _lastStamps;

  void start() {
    if (!_started) {
      _started = true;
      WidgetsBinding.instance.addObserver(this);
    }
    _scheduleNext();
  }

  void stop() {
    _timer?.cancel();
    _timer = null;
    if (_started) {
      WidgetsBinding.instance.removeObserver(this);
      _started = false;
    }
    _lastStamps = null;
  }

  void reset() {
    _lastStamps = null;
  }

  void _scheduleNext() {
    _timer?.cancel();
    if (!_started || !_isForeground) return;
    final jitterMs = _rng.nextInt(1500);
    _timer = Timer(Duration(milliseconds: 15000 + jitterMs), () async {
      await checkNow();
      _scheduleNext();
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _isForeground = true;
      checkNow();
      _scheduleNext();
    } else if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.inactive ||
        state == AppLifecycleState.detached) {
      _isForeground = false;
      _timer?.cancel();
      _timer = null;
    }
  }

  Future<void> checkNow() async {
    if (_inFlight || !_isForeground || !_api.isLoggedIn) return;
    _inFlight = true;
    try {
      final stamps = await _api.getSyncStamp();
      if (stamps == null) return;

      if (_lastStamps != null) {
        final changed = <String>{};
        if (stamps['catalog_v'] != _lastStamps!['catalog_v']) changed.add('catalog');
        if (stamps['orders_v'] != _lastStamps!['orders_v']) changed.add('orders');
        if (stamps['inspections_v'] != _lastStamps!['inspections_v']) changed.add('inspections');
        if (stamps['payouts_v'] != _lastStamps!['payouts_v']) changed.add('payouts');
        if (stamps['profile_v'] != _lastStamps!['profile_v']) changed.add('profile');
        if (stamps['notif_v'] != _lastStamps!['notif_v']) changed.add('notif');

        if (changed.isNotEmpty && !_controller.isClosed) {
          _controller.add(changed);
        }
      }
      _lastStamps = stamps;
    } catch (_) {
      // Silent background sync: ignore transient network errors
    } finally {
      _inFlight = false;
    }
  }
}
