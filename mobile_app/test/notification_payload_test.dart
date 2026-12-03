import 'package:flutter_test/flutter_test.dart';
import 'package:recell_1103/services/app_notification_service.dart';

void main() {
  group('AppNotificationService.normalizePayload', () {
    test('parses v2 snake_case FCM payload correctly', () {
      final normalized = AppNotificationService.normalizePayload({
        'schema_version': '2',
        'notification_id': '42',
        'action_type': 'VIEW_ORDER',
        'redirect_route': '/track?code=PHN-2026',
        'sale_code': 'PHN-2026',
        'recipient_id': '7',
        'target_audience': 'ORDER',
        'expires_at': '2030-01-01T00:00:00Z',
      });

      expect(normalized['id'], 'remote_42');
      expect(normalized['actionType'], 'VIEW_ORDER');
      expect(normalized['actionUrl'], '/track?code=PHN-2026');
      expect(normalized['saleCode'], 'PHN-2026');
      expect(normalized['recipientId'], '7');
      expect(normalized['targetAudience'], 'ORDER');
      expect(normalized['expiresAt'], '2030-01-01T00:00:00Z');
    });

    test('parses v1 camelCase in-app payload with backward compatibility', () {
      final normalized = AppNotificationService.normalizePayload({
        'id': 'remote_99',
        'actionType': 'APP_UPDATE',
        'actionUrl': 'https://play.google.com/store/apps/details?id=com.zuno.buyback',
      });

      expect(normalized['id'], 'remote_99');
      expect(normalized['actionType'], 'APP_UPDATE');
      expect(normalized['actionUrl'], 'https://play.google.com/store/apps/details?id=com.zuno.buyback');
    });

    test('falls back to sale_code when redirect_route is empty', () {
      final normalized = AppNotificationService.normalizePayload({
        'notification_id': '105',
        'action_type': 'view_order',
        'sale_code': 'PHN-9001',
      });

      expect(normalized['id'], 'remote_105');
      expect(normalized['actionType'], 'VIEW_ORDER');
      expect(normalized['actionUrl'], 'PHN-9001');
      expect(normalized['saleCode'], 'PHN-9001');
    });
  });
}
