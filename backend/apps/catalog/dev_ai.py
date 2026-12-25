import base64
import io
import ipaddress
import json
import re
import socket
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


FAST_JSON_MODELS = [
    'meta/llama-3.3-70b-instruct',
    'meta/llama-3.1-70b-instruct',
    'nvidia/llama-3.1-nemotron-70b-instruct',
    'mistralai/mixtral-8x22b-instruct-v0.1',
    'google/gemma-2-27b-it',
]


def _call_ai_completion(
    messages: list,
    use_vision: bool = False,
    account_id: str = None,
    max_tokens: int = 250,
    prefer_fast_json: bool = False,
    timeout: int = 22,
) -> dict:
    """Runs strictly against the single active AI key with no fallback."""
    sec = _get_ai_section()
    data = sec.data_json if isinstance(sec.data_json, dict) else {}
    if not data.get('ai_enabled', True):
        raise ValueError('AI features are currently disabled in Developer Options.')

    accounts = _normalize_ai_accounts(data)
    configured = [a for a in accounts if a.get('api_key_enc')]
    if not configured:
        raise ValueError('No NVIDIA AI API key configured. Please add one in Developer Options -> AI.')

    if account_id:
        acc = next((a for a in configured if a['id'] == account_id), None)
        if not acc:
            raise ValueError('Selected AI key not found or has no API key.')
    else:
        acc = next((a for a in configured if a['is_enabled']), configured[0])

    api_key = _decrypt_secret(acc['api_key_enc'])
    if not api_key:
        raise ValueError(f"Active AI key '{acc['label']}' could not be decrypted.")

    model_name = acc['vision_model'] if use_vision else acc['text_model']
    if prefer_fast_json and not use_vision:
        avail = set(acc.get('available_models') or [])
        is_slow_reasoning = any(k in model_name.lower() for k in ('nemotron-3.5', 'kimi', 'deepseek-r1', 'qwq', 'glm-5', 'thinking'))
        if is_slow_reasoning and avail:
            fast_match = next((m for m in FAST_JSON_MODELS if m in avail), None)
            if fast_match:
                model_name = fast_match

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
            timeout=timeout,
        )
        if resp.status_code >= 400:
            raise ValueError(f"HTTP {resp.status_code}: {resp.text[:160]}")
        body = resp.json()
        msg_obj = (body.get('choices') or [{}])[0].get('message') or {}
        content = str(msg_obj.get('content') or '').strip()
        reasoning = str(msg_obj.get('reasoning_content') or '').strip()
        final_text = content or reasoning
        if not final_text:
            raise ValueError(f"Model {model_name} returned empty response.")
        _record_ai_usage(acc['id'], 'OK', '')
        return {
            'content': final_text,
            'model_used': model_name,
            'account_label': acc['label'],
        }
    except Exception as exc:
        _record_ai_usage(acc['id'], 'FAILED', str(exc))
        raise ValueError(f"AI key '{acc['label']}' failed: {exc}")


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
        'latency_ms': latency_ms,
        'message': f"NVIDIA AI connected ({res['account_label']} · {res['model_used']}) in {latency_ms}ms.",
    }


_BLOCKED_IMAGE_HOSTS = (
    'shutterstock', 'istockphoto', 'alamy', 'dreamstime', '123rf',
    'gettyimages', 'depositphotos', 'vecteezy', 'wikimedia.org', 'wikipedia.org',
    'pinterest', 'freepik',
)


def _is_safe_public_url(url: str) -> bool:
    """Blocks non-HTTP(S) schemes and private/loopback/link-local SSRF targets."""
    try:
        parsed = urllib.parse.urlparse(str(url or '').strip())
        if parsed.scheme not in ('http', 'https'):
            return False
        host = (parsed.hostname or '').strip().lower()
        if not host or host in ('localhost', '0.0.0.0'):
            return False
        infos = socket.getaddrinfo(host, None)
        if not infos:
            return False
        for info in infos:
            ip_str = info[4][0]
            ip_obj = ipaddress.ip_address(ip_str)
            if (
                ip_obj.is_private
                or ip_obj.is_loopback
                or ip_obj.is_link_local
                or ip_obj.is_multicast
                or ip_obj.is_reserved
                or ip_obj.is_unspecified
            ):
                return False
        return True
    except Exception:
        return False


def _safe_fetch_bytes(url: str, max_bytes: int = 5 * 1024 * 1024, timeout: int = 6, require_image: bool = True) -> bytes:
    """Fetches remote URL with SSRF IP verification, redirect checks, and size limits."""
    current = str(url or '').strip()
    headers = {'User-Agent': 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36'}
    for _ in range(3):
        if not _is_safe_public_url(current):
            raise ValueError('Blocked unsafe image URL.')
        resp = requests.get(current, headers=headers, timeout=timeout, stream=True, allow_redirects=False)
        if resp.status_code in (301, 302, 303, 307, 308):
            loc = resp.headers.get('Location') or ''
            resp.close()
            if not loc:
                return b''
            current = urllib.parse.urljoin(current, loc)
            continue
        if resp.status_code != 200:
            resp.close()
            return b''
        ctype = (resp.headers.get('Content-Type') or '').lower()
        if require_image and ctype and not ctype.startswith('image/'):
            resp.close()
            return b''
        buf = bytearray()
        for chunk in resp.iter_content(chunk_size=65536):
            if not chunk:
                continue
            buf.extend(chunk)
            if len(buf) > max_bytes:
                resp.close()
                raise ValueError('Remote image exceeds 5MB limit.')
        resp.close()
        return bytes(buf)
    return b''


def _search_candidate_image_urls(query: str, limit: int = 6, kind: str = 'model') -> list:
    clean_q = re.sub(r'[\x00-\x1f\x7f]', ' ', str(query or '')).strip()[:80]
    if not clean_q:
        return []
    clean_kind = str(kind or 'model').strip().lower()
    is_logo = clean_kind == 'logo'
    is_condition = clean_kind == 'condition'
    headers = {
        'User-Agent': 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/124.0.0.0 Safari/537.36',
        'Accept-Language': 'en-US,en;q=0.9',
    }
    urls = []
    seen = set()

    def _add_url(u: str):
        u = str(u or '').strip()
        if not u or u in seen or not u.startswith(('http://', 'https://')):
            return
        low = u.lower()
        if any(bad in low for bad in _BLOCKED_IMAGE_HOSTS):
            return
        seen.add(u)
        urls.append(u)

    # 1. Source 1: GSMArena official studio product photos (models only)
    if not is_logo and not is_condition:
        try:
            slug_base = re.sub(r'[^a-z0-9]+', '-', clean_q.lower()).strip('-')
            for cand_slug in dict.fromkeys([
                slug_base,
                slug_base.replace('-5g', ''),
                f"{slug_base}-5g" if '-5g' not in slug_base else slug_base,
            ]):
                if not cand_slug:
                    continue
                gsm_url = f"https://fdn2.gsmarena.com/vv/bigpic/{cand_slug}.jpg"
                try:
                    head_r = requests.head(gsm_url, headers=headers, timeout=3, allow_redirects=True)
                    if head_r.status_code == 200 and int(head_r.headers.get('Content-Length') or 2000) > 1500:
                        _add_url(gsm_url)
                except Exception:
                    pass
            if len(urls) < limit:
                gs = requests.get(
                    f"https://www.gsmarena.com/res.php3?sSearch={urllib.parse.quote_plus(clean_q)}",
                    headers=headers,
                    timeout=5,
                )
                if gs.status_code == 200:
                    for img_src in re.findall(r'https://fdn2\.gsmarena\.com/vv/bigpic/[a-zA-Z0-9_-]+\.(?:jpg|png|webp)', gs.text):
                        _add_url(img_src)
                        if len(urls) >= limit:
                            return urls
        except Exception:
            pass

    # 2. Source 2: Bing Images with Strict SafeSearch (&adlt=strict)
    try:
        phone_ctx = '' if any(w in clean_q.lower() for w in ('phone', 'mobile', 'smartphone', 'iphone', 'android')) else 'smartphone '
        bing_suffix = (
            'official brand logo png transparent'
            if is_logo
            else (f'{phone_ctx}vector icon illustration png transparent' if is_condition else 'smartphone phone official product')
        )
        q = urllib.parse.quote_plus(f"{clean_q} {bing_suffix}")
        r = requests.get(
            f"https://www.bing.com/images/search?q={q}&form=HDRSC2&adlt=strict",
            headers=headers,
            timeout=6,
        )
        if r.status_code == 200:
            for u in re.findall(r'murl&quot;:&quot;(https?://[^&]+?)&quot;', r.text):
                _add_url(u)
                if len(urls) >= limit:
                    return urls
    except Exception:
        pass

    # 3. Source 3: DuckDuckGo Images with Strict SafeSearch (p=1)
    try:
        phone_ctx_ddg = '' if any(w in clean_q.lower() for w in ('phone', 'mobile', 'smartphone', 'iphone', 'android')) else 'smartphone '
        ddg_q = (
            f"{clean_q} brand logo png"
            if is_logo
            else (f"{clean_q} {phone_ctx_ddg}icon illustration png" if is_condition else f"{clean_q} phone product")
        )
        r0 = requests.get(
            'https://duckduckgo.com/',
            params={'q': ddg_q, 'iax': 'images', 'ia': 'images'},
            headers=headers,
            timeout=5,
        )
        vqd_m = re.search(r'vqd=["\']([^"\']+)["\']', r0.text) or re.search(r'vqd=([0-9-]+)&', r0.text)
        if vqd_m:
            r1 = requests.get(
                'https://duckduckgo.com/i.js',
                params={'l': 'in-en', 'o': 'json', 'q': ddg_q, 'vqd': vqd_m.group(1), 'f': ',,,', 'p': '1'},
                headers={**headers, 'Referer': 'https://duckduckgo.com/'},
                timeout=6,
            )
            if r1.status_code == 200:
                for item in (r1.json().get('results') or []):
                    _add_url(item.get('image') or '')
                    if len(urls) >= limit:
                        return urls
    except Exception:
        pass

    return urls


def _download_to_webp_data_uri(img_url: str) -> str:
    raw_bytes = _safe_fetch_bytes(img_url, max_bytes=5 * 1024 * 1024, timeout=6, require_image=True)
    if len(raw_bytes) < 1200:
        return ''
    img = Image.open(io.BytesIO(raw_bytes)).convert('RGBA')
    img.thumbnail((420, 420), Image.Resampling.LANCZOS)
    buf = io.BytesIO()
    img.save(buf, format='WEBP', quality=82)
    b64 = base64.b64encode(buf.getvalue()).decode('ascii')
    return f"data:image/webp;base64,{b64}"


def ai_search_model_images(query: str, limit: int = 6, kind: str = 'model') -> dict:
    """Crawls clean candidate product or brand logo images and returns safe WebP thumbnails."""
    clean_q = re.sub(r'[\x00-\x1f\x7f]', ' ', str(query or '')).strip()[:80]
    if len(clean_q) < 2:
        raise ValueError('Enter a valid name to search images.')
    raw_kind = str(kind or '').strip().lower()
    clean_kind = raw_kind if raw_kind in ('logo', 'condition') else 'model'
    safe_limit = max(1, min(int(limit or 6), 8))
    candidates = _search_candidate_image_urls(clean_q, limit=safe_limit + 2, kind=clean_kind)
    results = []
    for img_url in candidates:
        try:
            webp_uri = _download_to_webp_data_uri(img_url)
            if webp_uri:
                results.append({'image_base64': webp_uri, 'source_url': img_url[:180]})
            if len(results) >= safe_limit:
                break
        except Exception:
            continue
    if not results:
        raise ValueError(f'No clean product images found for "{clean_q}".')
    return {
        'query': clean_q,
        'count': len(results),
        'images': results,
    }


def ai_check_and_apply_model_image(model_id: int, force: bool = False) -> dict:
    sec = _get_ai_section()
    data = sec.data_json if isinstance(sec.data_json, dict) else {}
    if not data.get('ai_enabled', True) or not data.get('ai_image_enabled', True):
        raise ValueError('AI Image Check is disabled in Developer Options.')

    model = PhoneModel.objects.select_related('brand', 'brand__category').get(pk=model_id)
    existing = (model.image_base64 or '').strip()
    is_svg_placeholder = existing.startswith('data:image/svg+xml')
    if not force and len(existing) > 200 and not is_svg_placeholder:
        return {
            'status': 'ALREADY_EXISTS',
            'applied': False,
            'model_id': model.id,
            'message': f'{model.brand.name} {model.name} already has a custom image.',
        }

    query = f"{model.brand.name} {model.name}"
    candidates = _search_candidate_image_urls(query, limit=6)
    if not candidates:
        raise ValueError(f'No clean candidate images found for {query}.')

    selected_uri = ''
    ai_meta = {}
    last_vision_err = None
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
        except Exception as exc:
            last_vision_err = exc
            continue

    if not selected_uri:
        if last_vision_err:
            raise ValueError(f'Vision AI check failed for {query}: {last_vision_err}')
        raise ValueError(f'Vision AI rejected all candidate images for {query}. Try Crawl & Pick Image.')

    model.image_base64 = selected_uri
    model.save(update_fields=['image_base64'])
    return {
        'status': 'APPLIED',
        'applied': True,
        'model_id': model.id,
        'image_base64': selected_uri,
        'model_used': ai_meta.get('model_used', ''),
        'message': f'AI verified & applied WebP image for {query}.',
    }


def ai_suggest_variant_prices(
    brand_name: str,
    model_name: str,
    category_name: str,
    storage_spec: str,
    current_mint_price: float = None,
    current_min_price: float = None,
) -> dict:
    sec = _get_ai_section()
    data = sec.data_json if isinstance(sec.data_json, dict) else {}
    if not data.get('ai_enabled', True) or not data.get('ai_price_enabled', True):
        raise ValueError('AI Price Suggestion is disabled in Developer Options.')

    clean_brand = re.sub(r'[\x00-\x1f\x7f]', ' ', str(brand_name or '')).strip()[:60]
    clean_model = re.sub(r'[\x00-\x1f\x7f]', ' ', str(model_name or '')).strip()[:80]
    clean_cat = re.sub(r'[\x00-\x1f\x7f]', ' ', str(category_name or '')).strip()[:40]
    clean_spec = re.sub(r'[\x00-\x1f\x7f]', ' ', str(storage_spec or '')).strip()[:40]
    if not clean_brand or not clean_model or not clean_cat or not clean_spec:
        raise ValueError('brand_name, model_name, category_name, and storage_spec are all required.')

    anchor_line = ''
    if current_mint_price and float(current_mint_price) > 0:
        anchor_line = (
            f"Current catalog reference (sanity check only, update if inaccurate): "
            f"Mint ₹{int(round(float(current_mint_price)))}, "
            f"Min ₹{int(round(float(current_min_price or 0)))}.\n"
        )

    prompt = (
        f"You are an Indian second-hand electronics buyback pricing expert.\n"
        f"Device: {clean_cat} | Brand: {clean_brand} | Model: {clean_model} | Variant/Spec: {clean_spec}\n"
        f"{anchor_line}"
        f"Estimate realistic Indian buyback prices in INR (integers only, >= 500):\n"
        f"- mint_price: maximum buyback price for a flawless mint-condition used unit\n"
        f"- min_price: minimum floor buyback price for a heavily worn/faulty working unit (roughly 35%-55% of mint_price)\n"
        f"Return STRICT JSON only: {{\"mint_price\": <integer>, \"min_price\": <integer>, \"reason\": \"<brief note>\"}}"
    )
    ai_res = _call_ai_completion(
        messages=[
            {'role': 'system', 'content': 'Return ONLY a valid JSON object with keys mint_price, min_price, reason. Do not include markdown, reasoning, or extra text.'},
            {'role': 'user', 'content': prompt},
        ],
        use_vision=False,
        max_tokens=600,
        prefer_fast_json=True,
        timeout=22,
    )
    raw = str(ai_res.get('content') or '').strip()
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
        raise ValueError(
            f"AI model ({ai_res['model_used']}) did not return valid JSON pricing (raw: {raw[:120]}). "
            "If using a thinking model, switch Text Model in Developer Options -> AI to a fast instruct model (e.g. meta/llama-3.3-70b-instruct)."
        )

    try:
        raw_mint = float(parsed.get('mint_price') or 0)
    except (TypeError, ValueError):
        raw_mint = 0
    if raw_mint < 100:
        raise ValueError(f"AI returned an unrealistic Mint Price ({raw_mint}). Please retry.")

    mint_price = int(round(raw_mint))
    try:
        raw_min = float(parsed.get('min_price') or 0)
    except (TypeError, ValueError):
        raw_min = 0
    if raw_min < 100 or raw_min > mint_price:
        raise ValueError(
            f"AI returned an invalid Min Price ({raw_min}) for Mint Price ({mint_price}). Please retry."
        )
    min_price = int(round(raw_min))
    reason = str(parsed.get('reason') or '').strip()[:180]
    if not reason:
        raise ValueError('AI did not return a pricing reason. Please retry.')

    return {
        'mint_price': mint_price,
        'min_price': min_price,
        'reason': reason,
        'model_used': ai_res['model_used'],
        'account_label': ai_res['account_label'],
    }

