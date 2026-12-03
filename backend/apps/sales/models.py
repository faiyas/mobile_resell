import uuid
from decimal import Decimal
from django.db import models
from django.conf import settings
from apps.catalog.models import StorageVariant
from apps.valuation.models import ConditionOption

class PhoneSale(models.Model):
    STATUS_CHOICES = (
        ('DRAFT', 'Draft'),
        ('SUBMITTED', 'Submitted / Request Received'),
        ('PICKUP_SCHEDULED', 'Pickup Scheduled'),
        ('PICKED_UP', 'Device Picked Up'),
        ('INSPECTION_PENDING', 'Inspection Pending'),
        ('INSPECTION_COMPLETED', 'Inspection Completed'),
        ('FINAL_OFFER_SENT', 'Final Offer Sent to Customer'),
        ('CUSTOMER_ACCEPTED', 'Offer Accepted by Customer'),
        ('CUSTOMER_REJECTED', 'Offer Rejected by Customer'),
        ('OWNERSHIP_TRANSFERRED', 'Ownership Transferred'),
        ('PAYMENT_PENDING', 'Awaiting Payout Authorization'),
        ('PAYMENT_COMPLETED', 'Payment Completed (Paid)'),
        ('PAYMENT_FAILED', 'Payment Failed'),
        ('CANCELLED', 'Cancelled'),
    )

    id = models.UUIDField(primary_key=True, default=uuid.uuid4, editable=False)
    sale_code = models.CharField(max_length=30, unique=True, blank=True)
    
    customer = models.ForeignKey(
        settings.AUTH_USER_MODEL,
        on_delete=models.SET_NULL,
        null=True,
        blank=True,
        related_name='phone_sales'
    )
    customer_name = models.CharField(max_length=150)
    customer_phone = models.CharField(max_length=20, db_index=True)
    alternate_phone = models.CharField(max_length=20, blank=True, default='')
    customer_email = models.EmailField(blank=True, db_index=True)

    # Variant is optional to support 'Others' category custom devices or archived SKUs
    variant = models.ForeignKey(StorageVariant, on_delete=models.SET_NULL, related_name='sales', null=True, blank=True)
    
    # Custom Device Fields (for Others, Tablets, Dead Phones without fixed SKUs)
    is_custom_device = models.BooleanField(default=False)
    custom_device_name = models.CharField(max_length=200, blank=True, default='')
    custom_device_category = models.CharField(max_length=50, blank=True, default='Mobile')
    custom_device_specs = models.TextField(blank=True, default='')
    
    # Consolidated user-entered custom defect notes from all steps
    other_defects_notes = models.TextField(blank=True, default='')

    # Financial valuation - DecimalFields per essential rules
    base_price = models.DecimalField(max_digits=10, decimal_places=2)
    estimated_price = models.DecimalField(max_digits=10, decimal_places=2)
    final_price = models.DecimalField(max_digits=10, decimal_places=2, null=True, blank=True)

    status = models.CharField(max_length=30, choices=STATUS_CHOICES, default='SUBMITTED', db_index=True)

    # Pickup Details
    assigned_agent = models.ForeignKey(
        settings.AUTH_USER_MODEL,
        on_delete=models.SET_NULL,
        null=True,
        blank=True,
        related_name='assigned_pickups'
    )
    pickup_address = models.TextField()
    pickup_city = models.CharField(max_length=100, default='City')
    pickup_pincode = models.CharField(max_length=10)
    pickup_date = models.DateField(null=True, blank=True, db_index=True)
    pickup_slot = models.CharField(max_length=50, blank=True, default='Morning (10:00 AM - 1:00 PM)')

    # Payment Details for Customer receiving funds
    BENEFICIARY_CHOICES = (
        ('UPI', 'UPI ID (Google Pay, PhonePe, Paytm)'),
        ('BANK', 'Direct Bank Transfer (IMPS/NEFT)'),
        ('CASH', 'Cash on Pickup'),
    )
    beneficiary_type = models.CharField(max_length=10, choices=BENEFICIARY_CHOICES, default='UPI')
    beneficiary_name = models.CharField(max_length=150)
    beneficiary_upi_id = models.CharField(max_length=100, blank=True, default='')
    beneficiary_account_no = models.CharField(max_length=50, blank=True, default='')
    beneficiary_ifsc = models.CharField(max_length=20, blank=True, default='')
    cash_handover_otp = models.CharField(max_length=6, blank=True, default='', help_text="In-app 4-digit verification OTP for cash handover")

    # Device verification & physical legal transfer
    imei_number = models.CharField(max_length=30, blank=True, default='')
    customer_handover_signed = models.BooleanField(default=False)
    admin_notes = models.TextField(blank=True, default='')

    created_at = models.DateTimeField(auto_now_add=True, db_index=True)
    updated_at = models.DateTimeField(auto_now=True)

    class Meta:
        ordering = ['-created_at']
        indexes = [
            models.Index(fields=['customer_phone', '-created_at']),
            models.Index(fields=['assigned_agent', 'status']),
            models.Index(fields=['status', '-created_at']),
            models.Index(fields=['pickup_date', 'status']),
        ]

    def save(self, *args, **kwargs):
        if not self.sale_code:
            short_id = str(self.id)[:6].upper()
            self.sale_code = f"PHN-2026-{short_id}"
        # Only generate Cash Handover OTP when Cash on Pickup (COD) is chosen
        if self.beneficiary_type == 'CASH':
            if not self.cash_handover_otp:
                import random
                self.cash_handover_otp = f"{random.randint(1000, 9999)}"
        else:
            self.cash_handover_otp = ''
        super().save(*args, **kwargs)

    def __str__(self):
        device_name = self.custom_device_name if self.is_custom_device else (self.variant.model.name if self.variant else "Custom Device")
        return f"{self.sale_code} - {device_name} ({self.get_status_display()})"

class PhoneSaleConditionAnswer(models.Model):
    sale = models.ForeignKey(PhoneSale, on_delete=models.CASCADE, related_name='answers')
    option = models.ForeignKey(ConditionOption, on_delete=models.SET_NULL, null=True, blank=True)
    step_name = models.CharField(max_length=150, blank=True, default='')
    custom_text = models.CharField(max_length=500, blank=True, default='')
    deduction_applied = models.DecimalField(max_digits=10, decimal_places=2, default=0.00)

    class Meta:
        ordering = ['id']

    def __str__(self):
        title = self.option.title if self.option else (self.step_name or "Custom Note")
        return f"{self.sale.sale_code} - {title} (-₹{self.deduction_applied})"

class UserNotification(models.Model):
    AUDIENCE_CHOICES = (
        ('ALL', 'All Users'),
        ('CUSTOMERS', 'Customers Only'),
        ('AGENTS', 'Field Agents Only'),
        ('ADMINS', 'Admins & Staff Only'),
        ('ORDER', 'Specific Order/User'),
    )
    CATEGORY_CHOICES = (
        ('ORDERS', 'Order Milestones'),
        ('PAYOUTS', 'Payouts & Cash Handover'),
        ('SYSTEM', 'System & Announcements'),
    )

    recipient = models.ForeignKey(
        settings.AUTH_USER_MODEL,
        on_delete=models.CASCADE,
        null=True,
        blank=True,
        related_name='notifications'
    )
    target_audience = models.CharField(max_length=20, choices=AUDIENCE_CHOICES, default='ORDER', db_index=True)
    title = models.CharField(max_length=200)
    message = models.TextField()
    category = models.CharField(max_length=20, choices=CATEGORY_CHOICES, default='ORDERS')
    related_order = models.ForeignKey(
        PhoneSale,
        on_delete=models.SET_NULL,
        null=True,
        blank=True,
        related_name='notifications'
    )
    redirect_route = models.CharField(max_length=255, blank=True, default='')
    action_type = models.CharField(max_length=50, blank=True, default='')
    priority = models.CharField(
        max_length=10,
        choices=(('NORMAL', 'Normal'), ('HIGH', 'High')),
        default='NORMAL',
    )
    expires_at = models.DateTimeField(null=True, blank=True, db_index=True)
    idempotency_key = models.CharField(max_length=128, null=True, blank=True, unique=True)
    is_read = models.BooleanField(default=False)
    is_dismissed = models.BooleanField(default=False)
    read_by_user_ids = models.JSONField(default=list, blank=True)
    dismissed_by_user_ids = models.JSONField(default=list, blank=True)
    created_at = models.DateTimeField(auto_now_add=True, db_index=True)
    updated_at = models.DateTimeField(auto_now=True, db_index=True)

    class Meta:
        ordering = ['-created_at']
        indexes = [
            models.Index(fields=['recipient', 'is_read', '-created_at']),
            models.Index(fields=['target_audience', '-created_at']),
            models.Index(fields=['recipient', 'is_dismissed', '-created_at']),
            models.Index(fields=['target_audience', 'is_dismissed', '-created_at']),
        ]

    def __str__(self):
        return f"[{self.category}] {self.title} -> {self.recipient or self.target_audience}"


class UserNotificationState(models.Model):
    """Sparse per-user read/dismiss state for broadcast and shared notifications."""
    user = models.ForeignKey(
        settings.AUTH_USER_MODEL,
        on_delete=models.CASCADE,
        related_name='notification_states',
    )
    notification = models.ForeignKey(
        UserNotification,
        on_delete=models.CASCADE,
        related_name='user_states',
    )
    is_read = models.BooleanField(default=False)
    read_at = models.DateTimeField(null=True, blank=True)
    is_dismissed = models.BooleanField(default=False, db_index=True)
    dismissed_at = models.DateTimeField(null=True, blank=True)

    class Meta:
        constraints = [
            models.UniqueConstraint(fields=['user', 'notification'], name='uniq_user_notification_state'),
        ]
        indexes = [
            models.Index(fields=['user', 'is_dismissed']),
            models.Index(fields=['notification', 'is_read']),
        ]

    def __str__(self):
        return f"User {self.user_id} -> Notif {self.notification_id} (read={self.is_read}, dismissed={self.is_dismissed})"


class NotificationDeliveryLog(models.Model):
    """Structured FCM delivery audit & metrics (zero PII)."""
    STATUS_CHOICES = (
        ('QUEUED', 'Queued'),
        ('SENT', 'Sent'),
        ('PARTIAL', 'Partial'),
        ('FAILED', 'Failed'),
        ('SKIPPED', 'Skipped'),
    )
    notification = models.ForeignKey(
        UserNotification,
        on_delete=models.CASCADE,
        related_name='delivery_logs',
    )
    idempotency_key = models.CharField(max_length=128, blank=True, default='', db_index=True)
    status = models.CharField(max_length=16, choices=STATUS_CHOICES, default='QUEUED', db_index=True)
    target_count = models.PositiveIntegerField(default=0)
    success_count = models.PositiveIntegerField(default=0)
    failure_count = models.PositiveIntegerField(default=0)
    attempt = models.PositiveSmallIntegerField(default=1)
    error_summary = models.CharField(max_length=255, blank=True, default='')
    duration_ms = models.PositiveIntegerField(default=0)
    created_at = models.DateTimeField(auto_now_add=True, db_index=True)

    class Meta:
        ordering = ['-created_at']


class DeviceToken(models.Model):
    user = models.ForeignKey(
        settings.AUTH_USER_MODEL,
        on_delete=models.CASCADE,
        null=True,
        blank=True,
        related_name='device_tokens',
    )
    phone = models.CharField(max_length=20, blank=True, default='', db_index=True)
    installation_id = models.CharField(max_length=64, blank=True, default='', db_index=True)
    token = models.CharField(max_length=512, unique=True)
    platform = models.CharField(max_length=20, default='android')
    app_version = models.CharField(max_length=32, blank=True, default='')
    enabled_categories = models.JSONField(default=list, blank=True)
    is_enabled = models.BooleanField(default=True, db_index=True)
    last_seen_at = models.DateTimeField(auto_now=True, db_index=True)
    created_at = models.DateTimeField(auto_now_add=True)
    updated_at = models.DateTimeField(auto_now=True)

    class Meta:
        ordering = ['-updated_at']
        indexes = [
            models.Index(fields=['user', 'installation_id']),
        ]

    def __str__(self):
        owner = getattr(self.user, 'phone', None) or self.phone or 'guest'
        state = 'ON' if self.is_enabled else 'OFF'
        return f"{owner} ({self.platform}) [{state}]"
