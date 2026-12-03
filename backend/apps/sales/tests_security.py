from django.contrib.auth import get_user_model
from rest_framework import status
from rest_framework.test import APITestCase

User = get_user_model()


class SecurityHardeningTests(APITestCase):
    def setUp(self):
        self.customer = User.objects.create_user(
            phone='9876543211', email='sec@example.com', password='pass1234', role='CUSTOMER'
        )

    def test_api_responses_include_no_store_cache_headers_and_nosniff(self):
        res = self.client.get('/api/v1/sales/notifications/')
        self.assertEqual(res.status_code, status.HTTP_200_OK)
        self.assertIn('no-store', res.headers.get('Cache-Control', ''))
        self.assertEqual(res.headers.get('Pragma'), 'no-cache')
        self.assertEqual(res.headers.get('X-Content-Type-Options'), 'nosniff')
        self.assertEqual(res.headers.get('X-Frame-Options'), 'DENY')
        # HSTS is owned by nginx so Django must not emit a duplicate Strict-Transport-Security header
        self.assertNotIn('Strict-Transport-Security', res.headers)

    def test_public_catalog_allowlist_cache_vs_authenticated_no_store(self):
        pub_res = self.client.get('/api/v1/catalog/categories/')
        self.assertEqual(pub_res.status_code, status.HTTP_200_OK)
        self.assertIn('public', pub_res.headers.get('Cache-Control', ''))
        self.assertIn('stale-while-revalidate', pub_res.headers.get('Cache-Control', ''))

        # Authenticated request to the same public catalog endpoint must NOT be publicly cached
        auth_res = self.client.get('/api/v1/catalog/categories/', HTTP_AUTHORIZATION='Bearer dummy-token')
        self.assertIn('no-store', auth_res.headers.get('Cache-Control', ''))

    def test_unauthenticated_cannot_access_protected_admin_metrics_or_sales(self):
        self.assertIn(self.client.get('/api/v1/sales/notifications/metrics/').status_code, [401, 403])
        self.assertIn(self.client.get('/api/v1/sales/admin-search/?q=test').status_code, [401, 403])

    def test_customer_cannot_broadcast_or_view_admin_metrics(self):
        self.client.force_authenticate(user=self.customer)
        res_broadcast = self.client.post(
            '/api/v1/sales/notifications/',
            {'title': 'Hack', 'message': 'Nope', 'target_audience': 'ALL'},
            format='json',
        )
        res_metrics = self.client.get('/api/v1/sales/notifications/metrics/')
        self.assertEqual(res_broadcast.status_code, status.HTTP_403_FORBIDDEN)
        self.assertEqual(res_metrics.status_code, status.HTTP_403_FORBIDDEN)
