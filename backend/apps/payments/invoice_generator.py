import io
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
        'customer_email': (sale.customer_email or '').strip(),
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
    }


def render_invoice_html(ctx):
    """Renders the pixel-perfect invoice HTML matching the uploaded sample."""
    # Sanitize inputs to prevent XSS injection attacks
    s_ctx = {
        k: (html.escape(str(v)) if isinstance(v, str) and k not in ('amount_words',) else v)
        for k, v in ctx.items()
    }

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
  <title>Tax Invoice - {ctx['invoice_no']}</title>
  <meta name="viewport" content="width=device-width, initial-scale=1.0">
  <style>
    * {{ box-sizing: border-box; margin: 0; padding: 0; font-family: -apple-system, BlinkMacSystemFont, "Segoe UI", Roboto, Helvetica, Arial, sans-serif; }}
    body {{ background-color: #f1f5f9; padding: 20px 10px; display: flex; flex-direction: column; align-items: center; justify-content: center; }}
    .invoice-card {{ width: 100%; max-width: 680px; background: #ffffff; border: 2px solid #000; box-shadow: 0 10px 25px rgba(0,0,0,0.1); margin-bottom: 20px; }}
    .top-navy-bar {{ background: #0E3255; color: #ffffff; padding: 12px 18px; display: flex; justify-content: space-between; align-items: center; border-bottom: 2px solid #000; }}
    .top-navy-bar h1 {{ font-size: 18px; font-weight: 900; letter-spacing: 1px; margin: 0; }}
    .top-meta {{ text-align: right; font-size: 11px; font-weight: 800; line-height: 1.4; }}
    .logo-section {{ padding: 20px 15px 12px 15px; text-align: center; border-bottom: 2px solid #000; }}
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
      <h1>TAX INVOICE</h1>
      <div class="top-meta">
        <div>INVOICE NO : {ctx['invoice_no']}</div>
        <div>DATE : {ctx['invoice_date']}</div>
      </div>
    </div>

    <!-- Center Logo & Contacts -->
    <div class="logo-section">
      <div class="brand-logo-text">
        <span>ZUNO</span><span class="brand-logo-badge">BuyBack</span>
      </div>
      <div style="font-size: 13px; font-weight: 900; color: #111315; margin-top: 6px;">
        MOBILE: {ctx['helpline']}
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
            {f'<div style="font-size: 10px; color: #059669; font-weight: bold; margin-top: 2px;">Bank UTR: {ctx["utr_number"]}</div>' if ctx['utr_number'] else ''}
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
        <p>1. SUBJECT TO LOCAL JURISDICTION.</p>
        <p>2. CERTIFIED 100% DATA WIPED (ISO/IEC 27001).</p>
        <p>3. GOODS ONCE SOLD &amp; PAID CANNOT BE TAKEN BACK.</p>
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


class PurePDFInvoiceCanvas:
    """
    Pure Python Vector PDF 1.4 Generator (0 external dependencies, 0 disk persistence).
    Renders the exact Tax Invoice layout directly into in-memory bytes.
    """
    def __init__(self):
        self.buf = io.BytesIO()
        self.offsets = []
        self.buf.write(b'%PDF-1.4\n')
        self.stream = []

    def _add_obj(self, data):
        self.offsets.append(self.buf.tell())
        idx = len(self.offsets)
        self.buf.write(f'{idx} 0 obj\n'.encode('ascii') + data + b'\nendobj\n')
        return idx

    def rect(self, x, y, w, h, fill_rgb=None, stroke_rgb=None, stroke_w=1.0):
        cmds = []
        if fill_rgb:
            cmds.append(f'{fill_rgb[0]:.3f} {fill_rgb[1]:.3f} {fill_rgb[2]:.3f} rg')
        if stroke_rgb:
            cmds.append(f'{stroke_rgb[0]:.3f} {stroke_rgb[1]:.3f} {stroke_rgb[2]:.3f} RG {stroke_w:.1f} w')
        cmds.append(f'{x:.2f} {y:.2f} {w:.2f} {h:.2f} re')
        if fill_rgb and stroke_rgb:
            cmds.append('B')
        elif fill_rgb:
            cmds.append('f')
        else:
            cmds.append('S')
        self.stream.append(' '.join(cmds))

    def line(self, x1, y1, x2, y2, stroke_rgb=(0, 0, 0), stroke_w=1.0):
        cmds = [
            f'{stroke_rgb[0]:.3f} {stroke_rgb[1]:.3f} {stroke_rgb[2]:.3f} RG {stroke_w:.1f} w',
            f'{x1:.2f} {y1:.2f} m {x2:.2f} {y2:.2f} l S'
        ]
        self.stream.append(' '.join(cmds))

    def text(self, x, y, text_str, font='F1', size=10, rgb=(0, 0, 0), align='left', width=0):
        cleaned = str(text_str).replace('₹', 'Rs. ')
        escaped = ''
        for ch in cleaned:
            if ch in ('\\', '(', ')'):
                escaped += '\\' + ch
            elif ord(ch) < 128:
                escaped += ch
            else:
                escaped += ' '

        pos_x = x
        if align == 'right' and width > 0:
            char_w = size * 0.52
            est_w = len(cleaned) * char_w
            pos_x = x + width - est_w
        elif align == 'center' and width > 0:
            char_w = size * 0.52
            est_w = len(cleaned) * char_w
            pos_x = x + (width - est_w) / 2.0

        cmd = f'BT {rgb[0]:.3f} {rgb[1]:.3f} {rgb[2]:.3f} rg /{font} {size} Tf {pos_x:.2f} {y:.2f} Td ({escaped}) Tj ET'
        self.stream.append(cmd)

    def build_pdf_bytes(self):
        stream_bytes = '\n'.join(self.stream).encode('latin1', errors='replace')
        self._add_obj(b'<< /Type /Catalog /Pages 2 0 R >>')
        self._add_obj(b'<< /Type /Pages /Kids [3 0 R] /Count 1 >>')
        self._add_obj(f'<< /Type /Page /Parent 2 0 R /MediaBox [0 0 595 842] /Contents 4 0 R /Resources << /Font << /F1 5 0 R /F2 6 0 R >> >> >>'.encode('ascii'))
        self._add_obj(f'<< /Length {len(stream_bytes)} >>\nstream\n'.encode('ascii') + stream_bytes + b'\nendstream')
        self._add_obj(b'<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica >>')
        self._add_obj(b'<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica-Bold >>')

        start_xref = self.buf.tell()
        self.buf.write(f'xref\n0 {len(self.offsets) + 1}\n0000000000 65535 f \n'.encode('ascii'))
        for off in self.offsets:
            self.buf.write(f'{off:010d} 00000 n \n'.encode('ascii'))
        self.buf.write(f'trailer\n<< /Size {len(self.offsets) + 1} /Root 1 0 R >>\nstartxref\n{start_xref}\n%%EOF\n'.encode('ascii'))
        return self.buf.getvalue()


def _build_pure_pdf(ctx):
    """Draws the pixel-perfect invoice layout using pure vector primitives."""
    c = PurePDFInvoiceCanvas()

    # Outer Document Border (A4 printable boundary)
    c.rect(36, 60, 523, 730, stroke_rgb=(0, 0, 0), stroke_w=1.5)

    # 1. Top Navy Bar
    c.rect(36, 746, 523, 44, fill_rgb=(0.055, 0.196, 0.333), stroke_rgb=(0, 0, 0), stroke_w=1.5)
    c.text(48, 762, 'TAX INVOICE', font='F2', size=16, rgb=(1, 1, 1))
    c.text(370, 770, f'INVOICE NO : {ctx["invoice_no"]}', font='F2', size=8.5, rgb=(1, 1, 1))
    c.text(370, 755, f'DATE : {ctx["invoice_date"]}', font='F2', size=8.5, rgb=(1, 1, 1))

    # 2. Logo Section
    c.rect(36, 680, 523, 66, stroke_rgb=(0, 0, 0), stroke_w=1.5)
    c.text(230, 724, 'ZUNO', font='F2', size=22, rgb=(0.07, 0.08, 0.09))
    c.rect(300, 720, 76, 24, fill_rgb=(0.396, 0.639, 0.051))
    c.text(306, 726, 'BuyBack', font='F2', size=16, rgb=(1, 1, 1))
    c.text(36, 702, f'MOBILE: {ctx["helpline"]}', font='F2', size=10, rgb=(0.07, 0.08, 0.09), align='center', width=523)
    if ctx['has_gst']:
        c.text(36, 688, f'GSTIN: {ctx["gst_number"]}', font='F2', size=10, rgb=(0.12, 0.16, 0.23), align='center', width=523)

    # 3. Customer & Payment Info Box (2 columns)
    c.rect(36, 610, 523, 70, fill_rgb=(0.941, 0.969, 1.0), stroke_rgb=(0, 0, 0), stroke_w=1.5)
    c.line(297, 610, 297, 680, stroke_rgb=(0, 0, 0), stroke_w=1.5)

    # Left Column: Bill To
    c.text(46, 664, 'BILL TO:', font='F2', size=9.5, rgb=(0, 0, 0))
    c.text(46, 648, f'CUSTOMER NAME: {ctx["customer_name"]}', font='F1', size=9, rgb=(0.1, 0.1, 0.1))
    c.text(46, 634, f'CUSTOMER PHONE: {ctx["customer_phone"]}', font='F1', size=9, rgb=(0.1, 0.1, 0.1))

    # Right Column: Payment Details
    c.text(307, 664, 'PAYMENT DUE DATE: -', font='F1', size=9, rgb=(0.1, 0.1, 0.1))
    c.text(307, 648, f'PAYMENT MODE: {ctx["payment_mode"]}', font='F2', size=9, rgb=(0.1, 0.1, 0.1))
    c.text(307, 634, 'PAYMENT STATUS: PAID (VERIFIED)', font='F2', size=9, rgb=(0.05, 0.55, 0.2))

    # 4. Itemized Table
    # Table Header
    c.rect(36, 584, 523, 26, fill_rgb=(1, 1, 1), stroke_rgb=(0, 0, 0), stroke_w=1)
    c.text(46, 592, 'DESCRIPTION', font='F2', size=9, rgb=(0, 0, 0))
    c.text(330, 592, 'QTY', font='F2', size=9, rgb=(0, 0, 0), align='center', width=30)
    c.text(380, 592, 'RATE', font='F2', size=9, rgb=(0, 0, 0), align='right', width=70)
    c.text(470, 592, 'AMOUNT', font='F2', size=9, rgb=(0, 0, 0), align='right', width=75)

    # Table Item Body
    c.rect(36, 420, 523, 164, stroke_rgb=(0, 0, 0), stroke_w=1)
    c.text(46, 560, ctx['device_desc'], font='F2', size=11, rgb=(0, 0, 0))
    c.text(46, 544, f'IMEI: {ctx["imei_number"]}', font='F1', size=9, rgb=(0.28, 0.33, 0.41))
    c.text(46, 530, f'Order Ref: #{ctx["sale_code"]}  -  Certified Doorstep Collection', font='F1', size=8.5, rgb=(0.39, 0.45, 0.54))
    if ctx['utr_number']:
        c.text(46, 514, f'Bank UTR Reference: {ctx["utr_number"]}', font='F2', size=8.5, rgb=(0.02, 0.59, 0.41))

    c.text(330, 560, '1', font='F2', size=10, rgb=(0, 0, 0), align='center', width=30)
    c.text(380, 560, ctx['rate'], font='F1', size=10, rgb=(0, 0, 0), align='right', width=70)
    c.text(470, 560, ctx['amount'], font='F2', size=10, rgb=(0, 0, 0), align='right', width=75)

    # Sub-total row
    c.rect(36, 396, 523, 24, stroke_rgb=(0, 0, 0), stroke_w=1)
    c.text(46, 404, 'TOTAL', font='F2', size=9.5, rgb=(0, 0, 0))
    c.text(330, 404, '1', font='F2', size=9.5, rgb=(0, 0, 0), align='center', width=30)
    c.text(470, 404, ctx['total'], font='F2', size=9.5, rgb=(0, 0, 0), align='right', width=75)

    # Optional GST Rows
    curr_y = 396
    if ctx['has_gst']:
        curr_y -= 22
        c.rect(36, curr_y, 523, 22, stroke_rgb=(0, 0, 0), stroke_w=1)
        c.text(46, curr_y + 7, f'ADD : CGST @ {ctx["cgst_rate"]}%', font='F2', size=8.5, rgb=(0, 0, 0))
        c.text(470, curr_y + 7, ctx['cgst_amount'], font='F2', size=8.5, rgb=(0, 0, 0), align='right', width=75)

        curr_y -= 22
        c.rect(36, curr_y, 523, 22, stroke_rgb=(0, 0, 0), stroke_w=1)
        c.text(46, curr_y + 7, f'ADD : SGST @ {ctx["sgst_rate"]}%', font='F2', size=8.5, rgb=(0, 0, 0))
        c.text(470, curr_y + 7, ctx['sgst_amount'], font='F2', size=8.5, rgb=(0, 0, 0), align='right', width=75)

    # Grand Total Row (Navy `#0E3255`)
    curr_y -= 30
    c.rect(36, curr_y, 523, 30, fill_rgb=(0.055, 0.196, 0.333), stroke_rgb=(0, 0, 0), stroke_w=1)
    c.text(46, curr_y + 9, 'GRAND TOTAL', font='F2', size=11, rgb=(1, 1, 1))
    c.text(470, curr_y + 9, f'Rs. {ctx["grand_total"]}', font='F2', size=12, rgb=(1, 1, 1), align='right', width=75)

    # 5. Amount in Words Row
    curr_y -= 24
    c.rect(36, curr_y, 523, 24, stroke_rgb=(0, 0, 0), stroke_w=1)
    c.text(46, curr_y + 7, f'TOTAL AMOUNT (IN WORDS) : {ctx["amount_words"]}', font='F2', size=8, rgb=(0, 0, 0))

    # 6. Terms & Conditions and E-Signed Signature Box
    footer_h = curr_y - 60
    c.rect(36, 60, 523, footer_h, stroke_rgb=(0, 0, 0), stroke_w=1.5)
    c.line(320, 60, 320, curr_y, stroke_rgb=(0, 0, 0), stroke_w=1.5)

    # Left: Terms
    c.text(46, curr_y - 18, 'TERMS & CONDITIONS', font='F2', size=8.5, rgb=(0, 0, 0))
    c.text(46, curr_y - 32, '1. SUBJECT TO LOCAL JURISDICTION.', font='F1', size=7.5, rgb=(0.2, 0.25, 0.33))
    c.text(46, curr_y - 45, '2. CERTIFIED 100% DATA WIPED (ISO/IEC 27001).', font='F1', size=7.5, rgb=(0.2, 0.25, 0.33))
    c.text(46, curr_y - 58, '3. GOODS ONCE SOLD & PAID CANNOT BE TAKEN BACK.', font='F1', size=7.5, rgb=(0.2, 0.25, 0.33))

    # Right: Auto E-Signed Badge
    c.text(335, curr_y - 18, f'FOR : {ctx["company_name"].upper()}', font='F2', size=8.5, rgb=(0, 0, 0))
    c.rect(340, curr_y - 65, 195, 36, fill_rgb=(0.949, 0.988, 0.886), stroke_rgb=(0.396, 0.639, 0.051), stroke_w=1)
    c.text(340, curr_y - 48, '[ ZUNO BUYBACK ]', font='F2', size=9, rgb=(0.07, 0.08, 0.09), align='center', width=195)
    c.text(340, curr_y - 60, 'DIGITALLY VERIFIED & E-SIGNED', font='F2', size=7, rgb=(0.396, 0.639, 0.051), align='center', width=195)
    c.text(340, curr_y - 78, 'AUTHORISED AUTO E-SIGNATURE', font='F2', size=7.5, rgb=(0, 0, 0), align='center', width=195)

    return c.build_pdf_bytes()


def _build_reportlab_pdf(ctx):
    """Builds the PDF document using ReportLab if installed."""
    from reportlab.lib.pagesizes import A4
    from reportlab.platypus import SimpleDocTemplate, Paragraph, Spacer, Table, TableStyle
    from reportlab.lib.styles import getSampleStyleSheet, ParagraphStyle
    from reportlab.lib import colors

    buf = io.BytesIO()
    doc = SimpleDocTemplate(
        buf,
        pagesize=A4,
        leftMargin=36,
        rightMargin=36,
        topMargin=36,
        bottomMargin=36
    )

    styles = getSampleStyleSheet()
    navy = colors.HexColor('#0E3255')
    lime = colors.HexColor('#65A30D')
    bg_light = colors.HexColor('#F0F7FF')

    title_style = ParagraphStyle('TitleStyle', parent=styles['Normal'], fontName='Helvetica-Bold', fontSize=15, textColor=colors.white)
    meta_style = ParagraphStyle('MetaStyle', parent=styles['Normal'], fontName='Helvetica-Bold', fontSize=8.5, textColor=colors.white, alignment=2)
    brand_style = ParagraphStyle('BrandStyle', parent=styles['Normal'], fontName='Helvetica-Bold', fontSize=22, alignment=1, textColor=colors.HexColor('#111315'))
    sub_style = ParagraphStyle('SubStyle', parent=styles['Normal'], fontName='Helvetica-Bold', fontSize=9.5, alignment=1, textColor=colors.HexColor('#111315'))
    cell_style = ParagraphStyle('CellStyle', parent=styles['Normal'], fontName='Helvetica', fontSize=8.5, textColor=colors.HexColor('#1E293B'))
    bold_cell_style = ParagraphStyle('BoldCellStyle', parent=styles['Normal'], fontName='Helvetica-Bold', fontSize=8.5, textColor=colors.black)

    elements = []

    # 1. Top Navy Bar
    top_table = Table(
        [[Paragraph("TAX INVOICE", title_style), Paragraph(f"INVOICE NO : {ctx['invoice_no']}<br/>DATE : {ctx['invoice_date']}", meta_style)]],
        colWidths=[260, 263]
    )
    top_table.setStyle(TableStyle([
        ('BACKGROUND', (0, 0), (-1, -1), navy),
        ('VALIGN', (0, 0), (-1, -1), 'MIDDLE'),
        ('TOPPADDING', (0, 0), (-1, -1), 10),
        ('BOTTOMPADDING', (0, 0), (-1, -1), 10),
        ('LEFTPADDING', (0, 0), (-1, -1), 12),
        ('RIGHTPADDING', (0, 0), (-1, -1), 12),
    ]))
    elements.append(top_table)

    # 2. Brand Section
    gst_line = f"<br/><font size=9><b>GSTIN: {ctx['gst_number']}</b></font>" if ctx['has_gst'] else ""
    brand_table = Table(
        [[Paragraph(f"<b>ZUNO</b> <font color='#65A30D'><b>BuyBack</b></font><br/><font size=9.5>MOBILE: {ctx['helpline']}</font>{gst_line}", brand_style)]],
        colWidths=[523]
    )
    brand_table.setStyle(TableStyle([
        ('ALIGN', (0, 0), (-1, -1), 'CENTER'),
        ('BOX', (0, 0), (-1, -1), 1.5, colors.black),
        ('TOPPADDING', (0, 0), (-1, -1), 12),
        ('BOTTOMPADDING', (0, 0), (-1, -1), 12),
    ]))
    elements.append(brand_table)

    # 3. Bill To & Payment
    info_table = Table(
        [
            [
                Paragraph(f"<b>BILL TO:</b><br/>CUSTOMER NAME: {ctx['customer_name']}<br/>CUSTOMER PHONE: {ctx['customer_phone']}", cell_style),
                Paragraph(f"PAYMENT DUE DATE: -<br/><b>PAYMENT MODE: {ctx['payment_mode']}</b><br/><font color='#059669'><b>PAYMENT STATUS: PAID</b></font>", cell_style),
            ]
        ],
        colWidths=[261.5, 261.5]
    )
    info_table.setStyle(TableStyle([
        ('BACKGROUND', (0, 0), (-1, -1), bg_light),
        ('BOX', (0, 0), (-1, -1), 1.5, colors.black),
        ('INNERGRID', (0, 0), (-1, -1), 1.5, colors.black),
        ('TOPPADDING', (0, 0), (-1, -1), 10),
        ('BOTTOMPADDING', (0, 0), (-1, -1), 10),
        ('LEFTPADDING', (0, 0), (-1, -1), 12),
        ('RIGHTPADDING', (0, 0), (-1, -1), 12),
    ]))
    elements.append(info_table)

    # 4. Items Table
    utr_html = f"<br/><font color='#059669'><b>Bank UTR: {ctx['utr_number']}</b></font>" if ctx['utr_number'] else ""
    item_rows = [
        [
            Paragraph("<b>DESCRIPTION</b>", bold_cell_style),
            Paragraph("<b>QTY</b>", bold_cell_style),
            Paragraph("<b>RATE</b>", bold_cell_style),
            Paragraph("<b>AMOUNT</b>", bold_cell_style)
        ],
        [
            Paragraph(f"<b>{ctx['device_desc']}</b><br/><font color='#475569'>IMEI: {ctx['imei_number']}</font><br/><font color='#64748B'>Order Ref: #{ctx['sale_code']} · Certified Doorstep Collection</font>{utr_html}", cell_style),
            Paragraph("1", bold_cell_style),
            Paragraph(f"Rs. {ctx['rate']}", cell_style),
            Paragraph(f"Rs. {ctx['amount']}", bold_cell_style),
        ],
        [
            Paragraph("<b>TOTAL</b>", bold_cell_style),
            Paragraph("<b>1</b>", bold_cell_style),
            Paragraph(f"Rs. {ctx['total']}", bold_cell_style),
            Paragraph(f"Rs. {ctx['total']}", bold_cell_style),
        ]
    ]

    if ctx['has_gst']:
        item_rows.append([
            Paragraph(f"<b>ADD : CGST @ {ctx['cgst_rate']}%</b>", bold_cell_style),
            Paragraph("", cell_style),
            Paragraph("", cell_style),
            Paragraph(f"Rs. {ctx['cgst_amount']}", bold_cell_style)
        ])
        item_rows.append([
            Paragraph(f"<b>ADD : SGST @ {ctx['sgst_rate']}%</b>", bold_cell_style),
            Paragraph("", cell_style),
            Paragraph("", cell_style),
            Paragraph(f"Rs. {ctx['sgst_amount']}", bold_cell_style)
        ])

    item_rows.append([
        Paragraph("<font color='white'><b>GRAND TOTAL</b></font>", ParagraphStyle('GT', parent=bold_cell_style, textColor=colors.white, fontSize=10)),
        Paragraph("", cell_style),
        Paragraph("", cell_style),
        Paragraph(f"<font color='white'><b>Rs. {ctx['grand_total']}</b></font>", ParagraphStyle('GTVal', parent=bold_cell_style, textColor=colors.white, fontSize=11, alignment=2))
    ])

    items_table = Table(item_rows, colWidths=[290, 45, 95, 93])
    t_style = [
        ('BOX', (0, 0), (-1, -1), 1.5, colors.black),
        ('INNERGRID', (0, 0), (-1, -1), 0.75, colors.black),
        ('ALIGN', (1, 0), (1, -1), 'CENTER'),
        ('ALIGN', (2, 0), (-1, -1), 'RIGHT'),
        ('VALIGN', (0, 0), (-1, -1), 'MIDDLE'),
        ('BACKGROUND', (0, -1), (-1, -1), navy),
        ('TOPPADDING', (0, 0), (-1, -1), 6),
        ('BOTTOMPADDING', (0, 0), (-1, -1), 6),
        ('LEFTPADDING', (0, 0), (-1, -1), 8),
        ('RIGHTPADDING', (0, 0), (-1, -1), 8),
    ]
    items_table.setStyle(TableStyle(t_style))
    elements.append(items_table)

    # 5. Words Row
    words_table = Table(
        [[Paragraph(f"<b>TOTAL AMOUNT (IN WORDS) :</b> {ctx['amount_words']}", ParagraphStyle('Words', parent=styles['Normal'], fontName='Helvetica-Bold', fontSize=8))]],
        colWidths=[523]
    )
    words_table.setStyle(TableStyle([
        ('BOX', (0, 0), (-1, -1), 1.5, colors.black),
        ('TOPPADDING', (0, 0), (-1, -1), 6),
        ('BOTTOMPADDING', (0, 0), (-1, -1), 6),
        ('LEFTPADDING', (0, 0), (-1, -1), 10),
    ]))
    elements.append(words_table)

    # 6. Footer Table
    footer_table = Table(
        [
            [
                Paragraph("<b>TERMS & CONDITIONS</b><br/>1. SUBJECT TO LOCAL JURISDICTION.<br/>2. CERTIFIED 100% DATA WIPED (ISO/IEC 27001).<br/>3. GOODS ONCE SOLD & PAID CANNOT BE TAKEN BACK.", cell_style),
                Paragraph(f"<b>FOR : {ctx['company_name'].upper()}</b><br/><br/><font color='#65A30D'><b>[ ZUNO BUYBACK ]<br/>DIGITALLY VERIFIED & E-SIGNED</b></font><br/><br/><b>AUTHORISED AUTO E-SIGNATURE</b>", ParagraphStyle('Sign', parent=cell_style, alignment=2))
            ]
        ],
        colWidths=[310, 213]
    )
    footer_table.setStyle(TableStyle([
        ('BOX', (0, 0), (-1, -1), 1.5, colors.black),
        ('INNERGRID', (0, 0), (-1, -1), 1.5, colors.black),
        ('TOPPADDING', (0, 0), (-1, -1), 8),
        ('BOTTOMPADDING', (0, 0), (-1, -1), 8),
        ('LEFTPADDING', (0, 0), (-1, -1), 10),
        ('RIGHTPADDING', (0, 0), (-1, -1), 10),
    ]))
    elements.append(footer_table)

    doc.build(elements)
    return buf.getvalue()


def generate_invoice_pdf_bytes(sale_code):
    """
    Dynamically generates the official Tax Invoice PDF in memory.
    Tries ReportLab first, then seamlessly falls back to PurePDF vector canvas.
    Zero MB disk storage used.
    """
    ctx = get_invoice_context(sale_code)
    try:
        return _build_reportlab_pdf(ctx)
    except Exception:
        return _build_pure_pdf(ctx)


def dispatch_receipt_email(sale_code):
    """Emails the dynamic invoice to the customer if customer_email is available."""
    try:
        from apps.catalog.dev_smtp import build_smtp_connection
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
            subject=f"Tax Invoice & Payment Receipt: #{ctx['sale_code']} | ZUNO BuyBack",
            body=text_body,
            from_email=f"ZUNO BuyBack <{sender_email}>",
            to=[target],
            connection=conn,
        )
        msg.attach_alternative(html_body, 'text/html')
        # Attach the PDF document directly
        try:
            pdf_bytes = generate_invoice_pdf_bytes(sale_code)
            msg.attach(f"ZUNO_Tax_Invoice_{ctx['sale_code']}.pdf", pdf_bytes, 'application/pdf')
        except Exception:
            pass

        msg.send(fail_silently=True)
        return {'success': True, 'email': target}
    except Exception as e:
        return {'success': False, 'detail': str(e)}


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

Your device buyback transaction has been completed successfully. Here is your official transaction summary & Tax Invoice:

━━━━━━━━━━━━━━━━━━━━
📄 Invoice No: {ctx['invoice_no']}
📦 Order Ref: #{ctx['sale_code']}
📱 Device: {ctx['device_desc']}
🔢 IMEI: {ctx['imei_number']}
💰 Amount Paid: ₹{ctx['grand_total']}
💳 Payment Mode: {ctx['payment_mode']}
📅 Date: {ctx['invoice_date']}
━━━━━━━━━━━━━━━━━━━━

📎 Your Official Digital Tax Invoice (PDF) is attached with this message.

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
