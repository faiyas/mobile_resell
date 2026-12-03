import React, { useState, useEffect } from 'react';
import { 
  Settings, ShieldCheck, CheckCircle2, Clock, IndianRupee, 
  MapPin, Bell, Globe, Save, RefreshCw, Key, Shield, UserCheck, AlertCircle,
  Lock, Mail, Eye, EyeOff, Send, Smartphone, Plus, Trash2, Check, Activity, Sparkles
} from 'lucide-react';
import { api } from '../services/api';

export default function SystemSettingsView({ mode = 'settings' }) {
  const [activeTab, setActiveTab] = useState(mode); // 'settings' | 'roles'
  const [loading, setLoading] = useState(false);
  const [saving, setSaving] = useState(false);
  const [saveSuccess, setSaveSuccess] = useState(false);
  const [errorMsg, setErrorMsg] = useState('');

  // Developer Option (PIN 9565 protected SMTP for nightly PDF reports & SMS Gateway)
  const [devPin, setDevPin] = useState('');
  const [devUnlocked, setDevUnlocked] = useState(false);
  const [devSubTab, setDevSubTab] = useState('smtp'); // 'smtp' | 'sms' | 'notifications' | 'billing' | 'ai'
  const [logPage, setLogPage] = useState(1);
  const [notifMetrics, setNotifMetrics] = useState(null);
  const [devLoading, setDevLoading] = useState(false);
  const [devSaving, setDevSaving] = useState(false);
  const [aiSaving, setAiSaving] = useState(false);
  const [aiTesting, setAiTesting] = useState(false);
  const [aiAccounts, setAiAccounts] = useState([]);
  const [aiConfig, setAiConfig] = useState({ ai_enabled: true, ai_image_enabled: true, ai_price_enabled: true });
  const [visibleAiKeys, setVisibleAiKeys] = useState({});

  // Audit Logs & Account Activity
  const [auditLogs, setAuditLogs] = useState([]);
  const [auditLoading, setAuditLoading] = useState(false);
  const [auditSearch, setAuditSearch] = useState('');
  const [auditEventFilter, setAuditEventFilter] = useState('ALL');
  const [expandedAuditId, setExpandedAuditId] = useState(null);
  const [purgeMode, setPurgeMode] = useState('date'); // 'date' | 'month' | 'range'
  const [purgeDate, setPurgeDate] = useState('');
  const [purgeMonth, setPurgeMonth] = useState('');
  const [purgeFrom, setPurgeFrom] = useState('');
  const [purgeTo, setPurgeTo] = useState('');
  const [auditMsg, setAuditMsg] = useState('');

  const loadAuditLogs = async (searchVal = auditSearch, eventVal = auditEventFilter) => {
    setAuditLoading(true);
    try {
      const res = await api.getAuditLogs({
        search: searchVal,
        event_type: eventVal,
        page_size: 100,
      });
      setAuditLogs(res?.results || []);
    } catch (err) {
      setAuditMsg(err.message || 'Failed to load audit logs');
    } finally {
      setAuditLoading(false);
    }
  };

  useEffect(() => {
    loadAuditLogs();
  }, []);

  const handlePurgeAuditLogs = async () => {
    const payload = { mode: purgeMode };
    if (purgeMode === 'date') {
      if (!purgeDate) return setAuditMsg('Select a date to delete logs.');
      payload.date = purgeDate;
    } else if (purgeMode === 'month') {
      if (!purgeMonth) return setAuditMsg('Select a month to delete logs.');
      payload.month = purgeMonth;
    } else if (purgeMode === 'range') {
      if (!purgeFrom || !purgeTo) return setAuditMsg('Select both From and To dates.');
      payload.date_from = purgeFrom;
      payload.date_to = purgeTo;
    }
    if (!window.confirm('Delete matching audit logs permanently?')) return;
    try {
      const res = await api.purgeAuditLogs(payload);
      setAuditMsg(res?.message || 'Audit logs deleted.');
      await loadAuditLogs();
    } catch (err) {
      setAuditMsg(err.message || 'Failed to delete audit logs');
    }
  };
  const [devTesting, setDevTesting] = useState(false);
  const [showAppPass, setShowAppPass] = useState(false);
  const [showSmsKey, setShowSmsKey] = useState(false);
  const [smsSaving, setSmsSaving] = useState(false);
  const [smsTesting, setSmsTesting] = useState(false);
  const [emailOtpTesting, setEmailOtpTesting] = useState(false);
  const [notificationsEnabled, setNotificationsEnabled] = useState(true);
  const [notifToggling, setNotifToggling] = useState(false);
  const [billingEnabled, setBillingEnabled] = useState(true);
  const [billingToggling, setBillingToggling] = useState(false);
  const [devMsg, setDevMsg] = useState({ type: '', text: '' });
  const [devForm, setDevForm] = useState({
    sender_email: '',
    app_password: '',
    smtp_host: 'smtp.gmail.com',
    smtp_port: 587,
    masked_password: '',
    is_configured: false,
  });
  const [smtpAccounts, setSmtpAccounts] = useState([]);
  const [visiblePasswords, setVisiblePasswords] = useState({});
  const [deliveryLogs, setDeliveryLogs] = useState([]);
  const [testingAccountId, setTestingAccountId] = useState(null);
  const [smsForm, setSmsForm] = useState({
    api_key: '',
    sender_id: '',
    test_phone: '9025232453',
    masked_api_key: '',
    is_configured: false,
    provider: 'NinzaSMS',
  });

  const syncSmtpFromResponse = (res) => {
    const accounts = Array.isArray(res.smtp_accounts) ? res.smtp_accounts : [];
    setSmtpAccounts(
      accounts.length > 0
        ? accounts.map((a) => ({ ...a, app_password: '' }))
        : [
            {
              id: 'primary',
              sender_email: res.sender_email || '',
              app_password: '',
              smtp_host: res.smtp_host || 'smtp.gmail.com',
              smtp_port: res.smtp_port || 587,
              is_enabled: true,
              is_configured: !!res.is_configured,
              masked_password: res.masked_password || '',
              last_status: 'UNTESTED',
              last_error: '',
              last_sent_at: '',
            },
          ]
    );
    if (Array.isArray(res.delivery_logs)) {
      setDeliveryLogs(res.delivery_logs);
    }
  };

  const handleUnlockDev = async (e) => {
    e.preventDefault();
    setDevLoading(true);
    setDevMsg({ type: '', text: '' });
    try {
      const res = await api.unlockDevSmtp(devPin);
      setDevForm(prev => ({
        ...prev,
        sender_email: res.sender_email || '',
        smtp_host: res.smtp_host || 'smtp.gmail.com',
        smtp_port: res.smtp_port || 587,
        masked_password: res.masked_password || '',
        is_configured: !!res.is_configured,
        app_password: '',
      }));
      syncSmtpFromResponse(res);
      const sms = res.sms || {};
      setSmsForm(prev => ({
        ...prev,
        masked_api_key: sms.masked_api_key || '',
        is_configured: !!sms.is_configured,
        sender_id: sms.sender_id || '',
        test_phone: sms.default_test_phone || prev.test_phone || '9025232453',
        api_key: '',
      }));
      setNotificationsEnabled(res.notifications_enabled !== false);
      setBillingEnabled(res.billing_enabled !== false);
      api.getNotificationMetrics().then((m) => setNotifMetrics(m)).catch(() => {});
      try {
        const aiRes = await api.getDevAiStatus(devPin);
        setAiConfig({
          ai_enabled: aiRes.ai_enabled !== false,
          ai_image_enabled: aiRes.ai_image_enabled !== false,
          ai_price_enabled: aiRes.ai_price_enabled !== false,
        });
        setAiAccounts(
          Array.isArray(aiRes.ai_accounts) && aiRes.ai_accounts.length > 0
            ? aiRes.ai_accounts.map((a) => ({ ...a, api_key: '' }))
            : [{ id: 'ai_primary', label: 'NVIDIA Primary', base_url: 'https://integrate.api.nvidia.com/v1', api_key: '', masked_api_key: '', is_enabled: true, is_configured: false, vision_model: 'nvidia/nemotron-3.5-super-vl-120b-a12b', text_model: 'nvidia/nemotron-3.5-lightning-30b-a3b', available_models: [], last_status: 'UNTESTED', last_error: '' }]
        );
      } catch (_) {}
      setDevUnlocked(true);
    } catch (err) {
      setDevMsg({ type: 'error', text: err.message || 'Invalid Developer PIN' });
    } finally {
      setDevLoading(false);
    }
  };

  const handleAddSmtpAccount = () => {
    setSmtpAccounts((prev) => [
      ...prev,
      {
        id: `smtp_${Date.now()}`,
        sender_email: '',
        app_password: '',
        smtp_host: 'smtp.gmail.com',
        smtp_port: 587,
        is_enabled: prev.length === 0,
        is_configured: false,
        masked_password: '',
        last_status: 'UNTESTED',
        last_error: '',
        last_sent_at: '',
      },
    ]);
  };

  const handleDeleteSmtpAccount = (id) => {
    setSmtpAccounts((prev) => {
      if (prev.length <= 1) {
        setDevMsg({ type: 'error', text: 'At least one SMTP sender must remain active.' });
        return prev;
      }
      const next = prev.filter((a) => a.id !== id);
      if (next.length > 0 && !next.some((a) => a.is_enabled)) {
        next[0] = { ...next[0], is_enabled: true };
      }
      return next;
    });
  };

  const handleUpdateSmtpField = (id, field, value) => {
    if (field === 'is_enabled') {
      setSmtpAccounts((prev) => {
        if (value) {
          return prev.map((a) => ({ ...a, is_enabled: a.id === id }));
        }
        if (prev.length <= 1) {
          setDevMsg({ type: 'error', text: 'At least one SMTP sender must remain active.' });
          return prev;
        }
        const curIdx = prev.findIndex((a) => a.id === id);
        const nextIdx = (curIdx + 1) % prev.length;
        return prev.map((a, idx) => ({ ...a, is_enabled: idx === nextIdx }));
      });
      return;
    }
    setSmtpAccounts((prev) => prev.map((a) => (a.id === id ? { ...a, [field]: value } : a)));
  };

  const handleAddAiAccount = () => {
    setAiAccounts((prev) => [
      ...prev,
      {
        id: `ai_${Date.now()}`,
        label: `NVIDIA Fallback #${prev.length + 1}`,
        base_url: 'https://integrate.api.nvidia.com/v1',
        api_key: '',
        masked_api_key: '',
        is_enabled: prev.length === 0,
        is_configured: false,
        vision_model: 'nvidia/nemotron-3.5-super-vl-120b-a12b',
        text_model: 'nvidia/nemotron-3.5-lightning-30b-a3b',
        available_models: [],
        last_status: 'UNTESTED',
        last_error: '',
      },
    ]);
  };

  const handleDeleteAiAccount = (id) => {
    setAiAccounts((prev) => {
      if (prev.length <= 1) {
        setDevMsg({ type: 'error', text: 'At least one AI key slot must remain.' });
        return prev;
      }
      const next = prev.filter((a) => a.id !== id);
      if (next.length > 0 && !next.some((a) => a.is_enabled)) {
        next[0] = { ...next[0], is_enabled: true };
      }
      return next;
    });
  };

  const handleUpdateAiField = (id, field, value) => {
    if (field === 'is_enabled') {
      setAiAccounts((prev) => {
        if (value) return prev.map((a) => ({ ...a, is_enabled: a.id === id }));
        if (prev.length <= 1) return prev;
        const curIdx = prev.findIndex((a) => a.id === id);
        const nextIdx = (curIdx + 1) % prev.length;
        return prev.map((a, idx) => ({ ...a, is_enabled: idx === nextIdx }));
      });
      return;
    }
    setAiAccounts((prev) => prev.map((a) => (a.id === id ? { ...a, [field]: value } : a)));
  };

  const handleSaveDevAi = async () => {
    setAiSaving(true);
    setDevMsg({ type: '', text: '' });
    try {
      const res = await api.saveDevAi({
        pin: devPin,
        ...aiConfig,
        ai_accounts: aiAccounts.map((a) => ({
          id: a.id,
          label: a.label,
          base_url: a.base_url,
          api_key: a.api_key || '',
          is_enabled: !!a.is_enabled,
          vision_model: a.vision_model || '',
          text_model: a.text_model || '',
        })),
      });
      if (Array.isArray(res.ai_accounts)) {
        setAiAccounts(res.ai_accounts.map((a) => ({ ...a, api_key: '' })));
      }
      setDevMsg({ type: 'success', text: res.message || 'AI configuration saved & models auto-detected.' });
    } catch (err) {
      setDevMsg({ type: 'error', text: err.message || 'Failed to save AI configuration.' });
    } finally {
      setAiSaving(false);
    }
  };

  const handleTestDevAi = async (accountId = null) => {
    setAiTesting(true);
    setDevMsg({ type: '', text: '' });
    try {
      const res = await api.testDevAi({ pin: devPin, account_id: accountId });
      if (res.ai && Array.isArray(res.ai.ai_accounts)) {
        setAiAccounts(res.ai.ai_accounts.map((a) => ({ ...a, api_key: '' })));
      }
      setDevMsg({ type: 'success', text: res.message || 'NVIDIA AI connected!' });
    } catch (err) {
      setDevMsg({ type: 'error', text: err.message || 'NVIDIA AI test failed.' });
    } finally {
      setAiTesting(false);
    }
  };

  const handleSaveDevSmtp = async () => {
    const validAccounts = smtpAccounts.filter((a) => (a.sender_email || '').trim().length > 0);
    if (validAccounts.length === 0) {
      setDevMsg({ type: 'error', text: 'Add at least one Sender Email ID before saving.' });
      return;
    }
    setDevSaving(true);
    setDevMsg({ type: '', text: '' });
    try {
      const res = await api.saveDevSmtp({
        pin: devPin,
        smtp_accounts: validAccounts.map((a) => ({
          id: a.id,
          sender_email: a.sender_email.trim(),
          app_password: a.app_password || '',
          smtp_host: a.smtp_host || 'smtp.gmail.com',
          smtp_port: Number(a.smtp_port) || 587,
          is_enabled: a.is_enabled !== false,
        })),
      });
      syncSmtpFromResponse(res);
      setDevForm(prev => ({
        ...prev,
        sender_email: res.sender_email || prev.sender_email,
        masked_password: res.masked_password || prev.masked_password,
        is_configured: !!res.is_configured,
        app_password: '',
      }));
      setDevMsg({ type: 'success', text: res.message || 'SMTP accounts saved securely.' });
    } catch (err) {
      setDevMsg({ type: 'error', text: err.message || 'Failed to save SMTP settings.' });
    } finally {
      setDevSaving(false);
    }
  };

  const handleTestDevSmtp = async (runReport = false) => {
    setDevTesting(true);
    setDevMsg({ type: '', text: '' });
    try {
      const res = await api.testDevSmtp({ pin: devPin, run_report: runReport });
      setDevMsg({ type: 'success', text: res.message || 'Sent successfully!' });
    } catch (err) {
      setDevMsg({ type: 'error', text: err.message || 'Failed to send email.' });
    } finally {
      setDevTesting(false);
    }
  };

  const handleToggleNotifications = async () => {
    const nextVal = !notificationsEnabled;
    setNotifToggling(true);
    setDevMsg({ type: '', text: '' });
    try {
      const res = await api.toggleDevNotifications({
        pin: devPin,
        notifications_enabled: nextVal,
      });
      const nextEnabled = res.notifications_enabled !== false;
      setNotificationsEnabled(nextEnabled);
      window.dispatchEvent(new CustomEvent('zuno:notifications-toggled', { detail: { enabled: nextEnabled } }));
      setDevMsg({
        type: 'success',
        text: res.message || `Notifications ${nextVal ? 'enabled' : 'disabled'} across App & Web.`,
      });
    } catch (err) {
      setDevMsg({ type: 'error', text: err.message || 'Failed to toggle notifications.' });
    } finally {
      setNotifToggling(false);
    }
  };

  const handleToggleBilling = async () => {
    const nextVal = !billingEnabled;
    setBillingToggling(true);
    setDevMsg({ type: '', text: '' });
    try {
      const res = await api.toggleDevBilling({
        pin: devPin,
        billing_enabled: nextVal,
      });
      const nextEnabled = res.billing_enabled !== false;
      setBillingEnabled(nextEnabled);
      window.dispatchEvent(new CustomEvent('zuno:billing-toggled', { detail: { enabled: nextEnabled } }));
      setDevMsg({
        type: 'success',
        text: res.message || `Billing & Invoices ${nextVal ? 'enabled' : 'disabled'} across App & Web.`,
      });
    } catch (err) {
      setDevMsg({ type: 'error', text: err.message || 'Failed to toggle billing.' });
    } finally {
      setBillingToggling(false);
    }
  };

  const handleSaveDevSms = async () => {
    setSmsSaving(true);
    setDevMsg({ type: '', text: '' });
    try {
      const res = await api.saveDevSms({
        pin: devPin,
        api_key: smsForm.api_key,
        sender_id: smsForm.sender_id,
      });
      setSmsForm(prev => ({
        ...prev,
        masked_api_key: res.masked_api_key || prev.masked_api_key,
        is_configured: !!res.is_configured,
        api_key: '',
      }));
      setDevMsg({ type: 'success', text: res.message || 'SMS Gateway credentials updated securely.' });
    } catch (err) {
      setDevMsg({ type: 'error', text: err.message || 'Failed to save SMS settings.' });
    } finally {
      setSmsSaving(false);
    }
  };

  const handleTestDevSms = async () => {
    setSmsTesting(true);
    setDevMsg({ type: '', text: '' });
    try {
      const res = await api.testDevSms({
        pin: devPin,
        phone: smsForm.test_phone,
        sender_id: smsForm.sender_id,
        type: 'sms',
      });
      setDevMsg({
        type: 'success',
        text: `✓ ${res.message || 'Test OTP sent successfully!'}`,
      });
    } catch (err) {
      setDevMsg({ type: 'error', text: err.message || 'Failed to send Test OTP SMS.' });
    } finally {
      setSmsTesting(false);
    }
  };

  const handleTestDevOtpEmail = async (accountId = null) => {
    const cleanAccountId = typeof accountId === 'string' ? accountId : null;
    if (cleanAccountId) setTestingAccountId(cleanAccountId);
    setEmailOtpTesting(true);
    setDevMsg({ type: '', text: '' });
    try {
      const res = await api.testDevSms({
        pin: devPin,
        type: 'email',
        account_id: cleanAccountId || '',
      });
      if (res.smtp) syncSmtpFromResponse(res.smtp);
      setDevMsg({
        type: 'success',
        text: `${res.message || 'Test OTP emailed successfully!'} (Code: ${res.otp_code})`,
      });
    } catch (err) {
      setDevMsg({ type: 'error', text: err.message || 'Failed to send Test OTP Email.' });
      try {
        const refreshed = await api.unlockDevSmtp(devPin);
        syncSmtpFromResponse(refreshed);
      } catch (_) {}
    } finally {
      setEmailOtpTesting(false);
      setTestingAccountId(null);
    }
  };

  // Settings form state
  const [form, setForm] = useState({
    minPayoutFloor: 500,
    doorstepFee: 0,
    inspectionWindowHours: 24,
    autoAssignAgents: true,
    whatsappAlerts: true,
    allowAllPincodes: false,
    pincodesServed: '605001, 605002, 605003, 605004, 605005, 605006, 605007, 605008, 605009, 605010, 605014',
    payoutMethods: ['UPI_QR', 'IMPS_BANK', 'INSTANT_CASH'],
    supportPhone: '+91 99885 52211',
    companyName: 'ZUNO BuyBack Services Pvt Ltd'
  });

  // Business Settings (contacts, website URL, privacy/terms URLs, logo, GST)
  const [bizForm, setBizForm] = useState({
    company_name: '',
    business_logo: '',
    gst_number: '',
    website_url: '',
    privacy_policy_url: '',
    terms_url: '',
    customer_helpline: '',
    agent_helpline: '',
    whatsapp_number: '',
    support_email: '',
    working_hours: '',
    office_address: '',
    google_maps_url: '',
  });

  useEffect(() => {
    setActiveTab(mode);
  }, [mode]);

  useEffect(() => {
    loadSettingsFromBackend();
  }, []);

  const loadSettingsFromBackend = async () => {
    setLoading(true);
    try {
      const [data, bizData] = await Promise.all([
        api.getSystemSettings().catch(() => ({})),
        api.getBusinessSettings().catch(() => ({})),
      ]);
      if (data && typeof data === 'object' && Object.keys(data).length > 0) {
        setForm(prev => ({ ...prev, ...data }));
      }
      if (bizData && typeof bizData === 'object' && Object.keys(bizData).length > 0) {
        setBizForm(prev => ({ ...prev, ...bizData }));
      }
    } catch (err) {
      console.error('Failed to load settings:', err);
    } finally {
      setLoading(false);
    }
  };

  const handleSave = async (e) => {
    e.preventDefault();
    setSaving(true);
    setErrorMsg('');
    try {
      const [updated, updatedBiz] = await Promise.all([
        api.updateSystemSettings(form),
        api.updateBusinessSettings({
          support_email: bizForm.support_email || '',
          customer_helpline: bizForm.customer_helpline || '',
          gst_number: (bizForm.gst_number || '').trim().toUpperCase(),
        }),
      ]);
      if (updated) {
        setForm(prev => ({ ...prev, ...updated }));
      }
      if (updatedBiz) {
        setBizForm(prev => ({ ...prev, ...updatedBiz }));
        try {
          localStorage.setItem('ZUNO_cached_business_settings', JSON.stringify(updatedBiz));
          window.dispatchEvent(new CustomEvent('ZUNO-biz-updated', { detail: updatedBiz }));
        } catch {}
      }
      setSaveSuccess(true);
      setTimeout(() => setSaveSuccess(false), 4000);
    } catch (err) {
      setErrorMsg(err.message || 'Failed to save system settings.');
    } finally {
      setSaving(false);
    }
  };

  return (
    <div className="space-y-6 animate-fade-in p-2 sm:p-4 max-w-5xl">
      <div className="flex items-center justify-between">
        <div>
          <span className="text-[11px] font-black uppercase text-[#65A30D] tracking-wider">System Administration</span>
          <h2 className="text-2xl sm:text-3xl font-black text-slate-900 tracking-tight mt-0.5">
            {activeTab === 'settings' ? 'Operations & Buyback Settings' : 'Access Control & User Roles'}
          </h2>
          <p className="text-xs text-slate-500">
            {activeTab === 'settings'
              ? 'Configure doorstep inspection rules, payout floor thresholds, and operational service areas.'
              : 'Enterprise permission boundaries, field agent privilege scoping, and supervisor roles.'}
          </p>
        </div>

        <div className="bg-slate-100 p-1 rounded-2xl flex items-center gap-1 border border-slate-200">
          <button
            type="button"
            onClick={() => setActiveTab('settings')}
            className={`px-3 py-1.5 rounded-xl text-xs font-bold transition ${
              activeTab === 'settings' ? 'bg-[#65A30D] text-white shadow-xs' : 'text-slate-600 hover:text-slate-900'
            }`}
          >
            Settings
          </button>
          <button
            type="button"
            onClick={() => setActiveTab('roles')}
            className={`px-3 py-1.5 rounded-xl text-xs font-bold transition ${
              activeTab === 'roles' ? 'bg-[#65A30D] text-white shadow-xs' : 'text-slate-600 hover:text-slate-900'
            }`}
          >
            User Roles
          </button>
        </div>
      </div>

      {saveSuccess && (
        <div className="p-3 rounded-2xl bg-emerald-50 border border-emerald-200 text-emerald-800 text-xs font-bold flex items-center gap-2 animate-fade-in">
          <CheckCircle2 className="w-4 h-4 text-emerald-600 shrink-0" />
          <span>System configuration successfully updated and synced across all nodes!</span>
        </div>
      )}

      {activeTab === 'settings' ? (
        <form onSubmit={handleSave} className="space-y-5">
          
          {/* Card 1: Valuation & Pricing Safeguards */}
          <div className="bg-white rounded-2xl p-5 border border-slate-200 shadow-xs space-y-4">
            <div className="flex items-center gap-2 text-slate-900 font-extrabold text-sm border-b border-slate-100 pb-3">
              <IndianRupee className="w-4 h-4 text-[#65A30D]" />
              <h3>Pricing & Payout Safeguards</h3>
            </div>

            <div className="grid grid-cols-1 sm:grid-cols-2 gap-4">
              <div>
                <label className="block text-xs font-bold text-slate-700 mb-1">
                  Guaranteed Minimum Payout Floor (₹)
                </label>
                <input
                  type="number"
                  value={form.minPayoutFloor}
                  onChange={(e) => setForm({ ...form, minPayoutFloor: Number(e.target.value) })}
                  className="w-full p-2.5 bg-slate-50 border border-slate-300 rounded-xl text-xs font-bold font-mono focus:bg-white focus:border-[#65A30D] outline-none"
                />
                <span className="text-[10px] text-slate-400 mt-1 block">
                  Prevents valuation deductions from driving salvage devices below this base floor.
                </span>
              </div>

              <div>
                <label className="block text-xs font-bold text-slate-700 mb-1">
                  Doorstep Pickup Convenience Fee (₹)
                </label>
                <input
                  type="number"
                  value={form.doorstepFee}
                  onChange={(e) => setForm({ ...form, doorstepFee: Number(e.target.value) })}
                  className="w-full p-2.5 bg-slate-50 border border-slate-300 rounded-xl text-xs font-bold font-mono focus:bg-white focus:border-[#65A30D] outline-none"
                />
                <span className="text-[10px] text-slate-400 mt-1 block">
                  Set to 0 for 100% Free Doorstep Pickup promotion.
                </span>
              </div>
            </div>
          </div>

          {/* Card 2: Service Coverage & Logistics */}
          <div className="bg-white rounded-2xl p-5 border border-slate-200 shadow-xs space-y-4">
            <div className="flex items-center gap-2 text-slate-900 font-extrabold text-sm border-b border-slate-100 pb-3">
              <MapPin className="w-4 h-4 text-emerald-600" />
              <h3>Logistics & Service Pincodes</h3>
            </div>

            <div className="flex items-start gap-2.5 p-3 rounded-xl bg-lime-50/70 border border-lime-200">
              <input
                type="checkbox"
                id="allowAllPincodes"
                checked={!!form.allowAllPincodes}
                onChange={(e) => setForm({ ...form, allowAllPincodes: e.target.checked })}
                className="w-4 h-4 mt-0.5 accent-[#65A30D] rounded"
              />
              <label htmlFor="allowAllPincodes" className="text-xs font-bold text-slate-800 cursor-pointer">
                Allow All Pincodes (No Pincode Restriction)
                <span className="block text-[11px] font-medium text-slate-500 mt-0.5">
                  When enabled, all valid 6-digit Indian pincodes are accepted for doorstep pickup.
                </span>
              </label>
            </div>

            <div>
              <label className="block text-xs font-bold text-slate-700 mb-1">
                Active Operational Pincodes (Comma-separated)
              </label>
              <textarea
                rows={3}
                disabled={!!form.allowAllPincodes}
                value={form.pincodesServed}
                onChange={(e) => setForm({ ...form, pincodesServed: e.target.value })}
                className={`w-full p-2.5 border border-slate-300 rounded-xl text-xs font-mono font-medium outline-none ${
                  form.allowAllPincodes
                    ? 'bg-slate-100 text-slate-400 cursor-not-allowed'
                    : 'bg-slate-50 focus:bg-white focus:border-[#65A30D]'
                }`}
              />
              <span className="text-[10px] text-slate-400 mt-1 block">
                {form.allowAllPincodes
                  ? 'All valid 6-digit Indian pincodes are currently accepted (saved list preserved).'
                  : 'Doorstep pickup scheduling checks these pincodes during customer address submission.'}
              </span>
            </div>

            <div className="flex items-center gap-2 pt-2">
              <input
                type="checkbox"
                id="autoAssignAgents"
                checked={form.autoAssignAgents}
                onChange={(e) => setForm({ ...form, autoAssignAgents: e.target.checked })}
                className="w-4 h-4 accent-[#65A30D] rounded"
              />
              <label htmlFor="autoAssignAgents" className="text-xs font-bold text-slate-700">
                Auto-assign pickup requests to nearest available field agent in zone
              </label>
            </div>
          </div>

          {/* Card 4: Support Contact Settings (Mail ID & Phone Number only) */}
          <div className="bg-white rounded-2xl p-5 border border-slate-200 shadow-xs space-y-4">
            <div className="flex items-center gap-2 text-slate-900 font-extrabold text-sm border-b border-slate-100 pb-3">
              <Globe className="w-4 h-4 text-[#65A30D]" />
              <h3>Support Contact Settings</h3>
            </div>

            <div className="grid grid-cols-1 sm:grid-cols-2 gap-4">
              <div>
                <label className="block text-xs font-bold text-slate-700 mb-1">
                  GSTIN / Tax ID Number <span className="text-slate-400 font-normal">(Optional)</span>
                </label>
                <input
                  type="text"
                  placeholder="e.g. 33AAAAA0000A1Z5 (Leave blank if no GST)"
                  value={bizForm.gst_number || ''}
                  onChange={(e) => setBizForm({ ...bizForm, gst_number: e.target.value.toUpperCase() })}
                  className="w-full p-2.5 bg-slate-50 border border-slate-300 rounded-xl text-xs font-mono uppercase focus:bg-white focus:border-[#65A30D] outline-none"
                />
                <p className="text-[10px] text-slate-500 mt-1">
                  If entered, GSTIN and 18% CGST/SGST tax breakdown will appear on customer bills. If blank, no GST rows are shown.
                </p>
              </div>
              <div>
                <label className="block text-xs font-bold text-slate-700 mb-1">Phone Number (Customer Helpline)</label>
                <input
                  type="text"
                  placeholder="+91 90252 32453"
                  value={bizForm.customer_helpline || ''}
                  onChange={(e) => setBizForm({ ...bizForm, customer_helpline: e.target.value })}
                  className="w-full p-2.5 bg-slate-50 border border-slate-300 rounded-xl text-xs font-mono focus:bg-white focus:border-[#65A30D] outline-none"
                />
              </div>
            </div>

            <div className="mt-4">
              <label className="block text-xs font-bold text-slate-700 mb-1">Mail ID (Support Email)</label>
              <input
                type="email"
                placeholder="support@zuno.net.in"
                value={bizForm.support_email || ''}
                onChange={(e) => setBizForm({ ...bizForm, support_email: e.target.value })}
                className="w-full sm:w-1/2 p-2.5 bg-slate-50 border border-slate-300 rounded-xl text-xs font-mono focus:bg-white focus:border-[#65A30D] outline-none"
              />
            </div>
          </div>

          {errorMsg && (
            <div className="p-3 rounded-2xl bg-rose-50 border border-rose-200 text-rose-800 text-xs font-bold flex items-center gap-2 animate-fade-in">
              <AlertCircle className="w-4 h-4 text-rose-600 shrink-0" />
              <span>{errorMsg}</span>
            </div>
          )}

          <div className="flex justify-end">
            <button
              type="submit"
              disabled={saving}
              className="bg-[#65A30D] hover:bg-[#111315] disabled:opacity-50 text-white text-xs font-bold px-6 py-2.5 rounded-xl shadow-md transition flex items-center gap-2"
            >
              {saving ? <RefreshCw className="w-4 h-4 animate-spin" /> : <Save className="w-4 h-4" />}
              <span>{saving ? 'Saving Settings...' : 'Save System Settings'}</span>
            </button>
          </div>
        </form>
      ) : (
        <div className="bg-white rounded-2xl p-5 border border-slate-200 shadow-xs space-y-4">
          <div className="flex items-center gap-2 text-slate-900 font-extrabold text-sm border-b border-slate-100 pb-3">
            <Shield className="w-4 h-4 text-emerald-600" />
            <h3>Role-Based Access Control (RBAC) Matrix</h3>
          </div>

          <div className="divide-y divide-slate-100 text-xs">
            <div className="py-3 flex items-start justify-between gap-4">
              <div>
                <span className="font-extrabold text-slate-900 flex items-center gap-1.5">
                  <span className="w-2.5 h-2.5 rounded-full bg-amber-500" />
                  SUPER_ADMIN / ADMIN
                </span>
                <p className="text-slate-500 text-[11px] mt-0.5">
                  Full unrestricted platform authority: Catalogue management, pricing rules, agent creation, customer deletion, and payout clearance.
                </p>
              </div>
              <span className="text-[10px] font-bold bg-amber-50 text-amber-800 border border-amber-200 px-2 py-0.5 rounded-full uppercase shrink-0">
                All Permissions
              </span>
            </div>

            <div className="py-3 flex items-start justify-between gap-4">
              <div>
                <span className="font-extrabold text-slate-900 flex items-center gap-1.5">
                  <span className="w-2.5 h-2.5 rounded-full bg-emerald-500" />
                  COLLECTION_AGENT (FIELD AGENT)
                </span>
                <p className="text-slate-500 text-[11px] mt-0.5">
                  Doorstep mobile app and web portal: View assigned pickups, perform physical hardware evaluation, input IMEI, and issue handover receipt.
                </p>
              </div>
              <span className="text-[10px] font-bold bg-emerald-50 text-emerald-800 border border-emerald-200 px-2 py-0.5 rounded-full uppercase shrink-0">
                Inspection Only
              </span>
            </div>

            <div className="py-3 flex items-start justify-between gap-4">
              <div>
                <span className="font-extrabold text-slate-900 flex items-center gap-1.5">
                  <span className="w-2.5 h-2.5 rounded-full bg-blue-500" />
                  CUSTOMER
                </span>
                <p className="text-slate-500 text-[11px] mt-0.5">
                  Device valuation calculator, pickup booking, doorstep tracking timeline, and order status dashboard.
                </p>
              </div>
              <span className="text-[10px] font-bold bg-blue-50 text-blue-800 border border-blue-200 px-2 py-0.5 rounded-full uppercase shrink-0">
                End User
              </span>
            </div>
          </div>
        </div>
      )}

      {/* Developer Options (PIN Protected) */}
      <div className="bg-white rounded-3xl border border-slate-200 shadow-sm overflow-hidden">
        <div className="bg-gradient-to-r from-[#0F172A] via-[#1E293B] to-[#0F172A] px-5 py-4 flex flex-wrap items-center justify-between gap-3 text-white">
          <div className="flex items-center gap-3">
            <div className="w-10 h-10 rounded-xl bg-white/10 border border-white/15 flex items-center justify-center font-mono text-sm font-black text-lime-400">
              &lt;/&gt;
            </div>
            <div>
              <h3 className="text-base font-black tracking-tight">Developer Options</h3>
              <p className="text-[11px] text-slate-300">
                {!devUnlocked && 'PIN-protected SMTP, SMS Gateway, Notifications, Billing & AI Engine'}
                {devUnlocked && devSubTab === 'smtp' && 'Email SMTP & Reports (Single-Active Sender)'}
                {devUnlocked && devSubTab === 'sms' && 'SMS Gateway & OTP (NizoraSMS)'}
                {devUnlocked && devSubTab === 'notifications' && 'Notifications & Delivery Insights'}
                {devUnlocked && devSubTab === 'billing' && 'Billing & Invoices Controls'}
                {devUnlocked && devSubTab === 'ai' && 'AI Engine (NVIDIA NIM · Auto-Select + Fallback)'}
              </p>
            </div>
          </div>
          {devUnlocked && (
            <div className="flex items-center gap-2">
              <span className="text-[11px] font-black uppercase bg-emerald-400/20 text-emerald-300 border border-emerald-400/30 px-3 py-1 rounded-lg flex items-center gap-1.5">
                <Lock className="w-3 h-3" /> UNLOCKED
              </span>
              <button
                type="button"
                onClick={() => {
                  setDevUnlocked(false);
                  setDevPin('');
                  setShowAppPass(false);
                  setShowSmsKey(false);
                  setDevMsg({ type: '', text: '' });
                  setDevForm(prev => ({ ...prev, app_password: '' }));
                  setSmsForm(prev => ({ ...prev, api_key: '' }));
                }}
                className="text-xs font-bold bg-white/10 hover:bg-white/20 border border-white/15 text-white px-3 py-1 rounded-lg flex items-center gap-1.5 transition"
              >
                <Lock className="w-3.5 h-3.5" /> Lock
              </button>
            </div>
          )}
        </div>

        <div className="p-5 space-y-4">
        {!devUnlocked ? (
          <div className="space-y-3">
            <div className="p-3 rounded-xl bg-blue-50/80 border border-blue-200 text-blue-900 text-xs flex items-center gap-2">
              <Shield className="w-4 h-4 text-blue-600 shrink-0" />
              <span>Enter your Developer PIN to manage SMTP senders, NizoraSMS OTP keys, global Notification &amp; Billing switches, and NVIDIA AI keys.</span>
            </div>
            <form onSubmit={handleUnlockDev} className="flex flex-col sm:flex-row gap-2.5 items-stretch sm:items-end">
              <div className="flex-1 max-w-xs">
                <label className="block text-xs font-bold text-slate-700 mb-1">Developer PIN *</label>
                <input
                  type="password"
                  value={devPin}
                  onChange={(e) => setDevPin(e.target.value)}
                  placeholder="Enter Developer PIN"
                  className="w-full p-2.5 bg-slate-50 border border-slate-300 rounded-xl text-xs font-mono focus:bg-white focus:border-[#65A30D] outline-none"
                />
              </div>
              <button
                type="submit"
                disabled={devLoading || !devPin.trim()}
                className="bg-[#111315] hover:bg-[#65A30D] disabled:opacity-50 text-white text-xs font-bold px-5 py-2.5 rounded-xl transition"
              >
                {devLoading ? 'Verifying...' : 'Unlock Developer Option'}
              </button>
            </form>
          </div>
        ) : (
          <div className="space-y-4">
            <div className="flex flex-wrap gap-1.5 border-b border-slate-200 pb-3">
              {[
                { id: 'smtp', label: 'SMTP (Email & Reports)', icon: Mail },
                { id: 'sms', label: 'SMS Gateway (NizoraSMS)', icon: Smartphone },
                { id: 'notifications', label: 'Notifications', icon: Bell },
                { id: 'billing', label: 'Billing & Invoices', icon: IndianRupee },
                { id: 'ai', label: 'AI Engine (NVIDIA)', icon: Sparkles },
              ].map((t) => {
                const Icon = t.icon;
                const active = devSubTab === t.id;
                return (
                  <button
                    key={t.id}
                    type="button"
                    onClick={() => setDevSubTab(t.id)}
                    className={`px-3 py-1.5 rounded-xl text-xs font-bold flex items-center gap-1.5 border transition ${
                      active
                        ? 'bg-[#0F172A] text-white border-[#0F172A] shadow-xs'
                        : 'bg-slate-50 text-slate-600 border-slate-200 hover:bg-slate-100'
                    }`}
                  >
                    <Icon className="w-3.5 h-3.5" />
                    <span>{t.label}</span>
                  </button>
                );
              })}
            </div>
            {devSubTab === 'smtp' && (
            <div className="space-y-4">
            <div className="flex items-center justify-between">
              <div>
                <h4 className="text-xs font-extrabold text-slate-900">SMTP Sender Accounts (One active at a time)</h4>
                <p className="text-[11px] text-slate-500">Only one email sender is active at a time. Deactivating one automatically activates the next sender.</p>
              </div>
              <button
                type="button"
                onClick={handleAddSmtpAccount}
                className="px-3 py-1.5 rounded-xl bg-slate-900 hover:bg-[#65A30D] text-white text-xs font-bold flex items-center gap-1.5 transition shrink-0"
              >
                <Plus className="w-3.5 h-3.5" />
                Add Mail
              </button>
            </div>

            <div className="space-y-3">
              {smtpAccounts.map((acc, idx) => (
                <div
                  key={acc.id}
                  className={`p-3.5 rounded-2xl border transition space-y-3 ${
                    acc.is_enabled ? 'border-[#65A30D]/50 bg-lime-50/30' : 'border-slate-200 bg-slate-50/50 opacity-80'
                  }`}
                >
                  <div className="flex flex-wrap items-center justify-between gap-2">
                    <div className="flex items-center gap-2">
                      <button
                        type="button"
                        onClick={() => handleUpdateSmtpField(acc.id, 'is_enabled', !acc.is_enabled)}
                        className={`px-2.5 py-1 rounded-lg text-[11px] font-black flex items-center gap-1 border transition ${
                          acc.is_enabled
                            ? 'bg-[#65A30D] text-white border-[#65A30D]'
                            : 'bg-white text-slate-500 border-slate-300'
                        }`}
                        title="Tick to enable this sender"
                      >
                        <Check className="w-3 h-3" />
                        <span>{acc.is_enabled ? 'Active' : 'Off'}</span>
                      </button>
                      <span className="text-xs font-extrabold text-slate-800">Sender #{idx + 1}</span>
                      {acc.last_status === 'OK' && (
                        <span className="text-[10px] font-bold bg-emerald-100 text-emerald-800 px-2 py-0.5 rounded-full">
                          ✓ Delivered
                        </span>
                      )}
                      {acc.last_status === 'FAILED' && (
                        <span className="text-[10px] font-bold bg-rose-100 text-rose-700 px-2 py-0.5 rounded-full" title={acc.last_error}>
                          × Failed
                        </span>
                      )}
                    </div>

                    <div className="flex items-center gap-1.5">
                      <button
                        type="button"
                        onClick={() => handleTestDevOtpEmail(acc.id)}
                        disabled={emailOtpTesting || !acc.sender_email}
                        className="px-2.5 py-1 rounded-lg bg-white border border-slate-300 hover:border-[#65A30D] text-[11px] font-bold text-slate-700 flex items-center gap-1 transition disabled:opacity-50"
                      >
                        <Send className="w-3 h-3 text-[#65A30D]" />
                        <span>{testingAccountId === acc.id ? 'Monitoring...' : 'Monitor OTP'}</span>
                      </button>
                      {smtpAccounts.length > 1 && (
                        <button
                          type="button"
                          onClick={() => handleDeleteSmtpAccount(acc.id)}
                          className="p-1.5 rounded-lg text-slate-400 hover:text-rose-600 hover:bg-rose-50 transition"
                          title="Delete sender"
                        >
                          <Trash2 className="w-4 h-4" />
                        </button>
                      )}
                    </div>
                  </div>

                  <div className="grid grid-cols-1 md:grid-cols-2 gap-3">
                    <div>
                      <label className="block text-[11px] font-bold text-slate-700 mb-1">Sender Email ID *</label>
                      <div className="relative">
                        <Mail className="w-3.5 h-3.5 text-slate-400 absolute left-3 top-2.5" />
                        <input
                          type="email"
                          value={acc.sender_email}
                          onChange={(e) => handleUpdateSmtpField(acc.id, 'sender_email', e.target.value)}
                          placeholder="yourgmail@gmail.com"
                          className="w-full pl-8 pr-3 py-2 bg-white border border-slate-300 rounded-xl text-xs focus:border-[#65A30D] outline-none"
                        />
                      </div>
                    </div>
                    <div>
                      <label className="block text-[11px] font-bold text-slate-700 mb-1">
                        {acc.is_configured
                          ? `App Password (blank keeps ${acc.masked_password})`
                          : 'SMTP App Password *'}
                      </label>
                      <div className="relative">
                        <Key className="w-3.5 h-3.5 text-slate-400 absolute left-3 top-2.5" />
                        <input
                          type={visiblePasswords[acc.id] ? 'text' : 'password'}
                          value={acc.app_password || ''}
                          onChange={(e) => handleUpdateSmtpField(acc.id, 'app_password', e.target.value)}
                          placeholder="16-char Google App Password"
                          className="w-full pl-8 pr-9 py-2 bg-white border border-slate-300 rounded-xl text-xs font-mono focus:border-[#65A30D] outline-none"
                        />
                        <button
                          type="button"
                          onClick={() => setVisiblePasswords((prev) => ({ ...prev, [acc.id]: !prev[acc.id] }))}
                          className="absolute right-2.5 top-2 text-slate-400 hover:text-slate-600"
                        >
                          {visiblePasswords[acc.id] ? <EyeOff className="w-4 h-4" /> : <Eye className="w-4 h-4" />}
                        </button>
                      </div>
                    </div>
                    <div>
                      <label className="block text-[11px] font-bold text-slate-700 mb-1">SMTP Host</label>
                      <input
                        type="text"
                        value={acc.smtp_host}
                        onChange={(e) => handleUpdateSmtpField(acc.id, 'smtp_host', e.target.value)}
                        className="w-full p-2 bg-white border border-slate-300 rounded-xl text-xs font-mono focus:border-[#65A30D] outline-none"
                      />
                    </div>
                    <div>
                      <label className="block text-[11px] font-bold text-slate-700 mb-1">SMTP Port</label>
                      <input
                        type="number"
                        value={acc.smtp_port}
                        onChange={(e) => handleUpdateSmtpField(acc.id, 'smtp_port', e.target.value)}
                        className="w-full p-2 bg-white border border-slate-300 rounded-xl text-xs font-mono focus:border-[#65A30D] outline-none"
                      />
                    </div>
                  </div>
                  {acc.last_error && acc.last_status === 'FAILED' && (
                    <p className="text-[11px] text-rose-600 font-semibold">Last Error: {acc.last_error}</p>
                  )}
                </div>
              ))}
            </div>

            <div className="flex flex-wrap gap-2 pt-1">
              <button
                type="button"
                onClick={handleSaveDevSmtp}
                disabled={devSaving}
                className="bg-[#65A30D] hover:bg-[#111315] disabled:opacity-50 text-white text-xs font-bold px-4 py-2 rounded-xl flex items-center gap-1.5 transition"
              >
                <Save className="w-3.5 h-3.5" />
                {devSaving ? 'Saving...' : 'Save SMTP Accounts'}
              </button>
              <button
                type="button"
                onClick={() => handleTestDevSmtp(false)}
                disabled={devTesting}
                className="border border-slate-300 hover:bg-slate-50 disabled:opacity-50 text-slate-800 text-xs font-bold px-4 py-2 rounded-xl flex items-center gap-1.5 transition"
              >
                <Send className="w-3.5 h-3.5" />
                {devTesting ? 'Sending...' : 'Send Test Email'}
              </button>
              <button
                type="button"
                onClick={() => handleTestDevSmtp(true)}
                disabled={devTesting}
                className="border border-[#65A30D] text-[#3F6212] hover:bg-lime-50 disabled:opacity-50 text-xs font-bold px-4 py-2 rounded-xl flex items-center gap-1.5 transition"
              >
                <Send className="w-3.5 h-3.5" />
                {devTesting ? 'Generating...' : 'Send Report Now'}
              </button>
            </div>

            {deliveryLogs.length > 0 && (
              <div className="grid grid-cols-1 lg:grid-cols-3 gap-4 border-t border-slate-100 pt-3">
                <div className="lg:col-span-2 bg-slate-50/70 rounded-2xl border border-slate-200 p-3.5 space-y-2">
                  <div className="flex items-center justify-between">
                    <div className="flex items-center gap-1.5 text-xs font-extrabold text-slate-800">
                      <Activity className="w-3.5 h-3.5 text-[#65A30D]" />
                      <span>Live Email OTP Delivery Monitor (Last {deliveryLogs.length})</span>
                    </div>
                    <span className="text-[10px] font-bold bg-emerald-100 text-emerald-800 px-2 py-0.5 rounded-full">
                      {deliveryLogs.filter((l) => l.status === 'DELIVERED').length} Delivered
                    </span>
                  </div>
                  <div className="space-y-1.5 text-[11px]">
                    {deliveryLogs.slice((logPage - 1) * 5, logPage * 5).map((log, i) => (
                      <div
                        key={i}
                        className="flex items-center justify-between gap-2 p-2 rounded-xl bg-white border border-slate-150"
                      >
                        <div className="min-w-0">
                          <span className={`font-black mr-2 ${log.status === 'DELIVERED' ? 'text-emerald-700' : 'text-rose-600'}`}>
                            {log.status === 'DELIVERED' ? '✓ DELIVERED' : '× FAILED'}
                          </span>
                          <span className="font-mono text-slate-700">{log.sender} → {log.recipients}</span>
                          {log.error && <p className="text-[10px] text-rose-600 truncate">{log.error}</p>}
                        </div>
                        <span className="text-[10px] font-mono text-slate-400 shrink-0">
                          {log.latency_ms ? `${log.latency_ms}ms` : ''}
                        </span>
                      </div>
                    ))}
                  </div>
                  {deliveryLogs.length > 5 && (
                    <div className="flex items-center justify-between pt-1 text-[11px] text-slate-500">
                      <span>Showing {(logPage - 1) * 5 + 1}–{Math.min(logPage * 5, deliveryLogs.length)} of {deliveryLogs.length}</span>
                      <div className="flex gap-1">
                        {Array.from({ length: Math.ceil(deliveryLogs.length / 5) }, (_, idx) => idx + 1).map((p) => (
                          <button
                            key={p}
                            type="button"
                            onClick={() => setLogPage(p)}
                            className={`w-6 h-6 rounded-md font-bold text-[11px] ${
                              logPage === p ? 'bg-[#0F172A] text-white' : 'bg-white border border-slate-200 text-slate-600'
                            }`}
                          >
                            {p}
                          </button>
                        ))}
                      </div>
                    </div>
                  )}
                </div>

                <div className="bg-slate-50/70 rounded-2xl border border-slate-200 p-3.5 space-y-2.5">
                  <h5 className="text-xs font-extrabold text-slate-900">Email Delivery Insights</h5>
                  <div className="p-2.5 bg-white rounded-xl border border-slate-100 flex items-center justify-between">
                    <span className="text-[11px] font-bold text-slate-600">Delivered (Last 20)</span>
                    <span className="text-xs font-black text-emerald-700">{deliveryLogs.filter((l) => l.status === 'DELIVERED').length}</span>
                  </div>
                  <div className="p-2.5 bg-white rounded-xl border border-slate-100 flex items-center justify-between">
                    <span className="text-[11px] font-bold text-slate-600">Avg Delivery Speed</span>
                    <span className="text-xs font-black text-slate-800">
                      {(() => {
                        const ok = deliveryLogs.filter((l) => l.status === 'DELIVERED' && l.latency_ms);
                        return ok.length ? `${Math.round(ok.reduce((s, l) => s + Number(l.latency_ms || 0), 0) / ok.length)} ms` : '—';
                      })()}
                    </span>
                  </div>
                  <div className="p-2.5 bg-white rounded-xl border border-slate-100">
                    <span className="text-[11px] font-bold text-slate-600 block">Active Sender</span>
                    <span className="text-[11px] font-mono font-bold text-[#65A30D] truncate block mt-0.5">
                      {(smtpAccounts.find((a) => a.is_enabled) || smtpAccounts[0])?.sender_email || 'Not configured'}
                    </span>
                  </div>
                </div>
              </div>
            )}
            </div>
            )}

            {/* NVIDIA AI Configuration & Fallback Keys */}
            {devSubTab === 'ai' && (
            <div className="space-y-3">
              <div className="flex flex-wrap items-center justify-between gap-2">
                <div>
                  <h4 className="text-xs font-extrabold text-slate-900 flex items-center gap-1.5">
                    <Sparkles className="w-3.5 h-3.5 text-[#65A30D]" />
                    <span>AI Engine (NVIDIA NIM · Auto-Select + Fallback)</span>
                  </h4>
                  <p className="text-[11px] text-slate-500">
                    One key is active at a time; fallback keys auto-engage only if the active key fails. Models auto-select on save.
                  </p>
                </div>
                <button
                  type="button"
                  onClick={handleAddAiAccount}
                  className="px-3 py-1.5 rounded-xl bg-slate-900 hover:bg-[#65A30D] text-white text-xs font-bold flex items-center gap-1.5 transition shrink-0"
                >
                  <Plus className="w-3.5 h-3.5" />
                  Add Fallback Key
                </button>
              </div>

              <div className="flex flex-wrap gap-3 text-xs">
                <label className="flex items-center gap-1.5 font-bold text-slate-700 cursor-pointer">
                  <input
                    type="checkbox"
                    checked={aiConfig.ai_enabled}
                    onChange={(e) => setAiConfig((p) => ({ ...p, ai_enabled: e.target.checked }))}
                  />
                  Enable AI Features
                </label>
                <label className="flex items-center gap-1.5 font-bold text-slate-700 cursor-pointer">
                  <input
                    type="checkbox"
                    checked={aiConfig.ai_image_enabled}
                    onChange={(e) => setAiConfig((p) => ({ ...p, ai_image_enabled: e.target.checked }))}
                  />
                  Auto Check &amp; Apply Missing Images
                </label>
                <label className="flex items-center gap-1.5 font-bold text-slate-700 cursor-pointer">
                  <input
                    type="checkbox"
                    checked={aiConfig.ai_price_enabled}
                    onChange={(e) => setAiConfig((p) => ({ ...p, ai_price_enabled: e.target.checked }))}
                  />
                  Second-Hand Mint &amp; Min Price AI
                </label>
              </div>

              <div className="space-y-2.5">
                {aiAccounts.map((acc) => (
                  <div
                    key={acc.id}
                    className={`p-3 rounded-2xl border transition space-y-2.5 ${
                      acc.is_enabled ? 'border-[#65A30D]/50 bg-lime-50/30' : 'border-slate-200 bg-slate-50/50 opacity-85'
                    }`}
                  >
                    <div className="flex flex-wrap items-center justify-between gap-2">
                      <div className="flex items-center gap-2">
                        <button
                          type="button"
                          onClick={() => handleUpdateAiField(acc.id, 'is_enabled', !acc.is_enabled)}
                          className={`px-2.5 py-1 rounded-lg text-[11px] font-black flex items-center gap-1 border transition ${
                            acc.is_enabled ? 'bg-[#65A30D] text-white border-[#65A30D]' : 'bg-white text-slate-500 border-slate-300'
                          }`}
                        >
                          <Check className="w-3 h-3" />
                          <span>{acc.is_enabled ? 'Active' : 'Fallback'}</span>
                        </button>
                        <input
                          type="text"
                          value={acc.label}
                          onChange={(e) => handleUpdateAiField(acc.id, 'label', e.target.value)}
                          className="px-2 py-1 bg-white border border-slate-200 rounded-lg text-xs font-bold text-slate-800 w-40"
                        />
                        {acc.last_status === 'OK' && (
                          <span className="text-[10px] font-bold bg-emerald-100 text-emerald-800 px-2 py-0.5 rounded-full">OK</span>
                        )}
                        {acc.last_status === 'FAILED' && (
                          <span className="text-[10px] font-bold bg-rose-100 text-rose-700 px-2 py-0.5 rounded-full" title={acc.last_error}>Failed</span>
                        )}
                      </div>
                      <div className="flex items-center gap-1.5">
                        <button
                          type="button"
                          onClick={() => handleTestDevAi(acc.id)}
                          disabled={aiTesting || !acc.is_configured}
                          className="px-2.5 py-1 rounded-lg bg-white border border-slate-300 hover:border-[#65A30D] text-[11px] font-bold text-slate-700 disabled:opacity-50"
                        >
                          Test Key
                        </button>
                        {aiAccounts.length > 1 && (
                          <button
                            type="button"
                            onClick={() => handleDeleteAiAccount(acc.id)}
                            className="p-1.5 rounded-lg text-slate-400 hover:text-rose-600 hover:bg-rose-50"
                          >
                            <Trash2 className="w-3.5 h-3.5" />
                          </button>
                        )}
                      </div>
                    </div>

                    <div className="grid grid-cols-1 sm:grid-cols-2 gap-2.5">
                      <div>
                        <label className="block text-[11px] font-bold text-slate-700 mb-1">
                          NVIDIA API Key {acc.masked_api_key ? `(blank keeps ${acc.masked_api_key})` : '*'}
                        </label>
                        <div className="relative">
                          <input
                            type={visibleAiKeys[acc.id] ? 'text' : 'password'}
                            value={acc.api_key || ''}
                            onChange={(e) => handleUpdateAiField(acc.id, 'api_key', e.target.value)}
                            placeholder="nvapi-..."
                            className="w-full p-2 pr-9 bg-white border border-slate-300 rounded-xl text-xs font-mono focus:border-[#65A30D] outline-none"
                          />
                          <button
                            type="button"
                            onClick={() => setVisibleAiKeys((p) => ({ ...p, [acc.id]: !p[acc.id] }))}
                            className="absolute right-2.5 top-1/2 -translate-y-1/2 text-slate-400 hover:text-slate-600"
                          >
                            {visibleAiKeys[acc.id] ? <EyeOff className="w-4 h-4" /> : <Eye className="w-4 h-4" />}
                          </button>
                        </div>
                      </div>
                      <div>
                        <label className="block text-[11px] font-bold text-slate-700 mb-1">API Base URL</label>
                        <input
                          type="text"
                          value={acc.base_url}
                          onChange={(e) => handleUpdateAiField(acc.id, 'base_url', e.target.value)}
                          className="w-full p-2 bg-white border border-slate-300 rounded-xl text-xs font-mono focus:border-[#65A30D] outline-none"
                        />
                      </div>
                      <div>
                        <label className="block text-[11px] font-bold text-slate-700 mb-1">Auto-Selected Vision Model</label>
                        <input
                          type="text"
                          value={acc.vision_model}
                          onChange={(e) => handleUpdateAiField(acc.id, 'vision_model', e.target.value)}
                          className="w-full p-2 bg-white border border-slate-200 rounded-xl text-[11px] font-mono"
                        />
                      </div>
                      <div>
                        <label className="block text-[11px] font-bold text-slate-700 mb-1">Auto-Selected Pricing/Text Model</label>
                        <input
                          type="text"
                          value={acc.text_model}
                          onChange={(e) => handleUpdateAiField(acc.id, 'text_model', e.target.value)}
                          className="w-full p-2 bg-white border border-slate-200 rounded-xl text-[11px] font-mono"
                        />
                      </div>
                    </div>
                  </div>
                ))}
              </div>

              <div className="flex flex-wrap gap-2">
                <button
                  type="button"
                  onClick={handleSaveDevAi}
                  disabled={aiSaving}
                  className="bg-[#65A30D] hover:bg-[#111315] disabled:opacity-50 text-white text-xs font-bold px-4 py-2 rounded-xl flex items-center gap-1.5 transition"
                >
                  <Save className="w-3.5 h-3.5" />
                  {aiSaving ? 'Saving & Auto-Detecting...' : 'Save AI & Auto-Select Models'}
                </button>
                <button
                  type="button"
                  onClick={() => handleTestDevAi(null)}
                  disabled={aiTesting}
                  className="border border-slate-300 hover:bg-slate-50 disabled:opacity-50 text-slate-800 text-xs font-bold px-4 py-2 rounded-xl flex items-center gap-1.5 transition"
                >
                  <Sparkles className="w-3.5 h-3.5" />
                  {aiTesting ? 'Testing AI...' : 'Test Active AI'}
                </button>
              </div>
            </div>
            )}

            {/* SMS Gateway (NizoraSMS & Test OTP) */}
            {devSubTab === 'sms' && (
            <div className="space-y-3">
              <div className="flex items-center gap-2 mb-2">
                <Smartphone className="w-4 h-4 text-[#65A30D]" />
                <h4 className="text-xs font-black uppercase text-slate-800 tracking-wider">
                  SMS Gateway (NizoraSMS &amp; OTP Testing)
                </h4>
                {smsForm.is_configured ? (
                  <span className="text-[10px] font-bold bg-emerald-100 text-emerald-800 px-2 py-0.5 rounded-full">
                    Active
                  </span>
                ) : (
                  <span className="text-[10px] font-bold bg-amber-100 text-amber-800 px-2 py-0.5 rounded-full">
                    Key Not Set
                  </span>
                )}
              </div>
              <p className="text-xs text-slate-500 mb-3">
                Configure your NizoraSMS Live API key to deliver OTP authentication &amp; order verification SMS directly to customer &amp; admin phones.
              </p>

              <div className="grid grid-cols-1 md:grid-cols-3 gap-3">
                <div className="md:col-span-2">
                  <label className="block text-xs font-bold text-slate-700 mb-1">
                    {smsForm.is_configured
                      ? `NizoraSMS API Key (leave blank to keep ${smsForm.masked_api_key})`
                      : 'NizoraSMS API Key *'}
                  </label>
                  <div className="relative">
                    <Key className="w-4 h-4 text-slate-400 absolute left-3 top-2.5" />
                    <input
                      type={showSmsKey ? 'text' : 'password'}
                      value={smsForm.api_key}
                      onChange={(e) => setSmsForm({ ...smsForm, api_key: e.target.value })}
                      placeholder="nzs_live_..."
                      className="w-full pl-9 pr-9 py-2 bg-slate-50 border border-slate-300 rounded-xl text-xs font-mono focus:bg-white focus:border-[#65A30D] outline-none"
                    />
                    <button
                      type="button"
                      onClick={() => setShowSmsKey((v) => !v)}
                      className="absolute right-2.5 top-2 text-slate-400 hover:text-slate-600"
                    >
                      {showSmsKey ? <EyeOff className="w-4 h-4" /> : <Eye className="w-4 h-4" />}
                    </button>
                  </div>
                </div>

                <div>
                  <label className="block text-xs font-bold text-slate-700 mb-1">Template ID</label>
                  <input
                    type="text"
                    value={smsForm.sender_id || 'default'}
                    onChange={(e) => setSmsForm({ ...smsForm, sender_id: e.target.value })}
                    placeholder="default"
                    className="w-full p-2 bg-slate-50 border border-slate-300 rounded-xl text-xs font-mono focus:bg-white focus:border-[#65A30D] outline-none"
                  />
                </div>

                <div className="md:col-span-3">
                  <label className="block text-xs font-bold text-slate-700 mb-1">Test Mobile Number (for Test OTP SMS)</label>
                  <div className="relative max-w-sm">
                    <Smartphone className="w-4 h-4 text-slate-400 absolute left-3 top-2.5" />
                    <input
                      type="tel"
                      value={smsForm.test_phone}
                      onChange={(e) => setSmsForm({ ...smsForm, test_phone: e.target.value })}
                      placeholder="10-digit mobile (e.g. 9025232453)"
                      className="w-full pl-9 pr-3 py-2 bg-slate-50 border border-slate-300 rounded-xl text-xs font-mono focus:bg-white focus:border-[#65A30D] outline-none"
                    />
                  </div>
                </div>
              </div>

              <div className="flex flex-wrap gap-2 pt-3">
                <button
                  type="button"
                  onClick={handleSaveDevSms}
                  disabled={smsSaving}
                  className="bg-[#111315] hover:bg-[#65A30D] disabled:opacity-50 text-white text-xs font-bold px-4 py-2 rounded-xl flex items-center gap-1.5 transition"
                >
                  <Save className="w-3.5 h-3.5" />
                  {smsSaving ? 'Saving SMS Key...' : 'Save SMS Settings'}
                </button>
                <button
                  type="button"
                  onClick={handleTestDevSms}
                  disabled={smsTesting || !smsForm.test_phone}
                  className="bg-[#65A30D] hover:bg-[#111315] disabled:opacity-50 text-white text-xs font-bold px-4 py-2 rounded-xl flex items-center gap-1.5 transition"
                >
                  <Smartphone className="w-3.5 h-3.5" />
                  {smsTesting ? 'Dispatching OTP...' : 'Send Test OTP SMS'}
                </button>
                <button
                  type="button"
                  onClick={() => handleTestDevOtpEmail()}
                  disabled={emailOtpTesting}
                  className="border border-slate-300 hover:bg-slate-50 disabled:opacity-50 text-slate-800 text-xs font-bold px-4 py-2 rounded-xl flex items-center gap-1.5 transition"
                >
                  <Mail className="w-3.5 h-3.5" />
                  {emailOtpTesting ? 'Sending Email OTP...' : 'Send Test OTP Email'}
                </button>
              </div>
            </div>
            )}

            {/* Global Notifications Master Toggle + Live Metrics */}
            {devSubTab === 'notifications' && (
            <div className="grid grid-cols-1 lg:grid-cols-3 gap-4">
              <div className="lg:col-span-2 bg-slate-50/70 rounded-2xl border border-slate-200 p-4 space-y-3">
                <div className="flex items-center justify-between">
                  <h4 className="text-xs font-extrabold text-slate-900">Recent Push Delivery Logs (7 Days)</h4>
                  <button
                    type="button"
                    onClick={() => api.getNotificationMetrics().then((m) => setNotifMetrics(m)).catch(() => {})}
                    className="text-[11px] font-bold text-[#65A30D] hover:underline flex items-center gap-1"
                  >
                    <RefreshCw className="w-3 h-3" /> Refresh
                  </button>
                </div>
                {notifMetrics?.recent_logs?.length > 0 ? (
                  <div className="overflow-x-auto">
                    <table className="w-full text-[11px] text-left">
                      <thead className="text-slate-500 border-b border-slate-200">
                        <tr>
                          <th className="py-1.5 pr-2">Status</th>
                          <th className="py-1.5 pr-2">Notification</th>
                          <th className="py-1.5 pr-2">OK / Fail</th>
                          <th className="py-1.5 text-right">Time</th>
                        </tr>
                      </thead>
                      <tbody className="divide-y divide-slate-100">
                        {notifMetrics.recent_logs.slice(0, 8).map((l) => (
                          <tr key={l.id}>
                            <td className="py-1.5 pr-2 font-black text-emerald-700">{l.status}</td>
                            <td className="py-1.5 pr-2 text-slate-800 truncate max-w-[200px]">{l.notification__title || `#${l.notification_id}`}</td>
                            <td className="py-1.5 pr-2 font-mono text-slate-600">{l.success_count} / {l.failure_count}</td>
                            <td className="py-1.5 text-right font-mono text-slate-500">{l.duration_ms} ms</td>
                          </tr>
                        ))}
                      </tbody>
                    </table>
                  </div>
                ) : (
                  <p className="text-xs text-slate-500 py-4 text-center">No FCM delivery logs recorded in the last 7 days.</p>
                )}
              </div>

              <div className="space-y-3">
                <div className="bg-slate-50/70 rounded-2xl border border-slate-200 p-3.5 space-y-2">
                  <h5 className="text-xs font-extrabold text-slate-900">Notification Insights</h5>
                  <div className="p-2.5 bg-white rounded-xl border border-slate-100 flex items-center justify-between">
                    <span className="text-[11px] font-bold text-slate-600">Active Push Devices</span>
                    <span className="text-xs font-black text-slate-900">{notifMetrics?.active_device_tokens ?? 0}</span>
                  </div>
                  <div className="p-2.5 bg-white rounded-xl border border-slate-100 flex items-center justify-between">
                    <span className="text-[11px] font-bold text-slate-600">7d Delivered</span>
                    <span className="text-xs font-black text-[#65A30D]">{notifMetrics?.total_success ?? 0}</span>
                  </div>
                  <div className="p-2.5 bg-white rounded-xl border border-slate-100 flex items-center justify-between">
                    <span className="text-[11px] font-bold text-slate-600">7d Failed</span>
                    <span className="text-xs font-black text-rose-600">{notifMetrics?.total_failure ?? 0}</span>
                  </div>
                </div>

                <div className="bg-slate-50/70 rounded-2xl border border-slate-200 p-3.5 flex items-center justify-between gap-4">
                  <div>
                    <div className="flex items-center gap-2 text-xs font-extrabold text-slate-900">
                      <Bell className="w-4 h-4 text-[#65A30D]" />
                      <span>Enable Notifications Across App &amp; Web</span>
                    </div>
                    <p className="text-[11px] text-slate-500 mt-0.5">
                      Master switch for Customer, Agent, and Admin notifications (in-app bells, popups &amp; background alerts).
                    </p>
                  </div>
                  <button
                    type="button"
                    role="switch"
                    aria-checked={notificationsEnabled}
                    disabled={notifToggling}
                    onClick={handleToggleNotifications}
                    className={`relative inline-flex h-6 w-11 shrink-0 cursor-pointer rounded-full border-2 border-transparent transition-colors duration-200 focus:outline-none disabled:opacity-50 ${
                      notificationsEnabled ? 'bg-[#65A30D]' : 'bg-slate-300'
                    }`}
                  >
                    <span
                      className={`pointer-events-none inline-block h-5 w-5 transform rounded-full bg-white shadow ring-0 transition duration-200 ${
                        notificationsEnabled ? 'translate-x-5' : 'translate-x-0'
                      }`}
                    />
                  </button>
                </div>
              </div>
            </div>
            )}

            {/* Global Billing & Invoices Master Toggle across App & Web */}
            {devSubTab === 'billing' && (
            <div className="grid grid-cols-1 md:grid-cols-2 gap-4">
              <div className="bg-slate-50/70 rounded-2xl border border-slate-200 p-4 flex items-center justify-between gap-4">
                <div>
                  <div className="flex items-center gap-2 text-xs font-extrabold text-slate-900">
                    <IndianRupee className="w-4 h-4 text-[#65A30D]" />
                    <span>Enable Billing &amp; Invoices Across App &amp; Web</span>
                  </div>
                  <p className="text-[11px] text-slate-500 mt-1">
                    Master switch for Customer &amp; Admin bill downloads, handover vouchers, and automated invoice emails.
                  </p>
                </div>
                <button
                  type="button"
                  role="switch"
                  aria-checked={billingEnabled}
                  disabled={billingToggling}
                  onClick={handleToggleBilling}
                  className={`relative inline-flex h-6 w-11 shrink-0 cursor-pointer rounded-full border-2 border-transparent transition-colors duration-200 focus:outline-none disabled:opacity-50 ${
                    billingEnabled ? 'bg-[#65A30D]' : 'bg-slate-300'
                  }`}
                >
                  <span
                    className={`pointer-events-none inline-block h-5 w-5 transform rounded-full bg-white shadow ring-0 transition duration-200 ${
                      billingEnabled ? 'translate-x-5' : 'translate-x-0'
                    }`}
                  />
                </button>
              </div>
              <div className="bg-slate-50/70 rounded-2xl border border-slate-200 p-4 space-y-2 text-xs">
                <h5 className="font-extrabold text-slate-900">Active Invoice Profile (from System Settings)</h5>
                <div className="flex justify-between">
                  <span className="text-slate-500">Company:</span>
                  <span className="font-bold text-slate-800">{bizForm.company_name || 'ZUNO BuyBack'}</span>
                </div>
                <div className="flex justify-between">
                  <span className="text-slate-500">GSTIN:</span>
                  <span className="font-mono font-bold text-slate-800">{bizForm.gst_number || 'Not Set (No GST)'}</span>
                </div>
                <div className="flex justify-between">
                  <span className="text-slate-500">Support Mail:</span>
                  <span className="font-mono text-slate-700">{bizForm.support_email || 'support@zuno.net.in'}</span>
                </div>
              </div>
            </div>
            )}
          </div>
        )}

        {devMsg.text && (
          <div
            className={`p-3 rounded-xl text-xs font-bold border flex items-center gap-2 ${
              devMsg.type === 'error'
                ? 'bg-rose-50 border-rose-200 text-rose-800'
                : 'bg-emerald-50 border-emerald-200 text-emerald-800'
            }`}
          >
            <CheckCircle2 className="w-4 h-4 shrink-0" />
            <span>{devMsg.text}</span>
          </div>
        )}
        </div>
      </div>

      {/* Audit Logs & Account Activity */}
      <div className="bg-white rounded-3xl border border-[#E7EEE9] shadow-sm p-5 space-y-4">
        <div className="flex flex-wrap items-center justify-between gap-3">
          <div>
            <h3 className="text-sm font-black text-[#111315] flex items-center gap-2">
              <Activity className="w-4 h-4 text-[#65A30D]" />
              <span>Audit Logs &amp; Account Activity (App &amp; Web)</span>
            </h3>
            <p className="text-xs text-slate-500 mt-0.5">
              Tracks every user creation, account deletion (with mobile &amp; order snapshot), payouts, and reports.
            </p>
          </div>
          <button
            type="button"
            onClick={() => loadAuditLogs()}
            disabled={auditLoading}
            className="text-xs font-bold px-3 py-1.5 rounded-xl bg-slate-100 hover:bg-slate-200 text-slate-700 flex items-center gap-1.5 transition"
          >
            <RefreshCw className={`w-3.5 h-3.5 ${auditLoading ? 'animate-spin' : ''}`} />
            Refresh Logs
          </button>
        </div>

        {/* Filters */}
        <div className="grid grid-cols-1 sm:grid-cols-3 gap-2.5">
          <input
            type="text"
            value={auditSearch}
            onChange={(e) => setAuditSearch(e.target.value)}
            onKeyDown={(e) => e.key === 'Enter' && loadAuditLogs(e.target.value, auditEventFilter)}
            placeholder="Search mobile, name, email..."
            className="sm:col-span-2 px-3 py-2 text-xs rounded-xl border border-slate-200 focus:outline-none focus:ring-2 focus:ring-[#65A30D]"
          />
          <div className="flex gap-2">
            <select
              value={auditEventFilter}
              onChange={(e) => {
                setAuditEventFilter(e.target.value);
                loadAuditLogs(auditSearch, e.target.value);
              }}
              className="flex-1 px-2.5 py-2 text-xs font-bold rounded-xl border border-slate-200 bg-white"
            >
              <option value="ALL">All Events</option>
              <option value="ACCOUNT_DELETED">Account Deleted</option>
              <option value="USER_CREATED">User Created</option>
              <option value="USER_UPDATED">Profile Updated</option>
              <option value="AGENT_CREATED">Agent Created</option>
              <option value="AGENT_DELETED">Agent Deleted</option>
              <option value="ORDER_CREATED">Order Created</option>
              <option value="PAYOUT_COMPLETED">Payout Completed</option>
              <option value="REPORT_GENERATED">Report Sent</option>
            </select>
            <button
              type="button"
              onClick={() => loadAuditLogs(auditSearch, auditEventFilter)}
              className="px-3 py-2 text-xs font-bold rounded-xl bg-[#111315] text-white hover:bg-[#65A30D] transition"
            >
              Go
            </button>
          </div>
        </div>

        {/* Delete Logs Toolbar (Date / Month / Range) */}
        <div className="p-3 rounded-2xl bg-slate-50 border border-slate-200 space-y-2.5">
          <div className="flex flex-wrap items-center justify-between gap-2">
            <span className="text-[11px] font-black text-slate-700 uppercase tracking-wider">Delete Logs By</span>
            <div className="flex gap-1.5">
              {[
                { key: 'date', label: 'Single Date' },
                { key: 'month', label: 'Month' },
                { key: 'range', label: 'Date Range' },
              ].map((m) => (
                <button
                  key={m.key}
                  type="button"
                  onClick={() => setPurgeMode(m.key)}
                  className={`px-2.5 py-1 text-[11px] font-bold rounded-lg border transition ${
                    purgeMode === m.key
                      ? 'bg-[#111315] text-white border-[#111315]'
                      : 'bg-white text-slate-600 border-slate-200'
                  }`}
                >
                  {m.label}
                </button>
              ))}
            </div>
          </div>
          <div className="flex flex-wrap items-center gap-2">
            {purgeMode === 'date' && (
              <input
                type="date"
                value={purgeDate}
                onChange={(e) => setPurgeDate(e.target.value)}
                className="px-2.5 py-1.5 text-xs rounded-xl border border-slate-300 bg-white"
              />
            )}
            {purgeMode === 'month' && (
              <input
                type="month"
                value={purgeMonth}
                onChange={(e) => setPurgeMonth(e.target.value)}
                className="px-2.5 py-1.5 text-xs rounded-xl border border-slate-300 bg-white"
              />
            )}
            {purgeMode === 'range' && (
              <>
                <input
                  type="date"
                  value={purgeFrom}
                  onChange={(e) => setPurgeFrom(e.target.value)}
                  className="px-2.5 py-1.5 text-xs rounded-xl border border-slate-300 bg-white"
                />
                <span className="text-xs text-slate-500 font-bold">to</span>
                <input
                  type="date"
                  value={purgeTo}
                  onChange={(e) => setPurgeTo(e.target.value)}
                  className="px-2.5 py-1.5 text-xs rounded-xl border border-slate-300 bg-white"
                />
              </>
            )}
            <button
              type="button"
              onClick={handlePurgeAuditLogs}
              className="px-3 py-1.5 text-xs font-bold rounded-xl bg-rose-600 hover:bg-rose-700 text-white flex items-center gap-1 transition"
            >
              <Trash2 className="w-3.5 h-3.5" />
              Delete Matching Logs
            </button>
          </div>
        </div>

        {auditMsg && (
          <div className="p-2.5 rounded-xl bg-emerald-50 border border-emerald-200 text-emerald-800 text-xs font-bold">
            {auditMsg}
          </div>
        )}

        {/* Log List */}
        <div className="max-h-96 overflow-y-auto divide-y divide-slate-100 border border-slate-100 rounded-2xl">
          {auditLogs.length === 0 ? (
            <div className="p-6 text-center text-xs text-slate-400">
              {auditLoading ? 'Loading audit logs...' : 'No audit logs found.'}
            </div>
          ) : (
            auditLogs.map((log) => (
              <div key={log.id} className="p-3 hover:bg-slate-50 transition">
                <div className="flex flex-wrap items-center justify-between gap-2">
                  <div className="flex items-center gap-2">
                    <span
                      className={`text-[10px] font-black px-2 py-0.5 rounded-full ${
                        log.event_type.includes('DELETED')
                          ? 'bg-rose-100 text-rose-800'
                          : log.event_type.includes('CREATED')
                            ? 'bg-emerald-100 text-emerald-800'
                            : 'bg-slate-100 text-slate-700'
                      }`}
                    >
                      {log.event_type}
                    </span>
                    <span className="text-[10px] font-bold text-slate-400">{log.source}</span>
                  </div>
                  <span className="text-[10px] text-slate-400 font-mono">
                    {log.created_at ? new Date(log.created_at).toLocaleString() : ''}
                  </span>
                </div>
                <p className="text-xs font-bold text-slate-800 mt-1">{log.summary}</p>
                <div className="flex flex-wrap items-center gap-3 text-[11px] text-slate-500 mt-1">
                  {log.target_phone && <span>Mobile: <strong>{log.target_phone}</strong></span>}
                  {log.target_email && <span>Email: <strong>{log.target_email}</strong></span>}
                  {log.target_name && <span>Name: <strong>{log.target_name}</strong></span>}
                  <button
                    type="button"
                    onClick={() => setExpandedAuditId(expandedAuditId === log.id ? null : log.id)}
                    className="text-[#65A30D] font-bold hover:underline ml-auto"
                  >
                    {expandedAuditId === log.id ? 'Hide Details' : 'View Snapshot'}
                  </button>
                </div>
                {expandedAuditId === log.id && (
                  <pre className="mt-2 p-2.5 rounded-xl bg-slate-900 text-emerald-300 text-[10px] overflow-x-auto">
                    {JSON.stringify(log.details_json, null, 2)}
                  </pre>
                )}
              </div>
            ))
          )}
        </div>
      </div>
    </div>
  );
}
