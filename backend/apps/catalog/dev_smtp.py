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


def is_notifications_enabled() -> bool:
    sec = CMSHomeSection.objects.filter(section_type=DEV_SMTP_SECTION_TYPE).first()
    data = sec.data_json if (sec and isinstance(sec.data_json, dict)) else {}
    val = data.get('notifications_enabled')
    if val is None:
        return True
    return bool(val)


def save_notifications_enabled(enabled: bool) -> bool:
    sec, _ = CMSHomeSection.objects.get_or_create(
        section_type=DEV_SMTP_SECTION_TYPE,
        defaults={'title': 'Developer SMTP Settings', 'is_active': False, 'data_json': {}},
    )
    data = dict(sec.data_json) if isinstance(sec.data_json, dict) else {}
    data['notifications_enabled'] = bool(enabled)
    sec.is_active = False
    sec.data_json = data
    sec.save()
    return bool(enabled)


def is_billing_enabled() -> bool:
    sec = CMSHomeSection.objects.filter(section_type=DEV_SMTP_SECTION_TYPE).first()
    data = sec.data_json if (sec and isinstance(sec.data_json, dict)) else {}
    val = data.get('billing_enabled')
    if val is None:
        return True
    return bool(val)


def save_billing_enabled(enabled: bool) -> bool:
    sec, _ = CMSHomeSection.objects.get_or_create(
        section_type=DEV_SMTP_SECTION_TYPE,
        defaults={'title': 'Developer SMTP Settings', 'is_active': False, 'data_json': {}},
    )
    data = dict(sec.data_json) if isinstance(sec.data_json, dict) else {}
    data['billing_enabled'] = bool(enabled)
    sec.is_active = False
    sec.data_json = data
    sec.save()
    return bool(enabled)


def _normalize_smtp_accounts(data: dict) -> list:
    import uuid
    raw_list = data.get('smtp_accounts')
    accounts = []
    if isinstance(raw_list, list) and len(raw_list) > 0:
        for item in raw_list:
            if not isinstance(item, dict):
                continue
            email = str(item.get('sender_email') or '').strip()
            if not email:
                continue
            accounts.append({
                'id': str(item.get('id') or uuid.uuid4().hex[:10]),
                'sender_email': email,
                'app_password_enc': str(item.get('app_password_enc') or '').strip(),
                'smtp_host': str(item.get('smtp_host') or 'smtp.gmail.com').strip() or 'smtp.gmail.com',
                'smtp_port': int(item.get('smtp_port') or 587),
                'is_enabled': item.get('is_enabled', True) is not False,
                'last_status': str(item.get('last_status') or 'UNTESTED'),
                'last_error': str(item.get('last_error') or ''),
                'last_sent_at': str(item.get('last_sent_at') or ''),
            })
    else:
        legacy_email = str(data.get('sender_email') or '').strip()
        legacy_pw = str(data.get('app_password_enc') or '').strip()
        if legacy_email:
            accounts.append({
                'id': 'primary',
                'sender_email': legacy_email,
                'app_password_enc': legacy_pw,
                'smtp_host': str(data.get('smtp_host') or 'smtp.gmail.com').strip() or 'smtp.gmail.com',
                'smtp_port': int(data.get('smtp_port') or 587),
                'is_enabled': True,
                'last_status': 'UNTESTED',
                'last_error': '',
                'last_sent_at': '',
            })
    return accounts


def get_dev_smtp_public_status() -> dict:
    sec = CMSHomeSection.objects.filter(section_type=DEV_SMTP_SECTION_TYPE).first()
    data = sec.data_json if (sec and isinstance(sec.data_json, dict)) else {}
    accounts = _normalize_smtp_accounts(data)
    public_accounts = []
    for acc in accounts:
        dec_pw = _decrypt_secret(acc['app_password_enc']) if acc['app_password_enc'] else ''
        public_accounts.append({
            'id': acc['id'],
            'sender_email': acc['sender_email'],
            'smtp_host': acc['smtp_host'],
            'smtp_port': acc['smtp_port'],
            'is_enabled': acc['is_enabled'],
            'is_configured': bool(acc['sender_email'] and dec_pw),
            'masked_password': _mask_secret(dec_pw),
            'last_status': acc.get('last_status', 'UNTESTED'),
            'last_error': acc.get('last_error', ''),
            'last_sent_at': acc.get('last_sent_at', ''),
        })

    primary = next((a for a in public_accounts if a['is_enabled']), public_accounts[0] if public_accounts else None)
    delivery_logs = data.get('delivery_logs') if isinstance(data.get('delivery_logs'), list) else []
    return {
        'sender_email': primary['sender_email'] if primary else '',
        'smtp_host': primary['smtp_host'] if primary else 'smtp.gmail.com',
        'smtp_port': primary['smtp_port'] if primary else 587,
        'is_configured': bool(primary and primary['is_configured']),
        'masked_password': primary['masked_password'] if primary else '',
        'smtp_accounts': public_accounts,
        'delivery_logs': delivery_logs[:20],
        'notifications_enabled': is_notifications_enabled(),
        'billing_enabled': is_billing_enabled(),
        'sms': get_dev_sms_public_status(),
    }


def get_dev_sms_public_status() -> dict:
    sec = CMSHomeSection.objects.filter(section_type=DEV_SMTP_SECTION_TYPE).first()
    data = sec.data_json if (sec and isinstance(sec.data_json, dict)) else {}
    enc_key = str(data.get('sms_api_key_enc') or '').strip()
    dec_key = _decrypt_secret(enc_key) if enc_key else str(os.environ.get('NINZASMS_API_KEY', '') or os.environ.get('NIZORASMS_API_KEY', '')).strip()
    sender_id = str(data.get('sms_sender_id') or os.environ.get('NIZORASMS_TEMPLATE_ID', 'default')).strip() or 'default'
    return {
        'provider': 'NizoraSMS',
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
        data['sms_sender_id'] = str(sender_id or 'default').strip()
    sec.is_active = False
    sec.data_json = data
    sec.save()
    return get_dev_sms_public_status()


def get_decrypted_sms_credentials() -> dict:
    sec = CMSHomeSection.objects.filter(section_type=DEV_SMTP_SECTION_TYPE).first()
    data = sec.data_json if (sec and isinstance(sec.data_json, dict)) else {}
    enc_key = str(data.get('sms_api_key_enc') or '').strip()
    api_key = _decrypt_secret(enc_key) if enc_key else str(os.environ.get('NIZORASMS_API_KEY', '') or os.environ.get('NINZASMS_API_KEY', '')).strip()
    sender_id = str(data.get('sms_sender_id') or os.environ.get('NIZORASMS_TEMPLATE_ID', 'default')).strip() or 'default'
    return {
        'api_key': api_key,
        'sender_id': sender_id,
    }


def send_ninzasms_otp(phone: str, otp_code: str = None, sender_id: str = None) -> dict:
    import json
    import random
    import requests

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
        return {'success': False, 'detail': 'NizoraSMS API Key is not configured. Please save it first.'}

    if not otp_code:
        otp_code = f"{random.randint(100000, 999999)}"

    template_id = str(sender_id if (sender_id is not None and str(sender_id).strip() != '') else creds.get('sender_id') or 'default').strip() or 'default'

    import time
    import uuid
    idempotency_key = f"zuno_{clean_phone}_{int(time.time())}_{uuid.uuid4().hex[:8]}"

    url = 'https://nizorasms.com/api/v1/otp/send'
    headers = {
        'Authorization': f'Bearer {api_key}',
        'x-api-key': api_key,
        'Content-Type': 'application/json',
        'Idempotency-Key': idempotency_key,
        'User-Agent': 'ZUNO-BuyBack-Server/1.0',
    }
    payload = {
        'mobile': clean_phone,
        'otp': otp_code,
        'template_id': template_id,
        'reference_id': idempotency_key,
    }

    try:
        r = requests.post(url, json=payload, headers=headers, timeout=12)
        try:
            data = r.json()
        except Exception:
            data = {'raw': r.text}

        is_success = (r.status_code in (200, 201, 202)) or (isinstance(data, dict) and data.get('success') is True)
        if is_success:
            if isinstance(data, dict) and (data.get('status') == 'error' or data.get('success') is False):
                err = data.get('message') or data.get('detail') or 'NizoraSMS dispatch failed'
                return {'success': False, 'detail': f'NizoraSMS error: {err}'}

            return {
                'success': True,
                'status_code': r.status_code,
                'phone': clean_phone,
                'otp_code': otp_code,
                'gateway_response': data,
                'message': f'Test OTP {otp_code} sent successfully to +91 {clean_phone}!'
            }
        else:
            err_msg = ''
            if isinstance(data, dict):
                err_msg = data.get('message') or data.get('detail') or data.get('error') or str(data)
            return {
                'success': False,
                'detail': f'NizoraSMS HTTP {r.status_code}: {err_msg or r.text[:200]}'
            }
    except Exception as exc:
        return {
            'success': False,
            'detail': f'Failed to connect to NizoraSMS gateway: {exc}'
        }


def get_all_admin_emails() -> list:
    """Returns all distinct valid email addresses for active Admin & Super Admin users."""
    from django.db.models import Q
    from apps.accounts.models import User

    raw_emails = (
        User.objects.filter(
            Q(role__in=['ADMIN', 'SUPER_ADMIN']) | Q(is_staff=True) | Q(is_superuser=True),
            is_active=True,
        )
        .exclude(email__isnull=True)
        .exclude(email__exact='')
        .values_list('email', flat=True)
        .distinct()
    )
    seen = set()
    valid = []
    for em in raw_emails:
        clean = str(em or '').strip()
        if clean and '@' in clean and '@zuno.internal' not in clean.lower():
            low = clean.lower()
            if low not in seen:
                seen.add(low)
                valid.append(clean)
    return valid


def _record_smtp_delivery(account_id: str, sender_email: str, recipients: list, status_str: str, latency_ms: int = 0, error_msg: str = ''):
    try:
        from django.utils import timezone
        now_iso = timezone.now().isoformat()
        sec = CMSHomeSection.objects.filter(section_type=DEV_SMTP_SECTION_TYPE).first()
        if not sec:
            return
        data = dict(sec.data_json) if isinstance(sec.data_json, dict) else {}
        accounts = _normalize_smtp_accounts(data)
        for acc in accounts:
            if acc['id'] == account_id or acc['sender_email'].lower() == sender_email.lower():
                acc['last_status'] = 'OK' if status_str == 'DELIVERED' else 'FAILED'
                acc['last_error'] = '' if status_str == 'DELIVERED' else str(error_msg)[:200]
                acc['last_sent_at'] = now_iso
        data['smtp_accounts'] = accounts
        logs = list(data.get('delivery_logs') or []) if isinstance(data.get('delivery_logs'), list) else []
        logs.insert(0, {
            'timestamp': now_iso,
            'sender': sender_email,
            'recipients': ', '.join(recipients),
            'status': status_str,
            'latency_ms': latency_ms,
            'error': str(error_msg)[:200] if error_msg else '',
        })
        data['delivery_logs'] = logs[:20]
        sec.data_json = data
        sec.save(update_fields=['data_json'])
    except Exception:
        pass


def send_test_otp_email(target_email, otp_code: str = None, subject: str = None, heading: str = None, account_id: str = None) -> dict:
    import random
    import time
    from django.core.mail import EmailMultiAlternatives

    if not otp_code:
        otp_code = f"{random.randint(100000, 999999)}"

    if isinstance(target_email, (list, tuple, set)):
        recipients = [str(e or '').strip() for e in target_email if str(e or '').strip() and '@zuno.internal' not in str(e).lower()]
    else:
        single = str(target_email or '').strip()
        recipients = [single] if (single and '@zuno.internal' not in single.lower()) else []

    if not recipients:
        raise ValueError('Valid recipient email is required.')

    sub = subject or f'ZUNO BuyBack — Verification Code: {otp_code}'
    head = heading or 'Your Verification Code'
    text_content = f'Your ZUNO BuyBack verification code is: {otp_code}. This code is valid for 10 minutes. Do not share it with anyone.'
    html_content = f"""
    <div style="font-family: -apple-system, BlinkMacSystemFont, 'Segoe UI', Roboto, sans-serif; max-width: 520px; margin: 0 auto; padding: 24px; border: 1px solid #E5E7EB; border-radius: 16px; background: #FFFFFF;">
        <div style="margin-bottom: 20px;">
            <div style="background: #111315; color: #FFFFFF; font-weight: 900; font-size: 16px; padding: 6px 12px; border-radius: 8px; display: inline-block;">
                ZUNO <span style="color: #65A30D;">BUYBACK</span>
            </div>
        </div>
        <h2 style="color: #111827; font-size: 20px; font-weight: 800; margin: 0 0 8px 0;">{head}</h2>
        <p style="color: #4B5563; font-size: 14px; margin: 0 0 20px 0;">
            Use the 6-digit verification code below to authenticate your ZUNO BuyBack account:
        </p>
        <div style="background: #F3F4F6; border: 2px dashed #D1D5DB; border-radius: 12px; padding: 18px; text-align: center; margin-bottom: 20px;">
            <span style="font-size: 32px; font-weight: 900; letter-spacing: 8px; color: #111827; font-family: monospace;">{otp_code}</span>
        </div>
        <p style="color: #6B7280; font-size: 12px; margin: 0;">
            This code expires in 10 minutes. Never share your OTP with anyone.
        </p>
    </div>
    """

    sec = CMSHomeSection.objects.filter(section_type=DEV_SMTP_SECTION_TYPE).first()
    data = sec.data_json if (sec and isinstance(sec.data_json, dict)) else {}
    all_accounts = _normalize_smtp_accounts(data)
    if account_id:
        candidate_accounts = [a for a in all_accounts if a['id'] == account_id]
    else:
        # Strict single-active rule: use only the single active sender (never send simultaneously across all mails)
        active = next((a for a in all_accounts if a['is_enabled']), all_accounts[0] if all_accounts else None)
        candidate_accounts = [active] if active is not None else []

    if not candidate_accounts:
        candidate_accounts = [None]  # Fall back to env vars if configured

    last_err = None
    for acc in candidate_accounts:
        for fallback_port in [None, 465]:
            conn = None
            t0 = time.monotonic()
            try:
                conn, sender_email = build_smtp_connection(force_port=fallback_port, timeout=8, account=acc)
                msg = EmailMultiAlternatives(
                    subject=sub,
                    body=text_content,
                    from_email=f'ZUNO BuyBack <{sender_email}>',
                    to=recipients,
                    connection=conn,
                )
                msg.attach_alternative(html_content, 'text/html')
                msg.send(fail_silently=False)
                latency_ms = int((time.monotonic() - t0) * 1000)
                if acc:
                    _record_smtp_delivery(acc['id'], sender_email, recipients, 'DELIVERED', latency_ms=latency_ms)
                joined = ', '.join(recipients)
                return {
                    'success': True,
                    'email': recipients[0],
                    'recipients': recipients,
                    'sender_used': sender_email,
                    'latency_ms': latency_ms,
                    'otp_code': otp_code,
                    'message': f'Verification code {otp_code} emailed via {sender_email} to {joined} ({latency_ms}ms).'
                }
            except Exception as exc:
                last_err = exc
                latency_ms = int((time.monotonic() - t0) * 1000)
                if acc and fallback_port == 465:
                    _record_smtp_delivery(acc['id'], acc['sender_email'], recipients, 'FAILED', latency_ms=latency_ms, error_msg=str(exc))
                if conn is not None:
                    try:
                        conn.close()
                    except Exception:
                        pass
    raise last_err


def save_dev_smtp_config(sender_email: str = '', app_password: str = '', smtp_host: str = 'smtp.gmail.com', smtp_port: int = 587, smtp_accounts: list = None) -> dict:
    import uuid
    sec, _ = CMSHomeSection.objects.get_or_create(
        section_type=DEV_SMTP_SECTION_TYPE,
        defaults={'title': 'Developer SMTP Settings', 'is_active': False, 'data_json': {}},
    )
    data = dict(sec.data_json) if isinstance(sec.data_json, dict) else {}
    existing_accounts = _normalize_smtp_accounts(data)
    by_id = {a['id']: a for a in existing_accounts}
    by_email = {a['sender_email'].lower(): a for a in existing_accounts}

    if isinstance(smtp_accounts, list):
        new_list = []
        for item in smtp_accounts:
            if not isinstance(item, dict):
                continue
            email = str(item.get('sender_email') or '').strip()
            if not email:
                continue
            acc_id = str(item.get('id') or uuid.uuid4().hex[:10])
            prev = by_id.get(acc_id) or by_email.get(email.lower()) or {}
            clean_pw = str(item.get('app_password') or '').replace(' ', '').strip()
            enc_pw = _encrypt_secret(clean_pw) if clean_pw else str(prev.get('app_password_enc') or '')
            new_list.append({
                'id': acc_id,
                'sender_email': email,
                'app_password_enc': enc_pw,
                'smtp_host': str(item.get('smtp_host') or 'smtp.gmail.com').strip() or 'smtp.gmail.com',
                'smtp_port': int(item.get('smtp_port') or 587),
                'is_enabled': item.get('is_enabled', True) is not False,
                'last_status': str(prev.get('last_status') or 'UNTESTED'),
                'last_error': str(prev.get('last_error') or ''),
                'last_sent_at': str(prev.get('last_sent_at') or ''),
            })
        # Enforce strict single-active invariant (exactly 1 active sender when list is non-empty)
        active_idx = next((idx for idx, a in enumerate(new_list) if a['is_enabled']), None)
        if new_list:
            if active_idx is None:
                active_idx = 0
            for idx, a in enumerate(new_list):
                a['is_enabled'] = (idx == active_idx)
        data['smtp_accounts'] = new_list
        primary = new_list[active_idx] if new_list else None
        data['sender_email'] = primary['sender_email'] if primary else ''
        data['app_password_enc'] = primary['app_password_enc'] if primary else ''
        data['smtp_host'] = primary['smtp_host'] if primary else 'smtp.gmail.com'
        data['smtp_port'] = primary['smtp_port'] if primary else 587
    else:
        data['sender_email'] = str(sender_email or '').strip()
        data['smtp_host'] = str(smtp_host or 'smtp.gmail.com').strip()
        data['smtp_port'] = int(smtp_port or 587)
        clean_pw = str(app_password or '').replace(' ', '').strip()
        if clean_pw:
            data['app_password_enc'] = _encrypt_secret(clean_pw)
        data['smtp_accounts'] = _normalize_smtp_accounts(data)

    sec.is_active = False
    sec.data_json = data
    sec.save()
    return get_dev_smtp_public_status()


def get_decrypted_smtp_credentials(account: dict = None) -> dict:
    if isinstance(account, dict) and account.get('sender_email'):
        enc_pw = str(account.get('app_password_enc') or '').strip()
        password = _decrypt_secret(enc_pw) if enc_pw else ''
        smtp_host = str(account.get('smtp_host') or 'smtp.gmail.com').strip()
        smtp_port = int(account.get('smtp_port') or 587)
        return {
            'sender_email': str(account['sender_email']).strip(),
            'app_password': password,
            'smtp_host': smtp_host,
            'smtp_port': smtp_port,
            'use_tls': smtp_port != 465,
            'use_ssl': smtp_port == 465,
        }

    sec = CMSHomeSection.objects.filter(section_type=DEV_SMTP_SECTION_TYPE).first()
    data = sec.data_json if (sec and isinstance(sec.data_json, dict)) else {}
    accounts = _normalize_smtp_accounts(data)
    primary = next((a for a in accounts if a['is_enabled']), accounts[0] if accounts else None)
    if primary and primary.get('sender_email'):
        return get_decrypted_smtp_credentials(primary)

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


def build_smtp_connection(force_port=None, timeout=10, account=None):
    creds = get_decrypted_smtp_credentials(account=account)
    if not creds['sender_email'] or not creds['app_password']:
        raise ValueError('SMTP Sender Email and App Password are not configured in Developer Option.')
    port = int(force_port) if force_port else int(creds['smtp_port'])
    use_ssl = (port == 465)
    use_tls = not use_ssl
    conn = get_connection(
        backend='django.core.mail.backends.smtp.EmailBackend',
        host=creds['smtp_host'],
        port=port,
        username=creds['sender_email'],
        password=creds['app_password'],
        use_tls=use_tls,
        use_ssl=use_ssl,
        timeout=timeout,
    )
    return conn, creds['sender_email']
