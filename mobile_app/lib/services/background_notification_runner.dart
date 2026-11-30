import 'package:flutter/material.dart';
import 'api_service.dart';
import 'app_notification_service.dart';

class BackgroundNotificationRunner {
  static final BackgroundNotificationRunner _instance = BackgroundNotificationRunner._internal();
  factory BackgroundNotificationRunner() => _instance;
  BackgroundNotificationRunner._internal();

  bool _started = false;

  /// On-demand sync on app boot / resume (no continuous background polling)
  Future<void> start() async {
    if (_started) return;
    _started = true;
    await AppNotificationService().init();
    Future.delayed(const Duration(seconds: 2), () => runBackgroundSyncCycle());
  }

  void stop() {
    _started = false;
  }

  static Future<void> runBackgroundSyncCycle() async {
    try {
      // 1. Sync remote notifications first (also updates global notificationsEnabled flag & prevents local duplicates)
      await AppNotificationService().syncRemoteNotifications();
      if (!AppNotificationService().notificationsEnabled) return;

      // 2. Check for order status changes if logged in
      final api = ApiService();
      if (api.currentUser != null) {
        final sales = await api.getSales();
        if (sales.isNotEmpty) {
          final isAgent = api.currentUser?.isAgent == true;
          await AppNotificationService().syncOrderNotifications(sales, isAgent: isAgent);
        }
      }
    } catch (e) {
      debugPrint('Notification sync cycle: $e');
    }
  }
}
