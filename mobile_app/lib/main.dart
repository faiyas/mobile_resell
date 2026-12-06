import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';
import 'config/theme.dart';
import 'screens/orders/track_order_screen.dart';
import 'screens/splash_screen.dart';
import 'services/api_service.dart';
import 'services/app_notification_service.dart';
import 'services/app_update_service.dart';
import 'widgets/notification_center_sheet.dart';
import 'widgets/server_unavailable_sheet.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  try {
    await Firebase.initializeApp();
    FirebaseMessaging.onBackgroundMessage(firebaseMessagingBackgroundHandler);
  } catch (e) {
    debugPrint('Firebase init error: $e');
  }
  await ApiService().init();
  await AppNotificationService().init();
  runApp(const RecellApp());
}

class RecellApp extends StatefulWidget {
  const RecellApp({super.key});
  static final GlobalKey<NavigatorState> navigatorKey = GlobalKey<NavigatorState>();

  @override
  State<RecellApp> createState() => _RecellAppState();
}

class _RecellAppState extends State<RecellApp> with WidgetsBindingObserver {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    AppUpdateService.availableUpdateNotifier.addListener(_onUpdateAvailable);
    AppNotificationService.tapPayloadNotifier.addListener(_onNotificationTapped);
    ApiService.serverUnavailableNotifier.addListener(_onServerUnavailable);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (AppNotificationService.tapPayloadNotifier.value != null) {
        _onNotificationTapped();
      }
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    AppUpdateService.availableUpdateNotifier.removeListener(_onUpdateAvailable);
    AppNotificationService.tapPayloadNotifier.removeListener(_onNotificationTapped);
    ApiService.serverUnavailableNotifier.removeListener(_onServerUnavailable);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      AppNotificationService().setForegroundState(true);
    } else if (state == AppLifecycleState.paused || state == AppLifecycleState.detached) {
      AppNotificationService().setForegroundState(false);
    }
  }

  void _onServerUnavailable() {
    final tag = ApiService.serverUnavailableNotifier.value;
    final ctx = RecellApp.navigatorKey.currentContext;
    if (tag != null && ctx != null) {
      ApiService.serverUnavailableNotifier.value = null;
      ServerUnavailableSheet.show(ctx, contextTag: tag);
    }
  }

  void _onUpdateAvailable() {
    final info = AppUpdateService.availableUpdateNotifier.value;
    final ctx = RecellApp.navigatorKey.currentContext;
    if (info != null && info.isUpdateAvailable && ctx != null) {
      AppUpdateService.showUpdateDialog(ctx, info);
      AppUpdateService.availableUpdateNotifier.value = null;
    }
  }

  Future<void> _onNotificationTapped() async {
    final rawPayload = AppNotificationService.tapPayloadNotifier.value;
    if (rawPayload == null) return;
    AppNotificationService.tapPayloadNotifier.value = null;

    final payload = AppNotificationService.normalizePayload(rawPayload);
    final notifId = payload['id'] ?? '';
    final actionType = payload['actionType'] ?? '';
    final actionUrl = payload['actionUrl'] ?? '';
    final saleCode = payload['saleCode'] ?? '';
    final recipientId = payload['recipientId'] ?? '';
    final expiresAtRaw = payload['expiresAt'] ?? '';

    final ctx = RecellApp.navigatorKey.currentContext;
    final nav = RecellApp.navigatorKey.currentState;
    if (ctx == null || nav == null) return;

    // Ensure auth state is hydrated on cold start before ownership/read checks
    if (!ApiService().isAuthenticated) {
      await ApiService().init();
    }

    if (notifId.isNotEmpty) {
      AppNotificationService().markAsRead(notifId);
    }

    if (expiresAtRaw.isNotEmpty) {
      final exp = DateTime.tryParse(expiresAtRaw);
      if (exp != null && exp.isBefore(DateTime.now())) {
        NotificationCenterSheet.show(ctx);
        return;
      }
    }

    if (actionType == 'APP_UPDATE') {
      final info = await AppUpdateService().checkForUpdate();
      if (info.isUpdateAvailable && RecellApp.navigatorKey.currentContext != null) {
        AppUpdateService.showUpdateDialog(RecellApp.navigatorKey.currentContext!, info);
        return;
      }
      if (actionUrl.startsWith('https://') || actionUrl.startsWith('http://')) {
        final uri = Uri.tryParse(actionUrl);
        if (uri != null && await canLaunchUrl(uri)) {
          await launchUrl(uri, mode: LaunchMode.externalApplication);
        }
      }
      return;
    }

    if (actionType == 'VIEW_ORDER' || actionUrl.contains('/track') || actionUrl.startsWith('PHN-') || saleCode.isNotEmpty) {
      // Ownership & auth guard before opening protected order screen
      final api = ApiService();
      final currentUser = api.currentUser;
      final isAdmin = currentUser?.role == 'ADMIN' || currentUser?.role == 'SUPER_ADMIN';
      if (!api.isAuthenticated || (recipientId.isNotEmpty && !isAdmin && currentUser?.id.toString() != recipientId)) {
        NotificationCenterSheet.show(ctx);
        return;
      }

      String code = saleCode;
      if (code.isEmpty && actionUrl.contains('code=')) {
        code = Uri.tryParse(actionUrl)?.queryParameters['code'] ?? '';
      }
      if (code.isEmpty) {
        final match = RegExp(r'PHN-[A-Z0-9-]+', caseSensitive: false).firstMatch(actionUrl);
        code = match?.group(0) ?? actionUrl;
      }
      nav.push(MaterialPageRoute(builder: (_) => TrackOrderScreen(initialSaleCode: code.isNotEmpty ? code : null)));
      return;
    }

    if (actionUrl.startsWith('https://') || actionUrl.startsWith('http://')) {
      final uri = Uri.tryParse(actionUrl);
      if (uri != null && await canLaunchUrl(uri)) {
        await launchUrl(uri, mode: LaunchMode.externalApplication);
        return;
      }
    }

    NotificationCenterSheet.show(ctx);
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      navigatorKey: RecellApp.navigatorKey,
      title: 'ZUNO',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.themeFor(context),
      home: const SplashScreen(),
    );
  }
}
