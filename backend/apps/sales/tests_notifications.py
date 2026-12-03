from datetime import timedelta
from unittest.mock import patch
from django.contrib.auth import get_user_model
from django.utils import timezone
from rest_framework import status
from rest_framework.test import APITestCase

from apps.sales.firebase_push import build_fcm_data_payload
from apps.sales.models import DeviceToken, NotificationDeliveryLog, UserNotification, UserNotificationState
from apps.sales.tasks import cleanup_notifications_and_tokens_task, dispatch_notification_push_task
from apps.sales.views import create_system_notification

User = get_user_model()


class NotificationSystemTests(APITestCase):
    def setUp(self):
        self.customer_a = User.objects.create_user(
            username='cust_a', phone='9876543210', email='a@example.com', password='pass1234', role='CUSTOMER'
        )
        self.customer_b = User.objects.create_user(
            username='cust_b', phone='9876500000', email='b@example.com', password='pass1234', role='CUSTOMER'
        )
        self.admin = User.objects.create_user(
            username='admin_u', phone='9000000001', email='admin@example.com', password='pass1234', role='ADMIN', is_staff=True
        )

    def test_v2_fcm_payload_contains_canonical_and_legacy_keys_without_pii(self):
        notif = UserNotification.objects.create(
            recipient=self.customer_a,
            target_audience='ORDER',
            title='Order Update',
            message='Pickup scheduled',
            category='ORDERS',
            redirect_route='/track?code=PHN-1001',
            action_type='VIEW_ORDER',
            priority='HIGH',
        )
        payload = build_fcm_data_payload(notif)
        self.assertEqual(payload['schema_version'], '2')
        self.assertEqual(payload['notification_id'], str(notif.id))
        self.assertEqual(payload['action_type'], 'VIEW_ORDER')
        self.assertEqual(payload['redirect_route'], '/track?code=PHN-1001')
        self.assertEqual(payload['id'], f'remote_{notif.id}')
        self.assertEqual(payload['actionType'], 'VIEW_ORDER')
        self.assertEqual(payload['actionUrl'], '/track?code=PHN-1001')
        self.assertNotIn('9876543210', str(payload))

    def test_guest_cannot_spoof_phone_in_fcm_token_registration(self):
        res = self.client.post(
            '/api/v1/sales/fcm-token/',
            {'token': 'tok-guest-1', 'phone': '9876543210', 'installation_id': 'inst-g1'},
            format='json',
        )
        self.assertEqual(res.status_code, status.HTTP_200_OK)
        tok = DeviceToken.objects.get(token='tok-guest-1')
        self.assertIsNone(tok.user)
        self.assertEqual(tok.phone, '')

    def test_multidevice_installation_rotation_preserves_other_devices(self):
        self.client.force_authenticate(user=self.customer_a)
        self.client.post('/api/v1/sales/fcm-token/', {'token': 'tok-dev1-old', 'installation_id': 'dev-1', 'platform': 'android'}, format='json')
        self.client.post('/api/v1/sales/fcm-token/', {'token': 'tok-dev2', 'installation_id': 'dev-2', 'platform': 'android'}, format='json')
        self.client.post('/api/v1/sales/fcm-token/', {'token': 'tok-dev1-new', 'installation_id': 'dev-1', 'platform': 'android'}, format='json')

        tokens = set(DeviceToken.objects.filter(user=self.customer_a).values_list('token', flat=True))
        self.assertEqual(tokens, {'tok-dev1-new', 'tok-dev2'})

    def test_cross_account_authorization_blocks_other_customer(self):
        notif = UserNotification.objects.create(
            recipient=self.customer_a,
            target_audience='ORDER',
            title='Private Order',
            message='Secret',
            category='ORDERS',
        )
        self.client.force_authenticate(user=self.customer_b)
        res_read = self.client.post(f'/api/v1/sales/notifications/{notif.id}/read/')
        res_dismiss = self.client.post(f'/api/v1/sales/notifications/{notif.id}/dismiss/')
        self.assertEqual(res_read.status_code, status.HTTP_403_FORBIDDEN)
        self.assertEqual(res_dismiss.status_code, status.HTTP_403_FORBIDDEN)

    def test_guest_never_receives_order_or_admin_notifications(self):
        UserNotification.objects.create(recipient=self.customer_a, target_audience='CUSTOMERS', title='Leak', message='Private')
        UserNotification.objects.create(target_audience='ADMINS', title='Admin Only', message='Internal')
        UserNotification.objects.create(target_audience='ALL', title='Public', message='Welcome')

        res = self.client.get('/api/v1/sales/notifications/?phone=9876543210')
        self.assertEqual(res.status_code, status.HTTP_200_OK)
        titles = [item['title'] for item in res.data['results']]
        self.assertEqual(titles, ['Public'])

    def test_normalized_broadcast_read_and_dismiss_state(self):
        broadcast = UserNotification.objects.create(
            target_audience='ALL', title='Promo', message='10% bonus', category='SYSTEM'
        )
        self.client.force_authenticate(user=self.customer_a)
        self.assertEqual(self.client.post(f'/api/v1/sales/notifications/{broadcast.id}/read/').status_code, status.HTTP_200_OK)
        state = UserNotificationState.objects.get(user=self.customer_a, notification=broadcast)
        self.assertTrue(state.is_read)
        self.assertFalse(state.is_dismissed)

        self.assertEqual(self.client.post(f'/api/v1/sales/notifications/{broadcast.id}/dismiss/').status_code, status.HTTP_200_OK)
        state.refresh_from_db()
        self.assertTrue(state.is_dismissed)

        res = self.client.get('/api/v1/sales/notifications/')
        self.assertEqual(res.data['results'], [])

    def test_idempotency_and_cleanup_task(self):
        with self.captureOnCommitCallbacks(execute=False):
            n1 = create_system_notification('Title', 'Msg', idempotency_key='idem-1')
            n2 = create_system_notification('Title', 'Msg', idempotency_key='idem-1')
        self.assertEqual(n1.id, n2.id)

        expired = UserNotification.objects.create(
            target_audience='ALL', title='Expired', message='Old', expires_at=timezone.now() - timedelta(hours=1)
        )
        stale_tok = DeviceToken.objects.create(token='stale-tok', platform='android')
        DeviceToken.objects.filter(pk=stale_tok.pk).update(last_seen_at=timezone.now() - timedelta(days=90))

        summary = cleanup_notifications_and_tokens_task()
        self.assertGreaterEqual(summary['expired_deleted'], 1)
        self.assertGreaterEqual(summary['stale_tokens_deleted'], 1)
        self.assertFalse(UserNotification.objects.filter(pk=expired.id).exists())

    @patch('apps.sales.firebase_push.dispatch_push_sync')
    def test_push_task_skips_if_already_sent_for_idempotency_key(self, mock_dispatch):
        notif = UserNotification.objects.create(target_audience='ALL', title='Hi', message='Body')
        NotificationDeliveryLog.objects.create(
            notification=notif, idempotency_key='k-123', status='SENT', target_count=1, success_count=1
        )
        res = dispatch_notification_push_task(notif.id, 'k-123')
        self.assertTrue(res['skipped'])
        mock_dispatch.assert_not_called()
