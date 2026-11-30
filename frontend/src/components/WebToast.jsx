import React, { useState, useEffect, useRef } from 'react';
import { createPortal } from 'react-dom';
import { CheckCircle2, AlertCircle, Info, X } from 'lucide-react';

const TOAST_EVENT = 'zuno:web-toast';

/**
 * Show a top-overlay toast that renders above all modals/navbars and auto-hides in 3s.
 */
export function showWebToast({
  message,
  type = 'info', // 'success' | 'error' | 'info'
  actionLabel = null,
  onAction = null,
  duration = 3000,
}) {
  window.dispatchEvent(
    new CustomEvent(TOAST_EVENT, {
      detail: { message, type, actionLabel, onAction, duration },
    })
  );
}

export function hideWebToast() {
  window.dispatchEvent(new CustomEvent(TOAST_EVENT, { detail: null }));
}

export default function WebToast() {
  const [toast, setToast] = useState(null);
  const timerRef = useRef(null);

  useEffect(() => {
    const handler = (e) => {
      if (timerRef.current) {
        clearTimeout(timerRef.current);
        timerRef.current = null;
      }
      const detail = e?.detail;
      if (!detail || !detail.message) {
        setToast(null);
        return;
      }
      setToast(detail);
      const ms = typeof detail.duration === 'number' ? detail.duration : 3000;
      timerRef.current = setTimeout(() => {
        setToast(null);
        timerRef.current = null;
      }, ms);
    };
    window.addEventListener(TOAST_EVENT, handler);
    return () => {
      window.removeEventListener(TOAST_EVENT, handler);
      if (timerRef.current) clearTimeout(timerRef.current);
    };
  }, []);

  if (!toast) return null;

  const bgClass =
    toast.type === 'error'
      ? 'bg-rose-600 text-white'
      : toast.type === 'success'
      ? 'bg-[#3F6212] text-white'
      : 'bg-[#111315] text-white';

  const Icon =
    toast.type === 'error'
      ? AlertCircle
      : toast.type === 'success'
      ? CheckCircle2
      : Info;

  return createPortal(
    <div className="fixed top-4 left-1/2 -translate-x-1/2 z-[99999] w-[calc(100%-2rem)] max-w-md pointer-events-auto animate-fade-in">
      <div className={`${bgClass} rounded-2xl px-4 py-3 shadow-2xl border border-white/15 flex items-center gap-3`}>
        <Icon className="w-4 h-4 shrink-0" />
        <span className="text-xs font-bold flex-1 leading-snug break-words">{toast.message}</span>
        {toast.actionLabel && toast.onAction && (
          <button
            type="button"
            onClick={() => {
              const cb = toast.onAction;
              hideWebToast();
              cb();
            }}
            className="px-2.5 py-1 rounded-lg bg-white/20 hover:bg-white/30 text-white text-[11px] font-black transition shrink-0"
          >
            {toast.actionLabel}
          </button>
        )}
        <button
          type="button"
          onClick={hideWebToast}
          className="p-0.5 rounded-lg text-white/70 hover:text-white transition shrink-0"
          aria-label="Close"
        >
          <X className="w-3.5 h-3.5" />
        </button>
      </div>
    </div>,
    document.body
  );
}
