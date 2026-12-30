from django.db import models
from django.conf import settings
from apps.catalog.models import PhoneModel, StorageVariant, DeviceCategory

class ConditionCategory(models.Model):
    SELECTION_CHOICES = (
        ('SINGLE', 'Single Selection (Card)'),
        ('MULTIPLE', 'Multiple Selection'),
        ('RADIO', 'Radio List'),
        ('ACCESSORY', 'Accessory Checklist'),
        ('WARRANTY', 'Warranty Gate'),
    )
    device_category = models.ForeignKey(DeviceCategory, on_delete=models.CASCADE, related_name='question_steps', null=True, blank=True)
    brand = models.ForeignKey('catalog.Brand', on_delete=models.CASCADE, related_name='brand_condition_steps', null=True, blank=True, help_text="Specific brand (e.g. Apple) or null for all brands")
    step_number = models.PositiveIntegerField(default=1, help_text="Step number in the questionnaire (e.g. 1 to 11)")
    name = models.CharField(max_length=100) # e.g. Display Glass Condition, Functional Faults
    subtitle = models.CharField(max_length=255, blank=True, default='') # e.g. "Choose the display glass condition of your device"
    selection_type = models.CharField(max_length=20, choices=SELECTION_CHOICES, default='SINGLE')
    pro_tip = models.CharField(max_length=255, blank=True, default='') # e.g. "Check your screen under bright light and from different angles"
    icon_name = models.CharField(max_length=50, default='Smartphone', help_text="Lucide icon name")
    image_base64 = models.TextField(blank=True, default='', help_text="Base64 encoded icon or illustration for category")
    is_mandatory = models.BooleanField(default=True, help_text="If True, customer cannot proceed without selecting an option in this step")
    display_order = models.PositiveIntegerField(default=0)
    is_active = models.BooleanField(default=True)
    show_if_triage = models.JSONField(
        default=dict, blank=True,
        help_text="Web-only: dict of {TRIAGE_CODE: 'YES'|'NO'} required to show this step"
    )
    hide_if_codes = models.JSONField(
        default=list, blank=True,
        help_text="Web-only: list of option codes that hide this step when selected"
    )

    class Meta:
        ordering = ['step_number', 'display_order']

    def __str__(self):
        brand_prefix = f"[{self.brand.name}] " if self.brand else "[Universal] "
        return f"{brand_prefix}Step {self.step_number}: {self.name}"

class ConditionOption(models.Model):
    DEDUCTION_TYPE_CHOICES = (
        ('FLAT', 'Flat Amount (₹)'),
        ('PERCENTAGE', 'Percentage of Base (%)'),
    )

    category = models.ForeignKey(ConditionCategory, on_delete=models.CASCADE, related_name='options')
    code = models.CharField(max_length=50, unique=True, help_text="e.g. SCREEN_CRACKED, BATTERY_SERVICE")
    title = models.CharField(max_length=150) # e.g. "Screen is broken or cracked"
    description = models.CharField(max_length=255, blank=True, default='')
    image_base64 = models.TextField(blank=True, default='', help_text="Base64 photo of the defect or clean condition")
    is_defect = models.BooleanField(default=True, help_text="True if this condition deducts money")
    is_accessory_bonus = models.BooleanField(default=False, help_text="True if this is an accessory item (Box, Charger, Cable, Bill)")
    is_warranty = models.BooleanField(default=False, help_text="True if this is a warranty tier option")
    
    deduction_type = models.CharField(max_length=20, choices=DEDUCTION_TYPE_CHOICES, default='FLAT')
    default_deduction_value = models.DecimalField(max_digits=10, decimal_places=2, default=0.00)

    # Smart Valuation Controls
    exclusive_group = models.CharField(
        max_length=50, blank=True, default='', 
        help_text="Mutually exclusive group (e.g. 'screen_glass'). Options in the same group take highest deduction instead of double-penalizing."
    )
    is_rejection = models.BooleanField(
        default=False, 
        help_text="If True, selecting this flags safety rejection or zero payout (e.g. swollen battery, activation lock)"
    )
    
    display_order = models.PositiveIntegerField(default=0)
    is_active = models.BooleanField(default=True)
    show_if_triage = models.JSONField(
        default=dict, blank=True,
        help_text="Web-only: dict of {TRIAGE_CODE: 'YES'|'NO'} required to show this option"
    )
    hide_if_codes = models.JSONField(
        default=list, blank=True,
        help_text="Web-only: list of option codes that hide this option when selected"
    )

    class Meta:
        ordering = ['display_order']

    def __str__(self):
        return f"[{self.category.name}] {self.title} ({self.deduction_type} {self.default_deduction_value})"

class BrandPricingOverride(models.Model):
    """Allows admin to override triage, questionnaire, or warranty deductions for an entire Brand."""
    DEDUCTION_TYPE_CHOICES = (
        ('FLAT', 'Flat Amount (₹)'),
        ('PERCENTAGE', 'Percentage of Base (%)'),
    )
    brand = models.ForeignKey('catalog.Brand', on_delete=models.CASCADE, related_name='pricing_overrides')
    option = models.ForeignKey(ConditionOption, on_delete=models.CASCADE, related_name='brand_overrides', null=True, blank=True)
    triage_question = models.ForeignKey('EvaluationTriageQuestion', on_delete=models.CASCADE, related_name='brand_overrides', null=True, blank=True)
    override_deduction_type = models.CharField(max_length=20, choices=DEDUCTION_TYPE_CHOICES, default='PERCENTAGE')
    override_deduction_value = models.DecimalField(max_digits=10, decimal_places=2)
    is_active = models.BooleanField(default=True)

    class Meta:
        unique_together = (('brand', 'option'), ('brand', 'triage_question'))

class ModelPricingOverride(models.Model):
    """Allows admin to override triage, questionnaire, or warranty deductions for specific phone models."""
    DEDUCTION_TYPE_CHOICES = (
        ('FLAT', 'Flat Amount (₹)'),
        ('PERCENTAGE', 'Percentage of Base (%)'),
    )
    phone_model = models.ForeignKey(PhoneModel, on_delete=models.CASCADE, related_name='pricing_overrides')
    option = models.ForeignKey(ConditionOption, on_delete=models.CASCADE, related_name='model_overrides', null=True, blank=True)
    triage_question = models.ForeignKey('EvaluationTriageQuestion', on_delete=models.CASCADE, related_name='model_overrides', null=True, blank=True)
    override_deduction_type = models.CharField(max_length=20, choices=DEDUCTION_TYPE_CHOICES, default='PERCENTAGE')
    override_deduction_value = models.DecimalField(max_digits=10, decimal_places=2)
    is_active = models.BooleanField(default=True)

    class Meta:
        unique_together = (('phone_model', 'option'), ('phone_model', 'triage_question'))

class PriceHistory(models.Model):
    """Audit trail tracking every single price modification made by Admin"""
    variant = models.ForeignKey(StorageVariant, on_delete=models.CASCADE, related_name='price_history')
    old_base_price = models.DecimalField(max_digits=10, decimal_places=2)
    new_base_price = models.DecimalField(max_digits=10, decimal_places=2)
    changed_by = models.ForeignKey(settings.AUTH_USER_MODEL, on_delete=models.SET_NULL, null=True, blank=True)
    reason = models.CharField(max_length=255, blank=True, default='Admin manual update')
    created_at = models.DateTimeField(auto_now_add=True)

    class Meta:
        ordering = ['-created_at']

    def __str__(self):
        return f"{self.variant} changed: ₹{self.old_base_price} -> ₹{self.new_base_price}"

class EvaluationTriageQuestion(models.Model):
    """
    Initial Pre-Qualification Yes/No Health Check Questions.
    Shown one-by-one before detailed cosmetic questionnaire.
    """
    DEDUCTION_TYPE_CHOICES = (
        ('FLAT', 'Flat Amount (₹)'),
        ('PERCENTAGE', 'Percentage of Base (%)'),
    )

    brand = models.ForeignKey(
        'catalog.Brand', on_delete=models.CASCADE, related_name='brand_triage_questions',
        null=True, blank=True, help_text="Specific brand (e.g. Apple) or null for all brands"
    )
    code = models.CharField(max_length=50, help_text="e.g. WORKING_CONDITION, TOUCH_WORKING, DISPLAY_ORIGINAL, VALID_WARRANTY")
    question_text = models.CharField(max_length=255, help_text="Main question asked to user")
    subtitle = models.CharField(max_length=255, blank=True, default='', help_text="Explanatory hint below question")
    is_power_on_gate = models.BooleanField(
        default=False,
        help_text="If True, answering 'No' hides all remaining questions and switches button to Finish"
    )
    skip_to_summary_on_no = models.BooleanField(
        default=False,
        help_text="If True, answering 'No' jumps directly to Quote & Booking Summary"
    )
    deduction_type = models.CharField(max_length=20, choices=DEDUCTION_TYPE_CHOICES, default='PERCENTAGE')
    deduction_value_on_no = models.DecimalField(
        max_digits=10, decimal_places=2, default=0.00,
        help_text="Deduction amount (flat ₹ or %) applied if user answers 'No'"
    )
    disables_question_codes = models.JSONField(
        default=list, blank=True,
        help_text="List of question codes to automatically turn OFF/skip if user answers 'No'"
    )
    display_order = models.PositiveIntegerField(default=1)
    is_active = models.BooleanField(default=True)
    created_at = models.DateTimeField(auto_now_add=True)

    class Meta:
        ordering = ['display_order']
        constraints = [
            models.UniqueConstraint(fields=['brand', 'code'], condition=models.Q(brand__isnull=False), name='uniq_brand_triage_code'),
            models.UniqueConstraint(fields=['code'], condition=models.Q(brand__isnull=True), name='uniq_universal_triage_code'),
        ]

    def __str__(self):
        sign = '%' if self.deduction_type == 'PERCENTAGE' else '₹'
        brand_prefix = f"[{self.brand.name}] " if self.brand else "[Universal] "
        return f"{brand_prefix}Q{self.display_order}: {self.question_text} (No = -{self.deduction_value_on_no}{sign})"
