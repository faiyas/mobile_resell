import { showWebToast } from '../components/WebToast';

// Auto-normalize API URL: Production always uses same-origin /api/v1 proxy; DEV uses local backend
const getApiBase = () => {
  if (!import.meta.env.DEV) {
    return '/api/v1';
  }
  let base = (import.meta.env.VITE_API_BASE_URL || 'http://127.0.0.1:8001/api/v1').trim();
  base = base.replace(/\/+$/, '');
  if (!base.endsWith('/api/v1')) {
    base = `${base}/api/v1`;
  }
  return base;
};

const API_BASE = getApiBase();

export const getAuthToken = () => localStorage.getItem('recell_token');
export const setAuthToken = (token) => localStorage.setItem('recell_token', token);
export const removeAuthToken = () => localStorage.removeItem('recell_token');

export const getCurrentUser = () => {
  const userStr = localStorage.getItem('recell_user');
  try {
    return userStr ? JSON.parse(userStr) : null;
  } catch (e) {
    return null;
  }
};
export const setCurrentUser = (user) => localStorage.setItem('recell_user', JSON.stringify(user));
export const removeCurrentUser = () => localStorage.removeItem('recell_user');

const inflightRequests = new Map();
const PUBLIC_CACHE_PREFIX = 'zuno_pub_v1_';
const PUBLIC_CACHE_TTL_MS = 5 * 60 * 1000;
const PUBLIC_CACHE_MAX_ENTRIES = 12;

const isPublicCatalogEndpoint = (endpoint) => (
  endpoint.startsWith('/catalog/categories/?all=false')
  || endpoint.startsWith('/catalog/brands/?include_models=false&all=false')
  || endpoint.startsWith('/catalog/series/')
  || endpoint === '/catalog/cms/sections/'
  || endpoint === '/catalog/business-settings/'
);

export const getCachedPublicSync = (endpoint) => {
  try {
    if (!isPublicCatalogEndpoint(endpoint)) return null;
    const raw = localStorage.getItem(`${PUBLIC_CACHE_PREFIX}${endpoint}`);
    if (!raw) return null;
    const parsed = JSON.parse(raw);
    if (!parsed || typeof parsed.ts !== 'number') return null;
    if (Date.now() - parsed.ts > PUBLIC_CACHE_TTL_MS) return null;
    return parsed.data;
  } catch {
    return null;
  }
};

const writePublicCache = (endpoint, data) => {
  try {
    if (!isPublicCatalogEndpoint(endpoint) || data == null) return;
    const keys = Object.keys(localStorage).filter((k) => k.startsWith(PUBLIC_CACHE_PREFIX));
    if (keys.length >= PUBLIC_CACHE_MAX_ENTRIES) {
      keys.slice(0, keys.length - PUBLIC_CACHE_MAX_ENTRIES + 1).forEach((k) => localStorage.removeItem(k));
    }
    localStorage.setItem(`${PUBLIC_CACHE_PREFIX}${endpoint}`, JSON.stringify({ ts: Date.now(), data }));
  } catch { }
};

async function request(endpoint, options = {}) {
  const method = (options.method || 'GET').toUpperCase();
  const isAuthEndpoint = endpoint.includes('/auth/login') || endpoint.includes('/auth/register');
  const isOrderSubmit = method === 'POST' && endpoint.startsWith('/sales/');
  const token = !isAuthEndpoint ? getAuthToken() : null;
  const headers = {
    'Content-Type': 'application/json',
    ...(token ? { 'Authorization': `Bearer ${token}` } : {}),
    ...options.headers,
  };

  const dedupeKey = method === 'GET' ? endpoint : null;
  if (dedupeKey && inflightRequests.has(dedupeKey)) {
    return inflightRequests.get(dedupeKey);
  }

  const cacheMode = (method === 'GET' && !token && isPublicCatalogEndpoint(endpoint)) ? 'default' : 'no-store';

  const exec = (async () => {
    let response;
    try {
      response = await fetch(`${API_BASE}${endpoint}`, {
        cache: cacheMode,
        ...options,
        headers,
      });
    } catch (networkErr) {
      if (isAuthEndpoint || isOrderSubmit) {
        window.dispatchEvent(new CustomEvent('ZUNO-server-unavailable', { detail: { endpoint, method } }));
      }
      throw networkErr;
    }

    if ([502, 503, 504].includes(response.status) && (isAuthEndpoint || isOrderSubmit)) {
      window.dispatchEvent(new CustomEvent('ZUNO-server-unavailable', { detail: { endpoint, method } }));
    }

    const data = await response.json().catch(() => ({}));
    if (!response.ok) {
      const isAuthError = response.status === 401 || (response.status === 403 && (
        data.detail === 'Invalid token' ||
        data.detail === 'Token has expired' ||
        data.detail?.includes('authentication')
      ));

      if (isAuthError && getAuthToken()) {
        // Stale or invalid token - auto-purge to avoid stuck authentication
        removeAuthToken();
        removeCurrentUser();
        window.dispatchEvent(new CustomEvent('recell-auth-expired'));
      }
      let errorMsg = data.detail || data.message || data.error;
      if (!errorMsg && typeof data === 'object' && data !== null) {
        const entries = Object.entries(data);
        if (entries.length > 0) {
          const [field, val] = entries[0];
          const valText = Array.isArray(val) ? val.join(', ') : (typeof val === 'string' ? val : JSON.stringify(val));
          errorMsg = field === 'detail' || field === 'non_field_errors' ? valText : `${field}: ${valText}`;
        }
      }
      errorMsg = errorMsg || (response.statusText ? `${response.status} ${response.statusText}` : 'API Request Failed');
      throw new Error(typeof errorMsg === 'string' ? errorMsg : JSON.stringify(errorMsg));
    }
    return data;
  })();

  if (dedupeKey) {
    inflightRequests.set(dedupeKey, exec);
    exec.finally(() => inflightRequests.delete(dedupeKey));
  }
  return exec;
}

// Versioned bounded SWR cache for explicit public catalog & CMS endpoints only
async function cachedRequest(endpoint, options = {}) {
  const data = await request(endpoint, options);
  writePublicCache(endpoint, data);
  return data;
}

export const clearCatalogCache = () => {
  try {
    Object.keys(sessionStorage).forEach(key => {
      if (key.startsWith('ZUNO_swr_')) {
        sessionStorage.removeItem(key);
      }
    });
    Object.keys(localStorage).forEach(key => {
      if (key.startsWith(PUBLIC_CACHE_PREFIX)) {
        localStorage.removeItem(key);
      }
    });
  } catch (e) { }
};

export const api = {
  // Auth
  getSyncStamp: () => request('/auth/sync-stamp/'),
  sendAuthOtp: (data) => request('/auth/otp/send/', { method: 'POST', body: JSON.stringify(data) }),
  verifyAuthOtp: (data) => request('/auth/otp/verify/', { method: 'POST', body: JSON.stringify(data) }),
  login: (credentials) => request('/auth/login/', { method: 'POST', body: JSON.stringify(credentials) }),
  register: (payload) => request('/auth/register/', { method: 'POST', body: JSON.stringify(payload) }),
  getMe: () => request('/auth/me/'),
  updateMe: (data) => request('/auth/me/', { method: 'PATCH', body: JSON.stringify(data) }),
  getAuditLogs: (params = {}) => {
    const q = new URLSearchParams();
    Object.entries(params).forEach(([k, v]) => {
      if (v !== undefined && v !== null && String(v).trim() !== '') q.set(k, v);
    });
    const qs = q.toString();
    return request(`/auth/audit-logs/${qs ? `?${qs}` : ''}`);
  },
  purgeAuditLogs: (data) => request('/auth/audit-logs/purge/', { method: 'POST', body: JSON.stringify(data) }),
  getAgents: () => request('/auth/agents/'),
  createAgent: (data) => request('/auth/agents/', { method: 'POST', body: JSON.stringify(data) }),
  updateAgent: (id, data) => request(`/auth/agents/${id}/`, { method: 'PATCH', body: JSON.stringify(data) }),
  adminResetAgentPassword: (id, newPassword) => request(`/auth/agents/${id}/reset-password/`, { method: 'POST', body: JSON.stringify({ new_password: newPassword }) }),
  deleteAgent: (id) => request(`/auth/agents/${id}/`, { method: 'DELETE' }),
  changePassword: (data) => request('/auth/change-password/', { method: 'POST', body: JSON.stringify(data) }),
  getCustomers: (search = '') => request(`/auth/customers/${search ? `?search=${encodeURIComponent(search)}` : ''}`).then(res => (res && Array.isArray(res.results)) ? res.results : res),
  createCustomer: (data) => request('/auth/customers/', { method: 'POST', body: JSON.stringify(data) }),
  updateCustomer: (id, data) => request(`/auth/customers/${id}/`, { method: 'PATCH', body: JSON.stringify(data) }),
  adminResetCustomerPassword: (id, newPassword) => request(`/auth/customers/${id}/reset-password/`, { method: 'POST', body: JSON.stringify({ new_password: newPassword }) }),
  adminResetCustomerPasswordByPhone: (phone, newPassword) => request('/auth/customers/reset-password/', { method: 'POST', body: JSON.stringify({ phone, new_password: newPassword }) }),
  toggleCustomerActive: (id) => request(`/auth/customers/${id}/?action=toggle`, { method: 'DELETE' }),
  deleteCustomer: (id, deleteOrders = false) => request(`/auth/customers/${id}/?action=delete&delete_orders=${deleteOrders ? 'true' : 'false'}`, { method: 'DELETE' }),

  // Catalog & Categories (Cached via SWR for instant 0ms front-page paints)
  getCatalogStats: () => request('/catalog/stats/'),
  getCatalogVersions: () => request('/catalog/versions/'),
  getCategories: (all = false) => (all ? request(`/catalog/categories/?all=true`) : cachedRequest('/catalog/categories/?all=false')),
  createCategory: (data) => { clearCatalogCache(); return request('/catalog/categories/', { method: 'POST', body: JSON.stringify(data) }); },
  updateCategory: (id, data) => { clearCatalogCache(); return request(`/catalog/categories/${id}/`, { method: 'PUT', body: JSON.stringify(data) }); },
  deleteCategory: (id) => { clearCatalogCache(); return request(`/catalog/categories/${id}/`, { method: 'DELETE' }); },

  getBrands: (includeModels = false, all = false, categoryId = null) => {
    const url = `/catalog/brands/?include_models=${includeModels}&all=${all}${categoryId ? `&category=${categoryId}` : ''}`;
    return all || includeModels ? request(url) : cachedRequest(url);
  },
  createBrand: (data) => { clearCatalogCache(); return request('/catalog/brands/', { method: 'POST', body: JSON.stringify(data) }); },
  updateBrand: (id, data) => { clearCatalogCache(); return request(`/catalog/brands/${id}/`, { method: 'PUT', body: JSON.stringify(data) }); },
  deleteBrand: (id) => { clearCatalogCache(); return request(`/catalog/brands/${id}/`, { method: 'DELETE' }); },

  getSeries: (brandId) => cachedRequest(`/catalog/series/?${brandId ? `brand=${brandId}` : ''}`),
  createSeries: (data) => { clearCatalogCache(); return request('/catalog/series/', { method: 'POST', body: JSON.stringify(data) }); },
  updateSeries: (id, data) => { clearCatalogCache(); return request(`/catalog/series/${id}/`, { method: 'PUT', body: JSON.stringify(data) }); },
  deleteSeries: (id) => { clearCatalogCache(); return request(`/catalog/series/${id}/`, { method: 'DELETE' }); },

  getModels: (brandId, all = false, seriesId = null, page = null, pageSize = 24, search = '') => {
    const params = new URLSearchParams();
    if (brandId) params.append('brand', brandId);
    if (seriesId) params.append('series', seriesId);
    if (all) params.append('all', 'true');
    if (page) params.append('page', page);
    if (pageSize) params.append('page_size', pageSize);
    if (search) params.append('search', search);
    return request(`/catalog/models/?${params.toString()}`);
  },
  getModelDetail: (id) => request(`/catalog/models/${id}/`),
  createModel: (data) => { clearCatalogCache(); return request('/catalog/models/', { method: 'POST', body: JSON.stringify(data) }); },
  updateModel: (id, data) => { clearCatalogCache(); return request(`/catalog/models/${id}/`, { method: 'PUT', body: JSON.stringify(data) }); },
  deleteModel: (id) => { clearCatalogCache(); return request(`/catalog/models/${id}/`, { method: 'DELETE' }); },

  getCMSSections: () => cachedRequest('/catalog/cms/sections/').then(res => Array.isArray(res) ? res : (Array.isArray(res?.results) ? res.results : [])),
  updateCMSSection: (data) => { clearCatalogCache(); return request('/catalog/cms/sections/', { method: 'POST', body: JSON.stringify(data) }); },
  getSystemSettings: () => request('/catalog/settings/'),
  updateSystemSettings: (data) => request('/catalog/settings/', { method: 'POST', body: JSON.stringify(data) }),
  getBusinessSettings: () => request('/catalog/business-settings/'),
  updateBusinessSettings: (data) => request('/catalog/business-settings/', { method: 'POST', body: JSON.stringify(data) }),
  unlockDevSmtp: (pin) => request('/catalog/dev-smtp/unlock/', { method: 'POST', body: JSON.stringify({ pin }) }),
  saveDevSmtp: (data) => request('/catalog/dev-smtp/save/', { method: 'POST', body: JSON.stringify(data) }),
  testDevSmtp: (data) => request('/catalog/dev-smtp/test/', { method: 'POST', body: JSON.stringify(data) }),
  saveDevSms: (data) => request('/catalog/dev-sms/save/', { method: 'POST', body: JSON.stringify(data) }),
  testDevSms: (data) => request('/catalog/dev-sms/test/', { method: 'POST', body: JSON.stringify(data) }),
  toggleDevNotifications: (data) => request('/catalog/dev-notifications/toggle/', { method: 'POST', body: JSON.stringify(data) }),
  toggleDevBilling: (data) => request('/catalog/dev-billing/toggle/', { method: 'POST', body: JSON.stringify(data) }),
  getDevAiStatus: (pin) => request('/catalog/dev-ai/status/', { method: 'POST', body: JSON.stringify({ pin }) }),
  saveDevAi: (data) => request('/catalog/dev-ai/save/', { method: 'POST', body: JSON.stringify(data) }),
  testDevAi: (data) => request('/catalog/dev-ai/test/', { method: 'POST', body: JSON.stringify(data) }),
  aiCheckModelImage: (modelId, force = false) => request('/catalog/dev-ai/check-image/', { method: 'POST', body: JSON.stringify({ model_id: modelId, force }) }),
  aiSearchModelImages: (query, limit = 6, kind = 'model') => request('/catalog/dev-ai/search-images/', { method: 'POST', body: JSON.stringify({ query, limit, kind }) }),
  aiSuggestPrices: (data) => request('/catalog/dev-ai/suggest-price/', { method: 'POST', body: JSON.stringify(data) }),

  getVariants: (modelId, all = false, brandId = null, seriesId = null) =>
    request(`/catalog/variants/?${modelId ? `model=${modelId}&` : ''}${brandId ? `brand=${brandId}&` : ''}${seriesId ? `series=${seriesId}&` : ''}all=${all}`).then(res => (res && Array.isArray(res.results)) ? res.results : res),
  getVariantsPaginated: ({ modelId = '', brandId = '', seriesId = '', search = '', page = 1, pageSize = 25, all = true } = {}) => {
    const params = new URLSearchParams();
    params.set('paginate', 'true');
    params.set('page', String(page));
    params.set('page_size', String(pageSize));
    params.set('all', String(all));
    if (modelId) params.set('model', String(modelId));
    if (brandId) params.set('brand', String(brandId));
    if (seriesId) params.set('series', String(seriesId));
    if (search) params.set('search', search);
    return request(`/catalog/variants/?${params.toString()}`);
  },
  createVariant: (data) => request('/catalog/variants/', { method: 'POST', body: JSON.stringify(data) }),
  updateVariant: (id, data) => request(`/catalog/variants/${id}/`, { method: 'PUT', body: JSON.stringify(data) }),
  deleteVariant: (id) => request(`/catalog/variants/${id}/`, { method: 'DELETE' }),
  bulkDeleteCatalog: (target, ids = [], all = false) => request('/catalog/bulk-delete/', { method: 'POST', body: JSON.stringify({ target, ids, all }) }),

  // Valuation & Dynamic Pricing
  // Initial Health Check (4 Yes/No Triage Questions)
  getTriageQuestions: (all = true, brandId = '') => request(`/valuation/triage-questions/?all=${all}${brandId ? `&brand=${brandId}` : ''}`),
  createTriageQuestion: (data) => request('/valuation/triage-questions/', { method: 'POST', body: JSON.stringify(data) }),
  updateTriageQuestion: (id, data) => request(`/valuation/triage-questions/${id}/`, { method: 'PUT', body: JSON.stringify(data) }),
  deleteTriageQuestion: (id, permanent = false) => request(`/valuation/triage-questions/${id}/?permanent=${permanent}`, { method: 'DELETE' }),

  getConditionCategories: (all = false, brandId = '') => request(`/valuation/conditions/?all=${all}${brandId ? `&brand=${brandId}` : ''}`),
  createConditionCategory: (data) => request('/valuation/conditions/', { method: 'POST', body: JSON.stringify(data) }),
  updateConditionCategory: (id, data) => request(`/valuation/conditions/${id}/`, { method: 'PUT', body: JSON.stringify(data) }),
  deleteConditionCategory: (id) => request(`/valuation/conditions/${id}/`, { method: 'DELETE' }),
  bulkDeleteValuation: (target, ids = [], all = false) => request('/valuation/bulk-delete/', { method: 'POST', body: JSON.stringify({ target, ids, all }) }),
  copyQuestionsFromBrand: (sourceBrandId, targetBrandId, markMandatory = true) =>
    request('/valuation/conditions/copy-from-brand/', {
      method: 'POST',
      body: JSON.stringify({
        source_brand_id: sourceBrandId ? Number(sourceBrandId) : null,
        target_brand_id: Number(targetBrandId),
        mark_mandatory: markMandatory
      })
    }),

  getConditionOptions: (categoryId, all = false) => request(`/valuation/options/?${categoryId ? `category=${categoryId}&` : ''}all=${all}`),
  createConditionOption: (data) => request('/valuation/options/', { method: 'POST', body: JSON.stringify(data) }),
  updateConditionOption: (id, data) => request(`/valuation/options/${id}/`, { method: 'PUT', body: JSON.stringify(data) }),
  deleteConditionOption: (id) => request(`/valuation/options/${id}/`, { method: 'DELETE' }),
  getModelOverrides: (modelId) => request(`/valuation/model-overrides/?model_id=${modelId}`),
  saveModelOverrides: (payload) => request('/valuation/model-overrides/save/', { method: 'POST', body: JSON.stringify(payload) }),
  getBrandOverrides: (brandId) => request(`/valuation/brand-overrides/?brand_id=${brandId}`),
  saveBrandOverrides: (payload) => request('/valuation/brand-overrides/save/', { method: 'POST', body: JSON.stringify(payload) }),

  calculateEstimate: (variantId, selectedCodes, triageAnswers = {}) =>
    request('/valuation/estimate/', {
      method: 'POST',
      body: JSON.stringify({
        variant_id: variantId,
        selected_option_codes: selectedCodes,
        triage_answers: triageAnswers,
      })
    }),
  previewValuation: (variantId, selectedCodes) =>
    request('/valuation/pricing/preview/', {
      method: 'POST',
      body: JSON.stringify({ variant_id: variantId, selected_option_codes: selectedCodes })
    }),
  getPriceHistory: (variantId) => request(`/valuation/pricing/history/${variantId ? `?variant=${variantId}` : ''}`),

  // Sales
  submitSale: (payload) => request('/sales/', { method: 'POST', body: JSON.stringify(payload) }),
  deleteSale: (id) => request(`/sales/${id}/`, { method: 'DELETE' }),
  getSales: (params = {}) => {
    const query = new URLSearchParams(params).toString();
    return request(`/sales/${query ? `?${query}` : ''}`).then(res => (res && Array.isArray(res.results)) ? res.results : res);
  },
  getSaleDetail: (idOrCode) => request(`/sales/${idOrCode}/`),
  getSaleByCode: (code) => request(`/sales/${code}/`),
  acceptOffer: (id) => request(`/sales/${id}/accept-offer/`, { method: 'POST' }),
  rejectOffer: (id) => request(`/sales/${id}/reject-offer/`, { method: 'POST' }),
  cancelOrder: (id, payload = {}) => request(`/sales/${id}/cancel/`, { method: 'POST', body: JSON.stringify(payload) }),
  markDeviceCollected: (id) => request(`/sales/${id}/mark-collected/`, { method: 'POST' }),
  assignPickup: (id, payload) => request(`/sales/${id}/schedule-pickup/`, { method: 'POST', body: JSON.stringify(payload) }),
  shiftPickupToNextDay: (id, payload = {}) => request(`/sales/${id}/shift-next-day/`, { method: 'POST', body: JSON.stringify(payload) }),
  lookupPincode: (pincode) => request(`/sales/pincode-lookup/?pincode=${pincode}`),
  transferOwnership: (id, payload) => request(`/sales/${id}/transfer-ownership/`, { method: 'POST', body: JSON.stringify(payload) }),
  adminApproveFinalOffer: (id, payload) => request(`/sales/${id}/approve-final-offer/`, { method: 'POST', body: JSON.stringify(payload) }),

  // Inspection
  recordInspection: (payload) => request('/inspections/', { method: 'POST', body: JSON.stringify(payload) }),

  // Payments (Manual Payout Proof & UTR)
  getPaymentQR: (saleId) => request(`/payments/qr/${saleId}/`),
  recordPayout: (payload) => request('/payments/record-payout/', { method: 'POST', body: JSON.stringify(payload) }),
  getPaymentsList: (params = {}) => {
    const query = new URLSearchParams(params).toString();
    return request(`/payments/${query ? `?${query}` : ''}`);
  },
  getPaymentReceipt: (saleCode) => request(`/payments/receipt/${saleCode}/`),
  getWhatsAppReceipt: (saleCode) => request(`/payments/whatsapp-receipt/${saleCode}/`),
  getInvoiceToken: (saleCode) => request(`/payments/invoice-token/${saleCode}/`),

  viewInvoicePdf: async (saleCode) => {
    const token = getAuthToken();
    const headers = token ? { 'Authorization': `Bearer ${token}` } : {};
    const res = await fetch(`${API_BASE}/payments/download-pdf/${saleCode}/`, {
      headers,
      cache: 'no-store',
    });
    if (!res.ok) {
      const err = await res.json().catch(() => ({}));
      throw new Error(err.detail || `Failed to view invoice (status ${res.status})`);
    }
    const blob = await res.blob();
    const blobUrl = window.URL.createObjectURL(new Blob([blob], { type: 'application/pdf' }));
    window.open(blobUrl, '_blank', 'noopener,noreferrer');
    setTimeout(() => window.URL.revokeObjectURL(blobUrl), 60000);
    return true;
  },

  downloadInvoicePdf: async (saleCode) => {
    const fileName = `ZUNO_Bill_${saleCode}.pdf`;
    const controller = new AbortController();
    let userCancelled = false;
    let fileHandle = null;

    if (typeof window.showSaveFilePicker === 'function') {
      try {
        fileHandle = await window.showSaveFilePicker({
          suggestedName: fileName,
          types: [{ description: 'PDF Document', accept: { 'application/pdf': ['.pdf'] } }],
        });
      } catch (pickerErr) {
        if (pickerErr?.name === 'AbortError') {
          showWebToast({ message: 'Download cancelled', type: 'info' });
          return false;
        }
        // Fallback to standard browser download if picker is blocked/unsupported
        fileHandle = null;
      }
    }

    showWebToast({
      message: `Downloading ${fileName}...`,
      type: 'info',
      duration: 25000,
      actionLabel: 'Cancel',
      onAction: () => {
        userCancelled = true;
        controller.abort();
      },
    });

    try {
      const token = getAuthToken();
      const headers = token ? { 'Authorization': `Bearer ${token}` } : {};
      const res = await fetch(`${API_BASE}/payments/download-pdf/${saleCode}/?download=1`, {
        headers,
        cache: 'no-store',
        signal: controller.signal,
      });
      if (!res.ok) {
        const err = await res.json().catch(() => ({}));
        throw new Error(err.detail || `Invoice download failed (${res.status})`);
      }
      const blob = await res.blob();
      const pdfBlob = new Blob([blob], { type: 'application/pdf' });
      const blobUrl = window.URL.createObjectURL(pdfBlob);

      let savedLocation = `Downloads/${fileName}`;
      if (fileHandle) {
        const writable = await fileHandle.createWritable();
        await writable.write(pdfBlob);
        await writable.close();
        savedLocation = fileHandle.name || fileName;
      } else {
        const link = document.createElement('a');
        link.href = blobUrl;
        link.download = fileName;
        document.body.appendChild(link);
        link.click();
        document.body.removeChild(link);
      }

      showWebToast({
        message: `Bill saved: ${savedLocation}`,
        type: 'success',
        actionLabel: 'Open',
        onAction: () => window.open(blobUrl, '_blank', 'noopener,noreferrer'),
      });
      setTimeout(() => window.URL.revokeObjectURL(blobUrl), 60000);
      return true;
    } catch (err) {
      if (userCancelled || err?.name === 'AbortError') {
        showWebToast({ message: 'Download cancelled', type: 'info' });
        return false;
      }
      showWebToast({ message: err?.message || 'Could not download bill', type: 'error' });
      throw err;
    }
  },

  getReceiptViewUrl: (saleCode) => {
    const base = API_BASE.startsWith('http') ? API_BASE : `${window.location.origin}${API_BASE}`;
    return `${base}/payments/download-pdf/${saleCode}/`;
  },

  // Notifications Engine
  getNotifications: (phone = '', filters = {}) => {
    const params = new URLSearchParams();
    const p = phone || localStorage.getItem('recell_customer_phone') || '';
    if (p) params.append('phone', p);
    if (filters?.category && filters.category !== 'ALL') params.append('category', filters.category);
    if (filters?.target_audience && filters.target_audience !== 'ALL_FILTER') params.append('target_audience', filters.target_audience);
    if (filters?.search && filters.search.trim()) params.append('search', filters.search.trim());
    if (filters?.date_from) params.append('date_from', filters.date_from);
    if (filters?.date_to) params.append('date_to', filters.date_to);
    if (filters?.since) params.append('since', filters.since);
    if (filters?.limit) params.append('limit', String(filters.limit));
    if (filters?.offset) params.append('offset', String(filters.offset));
    const qs = params.toString();
    return request(`/sales/notifications/${qs ? `?${qs}` : ''}`);
  },
  getNotificationMetrics: () => request('/sales/notifications/metrics/'),
  broadcastNotification: (data) => request('/sales/notifications/', { method: 'POST', body: JSON.stringify(data) }),
  markNotificationRead: (id) => request(`/sales/notifications/${id}/read/`, { method: 'POST' }),
  dismissNotification: (id) => request(`/sales/notifications/${id}/dismiss/`, { method: 'POST' }),
  markAllNotificationsRead: () => request('/sales/notifications/mark-all-read/', { method: 'POST' }),
  clearAllNotifications: () => request('/sales/notifications/clear-all/', { method: 'POST' }),
  ackNotifications: (ids) => request('/sales/notifications/ack/', { method: 'POST', body: JSON.stringify({ ids }) }).catch(() => null),

  // Health & Keep-Alive Ping
  pingHealth: () => request('/health/').catch(() => null),
  adminSearch: (q) => request(`/sales/admin-search/?q=${encodeURIComponent(q)}`),
};

export default api;
