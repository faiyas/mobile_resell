from django.urls import path
from .views import (
    categories_list_view, category_detail_view,
    brands_list_view, brand_detail_view, 
    series_list_view, series_detail_view,
    models_list_view, model_detail_view, 
    variants_list_create_view, variant_detail_view,
    cms_sections_view, system_settings_view, business_settings_view,
    catalog_bulk_delete_view, catalog_sync_bundle_view,
    catalog_stats_view, catalog_versions_view,
    dev_smtp_unlock_view, dev_smtp_save_view, dev_smtp_test_view,
    dev_sms_save_view, dev_sms_test_view, dev_notifications_toggle_view,
    dev_billing_toggle_view,
    dev_ai_status_view, dev_ai_save_view, dev_ai_test_view,
    dev_ai_check_image_view, dev_ai_suggest_price_view,
    dev_ai_bulk_suggest_prices_view, dev_ai_bulk_apply_prices_view,
)

urlpatterns = [
    # Device Categories (Mobile, Tablet, Laptop, Watch, Dead Phone, Other)
    path('categories/', categories_list_view, name='catalog-categories'),
    path('categories/<int:pk>/', category_detail_view, name='catalog-category-detail'),

    # Brands
    path('brands/', brands_list_view, name='catalog-brands'),
    path('brands/<int:pk>/', brand_detail_view, name='catalog-brand-detail'),

    # Series
    path('series/', series_list_view, name='catalog-series'),
    path('series/<int:pk>/', series_detail_view, name='catalog-series-detail'),

    # Models
    path('models/', models_list_view, name='catalog-models'),
    path('models/<int:pk>/', model_detail_view, name='catalog-model-detail'),

    # Variants & Base Prices
    path('variants/', variants_list_create_view, name='catalog-variants'),
    path('variants/<int:pk>/', variant_detail_view, name='catalog-variant-detail'),

    # Dynamic CMS Home Sections
    path('cms/sections/', cms_sections_view, name='catalog-cms-sections'),

    # System Operational Settings
    path('settings/', system_settings_view, name='catalog-system-settings'),
    path('business-settings/', business_settings_view, name='catalog-business-settings'),

    # Fast Admin Sidebar Counts & Stats
    path('stats/', catalog_stats_view, name='catalog-stats'),
    path('versions/', catalog_versions_view, name='catalog-versions'),

    # Bulk Delete & Mobile Offline Sync Bundle
    path('bulk-delete/', catalog_bulk_delete_view, name='catalog-bulk-delete'),
    path('sync-bundle/', catalog_sync_bundle_view, name='catalog-sync-bundle'),

    # Developer Option SMTP & SMS Settings (PIN Protected)
    path('dev-smtp/unlock/', dev_smtp_unlock_view, name='catalog-dev-smtp-unlock'),
    path('dev-smtp/save/', dev_smtp_save_view, name='catalog-dev-smtp-save'),
    path('dev-smtp/test/', dev_smtp_test_view, name='catalog-dev-smtp-test'),
    path('dev-sms/save/', dev_sms_save_view, name='catalog-dev-sms-save'),
    path('dev-sms/test/', dev_sms_test_view, name='catalog-dev-sms-test'),
    path('dev-notifications/toggle/', dev_notifications_toggle_view, name='catalog-dev-notifications-toggle'),
    path('dev-billing/toggle/', dev_billing_toggle_view, name='catalog-dev-billing-toggle'),

    # Developer Option AI Settings & Admin AI Helpers
    path('dev-ai/status/', dev_ai_status_view, name='catalog-dev-ai-status'),
    path('dev-ai/save/', dev_ai_save_view, name='catalog-dev-ai-save'),
    path('dev-ai/test/', dev_ai_test_view, name='catalog-dev-ai-test'),
    path('dev-ai/check-image/', dev_ai_check_image_view, name='catalog-dev-ai-check-image'),
    path('dev-ai/suggest-price/', dev_ai_suggest_price_view, name='catalog-dev-ai-suggest-price'),
    path('dev-ai/bulk-suggest-prices/', dev_ai_bulk_suggest_prices_view, name='catalog-dev-ai-bulk-suggest-prices'),
    path('dev-ai/bulk-apply-prices/', dev_ai_bulk_apply_prices_view, name='catalog-dev-ai-bulk-apply-prices'),
]
