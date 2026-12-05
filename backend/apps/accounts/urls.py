from django.urls import path
from .views import (
    register_view, login_view, me_view, collection_agents_view,
    agent_detail_view, customers_view, customer_detail_view, delete_account_view,
    change_password_view, admin_reset_customer_password_view,
    otp_send_view, otp_verify_view,
    audit_logs_list_view, audit_logs_purge_view, sync_stamp_view
)

urlpatterns = [
    # Omni-Channel OTP Authentication (Mobile OR Email with Fallback)
    path('otp/send/', otp_send_view, name='auth-otp-send'),
    path('otp/verify/', otp_verify_view, name='auth-otp-verify'),

    path('register/', register_view, name='auth-register'),
    path('login/', login_view, name='auth-login'),
    path('me/', me_view, name='auth-me'),
    path('sync-stamp/', sync_stamp_view, name='auth-sync-stamp'),
    path('change-password/', change_password_view, name='auth-change-password'),
    path('agents/', collection_agents_view, name='auth-agents'),
    path('agents/<int:agent_id>/', agent_detail_view, name='auth-agent-detail'),
    path('agents/<int:user_id>/reset-password/', admin_reset_customer_password_view, name='auth-admin-reset-agent-password-by-id'),
    path('customers/', customers_view, name='auth-customers'),
    path('customers/<int:user_id>/', customer_detail_view, name='auth-customer-detail'),
    path('customers/<int:user_id>/reset-password/', admin_reset_customer_password_view, name='auth-admin-reset-customer-password-by-id'),
    path('customers/reset-password/', admin_reset_customer_password_view, name='auth-admin-reset-customer-password'),
    path('users/reset-password/', admin_reset_customer_password_view, name='auth-admin-reset-user-password'),
    path('delete-account/', delete_account_view, name='auth-delete-account'),
    path('audit-logs/', audit_logs_list_view, name='auth-audit-logs'),
    path('audit-logs/purge/', audit_logs_purge_view, name='auth-audit-logs-purge'),
]