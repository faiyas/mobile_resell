import base64
import hashlib
import hmac
import os
import secrets
from django.conf import settings
from django.core.mail import get_connection
from .models import CMSHomeSection

DEV_SMTP_SECTION_TYPE = 'DEV_SMTP_SETTINGS'


def verify_dev_pin(pin: str) -> bool:
    expected = str(os.environ.get('DEV_SMTP_PIN', '9565')).strip()
    provided = str(pin or '').strip()
    return bool(provided) and hmac.compare_digest(provided, expected)


def _derive_key() -> bytes:
    secret = str(getattr(settings, 'SECRET_KEY', 'zuno-fallback-key')).encode('utf-8')
    return hashlib.sha256(b'zuno-dev-smtp-v1:' + secret).digest()


def _encrypt_secret(plaintext: str) -> str:
    if not plaintext:
        return ''
    key = _derive_key()
    nonce = secrets.token_bytes(16)
    raw = plaintext.encode('utf-8')
    stream = bytearray()
    counter = 0
    while len(stream) < len(raw):
        block = hashlib.sha256(key + nonce + counter.to_bytes(4, 'big')).digest()
        stream.extend(block)
        counter += 1
    cipher = bytes(b ^ stream[i] for i, b in enumerate(raw))
    mac = hmac.new(key, nonce + cipher, hashlib.sha256).digest()
    return base64.urlsafe_b64encode(nonce + mac + cipher).decode('ascii')


def _decrypt_secret(token: str) -> str:
    if not token:
        return ''
    try:
        blob = base64.urlsafe_b64decode(token.encode('ascii'))
        if len(blob) < 48:
            return ''
        nonce, mac, cipher = blob[:16], blob[16:48], blob[48:]
        key = _derive_key()
        expected_mac = hmac.new(key, nonce + cipher, hashlib.sha256).digest()
        if not hmac.compare_digest(mac, expected_mac):
            return ''
        stream = bytearray()
        counter = 0
        while len(stream) < len(cipher):
            block = hashlib.sha256(key + nonce + counter.to_bytes(4, 'big')).digest()
            stream.extend(block)
            counter += 1
        plain = bytes(b ^ stream[i] for i, b in enumerate(cipher))
        return plain.decode('utf-8')
    except Exception:
        return ''


def _mask_secret(secret: str) -> str:
    if not secret:
        return ''
    if len(secret) <= 4:
        return '•' * len(secret)
    return '•' * (len(secret) - 4) + secret[-4:]


def get_dev_smtp_public_status() -> dict:
    sec = CMSHomeSection.objects.filter(section_type=DEV_SMTP_SECTION_TYPE).first()
    data = sec.data_json if (sec and isinstance(sec.data_json, dict)) else {}
    sender_email = str(data.get('sender_email') or '').strip()
    smtp_host = str(data.get('smtp_host') or 'smtp.gmail.com').strip()
    smtp_port = int(data.get('smtp_port') or 587)
    enc_pw = str(data.get('app_password_enc') or '').strip()
    dec_pw = _decrypt_secret(enc_pw) if enc_pw else ''
    return {
        'sender_email': sender_email,
        'smtp_host': smtp_host,
        'smtp_port': smtp_port,
        'is_configured': bool(sender_email and dec_pw),
        'masked_password': _mask_secret(dec_pw),
        'sms': get_dev_sms_public_status(),
    }


def get_dev_sms_public_status() -> dict:
    sec = CMSHomeSection.objects.filter(section_type=DEV_SMTP_SECTION_TYPE).first()
    data = sec.data_json if (sec and isinstance(sec.data_json, dict)) else {}
    enc_key = str(data.get('sms_api_key_enc') or '').strip()
    dec_key = _decrypt_secret(enc_key) if enc_key else str(os.environ.get('NINZASMS_API_KEY', '')).strip()
    sender_id = str(data.get('sms_sender_id') or os.environ.get('NINZASMS_SENDER_ID', '')).strip()
    return {
        'provider': 'NinzaSMS',
        'is_configured': bool(dec_key),
        'masked_api_key': _mask_secret(dec_key),
        'sender_id': sender_id,
        'default_test_phone': '9025232453',
    }


def save_dev_sms_config(api_key: str = '', sender_id: str = '') -> dict:
    sec, _ = CMSHomeSection.objects.get_or_create(
        section_type=DEV_SMTP_SECTION_TYPE,
        defaults={'title': 'Developer SMTP Settings', 'is_active': False, 'data_json': {}},
    )
    data = dict(sec.data_json) if isinstance(sec.data_json, dict) else {}
    clean_key = str(api_key or '').strip()
    if clean_key:
        data['sms_api_key_enc'] = _encrypt_secret(clean_key)
    if sender_id is not None:
        data['sms_sender_id'] = str(sender_id or '').strip()
    sec.is_active = False
    sec.data_json = data
    sec.save()
    return get_dev_sms_public_status()


def get_decrypted_sms_credentials() -> dict:
    sec = CMSHomeSection.objects.filter(section_type=DEV_SMTP_SECTION_TYPE).first()
    data = sec.data_json if (sec and isinstance(sec.data_json, dict)) else {}
    enc_key = str(data.get('sms_api_key_enc') or '').strip()
    api_key = _decrypt_secret(enc_key) if enc_key else str(os.environ.get('NINZASMS_API_KEY', '')).strip()
    sender_id = str(data.get('sms_sender_id') or os.environ.get('NINZASMS_SENDER_ID', '')).strip()
    return {
        'api_key': api_key,
        'sender_id': sender_id,
    }


def send_ninzasms_otp(phone: str, otp_code: str = None, sender_id: str = None) -> dict:
    import json
    import random
    import urllib.error
    import urllib.request

    clean_digits = ''.join(c for c in str(phone or '') if c.isdigit())
    if len(clean_digits) > 10:
        clean_phone = clean_digits[-10:]
    else:
        clean_phone = clean_digits

    if len(clean_phone) != 10:
        return {'success': False, 'detail': 'Please enter a valid 10-digit mobile number.'}

    creds = get_decrypted_sms_credentials()
    api_key = creds['api_key']
    if not api_key:
        return {'success': False, 'detail': 'NinzaSMS API Key is not configured. Please enter and save your API key first.'}

    if not otp_code:
        otp_code = f"{random.randint(100000, 999999)}"

    sid = sender_id if (sender_id is not None and str(sender_id).strip() != '') else creds.get('sender_id', '')
    clean_sid = str(sid or '').strip()
    if not clean_sid:
        return {
            'success': False,
            'detail': 'Sender ID is required by NinzaSMS (e.g. 121). Please enter it in the Sender ID field.'
        }

    sid_val = int(clean_sid) if clean_sid.isdigit() else clean_sid

    headers = {
        'Authorization': f'Bearer {api_key}',
        'Content-Type': 'application/json',
        'User-Agent': 'Mozilla/5.0 (Windows NT 10.0; Win64; x64)',
        'Accept': 'application/json',
    }

    # Try requests library if available
    try:
        import requests
        has_requests = True
    except ImportError:
        has_requests = False

    endpoints_to_try = [
        ('https://ninzasms.in.net/auth/send_sms.php', 'sms'),
        ('https://ninzasms.in.net/auth/send_sms.php', 'otp'),
        ('https://ninzasms.in.net/api/send_sms.php', 'sms'),
        ('https://ninzasms.in.net/send_sms.php', 'sms'),
    ]

    last_error = ''
    for url, route in endpoints_to_try:
        payload = {
            'sender_id': sid_val,
            'numbers': clean_phone,
            'variables_values': otp_code,
            'rout': route,
        }

        if has_requests:
            try:
                r = requests.post(url, json=payload, headers=headers, timeout=12)
                try:
                    data = r.json()
                except Exception:
                    data = {'raw': r.text}

                if r.status_code == 404:
                    last_error = f'404 on {url} (route: {route})'
                    continue

                if r.status_code == 200:
                    if isinstance(data, dict) and (data.get('status') == 0 or data.get('return') is False):
                        err_msg = data.get('msg') or data.get('message') or 'NinzaSMS dispatch failed'
                        return {'success': False, 'detail': f'NinzaSMS: {err_msg}'}

                    return {
                        'success': True,
                        'status_code': r.status_code,
                        'phone': clean_phone,
                        'otp_code': otp_code,
                        'gateway_response': data,
                        'message': f'Test OTP {otp_code} dispatched to +91 {clean_phone} via NinzaSMS.'
                    }
                else:
                    last_error = f'HTTP {r.status_code}: {r.text[:200]}'
            except Exception as e:
                last_error = str(e)
        else:
            req_data = json.dumps(payload).encode('utf-8')
            req = urllib.request.Request(url, data=req_data, headers=headers, method='POST')
            try:
                with urllib.request.urlopen(req, timeout=12) as response:
                    status_code = response.status
                    resp_body = response.read().decode('utf-8')
                    try:
                        data = json.loads(resp_body)
                    except Exception:
                        data = {'raw': resp_body}

                    if isinstance(data, dict) and (data.get('status') == 0 or data.get('return') is False):
                        err_msg = data.get('msg') or data.get('message') or 'NinzaSMS dispatch failed'
                        return {'success': False, 'detail': f'NinzaSMS: {err_msg}'}

                    return {
                        'success': True,
                        'status_code': status_code,
                        'phone': clean_phone,
                        'otp_code': otp_code,
                        'gateway_response': data,
                        'message': f'Test OTP {otp_code} dispatched to +91 {clean_phone} via NinzaSMS.'
                    }
            except urllib.error.HTTPError as http_err:
                if http_err.code == 404:
                    last_error = f'404 on {url} (route: {route})'
                    continue
                err_body = ''
                try:
                    err_body = http_err.read().decode('utf-8')
                except Exception:
                    pass
                last_error = f'HTTP {http_err.code}: {err_body or str(http_err)}'
            except Exception as exc:
                last_error = str(exc)

    return {
        'success': False,
        'detail': f'NinzaSMS Gateway error: {last_error}'
    }


def send_test_otp_email(target_email: str, otp_code: str = None) -> dict:
    import random
    from django.core.mail import EmailMultiAlternatives

    if not otp_code:
        otp_code = f"{random.randint(100000, 999999)}"

    conn, sender_email = build_smtp_connection()
    target = str(target_email or '').strip()
    if not target:
        raise ValueError('Recipient email is required.')

    subject = f'ZUNO BuyBack — Verification OTP: {otp_code}'
    text_content = f'Your ZUNO BuyBack verification code is: {otp_code}. This code is valid for 10 minutes. Do not share it with anyone.'
    html_content = f"""
    <div style="font-family: -apple-system, BlinkMacSystemFont, 'Segoe UI', Roboto, sans-serif; max-width: 520px; margin: 0 auto; padding: 24px; border: 1px solid #E5E7EB; border-radius: 16px; background: #FFFFFF;">
        <div style="margin-bottom: 20px;">
            <div style="background: #111315; color: #FFFFFF; font-weight: 900; font-size: 16px; padding: 6px 12px; border-radius: 8px; display: inline-block;">
                ZUNO <span style="color: #65A30D;">BUYBACK</span>
            </div>
        </div>
        <h2 style="color: #111827; font-size: 20px; font-weight: 800; margin: 0 0 8px 0;">Developer OTP Verification Test</h2>
        <p style="color: #4B5563; font-size: 14px; margin: 0 0 20px 0;">
            Use the 6-digit verification code below to test your OTP authentication setup:
        </p>
        <div style="background: #F3F4F6; border: 2px dashed #D1D5DB; border-radius: 12px; padding: 18px; text-align: center; margin-bottom: 20px;">
            <span style="font-size: 32px; font-weight: 900; letter-spacing: 8px; color: #111827; font-family: monospace;">{otp_code}</span>
        </div>
        <p style="color: #6B7280; font-size: 12px; margin: 0;">
            This is a test notification generated from the ZUNO BuyBack Developer Option panel.
        </p>
    </div>
    """
    msg = EmailMultiAlternatives(
        subject=subject,
        body=text_content,
        from_email=f'ZUNO BuyBack <{sender_email}>',
        to=[target],
        connection=conn,
    )
    msg.attach_alternative(html_content, 'text/html')
    msg.send(fail_silently=False)
    return {
        'success': True,
        'email': target,
        'otp_code': otp_code,
        'message': f'Test OTP {otp_code} emailed successfully to {target}.'
    }


def save_dev_smtp_config(sender_email: str, app_password: str = '', smtp_host: str = 'smtp.gmail.com', smtp_port: int = 587) -> dict:
    sec, _ = CMSHomeSection.objects.get_or_create(
        section_type=DEV_SMTP_SECTION_TYPE,
        defaults={'title': 'Developer SMTP Settings', 'is_active': False, 'data_json': {}},
    )
    data = dict(sec.data_json) if isinstance(sec.data_json, dict) else {}
    data['sender_email'] = str(sender_email or '').strip()
    data['smtp_host'] = str(smtp_host or 'smtp.gmail.com').strip()
    data['smtp_port'] = int(smtp_port or 587)
    clean_pw = str(app_password or '').replace(' ', '').strip()
    if clean_pw:
        data['app_password_enc'] = _encrypt_secret(clean_pw)
    sec.is_active = False
    sec.data_json = data
    sec.save()
    return get_dev_smtp_public_status()


def get_decrypted_smtp_credentials() -> dict:
    sec = CMSHomeSection.objects.filter(section_type=DEV_SMTP_SECTION_TYPE).first()
    data = sec.data_json if (sec and isinstance(sec.data_json, dict)) else {}
    sender_email = str(data.get('sender_email') or os.environ.get('EMAIL_HOST_USER', '')).strip()
    enc_pw = str(data.get('app_password_enc') or '').strip()
    password = _decrypt_secret(enc_pw) if enc_pw else str(os.environ.get('EMAIL_HOST_PASSWORD', '')).strip()
    smtp_host = str(data.get('smtp_host') or os.environ.get('EMAIL_HOST', 'smtp.gmail.com')).strip()
    smtp_port = int(data.get('smtp_port') or os.environ.get('EMAIL_PORT', 587) or 587)
    return {
        'sender_email': sender_email,
        'app_password': password,
        'smtp_host': smtp_host,
        'smtp_port': smtp_port,
        'use_tls': smtp_port != 465,
        'use_ssl': smtp_port == 465,
    }


def build_smtp_connection():
    creds = get_decrypted_smtp_credentials()
    if not creds['sender_email'] or not creds['app_password']:
        raise ValueError('SMTP Sender Email and App Password are not configured in Developer Option.')
    conn = get_connection(
        backend='django.core.mail.backends.smtp.EmailBackend',
        host=creds['smtp_host'],
        port=creds['smtp_port'],
        username=creds['sender_email'],
        password=creds['app_password'],
        use_tls=creds['use_tls'],
        use_ssl=creds['use_ssl'],
        timeout=20,
    )
    return conn, creds['sender_email']
