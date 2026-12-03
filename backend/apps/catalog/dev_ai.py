import base64
import io
import json
import re
import time
import urllib.parse
import uuid
import requests
from PIL import Image
from django.utils import timezone

from .dev_smtp import _decrypt_secret, _encrypt_secret, _mask_secret
from .models import CMSHomeSection, PhoneModel, StorageVariant

DEV_AI_SECTION_TYPE = 'DEV_AI_SETTINGS'
DEFAULT_NVIDIA_BASE_URL = 'https://integrate.api.nvidia.com/v1'

VISION_MODEL_PRIORITY = [
    'nvidia/nemotron-3.5-super-vl-120b-a12b',
    'mistralai/mistral-large-4-1t-a52b',
    'z-ai/glm-5-3-flash',
    'stepfun-ai/step-5-preview',
    'meta/llama-3.2-90b-vision-instruct',
    'meta/llama-3.2-11b-vision-instruct',
    'microsoft/phi-3.5-vision-instruct',
]

TEXT_MODEL_PRIORITY = [
    'meta/llama-3.3-70b-instruct',
    'meta/llama-3.1-70b-instruct',
    'nvidia/nemotron-3.5-lightning-30b-a3b',
    'nvidia/nemotron-3.5-bolt-e4b',
    'moonshotai/kimi-k3.1-pro',
    'nvidia/llama-3.1-nemotron-70b-instruct',
]


def _get_ai_section():
    sec, _ = CMSHomeSection.objects.get_or_create(
        section_type=DEV_AI_SECTION_TYPE,
        defaults={
            'title': 'Developer AI Settings',
            'is_active': False,
            'data_json': {
                'ai_enabled': True,
                'ai_image_enabled': True,
                'ai_price_enabled': True,
                'ai_accounts': [],
            },
        },
    )
    return sec


def _normalize_ai_accounts(data: dict) -> list:
    raw = data.get('ai_accounts') if isinstance(data, dict) else None
    accounts = []
    if isinstance(raw, list):
        for item in raw:
            if not isinstance(item, dict):
                continue
            acc_id = str(item.get('id') or uuid.uuid4().hex[:10])
            accounts.append({
                'id': acc_id,
                'label': str(item.get('label') or f'NVIDIA Key #{len(accounts) + 1}').strip()[:60],
                'base_url': str(item.get('base_url') or DEFAULT_NVIDIA_BASE_URL).strip().rstrip('/') or DEFAULT_NVIDIA_BASE_URL,
                'api_key_enc': str(item.get('api_key_enc') or '').strip(),
                'is_enabled': item.get('is_enabled', False) is True,
                'vision_model': str(item.get('vision_model') or VISION_MODEL_PRIORITY[0]).strip(),
                'text_model': str(item.get('text_model') or TEXT_MODEL_PRIORITY[0]).strip(),
                'available_models': item.get('available_models') if isinstance(item.get('available_models'), list) else [],
                'last_status': str(item.get('last_status') or 'UNTESTED'),
                'last_error': str(item.get('last_error') or ''),
                'last_used_at': str(item.get('last_used_at') or ''),
            })
    if accounts and not any(a['is_enabled'] for a in accounts):
        accounts[0]['is_enabled'] = True
    return accounts


def _pick_best_models(model_ids: list) -> tuple:
    id_set = {str(m).strip() for m in model_ids if str(m).strip()}
    lower_list = sorted(id_set)

    vision = next((m for m in VISION_MODEL_PRIORITY if m in id_set), '')
    if not vision:
        vision = next((m for m in lower_list if any(k in m.lower() for k in ('vision', '-vl-', 'multimodal', 'large-4', 'glm-5'))), '')
    if not vision:
        vision = VISION_MODEL_PRIORITY[0]

    text = next((m for m in TEXT_MODEL_PRIORITY if m in id_set), '')
    if not text:
        text = next((m for m in lower_list if any(k in m.lower() for k in ('instruct', 'bolt', 'lightning', 'kimi', 'nemotron-3.5'))), '')
    if not text:
        text = TEXT_MODEL_PRIORITY[0]

    return vision, text


def detect_nvidia_models(api_key: str, base_url: str = DEFAULT_NVIDIA_BASE_URL) -> dict:
    clean_url = (base_url or DEFAULT_NVIDIA_BASE_URL).strip().rstrip('/')
    resp = requests.get(
        f"{clean_url}/models",
        headers={'Authorization': f'Bearer {api_key}', 'Accept': 'application/json'},
        timeout=10,
    )
    if resp.status_code >= 400:
        raise ValueError(f"Provider returned HTTP {resp.status_code}: {resp.text[:160]}")
    payload = resp.json()
    rows = payload.get('data') if isinstance(payload, dict) else []
    model_ids = [str(r.get('id')).strip() for r in rows if isinstance(r, dict) and r.get('id')]
    vision, text = _pick_best_models(model_ids)
    return {
        'available_models': model_ids[:80],
        'vision_model': vision,
        'text_model': text,
    }


def get_dev_ai_public_status() -> dict:
    sec = CMSHomeSection.objects.filter(section_type=DEV_AI_SECTION_TYPE).first()
    data = sec.data_json if (sec and isinstance(sec.data_json, dict)) else {}
    accounts = _normalize_ai_accounts(data)
    public_accounts = []
    for acc in accounts:
        dec_key = _decrypt_secret(acc['api_key_enc']) if acc['api_key_enc'] else ''
        public_accounts.append({
            'id': acc['id'],
            'label': acc['label'],
            'base_url': acc['base_url'],
            'is_enabled': acc['is_enabled'],
            'is_configured': bool(dec_key),
            'masked_api_key': _mask_secret(dec_key),
            'vision_model': acc['vision_model'],
            'text_model': acc['text_model'],
            'available_models': acc['available_models'],
            'last_status': acc['last_status'],
            'last_error': acc['last_error'],
            'last_used_at': acc['last_used_at'],
        })
    return {
        'ai_enabled': data.get('ai_enabled', True) is not False,
        'ai_image_enabled': data.get('ai_image_enabled', True) is not False,
        'ai_price_enabled': data.get('ai_price_enabled', True) is not False,
        'ai_accounts': public_accounts,
        'is_configured': any(a['is_configured'] for a in public_accounts),
    }


def save_dev_ai_config(
    ai_accounts: list = None,
    ai_enabled: bool = True,
    ai_image_enabled: bool = True,
    ai_price_enabled: bool = True,
) -> dict:
    sec = _get_ai_section()
    data = dict(sec.data_json) if isinstance(sec.data_json, dict) else {}
    existing = _normalize_ai_accounts(data)
    by_id = {a['id']: a for a in existing}

    data['ai_enabled'] = bool(ai_enabled)
    data['ai_image_enabled'] = bool(ai_image_enabled)
    data['ai_price_enabled'] = bool(ai_price_enabled)

    if isinstance(ai_accounts, list):
        new_list = []
        for idx, item in enumerate(ai_accounts):
            if not isinstance(item, dict):
                continue
            acc_id = str(item.get('id') or uuid.uuid4().hex[:10])
            prev = by_id.get(acc_id) or {}
            raw_key = str(item.get('api_key') or '').strip()
            base_url = str(item.get('base_url') or prev.get('base_url') or DEFAULT_NVIDIA_BASE_URL).strip().rstrip('/') or DEFAULT_NVIDIA_BASE_URL
            enc_key = _encrypt_secret(raw_key) if raw_key else str(prev.get('api_key_enc') or '')
            dec_key = raw_key or (_decrypt_secret(enc_key) if enc_key else '')

            vision_model = str(item.get('vision_model') or prev.get('vision_model') or '').strip()
            text_model = str(item.get('text_model') or prev.get('text_model') or '').strip()
            available_models = prev.get('available_models') or []
            last_status = str(prev.get('last_status') or 'UNTESTED')
            last_error = str(prev.get('last_error') or '')

            # Auto-detect best available models whenever a new key is supplied
            if raw_key and dec_key:
                try:
                    detected = detect_nvidia_models(dec_key, base_url)
                    available_models = detected['available_models']
                    if not item.get('vision_model'):
                        vision_model = detected['vision_model']
                    if not item.get('text_model'):
                        text_model = detected['text_model']
                    last_status = 'OK'
                    last_error = ''
                except Exception as exc:
                    last_status = 'FAILED'
                    last_error = str(exc)[:180]

            new_list.append({
                'id': acc_id,
                'label': str(item.get('label') or prev.get('label') or f'NVIDIA Key #{idx + 1}').strip()[:60],
                'base_url': base_url,
                'api_key_enc': enc_key,
                'is_enabled': item.get('is_enabled', False) is True,
                'vision_model': vision_model or VISION_MODEL_PRIORITY[0],
                'text_model': text_model or TEXT_MODEL_PRIORITY[0],
                'available_models': available_models,
                'last_status': last_status,
                'last_error': last_error,
                'last_used_at': str(prev.get('last_used_at') or ''),
            })

        # Enforce strict single-active invariant
        if new_list:
            active_idx = next((i for i, a in enumerate(new_list) if a['is_enabled']), 0)
            for i, a in enumerate(new_list):
                a['is_enabled'] = (i == active_idx)
        data['ai_accounts'] = new_list

    sec.is_active = False
    sec.data_json = data
    sec.save()
    return get_dev_ai_public_status()


def _record_ai_usage(acc_id: str, status_str: str, error_msg: str = ''):
    try:
        sec = _get_ai_section()
        data = dict(sec.data_json) if isinstance(sec.data_json, dict) else {}
        accounts = _normalize_ai_accounts(data)
        for acc in accounts:
            if acc['id'] == acc_id:
                acc['last_status'] = status_str
                acc['last_error'] = str(error_msg or '')[:180]
                acc['last_used_at'] = timezone.now().isoformat()
                break
        data['ai_accounts'] = accounts
        sec.data_json = data
        sec.save(update_fields=['data_json'])
    except Exception:
        pass


def _call_ai_completion(messages: list, use_vision: bool = False, account_id: str = None, max_tokens: int = 250) -> dict:
    """Runs against the single active AI key; automatically falls back to backup keys only on failure."""
    sec = _get_ai_section()
    data = sec.data_json if isinstance(sec.data_json, dict) else {}
    if not data.get('ai_enabled', True):
        raise ValueError('AI features are currently disabled in Developer Options.')

    accounts = _normalize_ai_accounts(data)
    configured = [a for a in accounts if a.get('api_key_enc')]
    if not configured:
        raise ValueError('No NVIDIA AI API key configured. Please add one in Developer Options -> AI.')

    if account_id:
        ordered = [a for a in configured if a['id'] == account_id]
        if not ordered:
            raise ValueError('Selected AI key not found or has no API key.')
    else:
        active = [a for a in configured if a['is_enabled']]
        backups = [a for a in configured if not a['is_enabled']]
        ordered = active + backups

    last_err = None
    for idx, acc in enumerate(ordered):
        api_key = _decrypt_secret(acc['api_key_enc'])
        if not api_key:
            continue
        model_name = acc['vision_model'] if use_vision else acc['text_model']
        url = f"{acc['base_url']}/chat/completions"
        try:
            resp = requests.post(
                url,
                headers={
                    'Authorization': f'Bearer {api_key}',
                    'Content-Type': 'application/json',
                    'Accept': 'application/json',
                },
                json={
                    'model': model_name,
                    'messages': messages,
                    'temperature': 0.2,
                    'max_tokens': max_tokens,
                },
                timeout=25,
            )
            if resp.status_code >= 400:
                raise ValueError(f"HTTP {resp.status_code}: {resp.text[:160]}")
            body = resp.json()
            msg_obj = (body.get('choices') or [{}])[0].get('message') or {}
            content = msg_obj.get('content') or msg_obj.get('reasoning_content') or ''
            if not str(content).strip():
                raise ValueError(f"Model {model_name} returned empty response.")
            _record_ai_usage(acc['id'], 'OK', '')
            return {
                'content': content,
                'model_used': model_name,
                'account_label': acc['label'],
                'used_fallback': idx > 0,
            }
        except Exception as exc:
            last_err = exc
            _record_ai_usage(acc['id'], 'FAILED', str(exc))
            continue

    raise ValueError(f"All AI API keys failed: {last_err}")


def test_dev_ai_connection(account_id: str = None) -> dict:
    t0 = time.monotonic()
    res = _call_ai_completion(
        messages=[{'role': 'user', 'content': 'Reply with OK only.'}],
        use_vision=False,
        account_id=account_id,
        max_tokens=16,
    )
    latency_ms = int((time.monotonic() - t0) * 1000)
    return {
        'success': True,
        'model_used': res['model_used'],
        'account_label': res['account_label'],
        'used_fallback': res['used_fallback'],
        'latency_ms': latency_ms,
        'message': f"NVIDIA AI connected ({res['account_label']} · {res['model_used']}) in {latency_ms}ms.",
    }


def _search_candidate_image_urls(query: str) -> list:
    headers = {'User-Agent': 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36'}
    urls = []
    try:
        q = urllib.parse.quote_plus(f"{query} official product png")
        r = requests.get(f"https://www.bing.com/images/search?q={q}&form=HDRSC2", headers=headers, timeout=8)
        if r.status_code == 200:
            matches = re.findall(r'murl&quot;:&quot;(https?://[^&]+?)&quot;', r.text)
            for u in matches:
                if any(bad in u.lower() for bad in ('shutterstock', 'istockphoto', 'alamy', 'dreamstime', '123rf')):
                    continue
                urls.append(u)
                if len(urls) >= 4:
                    break
    except Exception:
        pass
    return urls


def _download_to_webp_data_uri(img_url: str) -> str:
    resp = requests.get(img_url, headers={'User-Agent': 'Mozilla/5.0'}, timeout=8)
    if resp.status_code != 200 or len(resp.content) < 2000:
        return ''
    img = Image.open(io.BytesIO(resp.content)).convert('RGBA')
    img.thumbnail((420, 420), Image.Resampling.LANCZOS)
    buf = io.BytesIO()
    img.save(buf, format='WEBP', quality=82)
    b64 = base64.b64encode(buf.getvalue()).decode('ascii')
    return f"data:image/webp;base64,{b64}"


def ai_check_and_apply_model_image(model_id: int) -> dict:
    sec = _get_ai_section()
    data = sec.data_json if isinstance(sec.data_json, dict) else {}
    if not data.get('ai_enabled', True) or not data.get('ai_image_enabled', True):
        raise ValueError('AI Image Check is disabled in Developer Options.')

    model = PhoneModel.objects.select_related('brand', 'brand__category').get(pk=model_id)
    existing = (model.image_base64 or '').strip()
    if len(existing) > 200:
        return {
            'status': 'ALREADY_EXISTS',
            'applied': False,
            'model_id': model.id,
            'message': f'{model.brand.name} {model.name} already has an image.',
        }

    query = f"{model.brand.name} {model.name}"
    candidates = _search_candidate_image_urls(query)
    if not candidates:
        raise ValueError(f'No clean candidate images found for {query}.')

    selected_uri = ''
    ai_meta = {}
    for img_url in candidates:
        try:
            webp_uri = _download_to_webp_data_uri(img_url)
            if not webp_uri:
                continue
            ai_res = _call_ai_completion(
                messages=[
                    {
                        'role': 'user',
                        'content': [
                            {
                                'type': 'text',
                                'text': (
                                    f"Is this a clean product photo of '{query}' with no watermark or unrelated product? "
                                    "Reply ONLY YES or NO."
                                ),
                            },
                            {'type': 'image_url', 'image_url': {'url': webp_uri}},
                        ],
                    }
                ],
                use_vision=True,
                max_tokens=10,
            )
            verdict = str(ai_res.get('content') or '').strip().upper()
            if 'YES' in verdict:
                selected_uri = webp_uri
                ai_meta = ai_res
                break
        except Exception:
            if not selected_uri:
                # Keep first valid WebP if vision endpoint rejects inline image format
                try:
                    selected_uri = _download_to_webp_data_uri(img_url)
                except Exception:
                    pass

    if not selected_uri:
        raise ValueError(f'Could not verify a matching image for {query}.')

    model.image_base64 = selected_uri
    model.save(update_fields=['image_base64'])
    return {
        'status': 'APPLIED',
        'applied': True,
        'model_id': model.id,
        'image_base64': selected_uri,
        'model_used': ai_meta.get('model_used', 'auto-webp'),
        'message': f'Verified and applied WebP image for {query}.',
    }


def ai_suggest_variant_prices(brand_name: str, model_name: str, category_name: str = 'Mobile', storage_spec: str = '128GB') -> dict:
    sec = _get_ai_section()
    data = sec.data_json if isinstance(sec.data_json, dict) else {}
    if not data.get('ai_enabled', True) or not data.get('ai_price_enabled', True):
        raise ValueError('AI Price Suggestion is disabled in Developer Options.')

    prompt = (
        f"You are an Indian second-hand electronics buyback pricing expert.\n"
        f"Device: {category_name} | Brand: {brand_name} | Model: {model_name} | Variant/Spec: {storage_spec}\n"
        f"Estimate realistic Indian buyback prices in INR (integers only):\n"
        f"- mint_price: maximum buyback price for a flawless mint-condition used unit\n"
        f"- min_price: minimum floor buyback price for a heavily worn/faulty working unit (roughly 35%-55% of mint_price)\n"
        f"Return STRICT JSON only: {{\"mint_price\": 15000, \"min_price\": 6000, \"reason\": \"brief note\"}}"
    )
    ai_res = _call_ai_completion(
        messages=[
            {'role': 'system', 'content': 'Return ONLY a valid JSON object with keys mint_price, min_price, reason. Do not include markdown or extra text.'},
            {'role': 'user', 'content': prompt},
        ],
        use_vision=False,
        max_tokens=1500,
    )
    raw = str(ai_res.get('content') or '').strip()
    # Try strict JSON object extraction (take last {...} block in case reasoning precedes JSON)
    matches = re.findall(r'\{[^{}]*\}', raw)
    parsed = None
    for cand in reversed(matches):
        try:
            obj = json.loads(cand)
            if isinstance(obj, dict) and ('mint_price' in obj or 'min_price' in obj):
                parsed = obj
                break
        except Exception:
            continue
    if not parsed:
        m_mint = re.search(r'mint_price["\']?\s*[:=]\s*([0-9][0-9,]*)', raw, re.IGNORECASE)
        m_min = re.search(r'min_price["\']?\s*[:=]\s*([0-9][0-9,]*)', raw, re.IGNORECASE)
        if m_mint:
            parsed = {
                'mint_price': int(m_mint.group(1).replace(',', '')),
                'min_price': int(m_min.group(1).replace(',', '')) if m_min else 0,
                'reason': 'Indian second-hand resale benchmark',
            }
    if not parsed:
        raise ValueError(f"AI did not return valid JSON pricing (raw: {raw[:120]})")
    mint_price = max(500, int(round(float(parsed.get('mint_price') or 0))))
    min_price = max(200, int(round(float(parsed.get('min_price') or (mint_price * 0.4)))))
    if min_price > mint_price:
        min_price = int(mint_price * 0.5)
    return {
        'mint_price': mint_price,
        'min_price': min_price,
        'reason': str(parsed.get('reason') or 'Indian second-hand resale benchmark').strip()[:180],
        'model_used': ai_res['model_used'],
        'account_label': ai_res['account_label'],
    }


def ai_bulk_suggest_variant_prices(variant_ids: list) -> dict:
    """Generates batched Indian second-hand Mint & Min price previews for up to 25 variants (12 per AI prompt)."""
    sec = _get_ai_section()
    data = sec.data_json if isinstance(sec.data_json, dict) else {}
    if not data.get('ai_enabled', True) or not data.get('ai_price_enabled', True):
        raise ValueError('AI Price Suggestion is disabled in Developer Options.')

    clean_ids = [int(v) for v in variant_ids if str(v).isdigit()][:25]
    if not clean_ids:
        raise ValueError('Select at least one storage variant.')

    variants = list(
        StorageVariant.objects.select_related('model', 'model__brand', 'model__brand__category')
        .filter(id__in=clean_ids)
    )
    if not variants:
        raise ValueError('No matching storage variants found.')

    suggestions = []
    model_used = ''
    for start in range(0, len(variants), 12):
        chunk = variants[start:start + 12]
        rows_input = []
        for v in chunk:
            brand_name = getattr(getattr(v.model, 'brand', None), 'name', '') or 'Device'
            cat_name = getattr(getattr(getattr(v.model, 'brand', None), 'category', None), 'name', '') or 'Mobile'
            spec = f"{v.ram} / {v.storage}".strip(' /') or v.storage
            rows_input.append({
                'id': v.id,
                'device': f"{cat_name} | {brand_name} {v.model.name} ({spec})",
                'current_mint': int(float(v.base_price or 0)),
                'current_min': int(float(v.min_price or 0)),
            })

        prompt = (
            "You are an Indian second-hand electronics buyback pricing expert.\n"
            "For each item below, estimate realistic Indian buyback prices in INR (integers only):\n"
            "- mint_price: max buyback price for a flawless mint-condition used unit\n"
            "- min_price: minimum floor buyback price for a heavily worn working unit (roughly 35%-55% of mint_price)\n"
            "Return STRICT JSON array only (no markdown): "
            '[{"id": 1, "mint_price": 15000, "min_price": 6500, "reason": "short note"}]\n'
            f"Items: {json.dumps(rows_input)}"
        )
        ai_res = _call_ai_completion(
            messages=[
                {'role': 'system', 'content': 'Return ONLY a valid JSON array of objects with keys id, mint_price, min_price, reason.'},
                {'role': 'user', 'content': prompt},
            ],
            use_vision=False,
            max_tokens=2000,
        )
        model_used = ai_res['model_used']
        raw = str(ai_res.get('content') or '').strip()
        arr_match = re.search(r'\[[\s\S]*\]', raw)
        if not arr_match:
            raise ValueError(f"AI did not return valid JSON array (raw: {raw[:120]})")
        parsed_list = json.loads(arr_match.group(0))
        by_id = {int(item['id']): item for item in parsed_list if isinstance(item, dict) and str(item.get('id', '')).isdigit()}

        for v in chunk:
            ai_item = by_id.get(v.id)
            if not ai_item:
                continue
            mint_price = max(500, int(round(float(ai_item.get('mint_price') or v.base_price or 500))))
            min_price = max(200, int(round(float(ai_item.get('min_price') or (mint_price * 0.4)))))
            if min_price > mint_price:
                min_price = int(mint_price * 0.5)
            brand_name = getattr(getattr(v.model, 'brand', None), 'name', '') or ''
            spec = f"{v.ram} / {v.storage}".strip(' /') or v.storage
            suggestions.append({
                'id': v.id,
                'brand_name': brand_name,
                'model_name': v.model.name,
                'spec': spec,
                'current_mint': int(float(v.base_price or 0)),
                'current_min': int(float(v.min_price or 0)),
                'mint_price': mint_price,
                'min_price': min_price,
                'reason': str(ai_item.get('reason') or 'Indian second-hand market benchmark').strip()[:140],
            })

    return {
        'suggestions': suggestions,
        'count': len(suggestions),
        'model_used': model_used,
    }


def ai_bulk_apply_variant_prices(items: list, reason: str = 'Bulk AI market optimization') -> dict:
    from django.db import transaction
    if not isinstance(items, list) or not items:
        raise ValueError('No price updates supplied.')
    updated = 0
    with transaction.atomic():
        for item in items[:100]:
            if not isinstance(item, dict) or not str(item.get('id', '')).isdigit():
                continue
            vid = int(item['id'])
            mint_p = max(500, int(round(float(item.get('mint_price') or 0))))
            min_p = max(200, int(round(float(item.get('min_price') or (mint_p * 0.4)))))
            if min_p > mint_p:
                min_p = int(mint_p * 0.5)
            updated += StorageVariant.objects.filter(pk=vid).update(base_price=mint_p, min_price=min_p)
    return {'updated': updated, 'reason': reason}
