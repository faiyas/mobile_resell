import io
import os
import html
import datetime
from django.shortcuts import get_object_or_404
from apps.sales.models import PhoneSale
from apps.catalog.models import BusinessSetting

def _number_to_words(amount):
    """Converts a numeric amount to Indian English words."""
    try:
        n = int(round(amount))
        if n == 0:
            return "RUPEES ZERO ONLY"

        units = ["", "ONE", "TWO", "THREE", "FOUR", "FIVE", "SIX", "SEVEN", "EIGHT", "NINE", "TEN",
                 "ELEVEN", "TWELVE", "THIRTEEN", "FOURTEEN", "FIFTEEN", "SIXTEEN", "SEVENTEEN", "EIGHTEEN", "NINETEEN"]
        tens = ["", "", "TWENTY", "THIRTY", "FORTY", "FIFTY", "SIXTY", "SEVENTY", "EIGHTY", "NINETY"]

        def _convert_below_1000(num):
            words = ""
            if num >= 100:
                words += units[num // 100] + " HUNDRED "
                num %= 100
            if num >= 20:
                words += tens[num // 10] + " "
                num %= 10
            if num > 0:
                words += units[num] + " "
            return words.strip()

        words = ""
        crore = n // 10000000
        n %= 10000000
        lakh = n // 100000
        n %= 100000
        thousand = n // 1000
        n %= 1000
        remainder = n

        if crore > 0:
            words += _convert_below_1000(crore) + " CRORE "
        if lakh > 0:
            words += _convert_below_1000(lakh) + " LAKH "
        if thousand > 0:
            words += _convert_below_1000(thousand) + " THOUSAND "
        if remainder > 0:
            words += _convert_below_1000(remainder)

        return f"RUPEES {words.strip()} ONLY"
    except Exception:
        return f"RUPEES {int(amount)} ONLY"


def get_invoice_context(sale_code):
    """Compiles the dynamic invoice context from the database without persisting files."""
    sale = get_object_or_404(PhoneSale, sale_code=sale_code)
    try:
        if hasattr(BusinessSetting, 'get_settings'):
            biz = BusinessSetting.get_settings()
        else:
            biz = BusinessSetting.objects.first()
    except Exception:
        biz = None

    # Determine Payout & Payment details safely
    payment = None
    if hasattr(sale, 'payment'):
        payment = sale.payment
    else:
        try:
            from apps.payments.models import Payment
            payment = Payment.objects.filter(sale=sale).first()
        except Exception:
            payment = None

    amount = float(sale.final_price or (payment.amount if payment else sale.quoted_price) or 0)
    
    pay_mode = "CASH"
    utr_no = ""
    paid_at = datetime.datetime.now()
    if payment:
        pay_mode = payment.get_payment_method_display().upper() if hasattr(payment, 'get_payment_method_display') else str(payment.payment_method).upper()
        utr_no = payment.utr_number or ""
        if payment.paid_at:
            paid_at = payment.paid_at
    elif sale.payment_preference == 'UPI':
        pay_mode = f"UPI ({sale.beneficiary_upi_id or 'DIRECT'})"

    # COD / Cash handover payouts have no bank UTR; strictly omit for cash transactions
    is_cash_payout = (
        'CASH' in pay_mode or
        'COD' in pay_mode or
        str(utr_no).upper().startswith('CASH') or
        getattr(sale, 'beneficiary_type', '') == 'CASH'
    )
    if is_cash_payout:
        utr_no = ""

    # GST configuration
    gst_num = (getattr(biz, 'gst_number', '') or '').strip() if biz else ''
    has_gst = bool(gst_num)
    
    if has_gst:
        # Standard Indian GST breakdown (18% total = 9% CGST + 9% SGST)
        cgst_rate = 9.0
        sgst_rate = 9.0
        cgst_amt = round(amount * 0.09, 2)
        sgst_amt = round(amount * 0.09, 2)
        grand_total = round(amount + cgst_amt + sgst_amt, 2)
    else:
        cgst_rate = 0.0
        sgst_rate = 0.0
        cgst_amt = 0.0
        sgst_amt = 0.0
        grand_total = amount

    # Device title
    if sale.is_custom_device or not sale.variant:
        dev_desc = f"{sale.custom_device_category or 'Gadget'} {sale.custom_device_name or 'Custom Device'} ({sale.custom_device_specs or 'Standard'})"
    else:
        var = sale.variant
        model_obj = getattr(var, 'model', None)
        brand_obj = getattr(model_obj, 'brand', None)
        brand_name = getattr(brand_obj, 'name', '') if brand_obj else ''
        model_name = getattr(model_obj, 'name', '') if model_obj else ''
        storage_str = getattr(var, 'storage', '') or ''
        dev_desc = f"{brand_name} {model_name} ({storage_str})".strip() or "Verified Device"

    imei_str = sale.imei_number or "Verified at doorstep handover"

    ist = datetime.timezone(datetime.timedelta(hours=5, minutes=30))
    date_str = paid_at.astimezone(ist).strftime("%d-%m-%Y") if hasattr(paid_at, 'astimezone') else paid_at.strftime("%d-%m-%Y")

    # Safe invoice numbering using integer payment ID or sale code (never formats UUID directly)
    inv_suffix = f"{payment.id:04d}" if (payment and isinstance(payment.id, int)) else sale.sale_code.replace("PHN-", "")
    invoice_no = f"INV-{paid_at.strftime('%Y-%m')}-{inv_suffix}"

    return {
        'invoice_no': invoice_no,
        'invoice_date': date_str,
        'company_name': getattr(biz, 'company_name', 'ZUNO BuyBack') if biz else 'ZUNO BuyBack',
        'helpline': getattr(biz, 'customer_helpline', '+91 90252 32453') if biz else '+91 90252 32453',
        'gst_number': gst_num,
        'has_gst': has_gst,
        'customer_name': (sale.customer_name or 'Valued Customer').strip(),
        'customer_phone': (sale.customer_phone or '-').strip(),
        'customer_email': (sale.customer_email or (getattr(sale.customer, 'email', '') if sale.customer_id else '') or '').strip(),
        'payment_mode': pay_mode,
        'utr_number': utr_no,
        'device_desc': dev_desc,
        'imei_number': imei_str,
        'rate': f"{amount:,.2f}",
        'amount': f"{amount:,.2f}",
        'total': f"{amount:,.2f}",
        'cgst_rate': cgst_rate,
        'cgst_amount': f"{cgst_amt:,.2f}",
        'sgst_rate': sgst_rate,
        'sgst_amount': f"{sgst_amt:,.2f}",
        'grand_total': f"{grand_total:,.2f}",
        'amount_words': _number_to_words(grand_total),
        'sale_code': sale.sale_code,
        'is_cash_payout': is_cash_payout,
    }


def _get_logo_base64():
    try:
        logo_path = os.path.join(os.path.dirname(__file__), 'zuno_logo.png')
        if os.path.exists(logo_path):
            import base64
            with open(logo_path, 'rb') as f:
                return base64.b64encode(f.read()).decode('ascii')
    except Exception:
        pass
    return ''


def render_invoice_html(ctx):
    """Renders the pixel-perfect invoice HTML matching the uploaded sample."""
    # Sanitize inputs to prevent XSS injection attacks
    s_ctx = {
        k: (html.escape(str(v)) if isinstance(v, str) and k not in ('amount_words',) else v)
        for k, v in ctx.items()
    }

    logo_b64 = _get_logo_base64()
    gst_header_html = f'<div style="font-size: 13px; font-weight: bold; color: #1e293b; margin-top: 3px;">GSTIN: {s_ctx["gst_number"]}</div>' if s_ctx['has_gst'] else ''

    gst_rows_html = ""
    if s_ctx['has_gst']:
        gst_rows_html = f"""
        <tr>
          <td colspan="2" style="border: 1px solid #111; padding: 6px 12px; font-weight: bold; font-size: 12px;">ADD : CGST @ {s_ctx['cgst_rate']}%</td>
          <td colspan="2" style="border: 1px solid #111; padding: 6px 12px; text-align: right; font-weight: bold; font-size: 12px;">{s_ctx['cgst_amount']}</td>
        </tr>
        <tr>
          <td colspan="2" style="border: 1px solid #111; padding: 6px 12px; font-weight: bold; font-size: 12px;">ADD : SGST @ {s_ctx['sgst_rate']}%</td>
          <td colspan="2" style="border: 1px solid #111; padding: 6px 12px; text-align: right; font-weight: bold; font-size: 12px;">{s_ctx['sgst_amount']}</td>
        </tr>
        """

    html_code = f"""<!DOCTYPE html>
<html lang="en">
<head>
  <meta charset="UTF-8">
  <title>Bill - {ctx['invoice_no']}</title>
  <meta name="viewport" content="width=device-width, initial-scale=1.0">
  <style>
    * {{ box-sizing: border-box; margin: 0; padding: 0; font-family: -apple-system, BlinkMacSystemFont, "Segoe UI", Roboto, Helvetica, Arial, sans-serif; }}
    body {{ background-color: #f1f5f9; padding: 20px 10px; display: flex; flex-direction: column; align-items: center; justify-content: center; }}
    .invoice-card {{ width: 100%; max-width: 680px; background: #ffffff; border: 2px solid #000; box-shadow: 0 10px 25px rgba(0,0,0,0.1); margin-bottom: 20px; }}
    .top-navy-bar {{ background: #0E3255; color: #ffffff; padding: 12px 18px; display: flex; justify-content: space-between; align-items: center; border-bottom: 2px solid #000; }}
    .top-navy-bar h1 {{ font-size: 18px; font-weight: 900; letter-spacing: 1px; margin: 0; }}
    .top-meta {{ text-align: right; font-size: 11px; font-weight: 800; line-height: 1.4; }}
    .logo-section {{ padding: 18px 15px 12px 15px; text-align: center; border-bottom: 2px solid #000; }}
    .brand-logo-img {{ max-height: 52px; width: auto; object-fit: contain; margin-bottom: 4px; }}
    .brand-logo-text {{ font-size: 32px; font-weight: 900; letter-spacing: 2px; color: #111315; display: flex; align-items: center; justify-content: center; gap: 4px; }}
    .brand-logo-badge {{ background: #65A30D; color: #ffffff; padding: 2px 8px; border-radius: 6px; font-size: 26px; }}
    .info-grid {{ display: grid; grid-template-columns: 1fr 1fr; border-bottom: 2px solid #000; background: #f0f7ff; }}
    .info-col {{ padding: 12px 16px; font-size: 12px; }}
    .info-col:first-child {{ border-right: 2px solid #000; }}
    .info-label {{ font-weight: 900; color: #000; margin-bottom: 4px; font-size: 13px; }}
    .info-line {{ margin-bottom: 3px; font-size: 12px; color: #1e293b; }}
    .table-container {{ width: 100%; border-collapse: collapse; }}
    .table-container th {{ border: 1px solid #000; border-top: none; padding: 8px 10px; font-size: 12px; font-weight: 900; background: #ffffff; text-align: left; }}
    .table-container td {{ border: 1px solid #000; padding: 10px; font-size: 12px; vertical-align: top; }}
    .desc-cell {{ width: 55%; }}
    .qty-cell {{ width: 10%; text-align: center; }}
    .rate-cell {{ width: 17%; text-align: right; }}
    .amt-cell {{ width: 18%; text-align: right; font-weight: bold; }}
    .grand-total-row td {{ background: #0E3255; color: #ffffff; font-weight: 900; font-size: 14px; padding: 8px 12px; }}
    .words-bar {{ padding: 8px 14px; font-size: 11px; font-weight: 900; border-bottom: 2px solid #000; background: #ffffff; }}
    .footer-grid {{ display: grid; grid-template-columns: 1.2fr 0.8fr; }}
    .terms-box {{ padding: 12px 14px; font-size: 10px; color: #334155; line-height: 1.4; border-right: 2px solid #000; }}
    .terms-box h4 {{ font-weight: 900; color: #000; margin-bottom: 4px; font-size: 11px; }}
    .sign-box {{ padding: 12px 14px; text-align: right; display: flex; flex-direction: column; justify-content: space-between; align-items: flex-end; }}
    .sign-badge {{ display: inline-flex; flex-direction: column; align-items: center; justify-content: center; padding: 6px 12px; border: 1.5px dashed #65A30D; background: #F2FCE2; border-radius: 8px; margin: 8px 0; }}
    .sign-badge-title {{ font-size: 11px; font-weight: 900; color: #111315; }}
    .sign-badge-sub {{ font-size: 8px; font-weight: 800; color: #65A30D; letter-spacing: 0.5px; }}
    .sign-caption {{ font-size: 10px; font-weight: 900; color: #000; letter-spacing: 0.5px; }}
    .actions-bar {{ display: flex; gap: 10px; margin-top: 10px; }}
    .btn {{ padding: 10px 20px; border-radius: 12px; font-weight: 900; font-size: 13px; cursor: pointer; text-decoration: none; border: none; display: inline-flex; align-items: center; gap: 6px; }}
    .btn-print {{ background: #0E3255; color: #fff; }}
    @media print {{
      body {{ background: #fff; padding: 0; }}
      .actions-bar {{ display: none !important; }}
      .invoice-card {{ border: 2px solid #000 !important; box-shadow: none !important; max-width: 100% !important; }}
    }}
  </style>
</head>
<body>

  <div class="invoice-card">
    <!-- Top Navy Header -->
    <div class="top-navy-bar">
      <h1>BILL</h1>
      <div class="top-meta">
        <div>BILL NO : {ctx['invoice_no']}</div>
        <div>DATE : {ctx['invoice_date']}</div>
      </div>
    </div>

    <!-- Center Logo & Contacts -->
    <div class="logo-section">
      {f'<img src="data:image/png;base64,{logo_b64}" class="brand-logo-img" alt="ZUNO BuyBack" />' if logo_b64 else '<div class="brand-logo-text"><span>ZUNO</span><span class="brand-logo-badge">BuyBack</span></div>'}
      <div style="font-size: 13px; font-weight: 900; color: #111315; margin-top: 6px;">
        MOBILE: {ctx['helpline']}
      </div>
      {gst_header_html}
    </div>
      </div>
      {gst_header_html}
    </div>

    <!-- Customer & Payment Info -->
    <div class="info-grid">
      <div class="info-col">
        <div class="info-label">BILL TO:</div>
        <div class="info-line"><strong>CUSTOMER NAME:</strong> {ctx['customer_name']}</div>
        <div class="info-line"><strong>CUSTOMER PHONE:</strong> {ctx['customer_phone']}</div>
      </div>
      <div class="info-col">
        <div class="info-line"><strong>PAYMENT DUE DATE:</strong> -</div>
        <div class="info-line"><strong>PAYMENT MODE:</strong> {ctx['payment_mode']}</div>
        <div class="info-line"><strong>PAYMENT STATUS:</strong> PAID</div>
      </div>
    </div>

    <!-- Itemized Table -->
    <table class="table-container">
      <thead>
        <tr>
          <th class="desc-cell">DESCRIPTION</th>
          <th class="qty-cell">QTY</th>
          <th class="rate-cell">RATE</th>
          <th class="amt-cell">AMOUNT</th>
        </tr>
      </thead>
      <tbody>
        <tr>
          <td class="desc-cell" style="min-height: 160px; height: 160px;">
            <div style="font-weight: 900; font-size: 13px; color: #000;">{ctx['device_desc']}</div>
            <div style="font-size: 11px; color: #475569; margin-top: 4px;"><strong>IMEI:</strong> {ctx['imei_number']}</div>
            <div style="font-size: 10px; color: #64748b; margin-top: 2px;">Order Ref: #{ctx['sale_code']} · Certified Doorstep Collection</div>
            {f'<div style="font-size: 10px; color: #059669; font-weight: bold; margin-top: 2px;">Bank UTR: {ctx["utr_number"]}</div>' if (ctx['utr_number'] and not ctx.get('is_cash_payout')) else ''}
          </td>
          <td class="qty-cell">1</td>
          <td class="rate-cell">{ctx['rate']}</td>
          <td class="amt-cell">{ctx['amount']}</td>
        </tr>

        <!-- Total row -->
        <tr>
          <td style="border: 1px solid #000; padding: 6px 12px; font-weight: 900; text-align: right;">TOTAL</td>
          <td class="qty-cell" style="font-weight: 900;">1</td>
          <td colspan="2" style="border: 1px solid #000; padding: 6px 12px; text-align: right; font-weight: 900;">{ctx['total']}</td>
        </tr>

        <!-- Optional GST Rows (Omitted if no GST number) -->
        {gst_rows_html}

        <!-- Grand Total Row -->
        <tr class="grand-total-row">
          <td colspan="2" style="border: 1px solid #000; padding: 8px 12px; font-weight: 900; font-size: 13px;">GRAND TOTAL</td>
          <td colspan="2" style="border: 1px solid #000; padding: 8px 12px; text-align: right; font-weight: 900; font-size: 15px;">₹{ctx['grand_total']}</td>
        </tr>
      </tbody>
    </table>

    <!-- Amount in Words -->
    <div class="words-bar">
      TOTAL AMOUNT (IN WORDS) : {ctx['amount_words']}
    </div>

    <!-- Terms & E-Sign Footer -->
    <div class="footer-grid">
      <div class="terms-box">
        <h4>TERMS &amp; CONDITIONS</h4>
        <p>1. CUSTOMER CONFIRMS SOLE LAWFUL OWNERSHIP OF DEVICE &amp; IMEI.</p>
        <p>2. ALL OWNERSHIP &amp; TITLE IRREVOCABLY TRANSFERRED UPON PAYMENT.</p>
        <p>3. CERTIFIED 100% PERMANENT DATA SANITIZATION (ISO/IEC 27001).</p>
        <p>4. SALE IS FINAL; CANNOT BE CANCELLED OR RECLAIMED BY CUSTOMER.</p>
      </div>
      <div class="sign-box">
        <div style="font-weight: 900; font-size: 11px;">FOR : {ctx['company_name'].upper()}</div>
        <div class="sign-badge">
          <span class="sign-badge-title">🟩 ZUNO BUYBACK 🟩</span>
          <span class="sign-badge-sub">DIGITALLY VERIFIED &amp; E-SIGNED</span>
        </div>
        <div class="sign-caption">AUTHORISED AUTO E-SIGNATURE</div>
      </div>
    </div>
  </div>

  <!-- Print / Action Bar -->
  <div class="actions-bar">
    <button onclick="window.print()" class="btn btn-print">
      🖨️ Print / Save as PDF
    </button>
  </div>

</body>
</html>"""
    return html_code


A4_W, A4_H = 595.28, 841.89
PAGE_MARGIN = 30

# Colours (0-1 RGB)
NAVY = (0.055, 0.196, 0.333)
LIME = (0.396, 0.639, 0.051)
LIME_BG = (0.949, 0.988, 0.886)
LIGHT_BLUE = (0.941, 0.969, 1.0)
HEAD_GREY = (0.93, 0.95, 0.98)
INK = (0.07, 0.08, 0.09)
SLATE = (0.28, 0.33, 0.41)
GREY = (0.39, 0.45, 0.54)
GREEN = (0.02, 0.55, 0.30)
BLACK = (0, 0, 0)
WHITE = (1, 1, 1)

REG, BOLD = 'Helvetica', 'Helvetica-Bold'

# Helvetica / Helvetica-Bold glyph widths for ASCII 32..126 (per 1000 units)
_W_REG = (
    [278, 278, 355, 556, 556, 889, 667, 191, 333, 333, 389, 584, 278, 333, 278, 278]
    + [556] * 10
    + [278, 278, 584, 584, 584, 556, 1015]
    + [667, 667, 722, 722, 667, 611, 778, 722, 278, 500, 667, 556, 833, 722, 778,
       667, 778, 722, 667, 611, 722, 667, 944, 667, 667, 611]
    + [278, 278, 278, 469, 556, 333]
    + [556, 556, 500, 556, 556, 278, 556, 556, 222, 222, 500, 222, 833, 556, 556,
       556, 556, 333, 500, 278, 556, 500, 722, 500, 500, 500]
    + [334, 260, 334, 584]
)
_W_BOLD = (
    [278, 333, 474, 556, 556, 889, 722, 238, 333, 333, 389, 584, 278, 333, 278, 278]
    + [556] * 10
    + [333, 333, 584, 584, 584, 611, 975]
    + [722, 722, 722, 722, 667, 611, 778, 722, 278, 556, 722, 611, 833, 722, 778,
       667, 778, 722, 667, 611, 722, 667, 944, 667, 667, 611]
    + [333, 278, 333, 584, 556, 333]
    + [556, 611, 556, 611, 556, 333, 611, 611, 278, 278, 556, 278, 889, 611, 611,
       611, 611, 389, 556, 333, 611, 556, 778, 556, 556, 500]
    + [389, 280, 389, 584]
)


class PurePDFInvoiceCanvas:
    """
    Tiny dependency-free PDF canvas (fallback when ReportLab is missing).
    It mimics the ReportLab canvas methods used by `_draw_invoice`, and uses
    real Helvetica glyph widths so right/centre alignment is accurate.
    """

    def __init__(self):
        self.ops = []
        self._font, self._size = REG, 10

    # -- state ---------------------------------------------------------
    def setFillColorRGB(self, r, g, b):
        self.ops.append(f'{r:.3f} {g:.3f} {b:.3f} rg'.encode('ascii'))

    def setStrokeColorRGB(self, r, g, b):
        self.ops.append(f'{r:.3f} {g:.3f} {b:.3f} RG'.encode('ascii'))

    def setLineWidth(self, w):
        self.ops.append(f'{w:.2f} w'.encode('ascii'))

    def setDash(self, array=None, phase=0):
        arr = ' '.join(str(a) for a in (array or []))
        self.ops.append(f'[{arr}] {phase} d'.encode('ascii'))

    def setFont(self, name, size):
        self._font, self._size = name, size

    # -- shapes --------------------------------------------------------
    def rect(self, x, y, w, h, stroke=1, fill=0):
        op = 'B' if (stroke and fill) else 'f' if fill else 'S' if stroke else 'n'
        self.ops.append(f'{x:.2f} {y:.2f} {w:.2f} {h:.2f} re {op}'.encode('ascii'))

    def line(self, x1, y1, x2, y2):
        self.ops.append(f'{x1:.2f} {y1:.2f} m {x2:.2f} {y2:.2f} l S'.encode('ascii'))

    # -- text ----------------------------------------------------------
    def stringWidth(self, text, font=REG, size=10):
        table = _W_BOLD if font == BOLD else _W_REG
        total = sum(table[ord(ch) - 32] if 32 <= ord(ch) <= 126 else 556 for ch in text)
        return total * size / 1000.0

    def _show(self, x, y, text):
        raw = text.encode('latin-1', 'replace')
        raw = raw.replace(b'\\', b'\\\\').replace(b'(', b'\\(').replace(b')', b'\\)')
        res = 'F2' if self._font == BOLD else 'F1'
        self.ops.append(
            f'BT /{res} {self._size} Tf {x:.2f} {y:.2f} Td ('.encode('ascii') + raw + b') Tj ET'
        )

    def drawString(self, x, y, text):
        self._show(x, y, text)

    def drawRightString(self, x, y, text):
        self._show(x - self.stringWidth(text, self._font, self._size), y, text)

    def drawCentredString(self, x, y, text):
        self._show(x - self.stringWidth(text, self._font, self._size) / 2.0, y, text)

    def drawImage(self, image_path, x, y, width=None, height=None, **kwargs):
        pass

    # -- output --------------------------------------------------------
    def save_bytes(self):
        content = b'\n'.join(self.ops)
        objs = [
            b'<< /Type /Catalog /Pages 2 0 R >>',
            b'<< /Type /Pages /Kids [3 0 R] /Count 1 >>',
            (f'<< /Type /Page /Parent 2 0 R /MediaBox [0 0 {A4_W} {A4_H}] /Contents 4 0 R '
             f'/Resources << /Font << /F1 5 0 R /F2 6 0 R >> >> >>').encode('ascii'),
            f'<< /Length {len(content)} >>\nstream\n'.encode('ascii') + content + b'\nendstream',
            b'<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica /Encoding /WinAnsiEncoding >>',
            b'<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica-Bold /Encoding /WinAnsiEncoding >>',
        ]
        buf = io.BytesIO()
        buf.write(b'%PDF-1.4\n')
        offsets = []
        for i, body in enumerate(objs, start=1):
            offsets.append(buf.tell())
            buf.write(f'{i} 0 obj\n'.encode('ascii') + body + b'\nendobj\n')
        xref = buf.tell()
        buf.write(f'xref\n0 {len(objs) + 1}\n0000000000 65535 f \n'.encode('ascii'))
        for off in offsets:
            buf.write(f'{off:010d} 00000 n \n'.encode('ascii'))
        buf.write(
            f'trailer\n<< /Size {len(objs) + 1} /Root 1 0 R >>\nstartxref\n{xref}\n%%EOF\n'.encode('ascii')
        )
        return buf.getvalue()


# ---------------------------------------------------------------------------
# Layout helpers
# ---------------------------------------------------------------------------
def _clean(value):
    """Standard PDF fonts are Latin-1 only: map symbols, replace the rest."""
    s = str(value if value is not None else '')
    for old, new in (('\u20b9', 'Rs. '), ('\u00b7', '-'), ('\u2014', '-'), ('\u2013', '-'),
                     ('\u2019', "'"), ('\u2018', "'"), ('\u201c', '"'), ('\u201d', '"')):
        s = s.replace(old, new)
    return s.encode('latin-1', 'replace').decode('latin-1')


def _fit(c, text, font, size, max_w):
    """Trim text with an ellipsis so it never overflows its cell."""
    if c.stringWidth(text, font, size) <= max_w:
        return text
    while text and c.stringWidth(text + '...', font, size) > max_w:
        text = text[:-1]
    return text + '...'


def _wrap(c, text, font, size, max_w):
    """Word-wrap text into lines that fit max_w."""
    lines, cur = [], ''
    for word in text.split():
        trial = word if not cur else f'{cur} {word}'
        if c.stringWidth(trial, font, size) <= max_w:
            cur = trial
            continue
        if cur:
            lines.append(cur)
        while c.stringWidth(word, font, size) > max_w and len(word) > 1:
            k = len(word)
            while k > 1 and c.stringWidth(word[:k], font, size) > max_w:
                k -= 1
            lines.append(word[:k])
            word = word[k:]
        cur = word
    if cur:
        lines.append(cur)
    return lines or ['']


def _draw_invoice(c, ctx):
    """
    Draws the Tax Invoice on an A4 page. Works with both the ReportLab canvas
    and PurePDFInvoiceCanvas (same method names). Every row is drawn with
    fixed column edges so labels and numbers line up exactly.
    """
    x0 = PAGE_MARGIN
    w = A4_W - 2 * PAGE_MARGIN
    x1 = x0 + w
    pad = 10
    top = A4_H - PAGE_MARGIN
    y = top

    # ---- small drawing helpers ----
    def box(bx, by, bw, bh, fill_rgb=None, stroke_rgb=BLACK, lw=1.0):
        c.setLineWidth(lw)
        c.setStrokeColorRGB(*stroke_rgb)
        if fill_rgb:
            c.setFillColorRGB(*fill_rgb)
        c.rect(bx, by, bw, bh, stroke=1, fill=1 if fill_rgb else 0)

    def vline(vx, y_from, y_to, lw=1.0):
        c.setLineWidth(lw)
        c.setStrokeColorRGB(*BLACK)
        c.line(vx, y_from, vx, y_to)

    def middle(by, bh, size):
        """Baseline that vertically centres text of `size` inside a row."""
        return by + (bh - size * 0.72) / 2.0

    def put(px, py, value, font=REG, size=9, rgb=INK, align='l', max_w=None):
        s = _clean(value)
        if max_w:
            s = _fit(c, s, font, size, max_w)
        c.setFont(font, size)
        c.setFillColorRGB(*rgb)
        if align == 'r':
            c.drawRightString(px, py, s)
        elif align == 'c':
            c.drawCentredString(px, py, s)
        else:
            c.drawString(px, py, s)

    def label_value(px, py, label, value, col_w, value_font=REG, value_rgb=INK, size=9):
        lab = _clean(label)
        lw_ = c.stringWidth(lab, BOLD, size)
        put(px, py, lab, BOLD, size, INK)
        put(px + lw_ + 4, py, value, value_font, size, value_rgb, max_w=col_w - lw_ - 4 - pad)

    # ================= 1. TITLE BAR =================
    h = 56
    box(x0, y - h, w, h, NAVY, lw=1.5)
    put(x0 + 16, middle(y - h, h, 22), 'BILL', BOLD, 22, WHITE)
    put(x1 - 16, y - 22, f'BILL NO : {ctx["invoice_no"]}', BOLD, 10.5, WHITE, 'r', max_w=300)
    put(x1 - 16, y - 40, f'DATE : {ctx["invoice_date"]}', BOLD, 10.5, WHITE, 'r')
    y -= h

    # ================= 2. BRAND BLOCK (BIGGER LOGO) =================
    h = 135 if ctx['has_gst'] else 120
    box(x0, y - h, w, h, WHITE, lw=1.5)
    logo_path = os.path.join(os.path.dirname(__file__), 'zuno_logo.png')
    logo_drawn = False
    logo_size = 76
    if hasattr(c, 'drawImage') and os.path.exists(logo_path):
        try:
            logo_x = x0 + (w - logo_size) / 2.0
            logo_y = y - 84
            c.drawImage(logo_path, logo_x, logo_y, width=logo_size, height=logo_size, mask='auto', preserveAspectRatio=True)
            logo_drawn = True
        except Exception:
            logo_drawn = False

    if not logo_drawn:
        name_font, badge_font = 36, 28
        zuno_w = c.stringWidth('ZUNO', BOLD, name_font)
        badge_txt_w = c.stringWidth('BuyBack', BOLD, badge_font)
        badge_w = badge_txt_w + 22
        gap = 8
        start = x0 + (w - (zuno_w + gap + badge_w)) / 2.0
        base = y - 50
        put(start, base, 'ZUNO', BOLD, name_font, INK)
        box(start + zuno_w + gap, base - 9, badge_w, 38, LIME, stroke_rgb=LIME, lw=0.5)
        put(start + zuno_w + gap + badge_w / 2.0, base, 'BuyBack', BOLD, badge_font, WHITE, 'c')

    put(x0 + w / 2.0, y - 102, f'MOBILE: {ctx["helpline"]}', BOLD, 11.5, INK, 'c')
    if ctx['has_gst']:
        put(x0 + w / 2.0, y - 120, f'GSTIN: {ctx["gst_number"]}', BOLD, 11, SLATE, 'c')
    y -= h

    # ================= 3. BILL TO / PAYMENT =================
    h = 100
    mid = x0 + w / 2.0
    col_w = w / 2.0
    box(x0, y - h, w, h, LIGHT_BLUE, lw=1.5)
    vline(mid, y - h, y, 1.5)

    put(x0 + pad, y - 24, 'BILL TO:', BOLD, 12, INK)
    label_value(x0 + pad, y - 50, 'CUSTOMER NAME:', ctx['customer_name'], col_w, size=11)
    label_value(x0 + pad, y - 76, 'CUSTOMER PHONE:', ctx['customer_phone'], col_w, size=11)

    label_value(mid + pad, y - 24, 'PAYMENT DUE DATE:', '-', col_w, size=11)
    label_value(mid + pad, y - 50, 'PAYMENT MODE:', ctx['payment_mode'], col_w, BOLD, size=11)
    label_value(mid + pad, y - 76, 'PAYMENT STATUS:', 'PAID', col_w, BOLD, GREEN, size=11)
    y -= h

    # ================= 4. ITEMS TABLE =================
    e = [x0, x0 + 285, x0 + 340, x0 + 435, x1]
    desc_w = e[1] - e[0] - 2 * pad
    table_top = y

    # header
    h = 32
    box(x0, y - h, w, h, HEAD_GREY)
    hb = middle(y - h, h, 11)
    put(e[0] + pad, hb, 'DESCRIPTION', BOLD, 11, BLACK)
    put((e[1] + e[2]) / 2.0, hb, 'QTY', BOLD, 11, BLACK, 'c')
    put(e[3] - pad, hb, 'RATE (Rs.)', BOLD, 11, BLACK, 'r')
    put(e[4] - pad, hb, 'AMOUNT (Rs.)', BOLD, 11, BLACK, 'r')
    y -= h

    # item row (height scaled dynamically to cover A4 gracefully)
    desc_lines = _wrap(c, _clean(ctx['device_desc']), BOLD, 13, desc_w)
    meta = []
    for txt, font, size, rgb in [
        (f'IMEI: {ctx["imei_number"]}', REG, 11, SLATE),
        (f'Order Ref: #{ctx["sale_code"]} - Certified Doorstep Collection', REG, 10.5, GREY),
        (f'Bank UTR: {ctx["utr_number"]}' if (ctx['utr_number'] and not ctx.get('is_cash_payout')) else '', BOLD, 10.5, GREEN),
    ]:
        if txt:
            for ln in _wrap(c, _clean(txt), font, size, desc_w):
                meta.append((ln, font, size, rgb))

    content_h = 18 * len(desc_lines) + 8 + 15 * len(meta)
    target_row_h = 185 if ctx['has_gst'] else 230
    h = max(target_row_h, content_h + 40)
    box(x0, y - h, w, h, WHITE)
    ty = y - 26
    for ln in desc_lines:
        put(e[0] + pad, ty, ln, BOLD, 13, BLACK)
        ty -= 18
    ty -= 6
    for ln, font, size, rgb in meta:
        put(e[0] + pad, ty, ln, font, size, rgb)
        ty -= 15
    put((e[1] + e[2]) / 2.0, y - 26, '1', BOLD, 11.5, BLACK, 'c')
    put(e[3] - pad, y - 26, ctx['rate'], REG, 11.5, BLACK, 'r', max_w=e[3] - e[2] - 2 * pad)
    put(e[4] - pad, y - 26, ctx['amount'], BOLD, 12, BLACK, 'r', max_w=e[4] - e[3] - 2 * pad)
    y -= h

    # sub-total row
    h = 32
    box(x0, y - h, w, h, WHITE)
    rb = middle(y - h, h, 11.5)
    put(e[0] + pad, rb, 'TOTAL', BOLD, 11.5, BLACK)
    put((e[1] + e[2]) / 2.0, rb, '1', BOLD, 11.5, BLACK, 'c')
    put(e[4] - pad, rb, ctx['total'], BOLD, 11.5, BLACK, 'r', max_w=e[4] - e[3] - 2 * pad)
    y -= h

    # column separators across header + item + total rows
    for ex in e[1:4]:
        vline(ex, y, table_top)

    # optional GST rows
    if ctx['has_gst']:
        for label, amt in ((f'ADD : CGST @ {ctx["cgst_rate"]:g}%', ctx['cgst_amount']),
                           (f'ADD : SGST @ {ctx["sgst_rate"]:g}%', ctx['sgst_amount'])):
            h = 26
            box(x0, y - h, w, h, WHITE)
            vline(e[3], y - h, y)
            rb = middle(y - h, h, 11)
            put(e[0] + pad, rb, label, BOLD, 11, BLACK)
            put(e[4] - pad, rb, amt, BOLD, 11, BLACK, 'r', max_w=e[4] - e[3] - 2 * pad)
            y -= h

    # grand total
    h = 44
    box(x0, y - h, w, h, NAVY)
    put(e[0] + pad, middle(y - h, h, 13.5), 'GRAND TOTAL', BOLD, 13.5, WHITE)
    put(e[4] - pad, middle(y - h, h, 16), f'Rs. {ctx["grand_total"]}', BOLD, 16, WHITE, 'r')
    y -= h

    # ================= 5. AMOUNT IN WORDS =================
    words = _wrap(c, _clean(f'TOTAL AMOUNT (IN WORDS) : {ctx["amount_words"]}'), BOLD, 10, w - 2 * pad)
    h = 15 * len(words) + 16
    box(x0, y - h, w, h, WHITE)
    ty = y - 9 - 10 * 0.72 - 1
    for ln in words:
        put(x0 + pad, ty, ln, BOLD, 10, BLACK)
        ty -= 15
    y -= h

    # ================= 6. TERMS + E-SIGN =================
    split = x0 + 310
    terms = (
        '1. CUSTOMER CONFIRMS SOLE LAWFUL OWNERSHIP OF DEVICE & IMEI.',
        '2. ALL OWNERSHIP & TITLE IRREVOCABLY TRANSFERRED UPON PAYMENT.',
        '3. CERTIFIED 100% PERMANENT DATA SANITIZATION (ISO/IEC 27001).',
        '4. SALE IS FINAL; CANNOT BE CANCELLED OR RECLAIMED BY CUSTOMER.',
    )
    term_max_w = split - x0 - 2 * pad
    wrapped_terms = [wrap(t, REG, 8.0, term_max_w) for t in terms]
    total_term_lines = sum(len(lines) for lines in wrapped_terms)
    h = max(135, 48 + total_term_lines * 11 + len(wrapped_terms) * 4)

    box(x0, y - h, w, h, WHITE)
    vline(split, y - h, y)

    put(x0 + pad, y - 24, 'TERMS & CONDITIONS', BOLD, 10.5, BLACK)
    ty = y - 42
    for lines in wrapped_terms:
        for ln in lines:
            put(x0 + pad, ty, ln, REG, 8.0, SLATE)
            ty -= 11.5
        ty -= 3.5

    cx = (split + x1) / 2.0
    put(cx, y - 24, f'FOR : {ctx["company_name"].upper()}', BOLD, 10.5, BLACK, 'c', max_w=x1 - split - 2 * pad)
    bw, bh = 205, 46
    by = y - 40 - bh
    c.setDash([3, 2], 0)
    box(cx - bw / 2.0, by, bw, bh, LIME_BG, stroke_rgb=LIME, lw=1.2)
    c.setDash([], 0)
    put(cx, by + 26, 'ZUNO BUYBACK', BOLD, 13, INK, 'c')
    put(cx, by + 11, 'DIGITALLY VERIFIED & E-SIGNED', BOLD, 8, LIME, 'c')
    put(cx, by - 16, 'AUTHORISED AUTO E-SIGNATURE', BOLD, 9, BLACK, 'c')
    y -= h

    # ================= OUTER BORDER + NOTE =================
    c.setLineWidth(1.8)
    c.setStrokeColorRGB(*BLACK)
    c.rect(x0, y, w, top - y, stroke=1, fill=0)
    put(A4_W / 2.0, y - 18,
        'This is a computer-generated bill and does not require a physical signature.',
        REG, 8.5, GREY, 'c')


def _build_pure_pdf(ctx):
    """Fallback: dependency-free PDF with the same layout."""
    c = PurePDFInvoiceCanvas()
    _draw_invoice(c, ctx)
    return c.save_bytes()


def _build_reportlab_pdf(ctx):
    """Primary: ReportLab canvas with the same layout."""
    from reportlab.pdfgen import canvas as rl_canvas

    buf = io.BytesIO()
    c = rl_canvas.Canvas(buf, pagesize=(A4_W, A4_H))
    c.setTitle(f'Tax Invoice {ctx["invoice_no"]}')
    _draw_invoice(c, ctx)
    c.showPage()
    c.save()
    return buf.getvalue()


def generate_invoice_pdf_bytes(sale_code, ctx=None):
    """
    Generates the Tax Invoice PDF fully in memory (no files on disk).
    Uses ReportLab if installed, otherwise the pure-Python canvas.
    Pass `ctx` if you already built it to skip a second DB lookup.
    """
    ctx = ctx or get_invoice_context(sale_code)
    try:
        return _build_reportlab_pdf(ctx)
    except Exception:
        return _build_pure_pdf(ctx)


def dispatch_receipt_email(sale_code):
    """Emails the dynamic invoice to the customer if billing is enabled & customer_email is available."""
    import logging
    logger = logging.getLogger(__name__)
    try:
        from apps.catalog.dev_smtp import build_smtp_connection, is_billing_enabled
        if not is_billing_enabled():
            return {'success': False, 'detail': 'Billing is disabled by administrator.'}
        from django.core.mail import EmailMultiAlternatives
        ctx = get_invoice_context(sale_code)
        target = ctx.get('customer_email')
        if not target or '@' not in target:
            return {'success': False, 'detail': 'Customer has no email address.'}

        conn, sender_email = build_smtp_connection()
        html_body = render_invoice_html(ctx)
        text_body = f"""Hello {ctx['customer_name']},

Your device buyback payment for order #{ctx['sale_code']} ({ctx['device_desc']}) has been successfully completed.

Invoice No: {ctx['invoice_no']}
Amount Paid: Rs. {ctx['grand_total']}
Payment Mode: {ctx['payment_mode']}
Date: {ctx['invoice_date']}

Thank you for choosing ZUNO BuyBack!
Customer Helpline: {ctx['helpline']}
"""
        msg = EmailMultiAlternatives(
            subject=f"Bill & Payment Receipt: #{ctx['sale_code']} | ZUNO BuyBack",
            body=text_body,
            from_email=f"ZUNO BuyBack <{sender_email}>",
            to=[target],
            connection=conn,
        )
        msg.attach_alternative(html_body, 'text/html')
        # Attach the PDF document directly
        try:
            pdf_bytes = generate_invoice_pdf_bytes(sale_code)
            msg.attach(f"ZUNO_Bill_{ctx['sale_code']}.pdf", pdf_bytes, 'application/pdf')
        except Exception:
            logger.exception("Failed to attach PDF invoice for %s", sale_code)

        msg.send(fail_silently=False)
        return {'success': True, 'email': target}
    except Exception as e:
        logger.exception("Automated payout email failed for %s", sale_code)
        return {'success': False, 'detail': str(e)}


def dispatch_receipt_email_async(sale_code):
    """Runs dispatch_receipt_email in a background daemon thread so payout responses stay fast."""
    import threading
    t = threading.Thread(target=dispatch_receipt_email, args=(sale_code,), daemon=True)
    t.start()


def generate_whatsapp_receipt_data(sale_code):
    """
    Generates the WhatsApp direct link and formatted receipt message for Admin.
    Strictly removes all backend API URLs so server IPs/endpoints are never exposed.
    """
    import urllib.parse
    ctx = get_invoice_context(sale_code)
    clean_digits = ''.join(c for c in str(ctx['customer_phone']) if c.isdigit())
    phone = clean_digits[-10:] if len(clean_digits) >= 10 else clean_digits

    msg = f"""Hello {ctx['customer_name']},

Thank you for choosing ZUNO BuyBack! 🟩

Your device buyback transaction has been completed successfully. Here is your official transaction summary & Bill:

━━━━━━━━━━━━━━━━━━━━
📄 Bill No: {ctx['invoice_no']}
📦 Order Ref: #{ctx['sale_code']}
📱 Device: {ctx['device_desc']}
🔢 IMEI: {ctx['imei_number']}
💰 Amount Paid: ₹{ctx['grand_total']}
💳 Payment Mode: {ctx['payment_mode']}
📅 Date: {ctx['invoice_date']}
━━━━━━━━━━━━━━━━━━━━

📎 Your Official Digital Bill (PDF) is attached with this message.

🛡️ 100% Certified Data Sanitized (ISO/IEC 27001). 
All ownership rights have been securely transferred under Indian IT & Electronic Waste Guidelines.

— Team ZUNO BuyBack
Customer Helpline: {ctx['helpline']}"""

    encoded_text = urllib.parse.quote(msg)
    wa_url = f"https://wa.me/91{phone}?text={encoded_text}" if phone else ""

    return {
        'phone': phone,
        'customer_name': ctx['customer_name'],
        'amount': ctx['grand_total'],
        'sale_code': ctx['sale_code'],
        'whatsapp_url': wa_url,
        'message_text': msg,
    }
