import React, { useState } from 'react';
import { createPortal } from 'react-dom';
import { X, Printer, ShieldCheck, CheckCircle2, Smartphone, Download, ExternalLink, MessageSquare, FileText, RefreshCw } from 'lucide-react';
import ImageZoomModal from '../components/ImageZoomModal';
import { api } from '../services/api';

export default function ReceiptModal({ receiptData, onClose }) {
  const [zoomOpen, setZoomOpen] = useState(false);
  const [sharingWa, setSharingWa] = useState(false);
  const [loadingBill, setLoadingBill] = useState(false);

  if (!receiptData) return null;

  const handlePrint = () => {
    window.print();
  };

  const handleViewBill = () => {
    if (!receiptData.sale_code) return;
    try {
      setLoadingBill(true);
      const url = api.getReceiptViewUrl(receiptData.sale_code);
      window.open(url, '_blank', 'noopener,noreferrer');
    } finally {
      setTimeout(() => setLoadingBill(false), 800);
    }
  };

  const handleShareWhatsApp = async () => {
    if (!receiptData.sale_code) return;
    try {
      setSharingWa(true);
      try {
        await api.downloadInvoicePdf(receiptData.sale_code);
      } catch (dlErr) {
        console.warn('PDF direct download note:', dlErr);
      }
      const res = await api.getWhatsAppReceipt(receiptData.sale_code);
      if (res && res.whatsapp_url) {
        window.open(res.whatsapp_url, '_blank', 'noopener,noreferrer');
      } else {
        alert('Could not generate WhatsApp receipt link.');
      }
    } catch (err) {
      alert(err.message || 'Failed to share receipt via WhatsApp.');
    } finally {
      setSharingWa(false);
    }
  };

  return createPortal(
    <div className="fixed inset-0 z-[9999] flex items-center justify-center p-4 bg-slate-950/75 backdrop-blur-md animate-fade-in">
      <div className="bg-white rounded-2xl max-w-2xl w-full shadow-2xl overflow-hidden border border-slate-200 max-h-[92vh] flex flex-col">
        
        {/* Modal Top Bar */}
        <div className="bg-slate-900 text-white px-4 sm:px-6 py-3.5 flex items-center justify-between print:hidden">
          <div className="flex items-center gap-2">
            <CheckCircle2 className="w-5 h-5 text-emerald-400" />
            <h3 className="font-bold text-xs sm:text-sm">Official Handover & Payment Voucher</h3>
          </div>
          <div className="flex items-center gap-1.5 sm:gap-2">
            <button
              onClick={handleViewBill}
              disabled={loadingBill}
              className="px-2.5 sm:px-3 py-1.5 rounded-lg bg-blue-600 hover:bg-blue-700 text-white text-xs font-bold flex items-center gap-1.5 transition shadow-sm active:scale-95 disabled:opacity-50"
              title="View Official Dynamic Tax Invoice"
            >
              {loadingBill ? <RefreshCw className="w-3.5 h-3.5 animate-spin" /> : <FileText className="w-3.5 h-3.5" />}
              <span className="hidden sm:inline">{loadingBill ? 'Opening...' : 'View Bill'}</span>
            </button>
            <button
              onClick={handleShareWhatsApp}
              disabled={sharingWa}
              className="px-2.5 sm:px-3 py-1.5 rounded-lg bg-emerald-600 hover:bg-emerald-700 text-white text-xs font-bold flex items-center gap-1.5 transition shadow-sm disabled:opacity-50 active:scale-95"
              title="Share Bill via WhatsApp"
            >
              {sharingWa ? <RefreshCw className="w-3.5 h-3.5 animate-spin" /> : <MessageSquare className="w-3.5 h-3.5" />}
              <span className="hidden sm:inline">{sharingWa ? 'Sharing...' : 'Share Bill'}</span>
            </button>
            <button
              onClick={handlePrint}
              className="px-2 sm:px-3 py-1.5 rounded-lg bg-slate-800 hover:bg-slate-700 text-slate-200 text-xs font-semibold flex items-center gap-1 transition"
            >
              <Printer className="w-3.5 h-3.5" /> <span className="hidden sm:inline">Print</span>
            </button>
            <button
              onClick={onClose}
              className="p-1 rounded-lg text-slate-400 hover:text-white transition ml-1"
            >
              <X className="w-5 h-5" />
            </button>
          </div>
        </div>

        {/* Printable Receipt Body */}
        <div className="p-4 sm:p-8 overflow-y-auto space-y-5 sm:space-y-6 text-slate-800 text-sm print:p-0">
          
          {/* Header */}
          <div className="flex flex-col sm:flex-row justify-between sm:items-start gap-3 border-b border-slate-200 pb-4 sm:pb-5">
            <div>
              <div className="flex items-center gap-2">
                <img src="/zuno_logo.png" alt="ZUNO BuyBack" className="h-7 sm:h-8 object-contain" onError={(e) => { e.currentTarget.src = '/dolly_logo.png'; }} />
                <span className="text-[10px] font-bold bg-emerald-100 text-emerald-800 px-2 py-0.5 rounded">VERIFIED BUYBACK</span>
              </div>
              <p className="text-[11px] sm:text-xs text-slate-600 font-semibold mt-1">ZUNO BuyBack Services</p>
              {receiptData.gst_number && receiptData.gst_number.trim().length > 0 ? (
                <p className="text-[11px] sm:text-xs text-slate-500 font-mono mt-0.5">GSTIN: {receiptData.gst_number.trim()}</p>
              ) : null}
            </div>
            <div className="text-left sm:text-right bg-slate-50 sm:bg-transparent p-2.5 sm:p-0 rounded-lg">
              <span className="text-[10px] sm:text-xs font-bold text-slate-400 uppercase">Receipt No.</span>
              <p className="font-mono font-bold text-slate-900 text-xs sm:text-sm">{receiptData.receipt_number}</p>
              <span className="text-[10px] sm:text-xs text-slate-400 block mt-0.5">Date & Time:</span>
              <p className="text-[11px] sm:text-xs font-medium text-slate-700">{receiptData.date}</p>
            </div>
          </div>

          {/* Status Stamp */}
          <div className="bg-emerald-50 border border-emerald-200 rounded-xl p-3.5 sm:p-4 flex flex-col sm:flex-row sm:items-center justify-between gap-3">
            <div>
              <span className="text-[10px] sm:text-xs font-bold uppercase tracking-wider text-emerald-800">Payment Status</span>
              <h4 className="text-base sm:text-lg font-black text-emerald-700 mt-0.5">COMPLETED & VERIFIED (PAID)</h4>
              <p className="text-[11px] sm:text-xs text-emerald-900 mt-0.5">
                Bank / UPI Reference (UTR): <strong className="font-mono text-emerald-800">{receiptData.utr_number}</strong>
              </p>
            </div>
            <div className="text-left sm:text-right border-t sm:border-t-0 pt-2 sm:pt-0 border-emerald-200">
              <span className="text-[10px] sm:text-xs text-slate-500 block">Total Payout Disbursed:</span>
              <span className="text-xl sm:text-2xl font-extrabold text-emerald-700">
                ₹{Number(receiptData.payout_amount).toLocaleString('en-IN')}
              </span>
            </div>
          </div>

          {/* Details Grid */}
          <div className="grid grid-cols-1 sm:grid-cols-2 gap-3 sm:gap-4 text-xs">
            <div className="bg-slate-50 p-4 rounded-xl border border-slate-200 space-y-1.5">
              <span className="font-bold text-slate-400 uppercase">Seller / Customer</span>
              <p className="font-bold text-slate-900 text-sm">{receiptData.customer_name}</p>
              <p className="text-slate-600">Phone: {receiptData.customer_phone}</p>
              <p className="text-slate-600">Sale Order ID: {receiptData.sale_code}</p>
            </div>

            <div className="bg-slate-50 p-4 rounded-xl border border-slate-200 space-y-1.5">
              <span className="font-bold text-slate-400 uppercase">Handed-Over Device</span>
              <p className="font-bold text-slate-900 text-sm">{receiptData.device} ({receiptData.storage})</p>
              <p className="text-slate-600">Verified IMEI: <strong className="font-mono">{receiptData.imei}</strong></p>
              <p className="text-slate-600">Payment Method: {receiptData.payment_method}</p>
            </div>
          </div>

          {/* Beneficiary Details */}
          <div className="bg-slate-50 p-4 rounded-xl border border-slate-200 text-xs">
            <span className="font-bold text-slate-400 uppercase block mb-1">Beneficiary Account Disbursed To:</span>
            <div className="grid grid-cols-2 gap-2">
              <div>
                <span className="text-slate-500">Beneficiary Name:</span>{' '}
                <strong className="text-slate-800">{receiptData.beneficiary?.name}</strong>
              </div>
              {receiptData.beneficiary?.upi_id ? (
                <div>
                  <span className="text-slate-500">UPI ID:</span>{' '}
                  <strong className="text-slate-800 font-mono">{receiptData.beneficiary.upi_id}</strong>
                </div>
              ) : (
                <div>
                  <span className="text-slate-500">Bank A/C:</span>{' '}
                  <strong className="text-slate-800 font-mono">{receiptData.beneficiary?.account_no} ({receiptData.beneficiary?.ifsc})</strong>
                </div>
              )}
            </div>
          </div>

          {/* Base64 Payment Proof Screenshot Preview */}
          {receiptData.payment_proof_base64 && (
            <div className="border border-slate-200 rounded-xl p-4 bg-white">
              <span className="text-xs font-bold text-slate-700 block mb-2">
                📸 Uploaded Bank / UPI Payment Confirmation Proof (Base64 Stored):
              </span>
              <div
                onClick={() => setZoomOpen(true)}
                title="Click to open & zoom"
                className="max-h-60 overflow-hidden rounded-lg bg-slate-950 flex items-center justify-center p-2 border border-slate-300 cursor-zoom-in hover:ring-2 hover:ring-emerald-400 transition"
              >
                <img 
                  src={receiptData.payment_proof_base64} 
                  alt="Payment Proof" 
                  className="max-h-56 max-w-full object-contain"
                />
              </div>
            </div>
          )}
          {zoomOpen && receiptData.payment_proof_base64 && (
            <ImageZoomModal
              images={[{ image_base64: receiptData.payment_proof_base64, label: 'Payment Confirmation Proof' }]}
              initialIndex={0}
              onClose={() => setZoomOpen(false)}
            />
          )}

          {/* Legal Handover statement */}
          <div className="text-[11px] text-slate-500 border-t border-slate-200 pt-3 space-y-1">
            <p className="font-semibold text-slate-700">Legal Ownership Transfer Declaration:</p>
            <p>
              The seller hereby confirms full legal ownership of the device described above, confirms that the device is free from financial liens, lost/stolen reports, and iCloud/Google locks, and transfers ownership to ZUNO BuyBack Services upon receipt of payment. Authorized data wipe procedure commenced.
            </p>
          </div>

        </div>

        {/* Modal Bottom Actions Bar */}
        <div className="bg-slate-50 border-t border-slate-200 px-4 sm:px-6 py-3 flex flex-col sm:flex-row items-center justify-between gap-2 print:hidden">
          <div className="text-[11px] text-slate-500 font-medium">
            <span>Official verified handover voucher #{receiptData.receipt_number}</span>
          </div>
          <div className="flex items-center gap-2 w-full sm:w-auto">
            <button
              onClick={handleViewBill}
              disabled={loadingBill}
              className="flex-1 sm:flex-initial px-3.5 py-2 rounded-xl bg-[#0E3255] hover:bg-[#16426d] text-white text-xs font-bold flex items-center justify-center gap-1.5 transition shadow-sm active:scale-98 disabled:opacity-50"
            >
              {loadingBill ? <RefreshCw className="w-3.5 h-3.5 animate-spin" /> : <FileText className="w-3.5 h-3.5" />}
              <span>{loadingBill ? 'Opening Invoice...' : 'View Official Invoice'}</span>
            </button>
            <button
              onClick={handleShareWhatsApp}
              disabled={sharingWa}
              className="flex-1 sm:flex-initial px-3.5 py-2 rounded-xl bg-emerald-600 hover:bg-emerald-700 text-white text-xs font-bold flex items-center justify-center gap-1.5 transition shadow-sm active:scale-98 disabled:opacity-50"
            >
              {sharingWa ? <RefreshCw className="w-3.5 h-3.5 animate-spin" /> : <MessageSquare className="w-3.5 h-3.5" />}
              <span>{sharingWa ? 'Opening WhatsApp...' : 'Share on WhatsApp'}</span>
            </button>
          </div>
        </div>

      </div>
    </div>,
    document.body
  );
}
