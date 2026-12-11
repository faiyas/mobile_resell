import React, { useState, useEffect, useRef } from 'react';
import { createPortal } from 'react-dom';
import { X, Lock, Mail, User, Phone, ArrowRight, Smartphone, RefreshCw, KeyRound, Eye, EyeOff } from 'lucide-react';
import { api, setAuthToken, setCurrentUser } from '../services/api';

export default function AuthModal({ isOpen, onClose, onAuthSuccess }) {
  if (!isOpen) return null;

  // Tabs: 'otp' | 'password' | 'onboarding'
  const [authMode, setAuthMode] = useState('otp');
  const [isRegister, setIsRegister] = useState(false);

  // Form Fields
  const [identifier, setIdentifier] = useState('');
  const [fullName, setFullName] = useState('');
  const [password, setPassword] = useState('');
  const [confirmPassword, setConfirmPassword] = useState('');
  const [onboardPhone, setOnboardPhone] = useState('');
  const [onboardEmail, setOnboardEmail] = useState('');
  const [onboardAddress, setOnboardAddress] = useState('');
  const [onboardCity, setOnboardCity] = useState('');
  const [onboardPincode, setOnboardPincode] = useState('');
  const [onboardPinLoading, setOnboardPinLoading] = useState(false);
  const [onboardPinInfo, setOnboardPinInfo] = useState(null);
  const [signedUpWithEmail, setSignedUpWithEmail] = useState(false);
  const [showPassword, setShowPassword] = useState(false);

  // OTP Step State
  const [otpSent, setOtpSent] = useState(false);
  const [otpCode, setOtpCode] = useState('');
  const [otpChannel, setOtpChannel] = useState('SMS'); // 'SMS' | 'EMAIL'
  const [maskedTarget, setMaskedTarget] = useState('');
  const [countdown, setCountdown] = useState(0);
  const otpRefs = useRef([]);

  // Feedback State
  const [loading, setLoading] = useState(false);
  const [error, setError] = useState('');
  const [infoMsg, setInfoMsg] = useState('');

  // Countdown timer for resend
  useEffect(() => {
    if (countdown <= 0) return;
    const timer = setInterval(() => {
      setCountdown((prev) => (prev > 1 ? prev - 1 : 0));
    }, 1000);
    return () => clearInterval(timer);
  }, [countdown]);

  const cleanDigits = identifier.replace(/\D/g, '');
  const isEmail = identifier.includes('@') && identifier.includes('.');
  const isPhone = cleanDigits.length >= 10 && !identifier.includes('@');

  // Trigger Send OTP
  const handleSendOtp = async (forceChannel = null) => {
    if (!identifier.trim()) {
      setError('Please enter your mobile number or email address.');
      return;
    }
    if (!isPhone && !isEmail) {
      setError('Please enter a valid 10-digit mobile number or email address.');
      return;
    }

    setLoading(true);
    setError('');
    setInfoMsg('');

    try {
      const res = await api.sendAuthOtp({
        identifier: identifier.trim(),
        purpose: 'AUTH',
        force_channel: forceChannel || (isEmail ? 'EMAIL' : 'SMS'),
      });

      setOtpSent(true);
      setOtpChannel(res.channel || 'SMS');
      setMaskedTarget(res.masked_target || identifier);
      setCountdown(res.cooldown_seconds || 45);
      setInfoMsg(forceChannel ? 'A fresh 6-digit code has been sent.' : '');
      setTimeout(() => otpRefs.current[0]?.focus(), 80);
    } catch (err) {
      setError(err.message || 'Failed to dispatch verification code. Please try again.');
    } finally {
      setLoading(false);
    }
  };

  // Verify OTP
  const verifyOtpCode = async (codeToVerify) => {
    const clean = String(codeToVerify || '').trim();
    if (clean.length !== 6) {
      setError('Please enter the complete 6-digit verification code.');
      return;
    }

    setLoading(true);
    setError('');

    try {
      const res = await api.verifyAuthOtp({
        identifier: identifier.trim(),
        otp: clean,
        full_name: fullName.trim(),
      });

      setAuthToken(res.token);
      setCurrentUser(res.user);
      if (res.is_new_user) {
        setSignedUpWithEmail(otpChannel === 'EMAIL');
        setAuthMode('onboarding');
        setInfoMsg('Account verified! Complete your profile to finish setup.');
        setError('');
        return;
      }
      onAuthSuccess(res.user);
      onClose();
    } catch (err) {
      setError(err.message || 'OTP is not valid. Please check and try again.');
    } finally {
      setLoading(false);
    }
  };

  const handleVerifyOtp = async (e) => {
    e.preventDefault();
    await verifyOtpCode(otpCode);
  };

  const verifyOnboardingPincode = async (pin) => {
    const clean = pin.replace(/\D/g, '').slice(0, 6);
    if (clean.length !== 6) {
      setOnboardPinInfo(null);
      return;
    }
    setOnboardPinLoading(true);
    try {
      const res = await api.lookupPincode(clean);
      setOnboardPinInfo(res);
      if (res?.valid && res?.city) {
        setOnboardCity(res.city);
      }
    } catch {
      setOnboardPinInfo(null);
    } finally {
      setOnboardPinLoading(false);
    }
  };

  const handleOnboardingSubmit = async (e) => {
    e.preventDefault();
    const cleanCity = onboardCity.trim();
    const cleanPin = onboardPincode.replace(/\D/g, '');
    if (!fullName.trim()) {
      setError('Please enter your full name.');
      return;
    }
    if (password.length < 6) {
      setError('Password must be at least 6 characters.');
      return;
    }
    if (password !== confirmPassword) {
      setError('Passwords do not match.');
      return;
    }
    if (signedUpWithEmail) {
      const digits = onboardPhone.replace(/\D/g, '');
      if (digits.length !== 10) {
        setError('Please enter a valid 10-digit mobile number.');
        return;
      }
    } else if (!onboardEmail.includes('@') || !onboardEmail.includes('.')) {
      setError('Please enter a valid email address.');
      return;
    }
    if (!onboardAddress.trim()) {
      setError('Please enter your doorstep address.');
      return;
    }
    if (!cleanCity || !/^[A-Za-z\s.-]+$/.test(cleanCity)) {
      setError('City must contain only letters and spaces (no numbers).');
      return;
    }
    if (cleanPin.length !== 6) {
      setError('Please enter a valid 6-digit PIN code.');
      return;
    }
    let pinCheck = onboardPinInfo;
    if (!pinCheck || pinCheck.pincode !== cleanPin) {
      try {
        pinCheck = await api.lookupPincode(cleanPin);
        setOnboardPinInfo(pinCheck);
      } catch {}
    }
    if (pinCheck && (pinCheck.valid === false || pinCheck.serviceable === false)) {
      setError(pinCheck.message || 'Not a valid Indian PIN code.');
      return;
    }

    setLoading(true);
    setError('');
    try {
      const payload = {
        full_name: fullName.trim(),
        password,
        default_address: onboardAddress.trim(),
        city: cleanCity,
        pincode: cleanPin,
      };
      if (signedUpWithEmail) {
        payload.phone = onboardPhone.replace(/\D/g, '');
      } else {
        payload.email = onboardEmail.trim().toLowerCase();
      }
      const res = await api.updateMe(payload);
      if (res?.user) {
        setCurrentUser(res.user);
        onAuthSuccess(res.user);
      } else {
        onAuthSuccess(res);
      }
      onClose();
    } catch (err) {
      setError(err.message || 'Failed to save profile details.');
    } finally {
      setLoading(false);
    }
  };

  // Traditional Password Authentication
  const handlePasswordSubmit = async (e) => {
    e.preventDefault();
    setLoading(true);
    setError('');

    try {
      let res;
      if (isRegister) {
        res = await api.register({
          email: identifier.trim(),
          password,
          full_name: fullName.trim(),
          phone: cleanDigits,
          role: 'CUSTOMER',
        });
      } else {
        res = await api.login({ email: identifier.trim(), password });
      }

      setAuthToken(res.token);
      setCurrentUser(res.user);
      onAuthSuccess(res.user);
      onClose();
    } catch (err) {
      setError(err.message || 'Authentication failed. Please check your credentials.');
    } finally {
      setLoading(false);
    }
  };

  const resetOtpFlow = () => {
    setOtpSent(false);
    setOtpCode('');
    setError('');
    setInfoMsg('');
    setCountdown(0);
  };

  return createPortal(
    <div
      className="fixed inset-0 z-[9999] flex items-end sm:items-center justify-center p-0 sm:p-4 bg-slate-950/75 backdrop-blur-md animate-fade-in overflow-y-auto"
      onClick={(e) => {
        if (e.target === e.currentTarget) onClose();
      }}
    >
      <div
        className="glass-panel rounded-t-3xl sm:rounded-3xl max-w-md w-full shadow-2xl overflow-hidden border border-white/80 max-h-[92vh] sm:max-h-[85vh] flex flex-col animate-slide-up sm:animate-zoom-in"
        onClick={(e) => e.stopPropagation()}
      >
        {/* Mobile drag handle */}
        <div className="sm:hidden pt-3 pb-1 flex justify-center bg-[#111315]">
          <div className="w-12 h-1.5 bg-white/30 rounded-full" />
        </div>

        {/* Header (ZUNO Carbon Dark + Electric Lime) */}
        <div className="bg-gradient-to-r from-[#111315] via-[#181B1F] to-[#283612] px-5 sm:px-6 py-4 sm:py-5 text-white flex items-center justify-between shrink-0 border-b border-white/20">
          <div>
            <div className="flex items-center gap-1.5 mb-1">
              <img src="/zuno_logo.png" alt="ZUNO" className="w-7 h-7 rounded-lg object-contain shadow-sm border border-[#A3E635]/40" />
              <span className="text-[11px] font-black uppercase tracking-wider text-[#A3E635]">ZUNO BUYBACK</span>
            </div>
            <h3 className="font-black text-base sm:text-lg">
              {authMode === 'onboarding'
                ? 'Complete Your Profile'
                : otpSent
                  ? 'Enter Verification Code'
                  : authMode === 'otp'
                    ? 'Sign In / Register with OTP'
                    : isRegister
                      ? 'Create Account'
                      : 'Sign In with Password'}
            </h3>
            <p className="text-[11px] sm:text-xs text-[#F2FCE2] mt-0.5">
              {authMode === 'onboarding'
                ? 'Set your password, contact & pickup address'
                : otpSent
                  ? 'Enter the 6-digit verification code'
                  : 'Instant access using Mobile Number or Email'}
            </p>
          </div>
          <button
            type="button"
            onClick={onClose}
            className="w-8 h-8 rounded-full bg-white/10 hover:bg-white/20 text-white flex items-center justify-center transition shrink-0"
          >
            <X className="w-4 h-4" />
          </button>
        </div>

        {/* Form Body */}
        <div className="p-4 sm:p-6 overflow-y-auto space-y-4">
          {error && (
            <div className="p-3 rounded-xl bg-rose-50 border border-rose-200 text-rose-700 text-xs font-bold animate-shake">
              {error}
            </div>
          )}

          {infoMsg && (
            <div className="p-3 rounded-xl bg-emerald-50 border border-emerald-200 text-emerald-800 text-xs font-bold">
              ✓ {infoMsg}
            </div>
          )}

          {/* MODE A: OTP FLOW */}
          {authMode === 'otp' ? (
            !otpSent ? (
              // Step 1: Identifier Input
              <div className="space-y-3 sm:space-y-4">
                <div>
                  <label className="block text-xs font-extrabold text-[#111315] mb-1">
                    Mobile Number or Email *
                  </label>
                  <div className="relative">
                    {isEmail ? (
                      <Mail className="w-4 h-4 text-[#65A30D] absolute left-3 top-3" />
                    ) : (
                      <User className="w-4 h-4 text-[#65A30D] absolute left-3 top-3" />
                    )}
                    <input
                      type="text"
                      autoFocus
                      required
                      value={identifier}
                      onChange={(e) => setIdentifier(e.target.value)}
                      placeholder="e.g. 9876543210 or name@example.com"
                      className="w-full pl-9 pr-3 py-2.5 border border-[#E7EEE9] rounded-xl text-xs sm:text-sm focus:outline-none focus:ring-2 focus:ring-[#65A30D] font-medium"
                    />
                  </div>
                  <span className="text-[10px] text-slate-400 mt-1 block">
                    We will send a 6-digit OTP code to verify your identity.
                  </span>
                </div>

                <button
                  type="button"
                  onClick={() => handleSendOtp()}
                  disabled={loading || !identifier.trim()}
                  className="w-full bg-gradient-to-r from-[#111315] to-[#65A30D] hover:brightness-105 disabled:opacity-50 text-white font-black py-3 rounded-2xl shadow-lg shadow-[#65A30D]/20 transition flex items-center justify-center gap-2 text-xs sm:text-sm active:scale-98"
                >
                  {loading ? (
                    <span>Sending Code...</span>
                  ) : (
                    <>
                      <span>Continue with OTP</span>
                      <ArrowRight className="w-4 h-4" />
                    </>
                  )}
                </button>
              </div>
            ) : (
              // Step 2: 6-Digit OTP Verification
              <form onSubmit={handleVerifyOtp} className="space-y-4">
                <div className="px-3.5 py-2.5 bg-slate-50 border border-slate-200 rounded-xl flex items-center justify-between gap-2">
                  <span className="text-xs font-bold text-slate-800 truncate">
                    Sent to {maskedTarget}
                  </span>
                  <button
                    type="button"
                    onClick={resetOtpFlow}
                    className="text-xs font-bold text-[#65A30D] hover:underline shrink-0"
                  >
                    Change
                  </button>
                </div>

                <div>
                  <label className="block text-xs font-extrabold text-[#111315] mb-2 text-center">
                    Enter 6-Digit Verification Code
                  </label>
                  <div className="grid grid-cols-6 gap-2">
                    {[0, 1, 2, 3, 4, 5].map((idx) => {
                      const digit = otpCode[idx] || '';
                      return (
                        <input
                          key={idx}
                          ref={(el) => (otpRefs.current[idx] = el)}
                          type="text"
                          inputMode="numeric"
                          autoComplete={idx === 0 ? 'one-time-code' : 'off'}
                          maxLength={6}
                          value={digit}
                          onChange={(e) => {
                            const raw = e.target.value.replace(/\D/g, '');
                            if (!raw) {
                              const arr = otpCode.padEnd(6, ' ').split('');
                              arr[idx] = '';
                              setOtpCode(arr.join('').replace(/\s/g, ''));
                              setError('');
                              return;
                            }
                            if (raw.length > 1) {
                              const pasted = raw.slice(0, 6);
                              setOtpCode(pasted);
                              setError('');
                              const focusIdx = Math.min(pasted.length - 1, 5);
                              otpRefs.current[focusIdx]?.focus();
                              if (pasted.length === 6) verifyOtpCode(pasted);
                              return;
                            }
                            const arr = Array.from({ length: 6 }, (_, i) => otpCode[i] || '');
                            arr[idx] = raw;
                            const nextCode = arr.join('');
                            setOtpCode(nextCode);
                            setError('');
                            if (idx < 5) {
                              otpRefs.current[idx + 1]?.focus();
                            }
                            if (nextCode.length === 6) {
                              verifyOtpCode(nextCode);
                            }
                          }}
                          onKeyDown={(e) => {
                            if (e.key === 'Backspace' && !digit && idx > 0) {
                              otpRefs.current[idx - 1]?.focus();
                            }
                          }}
                          className={`h-12 text-center text-lg font-mono font-black rounded-xl border-2 transition focus:outline-none ${
                            error
                              ? 'border-rose-400 bg-rose-50/40 text-rose-700'
                              : digit
                              ? 'border-[#65A30D]/60 bg-[#F2FCE2]/70 text-[#111315]'
                              : 'border-slate-200 bg-white text-[#111315] focus:border-[#65A30D] focus:ring-2 focus:ring-[#65A30D]/20'
                          }`}
                        />
                      );
                    })}
                  </div>
                </div>

                <button
                  type="submit"
                  disabled={loading || otpCode.length !== 6}
                  className="w-full bg-[#111315] hover:bg-[#65A30D] disabled:opacity-50 text-white font-black py-3 rounded-2xl shadow-lg transition flex items-center justify-center gap-2 text-xs sm:text-sm active:scale-98"
                >
                  {loading ? <span>Verifying...</span> : <span>Verify &amp; Continue</span>}
                </button>

                {/* Failover / Resend Options */}
                <div className="space-y-2 pt-1 border-t border-slate-100">
                  <div className="flex items-center justify-between text-xs">
                    <span className="text-slate-500">Didn't receive code?</span>
                    {countdown > 0 ? (
                      <span className="font-mono font-bold text-slate-400">Resend in {countdown}s</span>
                    ) : (
                      <button
                        type="button"
                        onClick={() => handleSendOtp(otpChannel)}
                        className="font-bold text-[#65A30D] hover:underline flex items-center gap-1"
                      >
                        <RefreshCw className="w-3 h-3" /> Resend OTP
                      </button>
                    )}
                  </div>
                </div>
              </form>
            )
          ) : authMode === 'onboarding' ? (
            <form onSubmit={handleOnboardingSubmit} className="space-y-3">
              <div>
                <label className="block text-xs font-extrabold text-[#111315] mb-1">Full Name *</label>
                <input
                  type="text"
                  required
                  value={fullName}
                  onChange={(e) => setFullName(e.target.value)}
                  placeholder="Enter your full name"
                  className="w-full px-3 py-2.5 border border-[#E7EEE9] rounded-xl text-xs sm:text-sm focus:outline-none focus:ring-2 focus:ring-[#65A30D]"
                />
              </div>

              {signedUpWithEmail ? (
                <div>
                  <label className="block text-xs font-extrabold text-[#111315] mb-1">Mobile Number *</label>
                  <input
                    type="tel"
                    inputMode="numeric"
                    maxLength={10}
                    required
                    value={onboardPhone}
                    onChange={(e) => setOnboardPhone(e.target.value.replace(/\D/g, '').slice(0, 10))}
                    placeholder="10-digit mobile number"
                    className="w-full px-3 py-2.5 border border-[#E7EEE9] rounded-xl text-xs sm:text-sm focus:outline-none focus:ring-2 focus:ring-[#65A30D]"
                  />
                </div>
              ) : (
                <div>
                  <label className="block text-xs font-extrabold text-[#111315] mb-1">Email Address *</label>
                  <input
                    type="email"
                    required
                    value={onboardEmail}
                    onChange={(e) => setOnboardEmail(e.target.value)}
                    placeholder="name@example.com"
                    className="w-full px-3 py-2.5 border border-[#E7EEE9] rounded-xl text-xs sm:text-sm focus:outline-none focus:ring-2 focus:ring-[#65A30D]"
                  />
                </div>
              )}

              <div className="grid grid-cols-1 sm:grid-cols-2 gap-2.5">
                <div>
                  <label className="block text-xs font-extrabold text-[#111315] mb-1">Password *</label>
                  <input
                    type={showPassword ? 'text' : 'password'}
                    required
                    value={password}
                    onChange={(e) => setPassword(e.target.value)}
                    placeholder="Min 6 chars"
                    className="w-full px-3 py-2.5 border border-[#E7EEE9] rounded-xl text-xs sm:text-sm focus:outline-none focus:ring-2 focus:ring-[#65A30D]"
                  />
                </div>
                <div>
                  <label className="block text-xs font-extrabold text-[#111315] mb-1">Retype Password *</label>
                  <input
                    type={showPassword ? 'text' : 'password'}
                    required
                    value={confirmPassword}
                    onChange={(e) => setConfirmPassword(e.target.value)}
                    placeholder="Confirm password"
                    className="w-full px-3 py-2.5 border border-[#E7EEE9] rounded-xl text-xs sm:text-sm focus:outline-none focus:ring-2 focus:ring-[#65A30D]"
                  />
                </div>
              </div>

              <div>
                <label className="block text-xs font-extrabold text-[#111315] mb-1">Doorstep Address *</label>
                <textarea
                  rows={2}
                  required
                  value={onboardAddress}
                  onChange={(e) => setOnboardAddress(e.target.value)}
                  placeholder="House/Flat No, Street, Landmark"
                  className="w-full px-3 py-2 border border-[#E7EEE9] rounded-xl text-xs sm:text-sm focus:outline-none focus:ring-2 focus:ring-[#65A30D]"
                />
              </div>

              <div className="grid grid-cols-2 gap-2.5">
                <div>
                  <label className="block text-xs font-extrabold text-[#111315] mb-1">City *</label>
                  <input
                    type="text"
                    required
                    value={onboardCity}
                    onChange={(e) => setOnboardCity(e.target.value.replace(/[^a-zA-Z\s.-]/g, ''))}
                    placeholder="City (letters only)"
                    className="w-full px-3 py-2.5 border border-[#E7EEE9] rounded-xl text-xs sm:text-sm focus:outline-none focus:ring-2 focus:ring-[#65A30D]"
                  />
                </div>
                <div>
                  <label className="block text-xs font-extrabold text-[#111315] mb-1">Pincode *</label>
                  <input
                    type="text"
                    inputMode="numeric"
                    maxLength={6}
                    required
                    value={onboardPincode}
                    onChange={(e) => {
                      const val = e.target.value.replace(/\D/g, '').slice(0, 6);
                      setOnboardPincode(val);
                      verifyOnboardingPincode(val);
                    }}
                    placeholder="6-digit PIN"
                    className="w-full px-3 py-2.5 border border-[#E7EEE9] rounded-xl text-xs sm:text-sm focus:outline-none focus:ring-2 focus:ring-[#65A30D]"
                  />
                </div>
              </div>
              {onboardPinLoading && (
                <p className="text-[11px] text-slate-500 font-semibold">Checking pincode...</p>
              )}
              {!onboardPinLoading && onboardPinInfo && (
                <div
                  className={`p-2 rounded-xl text-[11px] font-bold border ${
                    onboardPinInfo.valid && onboardPinInfo.serviceable
                      ? 'bg-emerald-50 border-emerald-200 text-emerald-800'
                      : 'bg-rose-50 border-rose-200 text-rose-800'
                  }`}
                >
                  {onboardPinInfo.message}
                </div>
              )}

              <button
                type="submit"
                disabled={loading}
                className="w-full bg-[#111315] hover:bg-[#65A30D] text-white font-black py-3 rounded-2xl shadow-lg transition flex items-center justify-center gap-2 text-xs sm:text-sm"
              >
                {loading ? <span>Saving Profile...</span> : <span>Save &amp; Continue</span>}
              </button>
            </form>
          ) : (
            // MODE B: PASSWORD FLOW (for Admins, Agents, or Password preference)
            <form onSubmit={handlePasswordSubmit} className="space-y-3 sm:space-y-4">
              {isRegister && (
                <div>
                  <label className="block text-xs font-extrabold text-[#111315] mb-1">Full Name *</label>
                  <div className="relative">
                    <User className="w-4 h-4 text-slate-400 absolute left-3 top-3" />
                    <input
                      type="text"
                      required
                      value={fullName}
                      onChange={(e) => setFullName(e.target.value)}
                      placeholder="e.g. Ramesh Patel"
                      className="w-full pl-9 pr-3 py-2.5 border border-[#E7EEE9] rounded-xl text-xs sm:text-sm focus:outline-none focus:ring-2 focus:ring-[#65A30D]"
                    />
                  </div>
                </div>
              )}

              <div>
                <label className="block text-xs font-extrabold text-[#111315] mb-1">
                  Mobile Number or Email *
                </label>
                <div className="relative">
                  <Mail className="w-4 h-4 text-slate-400 absolute left-3 top-3" />
                  <input
                    type="text"
                    required
                    value={identifier}
                    onChange={(e) => setIdentifier(e.target.value)}
                    placeholder="10-digit mobile or email"
                    className="w-full pl-9 pr-3 py-2.5 border border-[#E7EEE9] rounded-xl text-xs sm:text-sm focus:outline-none focus:ring-2 focus:ring-[#65A30D]"
                  />
                </div>
              </div>

              <div>
                <label className="block text-xs font-extrabold text-[#111315] mb-1">Password *</label>
                <div className="relative">
                  <Lock className="w-4 h-4 text-slate-400 absolute left-3 top-3" />
                  <input
                    type={showPassword ? 'text' : 'password'}
                    required
                    value={password}
                    onChange={(e) => setPassword(e.target.value)}
                    placeholder="••••••••"
                    className="w-full pl-9 pr-10 py-2.5 border border-[#E7EEE9] rounded-xl text-xs sm:text-sm focus:outline-none focus:ring-2 focus:ring-[#65A30D]"
                  />
                  <button
                    type="button"
                    onClick={() => setShowPassword((prev) => !prev)}
                    className="absolute right-2.5 top-2.5 p-0.5 text-slate-400 hover:text-slate-600"
                  >
                    {showPassword ? <EyeOff className="w-4 h-4" /> : <Eye className="w-4 h-4" />}
                  </button>
                </div>
              </div>

              <button
                type="submit"
                disabled={loading}
                className="w-full bg-[#111315] hover:bg-[#65A30D] text-white font-black py-3 rounded-2xl shadow-lg transition flex items-center justify-center gap-2 text-xs sm:text-sm active:scale-98"
              >
                {loading ? <span>Authenticating...</span> : <span>{isRegister ? 'Create Account' : 'Sign In'}</span>}
              </button>
            </form>
          )}

          {/* Mode Switchers */}
          {authMode !== 'onboarding' && (
            <div className="border-t border-slate-100 pt-3 flex flex-col items-center gap-2">
              {authMode === 'otp' ? (
                <button
                  type="button"
                  onClick={() => {
                    setAuthMode('password');
                    resetOtpFlow();
                  }}
                  className="text-xs font-bold text-slate-600 hover:text-[#65A30D] flex items-center gap-1.5 transition"
                >
                  Sign in with Password instead
                </button>
              ) : (
                <button
                  type="button"
                  onClick={() => {
                    setAuthMode('otp');
                    resetOtpFlow();
                  }}
                  className="text-xs font-bold text-[#65A30D] hover:underline flex items-center gap-1.5 transition"
                >
                  Sign in with OTP instead
                </button>
              )}
            </div>
          )}
        </div>
      </div>
    </div>,
    document.body
  );
}
