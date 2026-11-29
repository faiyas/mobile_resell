import datetime
import hmac
import os
import random
import re
import secrets
import threading
from django.conf import settings
from django.utils import timezone
from .models import User
from .authentication import generate_jwt_token
from apps.catalog.dev_smtp import send_ninzasms_otp, send_test_otp_email, get_dev_sms_public_status

# Thread-safe in-memory cache for OTP sessions with auto-expiration
_otp_lock = threading.Lock()
_otp_store = {}


def _clean_phone(raw: str) -> str:
    digits = ''.join(c for c in str(raw or '') if c.isdigit())
    return digits[-10:] if len(digits) >= 10 else digits


def _is_valid_email(raw: str) -> bool:
    email_regex = r'^[\w\.-]+@[\w\.-]+\.\w+$'
    return bool(re.match(email_regex, str(raw or '').strip().lower()))


def _mask_phone(phone: str) -> str:
    clean = _clean_phone(phone)
    if len(clean) == 10:
        return f"+91 ••••••{clean[-4:]}"
    return phone


def _mask_email(email: str) -> str:
    em = str(email or '').strip()
    if '@' not in em:
        return em
    name, domain = em.split('@', 1)
    if len(name) <= 2:
        masked_name = name[:1] + '*'
    else:
        masked_name = name[:2] + '*' * (len(name) - 2)
    return f"{masked_name}@{domain}"


def find_user_by_identifier(identifier: str):
    """
    Finds a user by either 10-digit mobile number or email address.
    """
    raw = str(identifier or '').strip()
    if not raw:
        return None
    # Check phone
    clean_phone = _clean_phone(raw)
    if len(clean_phone) == 10:
        user = User.objects.filter(phone__endswith=clean_phone).first()
        if user:
            return user
    # Check email
    if '@' in raw:
        user = User.objects.filter(email__iexact=raw).first()
        if user:
            return user
    return None


def send_auth_otp(identifier: str, purpose: str = 'AUTH', force_channel: str = None, email_hint: str = None) -> dict:
    """
    Dispatches a 6-digit verification OTP.
    - If identifier is a phone number: sends via NizoraSMS.
      - If NizoraSMS fails, auto-falls back to Email (if account has email or email_hint is provided).
    - If identifier is an email: sends via Gmail SMTP.
    - Supports force_channel='EMAIL' or 'SMS' for user-triggered failovers.
    """
    raw = str(identifier or '').strip()
    if not raw:
        return {'success': False, 'detail': 'Please provide a valid mobile number or email address.'}

    is_email = _is_valid_email(raw)
    clean_phone = _clean_phone(raw)
    is_phone = len(clean_phone) == 10

    if not is_email and not is_phone:
        return {'success': False, 'detail': 'Please enter a valid 10-digit mobile number or email address.'}

    existing_user = find_user_by_identifier(raw)
    user_email = (existing_user.email if existing_user and '@zuno.internal' not in existing_user.email else '') or str(email_hint or '').strip()
    user_phone = existing_user.phone if existing_user and existing_user.phone else clean_phone

    # Determine primary channel
    channel = force_channel.upper() if force_channel in ('SMS', 'EMAIL') else ('EMAIL' if is_email else 'SMS')

    otp_code = f"{secrets.randbelow(900000) + 100000}"
    expires_at = timezone.now() + datetime.timedelta(minutes=10)

    # Store in memory session
    storage_key = raw.lower()
    with _otp_lock:
        _otp_store[storage_key] = {
            'otp': otp_code,
            'expires_at': expires_at,
            'attempts': 0,
            'channel': channel,
            'purpose': purpose,
            'phone': clean_phone if is_phone else user_phone,
            'email': raw if is_email else user_email,
        }

    # Dispatch logic
    if channel == 'SMS':
        sms_res = send_ninzasms_otp(phone=clean_phone, otp_code=otp_code)
        if sms_res.get('success'):
            return {
                'success': True,
                'channel': 'SMS',
                'masked_target': _mask_phone(clean_phone),
                'can_fallback_email': bool(user_email and _is_valid_email(user_email)),
                'fallback_email_masked': _mask_email(user_email) if user_email else '',
                'is_new_user': existing_user is None,
                'cooldown_seconds': 45,
                'message': f'Verification OTP sent via SMS to {_mask_phone(clean_phone)}.',
            }
        else:
            # Automatic failover to email if available
            if user_email and _is_valid_email(user_email):
                try:
                    send_test_otp_email(target_email=user_email, otp_code=otp_code)
                    with _otp_lock:
                        if storage_key in _otp_store:
                            _otp_store[storage_key]['channel'] = 'EMAIL'
                    return {
                        'success': True,
                        'channel': 'EMAIL',
                        'is_fallback': True,
                        'masked_target': _mask_email(user_email),
                        'is_new_user': existing_user is None,
                        'cooldown_seconds': 45,
                        'message': f'SMS delivery delayed. We sent your 6-digit OTP to your email {_mask_email(user_email)}.',
                    }
                except Exception as mail_err:
                    return {'success': False, 'detail': f'SMS and Email delivery both failed: {mail_err}'}
            else:
                return {
                    'success': False,
                    'detail': sms_res.get('detail') or 'SMS delivery temporarily unavailable. Please enter your email to receive OTP.',
                    'prompt_email': True
                }

    # Email Channel
    target_email = raw if is_email else user_email
    if not target_email or not _is_valid_email(target_email):
        return {'success': False, 'detail': 'Valid email address is required to receive Email OTP.'}

    try:
        send_test_otp_email(target_email=target_email, otp_code=otp_code)
        return {
            'success': True,
            'channel': 'EMAIL',
            'masked_target': _mask_email(target_email),
            'can_fallback_sms': bool(user_phone and len(_clean_phone(user_phone)) == 10),
            'fallback_phone_masked': _mask_phone(user_phone) if user_phone else '',
            'is_new_user': existing_user is None,
            'cooldown_seconds': 45,
            'message': f'Verification OTP sent to your email {_mask_email(target_email)}.',
        }
    except Exception as exc:
        return {'success': False, 'detail': f'Failed to send Email OTP: {exc}'}


def verify_auth_otp(identifier: str, submitted_otp: str, full_name: str = '') -> dict:
    """
    Validates a submitted OTP for either registration or login.
    Creates customer account automatically if new, issues JWT auth tokens.
    """
    raw = str(identifier or '').strip()
    submitted = str(submitted_otp or '').strip()

    if not raw or not submitted:
        return {'success': False, 'detail': 'Identifier and 6-digit OTP are required.'}

    storage_key = raw.lower()
    now = timezone.now()

    with _otp_lock:
        session = _otp_store.get(storage_key)
        if not session:
            # Also try phone variation if numeric
            clean_digits = _clean_phone(raw)
            if clean_digits in _otp_store:
                session = _otp_store[clean_digits]

        if not session:
            return {'success': False, 'detail': 'No active OTP request found. Please request a new OTP.'}

        if now > session['expires_at']:
            _otp_store.pop(storage_key, None)
            return {'success': False, 'detail': 'OTP has expired. Please request a new one.'}

        session['attempts'] += 1
        if session['attempts'] > 5:
            _otp_store.pop(storage_key, None)
            return {'success': False, 'detail': 'Too many failed attempts. Please request a new OTP.'}

        expected = str(session['otp']).strip()
        if not hmac.compare_digest(submitted, expected):
            remaining = 5 - session['attempts']
            return {'success': False, 'detail': f'Invalid verification code. {remaining} attempt(s) remaining.'}

        # Successful verification! Consume OTP
        _otp_store.pop(storage_key, None)
        phone = session.get('phone') or (_clean_phone(raw) if len(_clean_phone(raw)) == 10 else '')
        email = session.get('email') or (raw if _is_valid_email(raw) else '')

    # Find or Create User
    user = find_user_by_identifier(raw)
    created = False

    if not user:
        # Create new customer account
        synthetic_email = email if (email and _is_valid_email(email)) else f"{phone}@zuno.internal"
        display_name = str(full_name or '').strip() or f"Customer {phone[-4:] if phone else 'User'}"

        # Ensure unique email
        if User.objects.filter(email__iexact=synthetic_email).exists():
            user = User.objects.filter(email__iexact=synthetic_email).first()
        else:
            user = User.objects.create(
                email=synthetic_email,
                phone=phone or '',
                full_name=display_name,
                role='CUSTOMER',
                is_active=True,
            )
            user.set_unusable_password()
            user.save()
            created = True
    else:
        # Attach phone or email if missing
        updates = []
        if phone and not user.phone:
            user.phone = phone
            updates.append('phone')
        if email and ('@zuno.internal' in user.email or not user.email):
            user.email = email
            updates.append('email')
        if full_name and (not user.full_name or user.full_name.startswith('Customer ')):
            user.full_name = full_name.strip()
            updates.append('full_name')
        if updates:
            user.save(update_fields=updates)

    token = generate_jwt_token(user)
    return {
        'success': True,
        'message': 'Account created & verified!' if created else 'Logged in successfully!',
        'is_new_user': created,
        'token': token,
        'user': {
            'id': user.id,
            'full_name': user.full_name,
            'email': user.email if '@zuno.internal' not in user.email else '',
            'phone': user.phone,
            'role': user.role,
        }
    }
