import os
import sys
from decimal import Decimal
import django

BASE_DIR = os.path.dirname(os.path.abspath(__file__))
if BASE_DIR not in sys.path:
    sys.path.insert(0, BASE_DIR)

os.environ.setdefault('DJANGO_SETTINGS_MODULE', 'config.settings')
django.setup()

from django.db import transaction
from apps.valuation.models import ConditionCategory, ConditionOption, EvaluationTriageQuestion
from apps.catalog.views import bump_catalog_version

@transaction.atomic
def seed_warranty_step():
    print("=" * 60)
    print("Seeding Step 7: Age of the mobile / Device Warranty")
    print("=" * 60)

    # 1. Keep VALID_WARRANTY active in Triage with 10% deduction when answered 'No' (since Step 7 is hidden on 'No')
    EvaluationTriageQuestion.objects.update_or_create(
        code='VALID_WARRANTY',
        defaults={
            'question_text': 'Is there a valid warranty for your phone?',
            'subtitle': "You'll get a better price if your device has a valid manufacturer warranty",
            'is_power_on_gate': False,
            'deduction_type': 'PERCENTAGE',
            'deduction_value_on_no': Decimal('10.00'),
            'disables_question_codes': [],
            'display_order': 4,
            'is_active': True,
        }
    )

    # 2. Create or update Step 7 ConditionCategory
    cat, created = ConditionCategory.objects.update_or_create(
        step_number=7,
        device_category=None,
        brand=None,
        defaults={
            'name': 'Age of the mobile',
            'subtitle': 'Select the age and warranty status of your device',
            'selection_type': 'SINGLE',
            'is_mandatory': True,
            'icon_name': 'Clock',
            'pro_tip': 'Valid bill is mandatory for devices under manufacturer warranty (below 11 months).',
            'display_order': 7,
            'is_active': True,
        }
    )
    print(f"[{'Created' if created else 'Updated'}] ConditionCategory: {cat}")

    # 3. Create or update the 4 month tiers
    options_data = [
        {
            'code': 'WARRANTY_BELOW_3M',
            'title': 'Purchase date below 3 months',
            'description': 'Valid bill mandatory',
            'default_deduction_value': Decimal('0.00'),
            'is_defect': False,
            'is_warranty': True,
            'exclusive_group': 'device_age_group',
            'display_order': 1,
        },
        {
            'code': 'WARRANTY_3_TO_6M',
            'title': 'Purchase date between 3 to 6 months',
            'description': 'Valid bill mandatory',
            'default_deduction_value': Decimal('3.00'),
            'is_defect': True,
            'is_warranty': True,
            'exclusive_group': 'device_age_group',
            'display_order': 2,
        },
        {
            'code': 'WARRANTY_6_TO_11M',
            'title': 'Purchase date between 6 to 11 months',
            'description': 'Valid bill mandatory',
            'default_deduction_value': Decimal('6.00'),
            'is_defect': True,
            'is_warranty': True,
            'exclusive_group': 'device_age_group',
            'display_order': 3,
        },
        {
            'code': 'WARRANTY_ABOVE_11M',
            'title': 'Above 11 months',
            'description': 'Out of manufacturer warranty',
            'default_deduction_value': Decimal('10.00'),
            'is_defect': True,
            'is_warranty': True,
            'exclusive_group': 'device_age_group',
            'display_order': 4,
        },
    ]

    for opt_data in options_data:
        code = opt_data.pop('code')
        opt, opt_created = ConditionOption.objects.update_or_create(
            code=code,
            defaults={
                'category': cat,
                'deduction_type': 'PERCENTAGE',
                'is_accessory_bonus': False,
                'is_active': True,
                **opt_data
            }
        )
        status_str = "Created" if opt_created else "Updated"
        print(f"  [{status_str}] {opt.title} ({opt.description}) -> -{opt.default_deduction_value}%")

    bump_catalog_version('deductions')
    bump_catalog_version('triage')
    print("=" * 60)
    print("Done! Catalog cache versions bumped successfully.")

if __name__ == '__main__':
    seed_warranty_step()
