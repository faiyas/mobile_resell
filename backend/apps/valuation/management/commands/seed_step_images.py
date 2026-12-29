import base64
from pathlib import Path
from django.core.management.base import BaseCommand
from django.db import transaction
from apps.catalog.views import bump_catalog_version
from apps.valuation.models import ConditionCategory, ConditionOption

ALLOWED_EXTS = ('.png', '.jpg', '.jpeg', '.webp')

STEP_IMAGE_KEYS = {
    1: 'step_1_screen_condition',
    2: 'step_2_touch_glass',
    3: 'step_3_back_panel',
    4: 'step_4_side_panel',
    5: 'step_5_functional_issues',
    6: 'step_6_accessories',
    7: 'step_7_device_age',
}

OPTION_IMAGE_KEYS = [
    'SCREEN_NO_SPOT', 'SCREEN_MINOR_SPOT', 'SCREEN_MAJOR_SPOT',
    'GLASS_NO_SCRATCH', 'GLASS_MINOR_SCRATCH', 'GLASS_HEAVY_SCRATCH', 'GLASS_CRACKED',
    'BACK_NO_DEFECT', 'BACK_MINOR_SCRATCH', 'BACK_HEAVY_SCRATCH', 'BACK_BROKEN',
    'FRAME_NO_DEFECT', 'FRAME_MINOR_DENT', 'FRAME_MAJOR_DENT', 'FRAME_CRACKED_BENT',
    'FUNC_BATTERY_LOW', 'FUNC_FRONT_CAM', 'FUNC_BACK_CAM', 'FUNC_CAM_GLASS',
    'FUNC_NETWORK', 'FUNC_SPEAKER', 'FUNC_MIC', 'FUNC_BIOMETRIC',
    'FUNC_VOLUME_BTN', 'FUNC_WIFI_BT', 'FUNC_CHARGING', 'FUNC_PROXIMITY',
    'FUNC_POWER_BTN', 'FUNC_EAR_SPEAKER', 'FUNC_VIBRATOR',
    'ACC_CHARGER', 'ACC_BOX', 'ACC_BILL',
    'WARRANTY_BELOW_3M', 'WARRANTY_3_TO_6M', 'WARRANTY_6_TO_11M', 'WARRANTY_ABOVE_11M',
]


def load_data_uri(folder: Path, stem: str):
    """Load an image file by stem and return a base64 data URI, or None if missing."""
    for ext in ALLOWED_EXTS:
        p = folder / f'{stem}{ext}'
        if p.is_file():
            mime = 'jpeg' if ext in ('.jpg', '.jpeg') else ext.lstrip('.')
            b64 = base64.b64encode(p.read_bytes()).decode('ascii')
            return f'data:image/{mime};base64,{b64}'
    return None


class Command(BaseCommand):
    help = 'Seeds base64 images for all 7 ConditionCategory steps and all ConditionOption items.'

    def add_arguments(self, parser):
        parser.add_argument(
            '--dir',
            default='step_images',
            help='Directory containing step/option image files (.png/.jpg/.jpeg/.webp)',
        )

    @transaction.atomic
    def handle(self, *args, **options):
        folder = Path(options['dir'])
        if not folder.exists():
            self.stderr.write(self.style.ERROR(f'Directory not found: {folder}'))
            return

        step_updated = 0
        for step_num, stem in STEP_IMAGE_KEYS.items():
            data_uri = load_data_uri(folder, stem)
            if data_uri:
                step_updated += ConditionCategory.objects.filter(
                    step_number=step_num, brand__isnull=True
                ).update(image_base64=data_uri)

        opt_updated = 0
        missing = []
        for code in OPTION_IMAGE_KEYS:
            data_uri = load_data_uri(folder, code)
            if not data_uri:
                missing.append(code)
                continue
            opt_updated += ConditionOption.objects.filter(code=code).update(image_base64=data_uri)

        bump_catalog_version('deductions')
        self.stdout.write(self.style.SUCCESS(
            f'Updated {step_updated} step images and {opt_updated} option images (cache bumped).'
        ))
        if missing:
            self.stdout.write(self.style.WARNING(f'Missing: {", ".join(missing)}'))
