import React, { useState, useEffect, useCallback } from 'react';
import { 
  Bell, Send, Users, ShieldAlert, Sparkles, RefreshCw, 
  Trash2, CheckCircle2, Clock, Megaphone, Search, Filter 
} from 'lucide-react';
import { api } from '../services/api';

export default function NotificationManagerView() {
  const [notifications, setNotifications] = useState([]);
  const [metrics, setMetrics] = useState(null);
  const [loading, setLoading] = useState(false);
  const [sending, setSending] = useState(false);
  const [deletingId, setDeletingId] = useState(null);
  const [statusMsg, setStatusMsg] = useState({ type: '', text: '' });

  const [filters, setFilters] = useState({
    search: '',
    category: 'ALL',
    target_audience: 'ALL_FILTER',
    date_from: '',
    date_to: '',
  });

  const [form, setForm] = useState({
    title: '',
    message: '',
    category: 'SYSTEM',
    target_audience: 'ALL',
    redirect_route: '',
  });

  const loadNotifications = useCallback(async (overrideFilters) => {
    setLoading(true);
    try {
      const activeFilters = overrideFilters || filters;
      const res = await api.getNotifications('', activeFilters);
      if (res && Array.isArray(res.results)) {
        setNotifications(res.results);
      } else if (Array.isArray(res)) {
        setNotifications(res);
      }
    } catch (e) {
      console.warn(e);
    } finally {
      setLoading(false);
    }
  }, [filters]);

  useEffect(() => {
    loadNotifications();
    api.getNotificationMetrics().then((m) => setMetrics(m)).catch(() => {});
  }, [loadNotifications]);

  const handleDelete = async (id) => {
    setDeletingId(id);
    try {
      await api.dismissNotification(id);
      setNotifications((prev) => prev.filter((item) => item.id !== id));
    } catch (e) {
      console.warn(e);
    } finally {
      setDeletingId(null);
    }
  };

  const handleClearAll = async () => {
    if (!window.confirm('Delete all visible notifications globally for all users?')) return;
    setLoading(true);
    try {
      await api.clearAllNotifications();
      setNotifications([]);
    } catch (e) {
      console.warn(e);
    } finally {
      setLoading(false);
    }
  };

  const handleSubmit = async (e) => {
    e.preventDefault();
    if (!form.title.trim() || !form.message.trim()) {
      setStatusMsg({ type: 'error', text: 'Title and Message are required.' });
      return;
    }

    setSending(true);
    setStatusMsg({ type: '', text: '' });
    try {
      await api.broadcastNotification(form);
      setStatusMsg({ type: 'success', text: 'Broadcast notification dispatched successfully!' });
      api.getNotificationMetrics().then((m) => setMetrics(m)).catch(() => {});
      setForm({
        title: '',
        message: '',
        category: 'SYSTEM',
        target_audience: 'ALL',
        redirect_route: '',
      });
      loadNotifications();
    } catch (err) {
      setStatusMsg({ type: 'error', text: err.message || 'Failed to dispatch broadcast alert.' });
    } finally {
      setSending(false);
    }
  };

  return (
    <div className="space-y-6 animate-fade-in p-2 sm:p-4 max-w-5xl">
      <div>
        <span className="text-[11px] font-black uppercase text-[#65A30D] tracking-wider">Communication & Alerts</span>
        <h2 className="text-2xl sm:text-3xl font-black text-slate-900 tracking-tight mt-0.5">
          Push Notification Desk
        </h2>
        <p className="text-xs text-slate-500">
          Broadcast instant milestone alerts, promotional updates, and operational notices to mobile apps and website customers.
        </p>
      </div>

      {metrics && (
        <div className="grid grid-cols-3 gap-3">
          <div className="bg-white rounded-2xl p-3 border border-slate-200">
            <div className="text-[11px] font-bold text-slate-500">Active Push Devices</div>
            <div className="text-lg font-black text-slate-900">{metrics.active_device_tokens ?? 0}</div>
          </div>
          <div className="bg-white rounded-2xl p-3 border border-slate-200">
            <div className="text-[11px] font-bold text-slate-500">7d Push Delivered</div>
            <div className="text-lg font-black text-[#65A30D]">{metrics.total_success ?? 0}</div>
          </div>
          <div className="bg-white rounded-2xl p-3 border border-slate-200">
            <div className="text-[11px] font-bold text-slate-500">7d Push Failed</div>
            <div className="text-lg font-black text-rose-600">{metrics.total_failure ?? 0}</div>
          </div>
        </div>
      )}

      <div className="grid grid-cols-1 lg:grid-cols-3 gap-6">
        {/* Left 1-Col: Broadcast Form */}
        <div className="lg:col-span-1 bg-white rounded-3xl p-5 border border-slate-200 shadow-xs space-y-4">
          <div className="flex items-center gap-2 border-b border-slate-100 pb-3">
            <Send className="w-4 h-4 text-[#65A30D]" />
            <h3 className="font-extrabold text-sm text-slate-900">Compose Broadcast</h3>
          </div>

          <form onSubmit={handleSubmit} className="space-y-3 text-xs">
            <div>
              <label className="block font-bold text-slate-700 mb-1">Target Audience</label>
              <select
                value={form.target_audience}
                onChange={(e) => setForm({ ...form, target_audience: e.target.value })}
                className="w-full p-2.5 rounded-xl border border-slate-300 bg-white font-bold"
              >
                <option value="ALL">🌐 All Users (Public Broadcast)</option>
                <option value="CUSTOMERS">👤 Customers Only</option>
                <option value="AGENTS">🛵 Field Pickup Agents Only</option>
              </select>
            </div>

            <div>
              <label className="block font-bold text-slate-700 mb-1">Alert Category</label>
              <select
                value={form.category}
                onChange={(e) => setForm({ ...form, category: e.target.value })}
                className="w-full p-2.5 rounded-xl border border-slate-300 bg-white font-bold"
              >
                <option value="SYSTEM">✨ System & Announcement</option>
                <option value="ORDERS">📦 Order Milestone</option>
                <option value="PAYOUTS">💰 Payout Alert</option>
              </select>
            </div>

            <div>
              <label className="block font-bold text-slate-700 mb-1">Alert Title</label>
              <input
                type="text"
                placeholder="e.g. Exclusive Weekend Buyback Bonus!"
                value={form.title}
                onChange={(e) => setForm({ ...form, title: e.target.value })}
                className="w-full p-2.5 rounded-xl border border-slate-300 font-bold"
                required
              />
            </div>

            <div>
              <label className="block font-bold text-slate-700 mb-1">Message Body</label>
              <textarea
                rows={3}
                placeholder="Get an extra ₹500 on all iPhone models booked before Sunday midnight..."
                value={form.message}
                onChange={(e) => setForm({ ...form, message: e.target.value })}
                className="w-full p-2.5 rounded-xl border border-slate-300 font-medium"
                required
              />
            </div>

            <div>
              <label className="block font-bold text-slate-700 mb-1">Target Route / URL (Optional)</label>
              <input
                type="text"
                placeholder="e.g. /sell or /track"
                value={form.redirect_route}
                onChange={(e) => setForm({ ...form, redirect_route: e.target.value })}
                className="w-full p-2.5 rounded-xl border border-slate-300 font-mono text-[11px]"
              />
            </div>

            {statusMsg.text && (
              <div className={`p-2.5 rounded-xl text-xs font-bold ${
                statusMsg.type === 'success' ? 'bg-emerald-50 text-emerald-800 border border-emerald-200' : 'bg-rose-50 text-rose-800 border border-rose-200'
              }`}>
                {statusMsg.text}
              </div>
            )}

            <button
              type="submit"
              disabled={sending}
              className="w-full py-3 bg-[#65A30D] hover:bg-[#111315] disabled:opacity-50 text-white font-black rounded-xl shadow-md transition flex items-center justify-center gap-2 mt-2"
            >
              {sending ? <RefreshCw className="w-4 h-4 animate-spin" /> : <Send className="w-4 h-4" />}
              <span>{sending ? 'Broadcasting...' : 'Send Broadcast'}</span>
            </button>
          </form>
        </div>

        {/* Right 2-Cols: Notification Feed History */}
        <div className="lg:col-span-2 bg-white rounded-3xl p-5 border border-slate-200 shadow-xs space-y-4 flex flex-col">
          <div className="flex items-center justify-between border-b border-slate-100 pb-3">
            <div className="flex items-center gap-2">
              <Clock className="w-4 h-4 text-slate-500" />
              <h3 className="font-extrabold text-sm text-slate-900">Recent Notifications & Dispatches</h3>
            </div>
            <div className="flex items-center gap-2">
              {notifications.length > 0 && (
                <button
                  onClick={handleClearAll}
                  className="px-2.5 py-1 rounded-lg text-[11px] font-bold text-rose-600 hover:bg-rose-50 border border-rose-200 transition flex items-center gap-1"
                  title="Delete all notifications globally"
                >
                  <Trash2 className="w-3 h-3" />
                  <span>Clear All</span>
                </button>
              )}
              <button
                onClick={() => loadNotifications()}
                className="p-1.5 rounded-lg text-slate-400 hover:text-slate-700 transition"
                title="Refresh"
              >
                <RefreshCw className="w-3.5 h-3.5" />
              </button>
            </div>
          </div>

          {/* History Filters */}
          <div className="grid grid-cols-1 sm:grid-cols-2 lg:grid-cols-4 gap-2 text-xs bg-slate-50/80 p-3 rounded-2xl border border-slate-100">
            <div className="relative">
              <Search className="w-3.5 h-3.5 text-slate-400 absolute left-2.5 top-1/2 -translate-y-1/2" />
              <input
                type="text"
                placeholder="Search title/message..."
                value={filters.search}
                onChange={(e) => setFilters((prev) => ({ ...prev, search: e.target.value }))}
                className="w-full pl-8 pr-2.5 py-2 rounded-xl border border-slate-200 bg-white font-medium text-xs"
              />
            </div>

            <select
              value={filters.target_audience}
              onChange={(e) => setFilters((prev) => ({ ...prev, target_audience: e.target.value }))}
              className="w-full p-2 rounded-xl border border-slate-200 bg-white font-bold text-xs"
            >
              <option value="ALL_FILTER">All Audiences</option>
              <option value="ALL">All Users (Broadcast)</option>
              <option value="CUSTOMERS">Customers Only</option>
              <option value="AGENTS">Agents Only</option>
              <option value="ADMINS">Admins Only</option>
              <option value="ORDER">Specific Order</option>
            </select>

            <select
              value={filters.category}
              onChange={(e) => setFilters((prev) => ({ ...prev, category: e.target.value }))}
              className="w-full p-2 rounded-xl border border-slate-200 bg-white font-bold text-xs"
            >
              <option value="ALL">All Categories</option>
              <option value="SYSTEM">System</option>
              <option value="ORDERS">Orders</option>
              <option value="PAYOUTS">Payouts</option>
            </select>

            <div className="flex items-center gap-1.5">
              <input
                type="date"
                value={filters.date_from}
                onChange={(e) => setFilters((prev) => ({ ...prev, date_from: e.target.value, date_to: e.target.value }))}
                className="w-full p-2 rounded-xl border border-slate-200 bg-white font-medium text-xs"
                title="Filter by date"
              />
              {(filters.search || filters.category !== 'ALL' || filters.target_audience !== 'ALL_FILTER' || filters.date_from) && (
                <button
                  type="button"
                  onClick={() => setFilters({ search: '', category: 'ALL', target_audience: 'ALL_FILTER', date_from: '', date_to: '' })}
                  className="px-2 py-2 rounded-xl bg-white border border-slate-200 text-[10px] font-bold text-slate-600 hover:bg-slate-100 shrink-0"
                >
                  Reset
                </button>
              )}
            </div>
          </div>

          <div className="flex-1 overflow-y-auto space-y-2.5 max-h-[500px]">
            {loading ? (
              <div className="text-center py-16 text-slate-400 text-xs">Loading history...</div>
            ) : notifications.length === 0 ? (
              <div className="text-center py-16 text-slate-400 text-xs">No notifications found.</div>
            ) : (
              notifications.map((n) => (
                <div key={n.id} className="p-3.5 rounded-2xl border border-slate-150 hover:bg-slate-50/70 transition flex items-start justify-between gap-3 text-xs">
                  <div className="space-y-1 flex-1 min-w-0">
                    <div className="flex items-center gap-2 flex-wrap">
                      <span className="font-black text-slate-900">{n.title}</span>
                      <span className="text-[10px] font-black px-2 py-0.5 rounded-full bg-slate-100 text-slate-600 uppercase border border-slate-200">
                        {n.target_audience}
                      </span>
                    </div>
                    <p className="text-[11px] text-slate-600 leading-relaxed">{n.message}</p>
                    <div className="flex items-center gap-3 text-[10px] text-slate-400 pt-1">
                      <span>{new Date(n.created_at).toLocaleString('en-IN', { month: 'short', day: 'numeric', hour: '2-digit', minute: '2-digit' })}</span>
                      <span>·</span>
                      <span className="font-bold text-[#65A30D]">{n.category}</span>
                    </div>
                  </div>
                  <button
                    type="button"
                    onClick={() => handleDelete(n.id)}
                    disabled={deletingId === n.id}
                    className="p-2 rounded-xl text-slate-400 hover:text-rose-600 hover:bg-rose-50 transition shrink-0 disabled:opacity-40"
                    title="Delete for all users"
                  >
                    <Trash2 className="w-4 h-4" />
                  </button>
                </div>
              ))
            )}
          </div>
        </div>
      </div>
    </div>
  );
}
