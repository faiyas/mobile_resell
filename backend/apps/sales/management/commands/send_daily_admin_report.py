import datetime
import gzip
import os
import shutil
import subprocess
import tempfile
from io import BytesIO

from django.conf import settings
from django.core.mail import EmailMessage
from django.core.management.base import BaseCommand
from django.db.models import F, Q
from django.utils import timezone
from reportlab.lib import colors
from reportlab.lib.pagesizes import A4, landscape
from reportlab.lib.styles import getSampleStyleSheet
from reportlab.lib.units import mm
from reportlab.platypus import Paragraph, SimpleDocTemplate, Spacer, Table, TableStyle

from apps.accounts.models import User
from apps.catalog.dev_smtp import build_smtp_connection
from apps.catalog.models import PhoneModel, StorageVariant
from apps.payments.models import Payment
from apps.sales.models import PhoneSale
from apps.valuation.models import ConditionOption, EvaluationTriageQuestion, PriceHistory

IST = datetime.timezone(datetime.timedelta(hours=5, minutes=30))
MAX_EMAIL_ATTACHMENT_BYTES = 22 * 1024 * 1024  # 22 MB safe margin below Gmail's 25 MB limit


def _fmt_dt(dt):
    if not dt:
        return '-'
    return dt.astimezone(IST).strftime('%d-%b %I:%M %p')


def _fmt_inr(val):
    try:
        return f"Rs. {float(val):,.0f}"
    except Exception:
        return "Rs. 0"


def _build_table(rows, col_widths, header_bg=colors.HexColor('#111315')):
    table = Table(rows, colWidths=col_widths, repeatRows=1)
    table.setStyle(TableStyle([
        ('BACKGROUND', (0, 0), (-1, 0), header_bg),
        ('TEXTCOLOR', (0, 0), (-1, 0), colors.white),
        ('FONTNAME', (0, 0), (-1, 0), 'Helvetica-Bold'),
        ('FONTSIZE', (0, 0), (-1, 0), 8),
        ('FONTSIZE', (0, 1), (-1, -1), 7.5),
        ('ROWBACKGROUNDS', (0, 1), (-1, -1), [colors.white, colors.HexColor('#F8FAFC')]),
        ('GRID', (0, 0), (-1, -1), 0.4, colors.HexColor('#CBD5E1')),
        ('VALIGN', (0, 0), (-1, -1), 'TOP'),
        ('LEFTPADDING', (0, 0), (-1, -1), 5),
        ('RIGHTPADDING', (0, 0), (-1, -1), 5),
        ('TOPPADDING', (0, 0), (-1, -1), 4),
        ('BOTTOMPADDING', (0, 0), (-1, -1), 4),
    ]))
    return table


def generate_daily_report_pdf(target_date_ist: datetime.date) -> tuple[bytes, dict]:
    start_ist = datetime.datetime.combine(target_date_ist, datetime.time.min, tzinfo=IST)
    end_ist = datetime.datetime.combine(target_date_ist, datetime.time.max, tzinfo=IST)

    orders_today = PhoneSale.objects.filter(
        Q(created_at__range=(start_ist, end_ist)) | Q(updated_at__range=(start_ist, end_ist))
    ).select_related('variant__model__brand', 'assigned_agent', 'payment').distinct().order_by('-created_at')

    paid_today = Payment.objects.filter(
        paid_at__range=(start_ist, end_ist)
    ).select_related('sale__variant__model__brand', 'sale__assigned_agent').order_by('-paid_at')

    negotiated_orders = orders_today.filter(
        final_price__isnull=False
    ).exclude(final_price=F('estimated_price'))

    new_customers = User.objects.filter(
        role='CUSTOMER',
        created_at__range=(start_ist, end_ist),
    ).order_by('-created_at')

    # Include active customers from today's orders as well
    order_customer_phones = {o.customer_phone for o in orders_today if o.customer_phone}
    active_customers = User.objects.filter(
        Q(id__in=new_customers.values_list('id', flat=True)) |
        Q(role='CUSTOMER', phone__in=order_customer_phones)
    ).distinct().order_by('-created_at')

    price_changes = PriceHistory.objects.filter(
        created_at__range=(start_ist, end_ist)
    ).select_related('variant__model__brand', 'changed_by').order_by('-created_at')

    edited_models = PhoneModel.objects.filter(
        created_at__range=(start_ist, end_ist)
    ).select_related('brand').order_by('-created_at')

    edited_variants = StorageVariant.objects.filter(
        created_at__range=(start_ist, end_ist)
    ).select_related('model__brand').order_by('-created_at')

    total_disbursed = sum(float(p.amount or 0) for p in paid_today)

    buf = BytesIO()
    doc = SimpleDocTemplate(
        buf,
        pagesize=landscape(A4),
        leftMargin=12 * mm,
        rightMargin=12 * mm,
        topMargin=12 * mm,
        bottomMargin=12 * mm,
    )
    styles = getSampleStyleSheet()
    h1 = styles['Heading1']
    h1.fontSize = 15
    h1.textColor = colors.HexColor('#111315')
    h2 = styles['Heading2']
    h2.fontSize = 11
    h2.textColor = colors.HexColor('#3F6212')
    normal = styles['Normal']
    normal.fontSize = 8.5

    elements = [
        Paragraph(f"ZUNO BuyBack — Daily Operations & Audit Report ({target_date_ist.strftime('%d %b %Y')})", h1),
        Paragraph(
            f"Window: {start_ist.strftime('%d-%b-%Y 12:00 AM')} to {end_ist.strftime('%d-%b-%Y 11:59 PM IST')} · "
            f"Generated: {timezone.now().astimezone(IST).strftime('%d-%b-%Y %I:%M %p IST')}",
            normal,
        ),
        Spacer(1, 8),
    ]

    summary_rows = [
        ['Orders Active/Created', 'Paid Orders', 'Total Disbursed', 'Negotiated Prices', 'Customers (New / Active)', 'Rate & Model Edits'],
        [
            str(orders_today.count()),
            str(paid_today.count()),
            _fmt_inr(total_disbursed),
            str(negotiated_orders.count()),
            f"{new_customers.count()} / {active_customers.count()}",
            f"{price_changes.count()} rates · {edited_models.count()} models",
        ],
    ]
    elements.append(_build_table(summary_rows, [43 * mm, 35 * mm, 45 * mm, 42 * mm, 52 * mm, 56 * mm], colors.HexColor('#3F6212')))
    elements.append(Spacer(1, 10))

    # 1. Paid Orders
    elements.append(Paragraph("1. Paid Orders & Payout Receipts", h2))
    paid_rows = [['Sale Code', 'Customer', 'Phone', 'Device', 'Method', 'UTR / Ref', 'Paid Amount', 'Agent', 'Paid At (IST)']]
    for p in paid_today:
        s = p.sale
        dev = f"{s.variant.model.brand.name} {s.variant.model.name} ({s.variant.storage})" if s.variant else (s.custom_device_name or 'Custom')
        paid_rows.append([
            s.sale_code,
            s.customer_name,
            s.customer_phone,
            dev,
            p.payment_method,
            p.utr_number or '-',
            _fmt_inr(p.amount),
            s.assigned_agent.full_name if s.assigned_agent else '-',
            _fmt_dt(p.paid_at),
        ])
    if len(paid_rows) == 1:
        paid_rows.append(['No paid orders recorded in this window', '-', '-', '-', '-', '-', '-', '-', '-'])
    elements.append(_build_table(paid_rows, [28 * mm, 32 * mm, 24 * mm, 52 * mm, 20 * mm, 32 * mm, 26 * mm, 30 * mm, 29 * mm]))
    elements.append(Spacer(1, 10))

    # 2. All Orders & Negotiated Prices
    elements.append(Paragraph("2. Orders & Negotiated / Revised Prices", h2))
    order_rows = [['Sale Code', 'Customer & Phone', 'Device', 'Est. Price', 'Negotiated / Final', 'Diff', 'Status', 'Agent']]
    for o in orders_today:
        dev = f"{o.variant.model.brand.name} {o.variant.model.name} ({o.variant.storage})" if o.variant else (o.custom_device_name or 'Custom')
        est = float(o.estimated_price or 0)
        fin = float(o.final_price) if o.final_price is not None else est
        diff = fin - est
        diff_str = f"{'+' if diff > 0 else ''}{_fmt_inr(diff)}" if o.final_price is not None and diff != 0 else 'No change'
        order_rows.append([
            o.sale_code,
            f"{o.customer_name}\n{o.customer_phone}",
            dev,
            _fmt_inr(est),
            _fmt_inr(fin) if o.final_price is not None else '-',
            diff_str,
            o.status,
            o.assigned_agent.full_name if o.assigned_agent else 'Unassigned',
        ])
    if len(order_rows) == 1:
        order_rows.append(['No orders created or updated in this window', '-', '-', '-', '-', '-', '-', '-'])
    elements.append(_build_table(order_rows, [28 * mm, 42 * mm, 56 * mm, 26 * mm, 30 * mm, 26 * mm, 34 * mm, 31 * mm]))
    elements.append(Spacer(1, 10))

    # 3. Customer Details
    elements.append(Paragraph("3. Customer Details (New & Active Today)", h2))
    cust_rows = [['Name', 'Phone', 'Email', 'City / Pincode', 'Joined (IST)']]
    for c in active_customers:
        cust_rows.append([
            c.full_name or '-',
            c.phone or '-',
            c.email or '-',
            f"{c.city or '-'} / {c.pincode or '-'}",
            _fmt_dt(c.created_at),
        ])
    if len(cust_rows) == 1:
        cust_rows.append(['No new or active customers in this window', '-', '-', '-', '-'])
    elements.append(_build_table(cust_rows, [50 * mm, 36 * mm, 75 * mm, 62 * mm, 50 * mm]))
    elements.append(Spacer(1, 10))

    # 4. Rate Changed & Edited Models / Variants
    elements.append(Paragraph("4. Rate Changed Details & Edited Models", h2))
    rate_rows = [['Type', 'Item', 'Old -> New Price / Details', 'Changed By', 'Time (IST)']]
    for ph in price_changes:
        v = ph.variant
        rate_rows.append([
            'Rate Change',
            f"{v.model.brand.name} {v.model.name} ({v.storage})",
            f"{_fmt_inr(ph.old_base_price)} -> {_fmt_inr(ph.new_base_price)}",
            ph.changed_by.full_name if ph.changed_by else 'Admin',
            _fmt_dt(ph.created_at),
        ])
    for m in edited_models:
        rate_rows.append([
            'Model Added',
            f"{m.brand.name} {m.name}",
            f"Warranty: {'Yes' if m.has_warranty else 'No'} · Active: {m.is_active}",
            'Admin',
            _fmt_dt(m.created_at),
        ])
    for v in edited_variants:
        rate_rows.append([
            'Variant Added',
            f"{v.model.brand.name} {v.model.name} ({v.storage})",
            f"Base: {_fmt_inr(v.base_price)} · Min: {_fmt_inr(v.min_price)}",
            'Admin',
            _fmt_dt(v.created_at),
        ])
    if len(rate_rows) == 1:
        rate_rows.append(['No rate or model changes recorded in this window', '-', '-', '-', '-'])
    elements.append(_build_table(rate_rows, [32 * mm, 78 * mm, 78 * mm, 42 * mm, 43 * mm]))
    elements.append(Spacer(1, 10))

    # 5. Daily Activity & Audit Logs
    elements.append(Paragraph("5. Order Activity & Audit Logs", h2))
    log_rows = [['Sale Code', 'Status', 'Updated (IST)', 'Audit Notes / Logs']]
    for o in orders_today:
        if o.admin_notes:
            log_rows.append([
                o.sale_code,
                o.status,
                _fmt_dt(o.updated_at),
                Paragraph(o.admin_notes.replace('\n', '<br/>'), normal),
            ])
    if len(log_rows) == 1:
        log_rows.append(['No order audit logs recorded in this window', '-', '-', '-'])
    elements.append(_build_table(log_rows, [30 * mm, 36 * mm, 38 * mm, 169 * mm]))

    doc.build(elements)
    pdf_bytes = buf.getvalue()
    buf.close()

    stats = {
        'orders': orders_today.count(),
        'paid': paid_today.count(),
        'disbursed': total_disbursed,
        'negotiated': negotiated_orders.count(),
        'customers': active_customers.count(),
        'rate_changes': price_changes.count(),
        'model_edits': edited_models.count(),
    }
    return pdf_bytes, stats


def create_temp_db_backup(temp_dir: str, date_str: str) -> tuple[str | None, str]:
    """Creates a compressed DB dump inside temp_dir (never persisted on server)."""
    db = settings.DATABASES['default']
    engine = str(db.get('ENGINE', '')).lower()

    if 'postgresql' in engine:
        out_path = os.path.join(temp_dir, f'zuno_pg_backup_{date_str}.sql.gz')
        env = os.environ.copy()
        if db.get('PASSWORD'):
            env['PGPASSWORD'] = str(db['PASSWORD'])
        cmd = [
            'pg_dump',
            '-h', str(db.get('HOST') or '127.0.0.1'),
            '-p', str(db.get('PORT') or '5432'),
            '-U', str(db.get('USER') or 'postgres'),
            '--no-owner',
            '--no-acl',
            str(db['NAME']),
        ]
        proc = subprocess.run(cmd, env=env, capture_output=True, check=False)
        if proc.returncode != 0:
            raise RuntimeError(f"pg_dump failed: {proc.stderr.decode('utf-8', errors='ignore')}")
        with gzip.open(out_path, 'wb') as gz:
            gz.write(proc.stdout)
        return out_path, 'PostgreSQL'

    if 'mysql' in engine:
        out_path = os.path.join(temp_dir, f'zuno_db_backup_{date_str}.sql.gz')
        env = os.environ.copy()
        if db.get('PASSWORD'):
            env['MYSQL_PWD'] = str(db['PASSWORD'])
        cmd = [
            'mysqldump',
            '-h', str(db.get('HOST') or '127.0.0.1'),
            '-P', str(db.get('PORT') or '3306'),
            '-u', str(db.get('USER') or 'root'),
            '--single-transaction',
            '--routines',
            '--triggers',
            str(db['NAME']),
        ]
        proc = subprocess.run(cmd, env=env, capture_output=True, check=False)
        if proc.returncode != 0:
            raise RuntimeError(f"mysqldump failed: {proc.stderr.decode('utf-8', errors='ignore')}")
        with gzip.open(out_path, 'wb') as gz:
            gz.write(proc.stdout)
        return out_path, 'MySQL/MariaDB'

    # SQLite fallback
    db_path = str(db.get('NAME') or '')
    if db_path and os.path.exists(db_path):
        out_path = os.path.join(temp_dir, f'zuno_sqlite_backup_{date_str}.sqlite3.gz')
        with open(db_path, 'rb') as src, gzip.open(out_path, 'wb') as gz:
            shutil.copyfileobj(src, gz)
        return out_path, 'SQLite3'

    return None, 'Unknown'


def send_nightly_report_email(use_today: bool = False) -> dict:
    now_ist = timezone.now().astimezone(IST)
    target_date = now_ist.date() if use_today else (now_ist.date() - datetime.timedelta(days=1))
    date_str = target_date.strftime('%Y-%m-%d')

    from apps.catalog.dev_smtp import get_all_admin_emails
    admin_emails = get_all_admin_emails()
    if not admin_emails:
        raise ValueError('No active Admin users with valid email addresses found.')

    conn, sender_email = build_smtp_connection()
    pdf_bytes, stats = generate_daily_report_pdf(target_date)

    backup_attached = False
    backup_note = ''
    db_kind = ''

    with tempfile.TemporaryDirectory() as tmpdir:
        backup_path = None
        try:
            backup_path, db_kind = create_temp_db_backup(tmpdir, date_str)
        except Exception as exc:
            backup_note = f'Database backup error: {exc}'

        body = (
            f"ZUNO BuyBack — Daily Nightly Report ({target_date.strftime('%d %b %Y')})\n\n"
            f"Summary:\n"
            f"- Orders Active/Created: {stats['orders']}\n"
            f"- Paid Orders: {stats['paid']} (Total Disbursed: Rs. {stats['disbursed']:,.0f})\n"
            f"- Negotiated / Revised Prices: {stats['negotiated']}\n"
            f"- Customers (New / Active): {stats['customers']}\n"
            f"- Rate & Model Edits: {stats['rate_changes']} rates, {stats['model_edits']} models\n\n"
        )

        msg = EmailMessage(
            subject=f"ZUNO BuyBack Daily Report & DB Backup ({target_date.strftime('%d %b %Y')})",
            body=body,
            from_email=f"ZUNO BuyBack Reports <{sender_email}>",
            to=admin_emails,
            connection=conn,
        )
        msg.attach(f"ZUNO_Daily_Report_{date_str}.pdf", pdf_bytes, 'application/pdf')

        if backup_path and os.path.exists(backup_path):
            size_bytes = os.path.getsize(backup_path)
            if size_bytes <= MAX_EMAIL_ATTACHMENT_BYTES:
                with open(backup_path, 'rb') as bf:
                    msg.attach(os.path.basename(backup_path), bf.read(), 'application/gzip')
                backup_attached = True
                backup_note = f"{db_kind} backup attached ({size_bytes / 1024 / 1024:.2f} MB). Temporary file deleted from server."
            else:
                backup_note = f"{db_kind} backup exceeded 22 MB ({size_bytes / 1024 / 1024:.2f} MB) and was skipped from email."

        msg.body = body + (backup_note or 'No database backup attached.')
        msg.send(fail_silently=False)
        try:
            from apps.accounts.audit_logger import log_audit_event
            log_audit_event(
                'REPORT_GENERATED',
                summary=f"Daily Admin Report & DB Backup sent ({target_date.strftime('%d %b %Y')})",
                details={
                    'report_date': date_str,
                    'recipients': recipients,
                    'total_orders': len(orders_today) if 'orders_today' in locals() else 0,
                },
                source='SYSTEM',
            )
        except Exception:
            pass

    return {
        'date': date_str,
        'recipients': admin_emails,
        'stats': stats,
        'backup_attached': backup_attached,
        'backup_note': backup_note,
    }


class Command(BaseCommand):
    help = 'Generates daily PDF operations report + zero-storage PostgreSQL backup and emails both admins.'

    def add_arguments(self, parser):
        parser.add_argument('--today', action='store_true', help='Report on today (IST) instead of yesterday.')

    def handle(self, *args, **options):
        result = send_nightly_report_email(use_today=bool(options.get('today')))
        self.stdout.write(self.style.SUCCESS(
            f"Daily report sent for {result['date']} to {', '.join(result['recipients'])}. {result['backup_note']}"
        ))
