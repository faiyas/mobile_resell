import 'dart:async';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../models/models.dart';
import 'api_service.dart';

@pragma('vm:entry-point')
Future<void> firebaseMessagingBackgroundHandler(RemoteMessage message) async {
  try {
    await Firebase.initializeApp();
  } catch (_) {}
}

enum NotificationCategory {
  all,
  orders,
  payouts,
  system,
}

class AppNotificationItem {
  final String id;
  final String title;
  final String body;
  final String category; // 'ORDERS', 'PAYOUTS', 'SYSTEM'
  final DateTime timestamp;
  bool isRead;
  final String? actionUrl;
  final String? actionType; // 'APP_UPDATE', 'VIEW_ORDER', 'NONE'

  AppNotificationItem({
    required this.id,
    required this.title,
    required this.body,
    required this.category,
    required this.timestamp,
    this.isRead = false,
    this.actionUrl,
    this.actionType,
  });
}

class AppNotificationService extends ChangeNotifier {
  static final AppNotificationService _instance = AppNotificationService._internal();
  factory AppNotificationService() => _instance;
  AppNotificationService._internal();

  static final ValueNotifier<Map<String, dynamic>?> tapPayloadNotifier =
      ValueNotifier<Map<String, dynamic>?>(null);

  /// Normalizes both v1 camelCase and v2 snake_case FCM/in-app tap payloads.
  static Map<String, String> normalizePayload(Map<String, dynamic> raw) {
    final rawId = (raw['id'] ?? raw['notification_id'] ?? '').toString().trim();
    final normalizedId = rawId.isEmpty
        ? ''
        : (rawId.startsWith('remote_') ? rawId : 'remote_$rawId');
    final actionType = (raw['actionType'] ?? raw['action_type'] ?? '').toString().trim().toUpperCase();
    final actionUrl = (raw['actionUrl'] ?? raw['redirect_route'] ?? raw['sale_code'] ?? '').toString().trim();
    final saleCode = (raw['sale_code'] ?? '').toString().trim();
    final recipientId = (raw['recipient_id'] ?? '').toString().trim();
    final targetAudience = (raw['target_audience'] ?? '').toString().trim().toUpperCase();
    final expiresAt = (raw['expires_at'] ?? '').toString().trim();
    return {
      'id': normalizedId,
      'actionType': actionType,
      'actionUrl': actionUrl,
      'saleCode': saleCode,
      'recipientId': recipientId,
      'targetAudience': targetAudience,
      'expiresAt': expiresAt,
    };
  }

  // Strictly in-memory live list from server (zero local storage)
  List<AppNotificationItem> _notifications = [];
  final Set<String> _sessionDismissedIds = {};
  bool _initialized = false;
  bool _notificationsEnabled = true;
  bool _syncingRemote = false;
  bool _isForeground = true;
  Timer? _pollTimer;

  List<AppNotificationItem> get notifications =>
      _notificationsEnabled ? List.unmodifiable(_notifications) : const [];

  bool get notificationsEnabled => _notificationsEnabled;

  int get unreadCount =>
      _notificationsEnabled ? _notifications.where((n) => !n.isRead).length : 0;

  Future<void> setNotificationsEnabled(bool enabled) async {
    _notificationsEnabled = enabled;
    if (!enabled) {
      _notifications = [];
    }
    notifyListeners();
    await syncFcmToken();
    if (enabled) {
      syncRemoteNotifications();
    }
  }

  Future<void> init() async {
    if (_initialized) return;
    try {
      // Purge any legacy local notification storage left by older app versions
      final prefs = await SharedPreferences.getInstance();
      for (final legacyKey in const [
        'ZUNO_in_app_notifications_v1',
        'ZUNO_dismissed_notif_ids_v1',
        'ZUNO_fcm_shown_ids_v1',
        'ZUNO_order_status_snapshot_v1',
        'ZUNO_notifications_enabled_v1',
      ]) {
        await prefs.remove(legacyKey);
      }
    } catch (_) {}
    await ApiService.loadCachedBillingEnabled();
    await _initFirebaseMessaging();
    _initialized = true;
    _startPeriodicSync();
    notifyListeners();
    syncRemoteNotifications();
  }

  void _startPeriodicSync() {
    _pollTimer?.cancel();
    if (!_isForeground) return;
    // Adaptive foreground fallback polling (FCM onMessage handles instant foreground pushes)
    _pollTimer = Timer.periodic(const Duration(seconds: 120), (_) {
      if (_isForeground) {
        syncRemoteNotifications();
      }
    });
  }

  void setForegroundState(bool isForeground) {
    if (_isForeground == isForeground) return;
    _isForeground = isForeground;
    if (isForeground) {
      _startPeriodicSync();
      syncRemoteNotifications();
    } else {
      _pollTimer?.cancel();
      _pollTimer = null;
    }
  }

  Future<void> _initFirebaseMessaging() async {
    try {
      final messaging = FirebaseMessaging.instance;
      final settings = await messaging.requestPermission(
        alert: true,
        badge: true,
        sound: true,
      );
      if (settings.authorizationStatus == AuthorizationStatus.denied) {
        _notificationsEnabled = false;
      }

      await syncFcmToken();

      messaging.onTokenRefresh.listen((newToken) {
        syncFcmToken(overrideToken: newToken);
      });

      // Foreground FCM message -> refresh in-app Notification Center live from server
      FirebaseMessaging.onMessage.listen((RemoteMessage message) {
        if (!_notificationsEnabled) return;
        syncRemoteNotifications();
      });

      // Tapped from background
      FirebaseMessaging.onMessageOpenedApp.listen((RemoteMessage message) {
        if (message.data.isNotEmpty) {
          tapPayloadNotifier.value = Map<String, dynamic>.from(message.data);
        }
      });

      // Tapped from terminated/closed state
      final initialMessage = await messaging.getInitialMessage();
      if (initialMessage != null && initialMessage.data.isNotEmpty) {
        Future.delayed(const Duration(milliseconds: 800), () {
          tapPayloadNotifier.value = Map<String, dynamic>.from(initialMessage.data);
        });
      }
    } catch (e) {
      debugPrint('FCM init error: $e');
    }
  }

  Future<void> syncFcmToken({String? overrideToken}) async {
    try {
      final token = overrideToken ?? await FirebaseMessaging.instance.getToken();
      if (token == null || token.trim().isEmpty) return;
      final settings = await FirebaseMessaging.instance.getNotificationSettings();
      final osAllowed = settings.authorizationStatus != AuthorizationStatus.denied;
      await ApiService().registerFcmToken(
        token,
        isEnabled: _notificationsEnabled && osAllowed,
      );
    } catch (e) {
      debugPrint('syncFcmToken error: $e');
    }
  }

  Future<void> clearFcmTokenOnLogout() async {
    _notifications = [];
    notifyListeners();
    try {
      final token = await FirebaseMessaging.instance.getToken();
      if (token != null && token.trim().isEmpty == false) {
        await ApiService().unregisterFcmToken(token);
      }
      await FirebaseMessaging.instance.deleteToken();
    } catch (_) {}
  }

  Future<void> markAsRead(String id) async {
    for (var n in _notifications) {
      if (n.id == id) {
        n.isRead = true;
        break;
      }
    }
    notifyListeners();
    if (id.startsWith('remote_')) {
      final remoteId = int.tryParse(id.substring(7));
      if (remoteId != null) {
        ApiService().markNotificationRead(remoteId);
      }
    }
  }

  Future<void> markAllAsRead() async {
    for (var n in _notifications) {
      n.isRead = true;
    }
    notifyListeners();
    ApiService().markAllNotificationsRead();
  }

  Future<void> removeNotification(String id) => dismissNotification(id);

  Future<void> dismissNotification(String id) async {
    _sessionDismissedIds.add(id);
    _notifications.removeWhere((n) => n.id == id);
    notifyListeners();
    if (id.startsWith('remote_')) {
      final remoteId = int.tryParse(id.substring(7));
      if (remoteId != null) {
        await ApiService().dismissNotification(remoteId);
      }
    }
  }

  Future<void> restoreNotification(AppNotificationItem item, int index) async {
    _sessionDismissedIds.remove(item.id);
    if (index >= 0 && index <= _notifications.length) {
      _notifications.insert(index, item);
    } else {
      _notifications.add(item);
    }
    notifyListeners();
  }

  Future<void> clearAll() async {
    for (final n in _notifications) {
      _sessionDismissedIds.add(n.id);
    }
    _notifications.clear();
    notifyListeners();
    await ApiService().clearAllNotifications();
  }

  /// Syncs notifications live from server into memory (no local storage, no local OS popups)
  Future<void> syncRemoteNotifications() async {
    if (!_initialized) {
      await init();
      return;
    }
    if (_syncingRemote) return;
    _syncingRemote = true;
    try {
      final res = await ApiService().getNotifications();
      if (res.containsKey('billing_enabled')) {
        await ApiService.setBillingEnabled(res['billing_enabled'] != false);
      }
      final remoteEnabled = res['notifications_enabled'] != false;
      if (!remoteEnabled) {
        if (_notificationsEnabled || _notifications.isNotEmpty) {
          await setNotificationsEnabled(false);
        }
        return;
      }
      if (!_notificationsEnabled) {
        _notificationsEnabled = true;
        notifyListeners();
        syncFcmToken();
      }
      final results = res['results'];
      if (results is List) {
        final List<AppNotificationItem> fresh = [];
        for (var item in results) {
          if (item is! Map) continue;
          final idNum = item['id'];
          final remoteKey = 'remote_$idNum';
          if (_sessionDismissedIds.contains(remoteKey)) continue;
          final parsedTime = item['created_at'] != null
              ? (DateTime.tryParse(item['created_at'].toString()) ?? DateTime.now())
              : DateTime.now();
          fresh.add(AppNotificationItem(
            id: 'remote_$idNum',
            title: item['title']?.toString() ?? 'Notification',
            body: item['message']?.toString() ?? '',
            category: item['category']?.toString() ?? 'SYSTEM',
            timestamp: parsedTime,
            isRead: item['is_read'] == true,
            actionUrl: item['redirect_route']?.toString(),
            actionType: item['action_type']?.toString(),
          ));
        }
        fresh.sort((a, b) => b.timestamp.compareTo(a.timestamp));
        _notifications = fresh;
        notifyListeners();
      }
    } catch (e) {
      debugPrint('Error syncing remote notifications: $e');
    } finally {
      _syncingRemote = false;
    }
  }
}
