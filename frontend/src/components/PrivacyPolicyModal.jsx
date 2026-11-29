import React, { useState, useEffect } from 'react';
import { 
  Shield, X, CheckCircle2, Lock, ExternalLink, 
  FileText, Scale, AlertTriangle, Smartphone, Banknote, UserCheck 
} from 'lucide-react';
import { api } from '../services/api';

export default function PrivacyPolicyModal({ isOpen, onClose, initialTab = 'privacy' }) {
  const [activeTab, setActiveTab] = useState(initialTab); // 'privacy' | 'terms' | 'imei'
  const [settings, setSettings] = useState(null);

  useEffect(() => {
    if (isOpen) {
      setActiveTab(initialTab || 'privacy');
      api.getBusinessSettings()
        .then(data => setSettings(data))
        .catch(() => {});
    }
  }, [isOpen, initialTab]);

  if (!isOpen) return null;

  const email = settings?.support_email || 'support@dollyresell.com';
  const phone = settings?.customer_helpline || '+91 90252 32453';
  const company = settings?.company_name || 'ZUNO BuyBack Technologies';
  const policyUrl = settings?.privacy_policy_url || '';
  const termsUrl = settings?.terms_url || '';

  return (
    <div className="fixed inset-0 z-50 flex items-center justify-center p-3 sm:p-4 bg-black/65 backdrop-blur-sm animate-fadeIn">
      <div className="bg-white rounded-3xl max-w-2xl w-full max-h-[88vh] overflow-hidden shadow-2xl flex flex-col border border-slate-100">
        
        {/* Header */}
        <div className="p-5 sm:p-6 bg-gradient-to-r from-[#111315] via-[#181B1F] to-[#283612] text-white flex items-center justify-between shrink-0">
          <div className="flex items-center gap-3">
            <div className="p-2.5 bg-[#A3E635]/20 rounded-2xl backdrop-blur-md border border-[#A3E635]/30">
              <Shield className="w-6 h-6 text-[#A3E635]" />
            </div>
            <div>
              <h2 className="text-lg sm:text-xl font-black tracking-tight">ZUNO BuyBack Legal &amp; Policies</h2>
              <p className="text-[11px] text-[#A3E635] font-bold">
                Last Updated: November 2026 · Compliant with Indian IT &amp; E-Waste Rules
              </p>
            </div>
          </div>
          <button 
            onClick={onClose}
            className="p-2 text-white/70 hover:text-white hover:bg-white/10 rounded-full transition-colors"
          >
            <X className="w-5 h-5" />
          </button>
        </div>

        {/* Tab Navigation */}
        <div className="px-5 pt-3 bg-slate-50 border-b border-slate-200/80 flex items-center gap-2 overflow-x-auto scrollbar-none shrink-0">
          <button
            type="button"
            onClick={() => setActiveTab('privacy')}
            className={`px-3.5 py-2.5 rounded-t-xl text-xs sm:text-sm font-black transition-all flex items-center gap-2 border-b-2 shrink-0 ${
              activeTab === 'privacy'
                ? 'border-[#65A30D] text-[#65A30D] bg-white shadow-sm'
                : 'border-transparent text-slate-500 hover:text-slate-800'
            }`}
          >
            <Lock className="w-4 h-4" />
            <span>Privacy &amp; Data Wiping</span>
          </button>

          <button
            type="button"
            onClick={() => setActiveTab('terms')}
            className={`px-3.5 py-2.5 rounded-t-xl text-xs sm:text-sm font-black transition-all flex items-center gap-2 border-b-2 shrink-0 ${
              activeTab === 'terms'
                ? 'border-[#65A30D] text-[#65A30D] bg-white shadow-sm'
                : 'border-transparent text-slate-500 hover:text-slate-800'
            }`}
          >
            <FileText className="w-4 h-4" />
            <span>Terms &amp; Conditions</span>
          </button>

          <button
            type="button"
            onClick={() => setActiveTab('imei')}
            className={`px-3.5 py-2.5 rounded-t-xl text-xs sm:text-sm font-black transition-all flex items-center gap-2 border-b-2 shrink-0 ${
              activeTab === 'imei'
                ? 'border-[#65A30D] text-[#65A30D] bg-white shadow-sm'
                : 'border-transparent text-slate-500 hover:text-slate-800'
            }`}
          >
            <Scale className="w-4 h-4" />
            <span>IMEI &amp; Theft Notice</span>
          </button>
        </div>

        {/* Content Body */}
        <div className="p-5 sm:p-6 overflow-y-auto space-y-5 text-xs sm:text-sm text-slate-700 leading-relaxed flex-1">
          
          {/* ================= 1. PRIVACY & DATA WIPING TAB ================= */}
          {activeTab === 'privacy' && (
            <div className="space-y-4">
              {policyUrl && (
                <div className="pb-2 border-b border-slate-100">
                  <a
                    href={policyUrl}
                    target="_blank"
                    rel="noopener noreferrer"
                    className="inline-flex items-center gap-1.5 px-3 py-1.5 rounded-xl bg-emerald-50 hover:bg-emerald-100 text-emerald-800 font-bold text-xs border border-emerald-200 transition"
                  >
                    <span>Download Full Legal Privacy Document</span>
                    <ExternalLink className="w-3.5 h-3.5" />
                  </a>
                </div>
              )}

              <section className="bg-emerald-50/50 p-4 rounded-2xl border border-emerald-100">
                <h3 className="font-black text-slate-900 text-sm sm:text-base mb-1.5 flex items-center gap-2 text-emerald-800">
                  <CheckCircle2 className="w-4 h-4 text-emerald-600 shrink-0" />
                  1. Information We Collect
                </h3>
                <p>
                  When you sell a gadget through ZUNO BuyBack, we collect necessary contact information (full name, phone number, and physical doorstep pickup address) strictly to dispatch our verified field inspection specialists and execute instant payouts directly to your UPI ID or bank account.
                </p>
              </section>

              <section className="bg-slate-50 p-4 rounded-2xl border border-slate-200/80">
                <h3 className="font-black text-slate-900 text-sm sm:text-base mb-1.5 flex items-center gap-2">
                  <Shield className="w-4 h-4 text-[#65A30D] shrink-0" />
                  2. Certified 100% Device Data Sanitization
                </h3>
                <p>
                  Before any collected pre-owned device is processed or re-homed, ZUNO BuyBack guarantees complete, irreversible data wiping and factory resetting following ISO/IEC 27001 data protection standards. We strictly never inspect, copy, or retain customer files, private photos, or personal accounts.
                </p>
              </section>

              <section className="bg-slate-50 p-4 rounded-2xl border border-slate-200/80">
                <h3 className="font-black text-slate-900 text-sm sm:text-base mb-1.5 flex items-center gap-2">
                  <Lock className="w-4 h-4 text-[#65A30D] shrink-0" />
                  3. 256-Bit Encryption &amp; Zero Advertising Sale
                </h3>
                <p>
                  All order records, valuation histories, and inspection timestamps are transmitted over 256-bit TLS encrypted channels. ZUNO BuyBack strictly never sells, rents, or trades customer data to third-party ad brokers or spam networks.
                </p>
              </section>

              <section className="bg-slate-50 p-4 rounded-2xl border border-slate-200/80">
                <h3 className="font-black text-slate-900 text-sm sm:text-base mb-1.5 flex items-center gap-2">
                  <UserCheck className="w-4 h-4 text-[#65A30D] shrink-0" />
                  4. Right to Erasure &amp; Profile Deletion (DPDP Act 2023)
                </h3>
                <p>
                  Under Indian Data Protection regulations and global privacy frameworks, you maintain the legal right to delete your customer profile, order records, and stored payout preferences at any time directly through your ZUNO account profile or by contacting support at <span className="font-bold text-slate-900">{email}</span>.
                </p>
              </section>
            </div>
          )}

          {/* ================= 2. TERMS & CONDITIONS TAB ================= */}
          {activeTab === 'terms' && (
            <div className="space-y-4">
              {termsUrl && (
                <div className="pb-2 border-b border-slate-100">
                  <a
                    href={termsUrl}
                    target="_blank"
                    rel="noopener noreferrer"
                    className="inline-flex items-center gap-1.5 px-3 py-1.5 rounded-xl bg-slate-100 hover:bg-slate-200 text-slate-800 font-bold text-xs border border-slate-200 transition"
                  >
                    <span>Download Full Terms &amp; Conditions PDF</span>
                    <ExternalLink className="w-3.5 h-3.5" />
                  </a>
                </div>
              )}

              <section className="bg-emerald-50/50 p-4 rounded-2xl border border-emerald-100">
                <h3 className="font-black text-slate-900 text-sm sm:text-base mb-1.5 flex items-center gap-2 text-emerald-800">
                  <Smartphone className="w-4 h-4 text-emerald-600 shrink-0" />
                  1. Lawful Ownership Declaration
                </h3>
                <p>
                  By initiating a sell request on ZUNO BuyBack, you legally warrant and declare that you are the sole and lawful owner of the device, or are duly authorized by the rightful owner to sell the device free from all liens, encumbrances, or ongoing finance locks.
                </p>
              </section>

              <section className="bg-slate-50 p-4 rounded-2xl border border-slate-200/80">
                <h3 className="font-black text-slate-900 text-sm sm:text-base mb-1.5 flex items-center gap-2">
                  <Banknote className="w-4 h-4 text-[#65A30D] shrink-0" />
                  2. Online Estimate vs. Physical Doorstep Valuation
                </h3>
                <p>
                  The online valuation generated on the website is a provisional estimate based on self-reported condition answers. The final confirmed purchase price is established upon hands-on physical verification by our certified technician using standard multi-point diagnostic checks.
                </p>
              </section>

              <section className="bg-slate-50 p-4 rounded-2xl border border-slate-200/80">
                <h3 className="font-black text-slate-900 text-sm sm:text-base mb-1.5 flex items-center gap-2">
                  <CheckCircle2 className="w-4 h-4 text-[#65A30D] shrink-0" />
                  3. Zero Pressure &amp; Free Cancellation Right
                </h3>
                <p>
                  You are under no obligation to accept a revised quotation. If the final inspection reveals defects not declared and the revised price does not meet your expectation, you may decline the offer with zero cancellation charge or penalty.
                </p>
              </section>

              <section className="bg-slate-50 p-4 rounded-2xl border border-slate-200/80">
                <h3 className="font-black text-slate-900 text-sm sm:text-base mb-1.5 flex items-center gap-2">
                  <FileText className="w-4 h-4 text-[#65A30D] shrink-0" />
                  4. Payout Finality &amp; Digital Bill of Sale
                </h3>
                <p>
                  Upon price agreement, instant payment is transferred directly to your verified UPI ID or Bank Account. Once payment is confirmed and the digital Bill of Sale is countersigned, title, ownership, and risk of the device irrevocably transfer to ZUNO BuyBack.
                </p>
              </section>
            </div>
          )}

          {/* ================= 3. IMEI & ANTI-THEFT NOTICE TAB ================= */}
          {activeTab === 'imei' && (
            <div className="space-y-4">
              <section className="bg-rose-50/70 p-4 rounded-2xl border border-rose-200">
                <h3 className="font-black text-rose-900 text-sm sm:text-base mb-1.5 flex items-center gap-2">
                  <AlertTriangle className="w-4 h-4 text-rose-600 shrink-0" />
                  1. Strict Prohibition of Stolen or Blacklisted Devices
                </h3>
                <p className="text-rose-950 font-medium">
                  ZUNO BuyBack maintains an uncompromising zero-tolerance policy against trafficking in stolen electronics. Every device IMEI/Serial Number is cross-verified against CEIR (Central Equipment Identity Register) and law enforcement databases prior to payout.
                </p>
              </section>

              <section className="bg-slate-50 p-4 rounded-2xl border border-slate-200/80">
                <h3 className="font-black text-slate-900 text-sm sm:text-base mb-1.5 flex items-center gap-2">
                  <UserCheck className="w-4 h-4 text-[#65A30D] shrink-0" />
                  2. Mandatory Government Photo ID Verification
                </h3>
                <p>
                  In compliance with the Indian IT Act and second-hand electronics regulations, the seller must present a valid Government Photo ID (Aadhaar Card, Driving License, Voter ID, or Passport) at the time of doorstep handover for digital verification.
                </p>
              </section>

              <section className="bg-slate-50 p-4 rounded-2xl border border-slate-200/80">
                <h3 className="font-black text-slate-900 text-sm sm:text-base mb-1.5 flex items-center gap-2">
                  <Scale className="w-4 h-4 text-[#65A30D] shrink-0" />
                  3. Full Law Enforcement Cooperation
                </h3>
                <p>
                  Any device flagged as stolen, lost, or obtained through fraudulent means will be immediately reported to cybercrime and local police authorities alongside the seller's verified GPS pickup coordinates and provided identification.
                </p>
              </section>
            </div>
          )}

          <section className="pt-2 border-t border-slate-100 text-[11px] text-slate-500 flex flex-col sm:flex-row items-start sm:items-center justify-between gap-2">
            <p>
              Operated by <span className="font-bold text-slate-700">{company}</span> · CIN Registered E-Waste Partner
            </p>
            <p>
              Legal &amp; Grievance Contact: <span className="font-bold text-slate-700">{email}</span>
            </p>
          </section>
        </div>

        {/* Footer */}
        <div className="p-4 bg-slate-50 border-t border-slate-100 flex items-center justify-between shrink-0">
          <div className="text-xs text-slate-500 font-bold hidden xs:block">
            Helpline: <span className="text-slate-800">{phone}</span>
          </div>
          <button
            onClick={onClose}
            className="px-6 py-2.5 bg-[#65A30D] hover:bg-[#111315] text-white font-black rounded-xl text-xs sm:text-sm shadow-md transition-all ml-auto"
          >
            I Understand
          </button>
        </div>

      </div>
    </div>
  );
}
