import { useEffect, useRef } from 'react';
import api, { clearCatalogCache } from '../services/api';

const _subscribers = new Set();
let _timerId = null;
let _inFlight = false;
let _lastStamps = null;
let _listenersAttached = false;

function _hasToken() {
  try {
    return Boolean(localStorage.getItem('recell_token'));
  } catch {
    return false;
  }
}

async function _runSyncCheck() {
  if (_inFlight || !_hasToken()) return;
  if (typeof document !== 'undefined' && document.visibilityState !== 'visible') return;
  _inFlight = true;
  try {
    const stamps = await api.getSyncStamp();
    if (!stamps || typeof stamps !== 'object') return;
    if (_lastStamps) {
      const changed = new Set();
      if (stamps.catalog_v !== _lastStamps.catalog_v) {
        changed.add('catalog');
        clearCatalogCache();
      }
      if (stamps.orders_v !== _lastStamps.orders_v) changed.add('orders');
      if (stamps.inspections_v !== _lastStamps.inspections_v) changed.add('inspections');
      if (stamps.payouts_v !== _lastStamps.payouts_v) changed.add('payouts');
      if (stamps.profile_v !== _lastStamps.profile_v) changed.add('profile');
      if (stamps.notif_v !== _lastStamps.notif_v) changed.add('notif');
      if (changed.size > 0) {
        _subscribers.forEach((cb) => {
          try { cb(changed, stamps); } catch (_) {}
        });
      }
    }
    _lastStamps = stamps;
  } catch (_) {
    // Silent background check; ignore transient errors
  } finally {
    _inFlight = false;
  }
}

function _scheduleNext() {
  if (_timerId) clearTimeout(_timerId);
  if (_subscribers.size === 0) return;
  const jitter = Math.floor(Math.random() * 1500);
  _timerId = setTimeout(async () => {
    await _runSyncCheck();
    _scheduleNext();
  }, 15000 + jitter);
}

function _onVisibilityOrFocus() {
  if (typeof document === 'undefined' || document.visibilityState === 'visible') {
    _runSyncCheck();
  }
}

function _ensureRunning() {
  if (!_listenersAttached && typeof window !== 'undefined') {
    _listenersAttached = true;
    document.addEventListener('visibilitychange', _onVisibilityOrFocus);
    window.addEventListener('focus', _onVisibilityOrFocus);
  }
  if (!_timerId && _subscribers.size > 0) {
    _scheduleNext();
  }
}

function _maybeStop() {
  if (_subscribers.size === 0) {
    if (_timerId) {
      clearTimeout(_timerId);
      _timerId = null;
    }
    if (_listenersAttached && typeof window !== 'undefined') {
      _listenersAttached = false;
      document.removeEventListener('visibilitychange', _onVisibilityOrFocus);
      window.removeEventListener('focus', _onVisibilityOrFocus);
    }
    _lastStamps = null;
  }
}

export function resetSilentSyncStamps() {
  _lastStamps = null;
}

export default function useSilentSync(enabled, onChanged) {
  const cbRef = useRef(onChanged);
  cbRef.current = onChanged;

  useEffect(() => {
    if (!enabled) return undefined;
    const handler = (changed, stamps) => {
      if (cbRef.current) cbRef.current(changed, stamps);
    };
    _subscribers.add(handler);
    _ensureRunning();
    return () => {
      _subscribers.delete(handler);
      _maybeStop();
    };
  }, [enabled]);
}
