import io
import html
import datetime
from django.shortcuts import get_object_or_404
from django.http import HttpResponse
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
    biz = BusinessSetting.get_settings() if hasattr(BusinessSetting, 'get_settings') else (BusinessSetting.objects.first() or BusinessSetting.objects.create())

    # Determine Payout & Payment details safely
    payment = sale.payment if hasattr(sale, 'payment') else None
    amount = float(sale.final_price or (payment.amount if payment else sale.quoted_price) or 0)
    
    pay_mode = "CASH"
    utr_no = ""
    paid_at = datetime.datetime.now()
    if payment:
        pay_mode = payment.get_payment_method_display().upper()
        utr_no = payment.utr_number or ""
        if payment.paid_at:
            paid_at = payment.paid_at
    elif sale.payment_preference == 'UPI':
        pay_mode = f"UPI ({sale.beneficiary_upi_id or 'DIRECT'})"

    # GST configuration
    gst_num = (getattr(biz, 'gst_number', '') or '').strip()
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
    inv_suffix = f"{payment.id:04d}" if payment else sale.sale_code.replace("PHN-", "")
    invoice_no = f"INV-{paid_at.strftime('%Y-%m')}-{inv_suffix}"

    return {
        'invoice_no': invoice_no,
        'invoice_date': date_str,
        'company_name': getattr(biz, 'company_name', 'ZUNO BuyBack') or 'ZUNO BuyBack',
        'helpline': getattr(biz, 'customer_helpline', '+91 90252 32453') or '+91 90252 32453',
        'gst_number': html.escape(gst_num),
        'has_gst': has_gst,
        'customer_name': html.escape(sale.customer_name or 'Valued Customer'),
        'customer_phone': html.escape(sale.customer_phone or '-'),
        'customer_email': html.escape(sale.customer_email or ''),
        'payment_mode': html.escape(pay_mode),
        'utr_number': html.escape(utr_no),
        'device_desc': html.escape(dev_desc),
        'imei_number': html.escape(imei_str),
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
    """Renders the pixel-perfect invoice layout matching the user's uploaded sample."""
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

    html = f"""<!DOCTYPE html>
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
    .btn-wa {{ background: #25D366; color: #fff; }}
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
    return html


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
Amount Paid: ₹{ctx['grand_total']}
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
        msg.send(fail_silently=True)
        return {'success': True, 'email': target}
    except Exception as e:
        print(f"Receipt email dispatch failed: {e}")
        return {'success': False, 'detail': str(e)}


def generate_whatsapp_receipt_data(sale_code):
    """Generates the WhatsApp direct link and formatted receipt message for Admin."""
    import urllib.parse
    ctx = get_invoice_context(sale_code)
    clean_digits = ''.join(c for c in str(ctx['customer_phone']) if c.isdigit())
    phone = clean_digits[-10:] if len(clean_digits) >= 10 else clean_digits

    # Live dynamic on-the-fly invoice URL (0 MB server disk storage)
    receipt_url = f"https://50-6-206-122.sslip.io/api/v1/payments/receipt-view/{ctx['sale_code']}/"

    msg = f"""Hello {ctx['customer_name']},

Thank you for choosing ZUNO BuyBack! 🟩

Your device buyback payment has been successfully completed. Here is your official transaction summary & digital Tax Invoice:

━━━━━━━━━━━━━━━━━━━━
📄 Invoice No: {ctx['invoice_no']}
📦 Order Ref: #{ctx['sale_code']}
📱 Device: {ctx['device_desc']}
🔢 IMEI: {ctx['imei_number']}
💰 Amount Paid: ₹{ctx['grand_total']}
💳 Payment Mode: {ctx['payment_mode']}
📅 Date: {ctx['invoice_date']}
━━━━━━━━━━━━━━━━━━━━

📥 View & Download Your Official Tax Invoice / Receipt:
{receipt_url}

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
        'receipt_url': receipt_url,
        'whatsapp_url': wa_url,
        'message_text': msg,
    }

