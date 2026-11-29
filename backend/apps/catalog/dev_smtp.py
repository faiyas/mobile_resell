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
