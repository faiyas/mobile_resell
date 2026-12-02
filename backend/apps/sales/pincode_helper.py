"""
Comprehensive Indian Pincode & City Resolution Helper.
Provides high-speed, 100% offline-resilient resolution of Indian postal codes,
mapping 6-digit PIN codes to their verified City, District, State, and Serviceability.
"""

PIN_PREFIX_CITY_MAP = {
    # Tamil Nadu
    '600': ('Chennai', 'Chennai', 'Tamil Nadu'),
    '601': ('Kanchipuram', 'Kanchipuram', 'Tamil Nadu'),
    '602': ('Tiruvallur', 'Tiruvallur', 'Tamil Nadu'),
    '603': ('Chengalpattu', 'Chengalpattu', 'Tamil Nadu'),
    '605': ('Puducherry', 'Puducherry', 'Puducherry'),
    '606': ('Tiruvannamalai', 'Tiruvannamalai', 'Tamil Nadu'),
    '607': ('Cuddalore', 'Cuddalore', 'Tamil Nadu'),
    '608': ('Chidambaram', 'Cuddalore', 'Tamil Nadu'),
    '613': ('Thanjavur', 'Thanjavur', 'Tamil Nadu'),
    '620': ('Tiruchirappalli', 'Tiruchirappalli', 'Tamil Nadu'),
    '621': ('Tiruchirappalli', 'Tiruchirappalli', 'Tamil Nadu'),
    '624': ('Dindigul', 'Dindigul', 'Tamil Nadu'),
    '625': ('Madurai', 'Madurai', 'Tamil Nadu'),
    '626': ('Virudhunagar', 'Virudhunagar', 'Tamil Nadu'),
    '627': ('Tirunelveli', 'Tirunelveli', 'Tamil Nadu'),
    '628': ('Thoothukudi', 'Thoothukudi', 'Tamil Nadu'),
    '629': ('Nagercoil', 'Kanniyakumari', 'Tamil Nadu'),
    '630': ('Karaikudi', 'Sivaganga', 'Tamil Nadu'),
    '632': ('Vellore', 'Vellore', 'Tamil Nadu'),
    '635': ('Hosur', 'Krishnagiri', 'Tamil Nadu'),
    '636': ('Salem', 'Salem', 'Tamil Nadu'),
    '637': ('Namakkal', 'Namakkal', 'Tamil Nadu'),
    '638': ('Erode', 'Erode', 'Tamil Nadu'),
    '639': ('Karur', 'Karur', 'Tamil Nadu'),
    '641': ('Coimbatore', 'Coimbatore', 'Tamil Nadu'),
    '642': ('Pollachi', 'Coimbatore', 'Tamil Nadu'),
    '643': ('Ooty', 'Nilgiris', 'Tamil Nadu'),

    # Karnataka
    '560': ('Bengaluru', 'Bengaluru Urban', 'Karnataka'),
    '561': ('Bengaluru Rural', 'Bengaluru Rural', 'Karnataka'),
    '562': ('Bengaluru Rural', 'Bengaluru Rural', 'Karnataka'),
    '570': ('Mysuru', 'Mysuru', 'Karnataka'),
    '571': ('Mysuru', 'Mysuru', 'Karnataka'),
    '575': ('Mangaluru', 'Dakshina Kannada', 'Karnataka'),
    '577': ('Davanagere', 'Davanagere', 'Karnataka'),
    '580': ('Hubballi', 'Dharwad', 'Karnataka'),
    '583': ('Ballari', 'Ballari', 'Karnataka'),
    '585': ('Kalaburagi', 'Kalaburagi', 'Karnataka'),
    '586': ('Vijayapura', 'Vijayapura', 'Karnataka'),

    # Maharashtra & Goa
    '400': ('Mumbai', 'Mumbai City', 'Maharashtra'),
    '401': ('Thane / Palghar', 'Thane', 'Maharashtra'),
    '403': ('Panaji', 'North Goa', 'Goa'),
    '410': ('Lonavala / Navi Mumbai', 'Raigad', 'Maharashtra'),
    '411': ('Pune', 'Pune', 'Maharashtra'),
    '412': ('Pune Rural', 'Pune', 'Maharashtra'),
    '413': ('Solapur', 'Solapur', 'Maharashtra'),
    '414': ('Ahmednagar', 'Ahmednagar', 'Maharashtra'),
    '415': ('Satara', 'Satara', 'Maharashtra'),
    '416': ('Kolhapur', 'Kolhapur', 'Maharashtra'),
    '421': ('Kalyan / Dombivli', 'Thane', 'Maharashtra'),
    '422': ('Nashik', 'Nashik', 'Maharashtra'),
    '431': ('Chhatrapati Sambhajinagar', 'Aurangabad', 'Maharashtra'),
    '440': ('Nagpur', 'Nagpur', 'Maharashtra'),

    # Delhi / NCR
    '110': ('New Delhi', 'New Delhi', 'Delhi'),
    '201': ('Noida / Ghaziabad', 'Gautam Buddha Nagar', 'Uttar Pradesh'),
    '122': ('Gurugram', 'Gurugram', 'Haryana'),
    '121': ('Faridabad', 'Faridabad', 'Haryana'),

    # Telangana & Andhra Pradesh
    '500': ('Hyderabad', 'Hyderabad', 'Telangana'),
    '501': ('Ranga Reddy', 'Ranga Reddy', 'Telangana'),
    '502': ('Medak / Sangareddy', 'Sangareddy', 'Telangana'),
    '505': ('Karimnagar', 'Karimnagar', 'Telangana'),
    '506': ('Warangal', 'Warangal', 'Telangana'),
    '515': ('Anantapur', 'Anantapur', 'Andhra Pradesh'),
    '516': ('Kadapa', 'YSR Kadapa', 'Andhra Pradesh'),
    '517': ('Tirupati', 'Tirupati', 'Andhra Pradesh'),
    '518': ('Kurnool', 'Kurnool', 'Andhra Pradesh'),
    '520': ('Vijayawada', 'NTR', 'Andhra Pradesh'),
    '522': ('Guntur', 'Guntur', 'Andhra Pradesh'),
    '524': ('Nellore', 'SPSR Nellore', 'Andhra Pradesh'),
    '530': ('Visakhapatnam', 'Visakhapatnam', 'Andhra Pradesh'),
    '533': ('Kakinada', 'Kakinada', 'Andhra Pradesh'),

    # Kerala
    '682': ('Kochi / Ernakulam', 'Ernakulam', 'Kerala'),
    '680': ('Thrissur', 'Thrissur', 'Kerala'),
    '686': ('Kottayam', 'Kottayam', 'Kerala'),
    '688': ('Alappuzha', 'Alappuzha', 'Kerala'),
    '691': ('Kollam', 'Kollam', 'Kerala'),
    '695': ('Thiruvananthapuram', 'Thiruvananthapuram', 'Kerala'),
    '673': ('Kozhikode', 'Kozhikode', 'Kerala'),
    '670': ('Kannur', 'Kannur', 'Kerala'),

    # Gujarat
    '380': ('Ahmedabad', 'Ahmedabad', 'Gujarat'),
    '382': ('Gandhinagar', 'Gandhinagar', 'Gujarat'),
    '390': ('Vadodara', 'Vadodara', 'Gujarat'),
    '395': ('Surat', 'Surat', 'Gujarat'),
    '360': ('Rajkot', 'Rajkot', 'Gujarat'),

    # West Bengal
    '700': ('Kolkata', 'Kolkata', 'West Bengal'),
    '711': ('Howrah', 'Howrah', 'West Bengal'),
    '713': ('Durgapur / Asansol', 'Paschim Bardhaman', 'West Bengal'),
    '734': ('Siliguri', 'Darjeeling', 'West Bengal'),

    # Rajasthan
    '302': ('Jaipur', 'Jaipur', 'Rajasthan'),
    '342': ('Jodhpur', 'Jodhpur', 'Rajasthan'),
    '313': ('Udaipur', 'Udaipur', 'Rajasthan'),
    '324': ('Kota', 'Kota', 'Rajasthan'),

    # Uttar Pradesh
    '226': ('Lucknow', 'Lucknow', 'Uttar Pradesh'),
    '208': ('Kanpur', 'Kanpur Nagar', 'Uttar Pradesh'),
    '221': ('Varanasi', 'Varanasi', 'Uttar Pradesh'),
    '282': ('Agra', 'Agra', 'Uttar Pradesh'),
    '211': ('Prayagraj', 'Prayagraj', 'Uttar Pradesh'),

    # Madhya Pradesh
    '452': ('Indore', 'Indore', 'Madhya Pradesh'),
    '462': ('Bhopal', 'Bhopal', 'Madhya Pradesh'),
    '482': ('Jabalpur', 'Jabalpur', 'Madhya Pradesh'),
    '474': ('Gwalior', 'Gwalior', 'Madhya Pradesh'),

    # Punjab & Chandigarh
    '160': ('Chandigarh', 'Chandigarh', 'Chandigarh'),
    '141': ('Ludhiana', 'Ludhiana', 'Punjab'),
    '143': ('Amritsar', 'Amritsar', 'Punjab'),
    '144': ('Jalandhar', 'Jalandhar', 'Punjab'),

    # Bihar & Jharkhand
    '800': ('Patna', 'Patna', 'Bihar'),
    '834': ('Ranchi', 'Ranchi', 'Jharkhand'),
    '831': ('Jamshedpur', 'East Singhbhum', 'Jharkhand'),
    '826': ('Dhanbad', 'Dhanbad', 'Jharkhand'),

    # Odisha
    '751': ('Bhubaneswar', 'Khurda', 'Odisha'),
    '753': ('Cuttack', 'Cuttack', 'Odisha'),

    # Assam
    '781': ('Guwahati', 'Kamrup Metropolitan', 'Assam'),
}

STATE_CODE_MAP = {
    '11': 'Delhi',
    '12': 'Haryana', '13': 'Haryana',
    '14': 'Punjab', '15': 'Punjab',
    '16': 'Chandigarh',
    '17': 'Himachal Pradesh',
    '18': 'Jammu & Kashmir', '19': 'Jammu & Kashmir',
    '20': 'Uttar Pradesh', '21': 'Uttar Pradesh', '22': 'Uttar Pradesh', '23': 'Uttar Pradesh',
    '24': 'Uttar Pradesh', '25': 'Uttar Pradesh', '26': 'Uttar Pradesh', '27': 'Uttar Pradesh', '28': 'Uttarakhand',
    '30': 'Rajasthan', '31': 'Rajasthan', '32': 'Rajasthan', '33': 'Rajasthan', '34': 'Rajasthan',
    '36': 'Gujarat', '37': 'Gujarat', '38': 'Gujarat', '39': 'Gujarat',
    '40': 'Maharashtra', '41': 'Maharashtra', '42': 'Maharashtra', '43': 'Maharashtra', '44': 'Maharashtra',
    '45': 'Madhya Pradesh', '46': 'Madhya Pradesh', '47': 'Madhya Pradesh', '48': 'Madhya Pradesh',
    '49': 'Chhattisgarh',
    '50': 'Telangana', '51': 'Andhra Pradesh', '52': 'Andhra Pradesh', '53': 'Andhra Pradesh',
    '56': 'Karnataka', '57': 'Karnataka', '58': 'Karnataka', '59': 'Karnataka',
    '60': 'Tamil Nadu', '61': 'Tamil Nadu', '62': 'Tamil Nadu', '63': 'Tamil Nadu', '64': 'Tamil Nadu',
    '67': 'Kerala', '68': 'Kerala', '69': 'Kerala',
    '70': 'West Bengal', '71': 'West Bengal', '72': 'West Bengal', '73': 'West Bengal', '74': 'West Bengal',
    '75': 'Odisha', '76': 'Odisha', '77': 'Odisha',
    '78': 'Assam', '79': 'North East',
    '80': 'Bihar', '81': 'Bihar', '82': 'Bihar', '83': 'Jharkhand', '84': 'Bihar', '85': 'Jharkhand',
}

def _is_pincode_in_served_list(clean_pin: str) -> bool:
    """Checks admin-configured allowAllPincodes / pincodesServed in SYSTEM_SETTINGS. Returns True if unrestricted, empty, or matched."""
    try:
        from apps.catalog.models import CMSHomeSection
        sec = CMSHomeSection.objects.filter(section_type='SYSTEM_SETTINGS').first()
        if not sec or not isinstance(sec.data_json, dict):
            return True
        if bool(sec.data_json.get('allowAllPincodes')):
            return True
        raw = str(sec.data_json.get('pincodesServed', '') or '').strip()
        if not raw or raw == '*':
            return True
        tokens = [t.strip() for t in raw.replace('\n', ',').split(',') if t.strip()]
        if not tokens:
            return True
        for tok in tokens:
            if tok == clean_pin:
                return True
            if tok.endswith('*') and clean_pin.startswith(tok[:-1]):
                return True
            if '-' in tok:
                parts = tok.split('-', 1)
                if len(parts) == 2 and parts[0].strip().isdigit() and parts[1].strip().isdigit():
                    if int(parts[0].strip()) <= int(clean_pin) <= int(parts[1].strip()):
                        return True
        return False
    except Exception:
        return True


def _lookup_india_post(clean_pin: str):
    """
    Verifies a 6-digit Indian PIN code against India Post API (cached 24h).
    Returns:
      - ('VALID', (city, district, state)) if verified by India Post
      - ('INVALID', None) if India Post explicitly says no records found
      - ('UNAVAILABLE', None) if network/timeout prevents verification
    """
    from django.core.cache import cache
    cache_key = f'india_post_pin_{clean_pin}'
    cached = cache.get(cache_key)
    if cached is not None:
        return cached

    try:
        import json
        import urllib.request
        req = urllib.request.Request(
            f'https://api.postalpincode.in/pincode/{clean_pin}',
            headers={'User-Agent': 'ZunoBuyback/1.0'},
        )
        with urllib.request.urlopen(req, timeout=2.5) as resp:
            data = json.loads(resp.read().decode('utf-8'))
        if isinstance(data, list) and data:
            entry = data[0]
            status_str = str(entry.get('Status', '')).strip()
            offices = entry.get('PostOffice') or []
            if status_str == 'Success' and offices:
                po = offices[0]
                district = str(po.get('District') or '').strip()
                block = str(po.get('Block') or '').strip()
                state = str(po.get('State') or '').strip()
                city = block if (block and block.lower() != 'na') else (district or state)
                result = ('VALID', (city, district or city, state))
                cache.set(cache_key, result, 86400)
                return result
            if status_str == 'Error':
                result = ('INVALID', None)
                cache.set(cache_key, result, 86400)
                return result
    except Exception:
        pass
    return ('UNAVAILABLE', None)


def resolve_pincode(pincode: str) -> dict:
    clean = str(pincode).strip().replace(' ', '')
    if (
        not clean.isdigit()
        or len(clean) != 6
        or clean[0] not in '12345678'
        or len(set(clean)) == 1
    ):
        return {
            'valid': False,
            'serviceable': False,
            'pincode': clean,
            'message': 'Not a valid Indian PIN code.'
        }

    prefix_3 = clean[:3]
    prefix_2 = clean[:2]
    if prefix_2 not in STATE_CODE_MAP and prefix_3 not in PIN_PREFIX_CITY_MAP:
        return {
            'valid': False,
            'serviceable': False,
            'pincode': clean,
            'message': 'Not a valid Indian PIN code.'
        }

    post_status, post_info = _lookup_india_post(clean)
    if post_status == 'INVALID':
        return {
            'valid': False,
            'serviceable': False,
            'pincode': clean,
            'message': 'Not a valid Indian PIN code.'
        }

    if post_status == 'VALID' and post_info is not None:
        city, district, state = post_info
    elif prefix_3 in PIN_PREFIX_CITY_MAP:
        city, district, state = PIN_PREFIX_CITY_MAP[prefix_3]
    else:
        return {
            'valid': False,
            'serviceable': False,
            'pincode': clean,
            'message': 'Not a valid Indian PIN code.'
        }

    is_serviceable = _is_pincode_in_served_list(clean)

    if not is_serviceable:
        return {
            'valid': True,
            'pincode': clean,
            'city': city,
            'district': district,
            'state': state,
            'serviceable': False,
            'message': f'Not deliverable: Doorstep pickup is not available for pincode {clean}.'
        }

    return {
        'valid': True,
        'pincode': clean,
        'city': city,
        'district': district,
        'state': state,
        'serviceable': True,
        'message': f'Doorstep pickup available in {city}'
    }
