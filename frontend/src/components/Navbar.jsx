import React, { useState, useEffect } from 'react';
import {
  Smartphone, Search, User, LogOut, ShieldCheck,
  ArrowRight, UserCheck, MapPin, ChevronDown, CheckCircle2, Bell
} from 'lucide-react';
import NotificationCenterModal from './NotificationCenterModal';
import { api } from '../services/api';

export default function Navbar({ activeTab, setActiveTab, currentUser, onOpenAuth, onLogout, selectedCity = '', onSelectCity, onSelectOrder }) {
  const [notifOpen, setNotifOpen] = useState(false);
  const [unreadNotifCount, setUnreadNotifCount] = useState(0);
  const [notificationsEnabled, setNotificationsEnabled] = useState(true);

  useEffect(() => {
    const fetchUnread = async () => {
      try {
        const res = await api.getNotifications(currentUser?.phone || '');
        if (res && res.notifications_enabled === false) {
          setNotificationsEnabled(false);
          setUnreadNotifCount(0);
          setNotifOpen(false);
        } else {
          setNotificationsEnabled(true);
          if (res && res.unread_count !== undefined) {
            setUnreadNotifCount(res.unread_count);
          }
        }
      } catch (_) {}
    };
    const handleToggleEvent = (e) => {
      const enabled = e?.detail?.enabled !== false;
      setNotificationsEnabled(enabled);
      if (!enabled) {
        setUnreadNotifCount(0);
        setNotifOpen(false);
      } else {
        fetchUnread();
      }
    };
    fetchUnread();
    window.addEventListener('zuno:notifications-toggled', handleToggleEvent);
    const interval = setInterval(fetchUnread, 30000); // Check every 30s
    return () => {
      clearInterval(interval);
      window.removeEventListener('zuno:notifications-toggled', handleToggleEvent);
    };
  }, [currentUser]);
  const categories = [
    { label: 'Sell Old Mobile', slug: 'mobile' },
    { label: 'Tablet', slug: 'tablet' },
    { label: 'Laptop', slug: 'laptop' },
    { label: 'Smartwatch', slug: 'smartwatch' },
    { label: 'Dead Phone', slug: 'dead-phone' },
  ];

  return (
    <header className="sticky top-0 z-30 glass-nav shadow-sm">
      {/* Top micro bar for categories */}
      <div className="hidden lg:block bg-white/60 backdrop-blur-md border-b border-white/80 py-1.5 px-4 text-xs font-semibold text-[#111315]">
        <div className="max-w-7xl mx-auto flex items-center justify-between">
          <div className="flex items-center gap-4">
            <span className="text-[10px] font-black uppercase text-[#65A30D] tracking-wider">Fast Services:</span>
            <div className="flex items-center gap-3">
              {categories.map((cat, i) => (
                <button
                  key={i}
                  onClick={() => setActiveTab('sell')}
                  className="hover:text-[#65A30D] transition-colors flex items-center gap-1 text-[11px]"
                >
                  <span className="text-[#65A30D]">●</span> {cat.label}
                </button>
              ))}
            </div>
          </div>
          <div className="flex items-center gap-3 text-[11px] text-[#64748B]">
            {selectedCity ? (
              <>
                <span className="flex items-center gap-1 text-[#111315] font-bold">
                  <MapPin className="w-3.5 h-3.5 text-[#65A30D]" /> {selectedCity}
                </span>
                <span>|</span>
              </>
            ) : null}
            <span className="text-[#65A30D] font-bold">Free Doorstep Pickup</span>
          </div>
        </div>
      </div>

      {/* Main Navbar */}
      <div className="max-w-7xl mx-auto px-3 sm:px-6 lg:px-8">
        <div className="flex items-center justify-between h-16 sm:h-18">

          {/* ZUNO Brand Logo */}
          <div
            onClick={() => setActiveTab((currentUser?.role === 'ADMIN' || currentUser?.role === 'SUPER_ADMIN') ? 'admin' : currentUser?.role === 'COLLECTION_AGENT' ? 'inspection' : 'sell')}
            className="flex items-center gap-2.5 cursor-pointer group shrink-0 select-none"
          >
            <img 
              src="/zuno_logo.png" 
              alt="ZUNO BuyBack" 
              className="w-9 h-9 sm:w-11 sm:h-11 rounded-2xl object-cover shadow-lg shadow-[#A3E635]/20 group-hover:scale-105 transition-transform border border-[#A3E635]/40" 
            />
            <div>
              <div className="flex items-center gap-1.5">
                <span className="text-xl sm:text-2xl font-black tracking-tight text-[#111315]">
                  ZUNO
                </span>
                <span className="text-[8px] sm:text-[9px] font-black uppercase tracking-wider bg-[#111315] text-[#A3E635] px-2 py-0.5 rounded-full border border-[#A3E635]/30">
                  BuyBack
                </span>
              </div>
              <p className="text-[9px] sm:text-[10px] text-[#64748B] font-bold tracking-wider uppercase -mt-0.5 hidden xs:block">
                BuyBack · Instant Device Valuation
              </p>
            </div>
          </div>

            {/* Desktop Navigation Links */}
          <nav className="hidden md:flex items-center gap-2 text-xs sm:text-sm font-bold">
            <button
              onClick={() => setActiveTab('sell')}
              className={`px-4 py-2 rounded-2xl transition-all duration-200 ${activeTab === 'sell'
                ? 'bg-[#111315] text-[#A3E635] border border-[#A3E635]/40 font-black shadow-sm'
                : 'text-[#111315] hover:bg-white/80 hover:text-[#65A30D] border border-transparent'
                }`}
            >
              Sell Device
            </button>

            <button
              onClick={() => setActiveTab('track')}
              className={`px-4 py-2 rounded-2xl transition-all duration-200 flex items-center gap-1.5 ${activeTab === 'track'
                ? 'bg-[#111315] text-[#A3E635] border border-[#A3E635]/40 font-black shadow-sm'
                : 'text-[#111315] hover:bg-white/80 hover:text-[#65A30D] border border-transparent'
                }`}
            >
              <Search className="w-4 h-4 text-[#65A30D]" />
              {currentUser?.role === 'CUSTOMER' ? 'My Orders' : 'Track Status'}
            </button>

            {/* Show Admin Dashboard ONLY to Admin */}
            {(currentUser?.role === 'ADMIN' || currentUser?.role === 'SUPER_ADMIN') && (
              <button
                onClick={() => setActiveTab('admin')}
                className={`px-4 py-2 rounded-2xl transition-all flex items-center gap-1.5 font-extrabold ${activeTab === 'admin'
                  ? 'bg-[#65A30D] text-white shadow-md shadow-[#65A30D]/25'
                  : 'text-[#111315] bg-[#F2FCE2] hover:bg-[#65A30D] hover:text-white'
                  }`}
              >
                <ShieldCheck className="w-4 h-4" />
                Admin Desk
              </button>
            )}

            {/* Show Agent Portal ONLY to Collection Staff & Admin */}
            {(['COLLECTION_AGENT', 'AGENT', 'FIELD_AGENT', 'ADMIN', 'SUPER_ADMIN'].includes((currentUser?.role || '').toUpperCase())) && (
              <button
                onClick={() => setActiveTab('inspection')}
                className={`px-4 py-2 rounded-2xl transition-all flex items-center gap-1.5 font-extrabold ${activeTab === 'inspection'
                  ? 'bg-amber-600 text-white shadow-md'
                  : 'text-amber-800 bg-amber-50 hover:bg-amber-100'
                  }`}
              >
                <UserCheck className="w-4 h-4" />
                Agent Inspection
              </button>
            )}
          </nav>

          {/* Right Action / Auth */}
          <div className="flex items-center gap-2 sm:gap-3">
            {/* Notification Bell (hidden when disabled in Developer Option) */}
            {notificationsEnabled && (
              <button
                type="button"
                onClick={() => setNotifOpen(true)}
                className="p-2.5 rounded-2xl border border-white/80 bg-white/70 backdrop-blur text-[#64748B] hover:text-[#65A30D] hover:border-emerald-200 transition relative"
                title="Notifications"
              >
                <Bell className="w-4 h-4" />
                {unreadNotifCount > 0 && (
                  <span className="absolute -top-1 -right-1 min-w-[18px] h-[18px] px-1 bg-rose-500 text-white font-black text-[9px] rounded-full flex items-center justify-center ring-2 ring-white">
                    {unreadNotifCount > 9 ? '9+' : unreadNotifCount}
                  </span>
                )}
              </button>
            )}

            {currentUser ? (
              <div className="flex items-center gap-2 sm:gap-3">
                <div className="text-right">
                  <p className="text-xs font-black text-[#111315] leading-none truncate max-w-[85px] xs:max-w-[120px] sm:max-w-none">
                    {currentUser.full_name || currentUser.email}
                  </p>
                  <span className={`text-[9px] sm:text-[10px] font-black uppercase tracking-wide ${(currentUser.role === 'ADMIN' || currentUser.role === 'SUPER_ADMIN') ? 'text-[#111315]' :
                    currentUser.role === 'COLLECTION_AGENT' ? 'text-amber-600' : 'text-[#65A30D]'
                    }`}>
                    {(currentUser.role === 'ADMIN' || currentUser.role === 'SUPER_ADMIN') ? '👑 Admin' : currentUser.role === 'COLLECTION_AGENT' ? '🛵 Agent' : '👤 Customer'}
                  </span>
                </div>
                <button
                  onClick={onLogout}
                  title="Logout"
                  className="p-2.5 rounded-2xl border border-white/80 bg-white/70 backdrop-blur text-[#64748B] hover:text-rose-600 hover:border-rose-200 hover:bg-rose-50 transition"
                >
                  <LogOut className="w-4 h-4" />
                </button>
              </div>
            ) : (
              <button
                onClick={onOpenAuth}
                className="flex items-center gap-1.5 text-xs font-black text-[#A3E635] bg-[#111315] hover:bg-[#181B1F] px-4 py-2.5 rounded-2xl shadow-md border border-[#A3E635]/30 hover:scale-[1.02] active:scale-[0.98] transition-all"
              >
                <User className="w-4 h-4" />
                <span>Login</span>
              </button>
            )}

            <button
              onClick={() => setActiveTab('sell')}
              className={`${currentUser ? 'hidden sm:flex' : 'hidden md:flex'} bg-gradient-to-r from-[#65A30D] to-[#4d7c0f] hover:from-[#4d7c0f] hover:to-[#111315] text-white font-black text-xs sm:text-sm px-4 sm:px-5 py-2.5 rounded-2xl shadow-lg shadow-[#65A30D]/25 border border-[#A3E635]/40 hover:scale-[1.02] active:scale-[0.98] transition-all items-center gap-1.5 shrink-0 whitespace-nowrap`}
            >
              <span>Sell Device</span>
              <ArrowRight className="w-3.5 h-3.5 text-[#A3E635]" />
            </button>
          </div>

        </div>
      </div>

      {/* Notification Slide-Over Modal */}
      <NotificationCenterModal
        isOpen={notifOpen}
        onClose={() => setNotifOpen(false)}
        currentUser={currentUser}
        onSelectOrder={(saleCode) => {
          if (onSelectOrder) onSelectOrder(saleCode);
        }}
      />
    </header>
  );
}
