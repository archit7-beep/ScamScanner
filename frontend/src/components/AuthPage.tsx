import React, { useEffect, useState } from 'react';
import {
  Eye,
  EyeOff,
  FileText,
  KeyRound,
  LogOut,
  ShieldAlert,
  UserCheck,
} from 'lucide-react';
import { apiUrl } from '../lib/api.ts';
import { formatINR } from '../types.ts';
import { CornerBrackets } from './CornerBrackets.tsx';

export interface AuthUser {
  user_id: string;
  full_name: string;
  email: string;
  mobile: string;
  role: string;
  created_at: string;
}

interface AuthPageProps {
  currentUser: AuthUser | null;
  onAuthenticated: (user: AuthUser) => void;
  onLoggedOut: () => void;
  onGoHome: () => void;
  onOpenForum: () => void;
  onOpenDossier: () => void;
}

type AuthMode = 'login' | 'register' | 'forgot' | 'reset';

function extractApiError(data: unknown, fallback: string): string {
  if (!data || typeof data !== 'object') return fallback;
  const detail = (data as { detail?: unknown }).detail;
  if (typeof detail === 'string' && detail.trim()) return detail;
  if (Array.isArray(detail) && detail.length > 0) {
    const messages = detail
      .map((item) => {
        if (typeof item === 'string') return item;
        if (item && typeof item === 'object') {
          const rec = item as { loc?: unknown[]; msg?: string };
          const field = Array.isArray(rec.loc)
            ? String(rec.loc[rec.loc.length - 1] || '').replace(/_/g, ' ')
            : '';
          const msg = typeof rec.msg === 'string' ? rec.msg : '';
          return field && msg ? `${field}: ${msg}` : msg;
        }
        return '';
      })
      .filter(Boolean);
    if (messages.length > 0) return messages.join(' · ');
  }
  return fallback;
}

export function AuthPage({
  currentUser,
  onAuthenticated,
  onLoggedOut,
  onGoHome,
  onOpenForum,
  onOpenDossier,
}: AuthPageProps) {
  const [mode, setMode] = useState<AuthMode>('login');
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const [info, setInfo] = useState<string | null>(null);

  // Login fields
  const [loginIdentifier, setLoginIdentifier] = useState('');
  const [loginPassword, setLoginPassword] = useState('');
  const [showLoginPw, setShowLoginPw] = useState(false);
  const [rememberMe, setRememberMe] = useState(false);

  // Register fields
  const [fullName, setFullName] = useState('');
  const [email, setEmail] = useState('');
  const [mobile, setMobile] = useState('');
  const [regPassword, setRegPassword] = useState('');
  const [confirmPassword, setConfirmPassword] = useState('');
  const [showRegPw, setShowRegPw] = useState(false);
  const [acceptTerms, setAcceptTerms] = useState(false);

  // Password Recovery fields
  const [recoveryIdentifier, setRecoveryIdentifier] = useState('');
  const [resetToken, setResetToken] = useState('');
  const [newPassword, setNewPassword] = useState('');
  const [confirmNewPassword, setConfirmNewPassword] = useState('');

  // Authenticated User Data
  const [submittedReports, setSubmittedReports] = useState<
    Array<{ id: number; vpa: string; category: string; status: string; created_at: string }>
  >([]);
  const [incidentDossiers, setIncidentDossiers] = useState<
    Array<{ id: string; vpa: string; amount: number; status: string; created_at: string }>
  >([]);

  useEffect(() => {
    if (!currentUser) return;
    let active = true;
    async function loadMe() {
      try {
        const res = await fetch(apiUrl('/api/v1/auth/me'), {
          credentials: 'include',
        });
        if (!res.ok || !active) return;
        const data = await res.json();
        if (Array.isArray(data.submitted_reports)) setSubmittedReports(data.submitted_reports);
        if (Array.isArray(data.incident_dossiers)) setIncidentDossiers(data.incident_dossiers);
      } catch {
        // Graceful fallback if offline
      }
    }
    void loadMe();
    return () => {
      active = false;
    };
  }, [currentUser]);

  const handleLogin = async (e: React.FormEvent) => {
    e.preventDefault();
    setError(null);
    setInfo(null);
    if (!loginIdentifier.trim() || !loginPassword) {
      setError('Enter your email or mobile number and password.');
      return;
    }
    setBusy(true);
    try {
      const res = await fetch(apiUrl('/api/v1/auth/login'), {
        method: 'POST',
        headers: { 'Content-Type': 'application/json' },
        credentials: 'include',
        body: JSON.stringify({
          identifier: loginIdentifier.trim(),
          password: loginPassword,
          remember_me: rememberMe,
        }),
      });
      const data = await res.json().catch(() => ({}));
      if (!res.ok) {
        throw new Error(extractApiError(data, `Login failed (HTTP ${res.status})`));
      }
      setLoginPassword('');
      onAuthenticated(data as AuthUser);
    } catch (err) {
      setError(err instanceof Error ? err.message : 'Unable to sign in.');
    } finally {
      setBusy(false);
    }
  };

  const handleRegister = async (e: React.FormEvent) => {
    e.preventDefault();
    setError(null);
    setInfo(null);
    if (regPassword.length < 8) {
      setError('Password must be at least 8 characters.');
      return;
    }
    if (regPassword !== confirmPassword) {
      setError('Passwords do not match.');
      return;
    }
    if (!acceptTerms) {
      setError('Please accept the Terms and Privacy Policy.');
      return;
    }
    setBusy(true);
    try {
      const res = await fetch(apiUrl('/api/v1/auth/register'), {
        method: 'POST',
        headers: { 'Content-Type': 'application/json' },
        credentials: 'include',
        body: JSON.stringify({
          full_name: fullName.trim(),
          email: email.trim().toLowerCase(),
          mobile: mobile.trim(),
          password: regPassword,
          confirm_password: confirmPassword,
          accept_terms: acceptTerms,
        }),
      });
      const data = await res.json().catch(() => ({}));
      if (!res.ok) {
        throw new Error(extractApiError(data, `Registration failed (HTTP ${res.status})`));
      }
      setRegPassword('');
      setConfirmPassword('');
      onAuthenticated(data as AuthUser);
    } catch (err) {
      setError(err instanceof Error ? err.message : 'Unable to create account.');
    } finally {
      setBusy(false);
    }
  };

  const handleForgotPassword = async (e: React.FormEvent) => {
    e.preventDefault();
    setError(null);
    setInfo(null);
    setBusy(true);
    try {
      const res = await fetch(apiUrl('/api/v1/auth/forgot-password'), {
        method: 'POST',
        headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify({ identifier: recoveryIdentifier.trim() }),
      });
      const data = await res.json().catch(() => ({}));
      if (!res.ok) {
        throw new Error(extractApiError(data, 'Password reset request failed.'));
      }
      setInfo(
        data.message ||
          'If a matching account exists, password reset instructions have been initiated.'
      );
      setMode('reset');
    } catch (err) {
      setError(err instanceof Error ? err.message : 'Unable to request password reset.');
    } finally {
      setBusy(false);
    }
  };

  const handleResetPassword = async (e: React.FormEvent) => {
    e.preventDefault();
    setError(null);
    setInfo(null);
    if (newPassword.length < 8 || newPassword !== confirmNewPassword) {
      setError('New passwords must match and be at least 8 characters.');
      return;
    }
    setBusy(true);
    try {
      const res = await fetch(apiUrl('/api/v1/auth/reset-password'), {
        method: 'POST',
        headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify({
          identifier: recoveryIdentifier.trim(),
          reset_token: resetToken.trim(),
          new_password: newPassword,
          confirm_password: confirmNewPassword,
        }),
      });
      const data = await res.json().catch(() => ({}));
      if (!res.ok) {
        throw new Error(extractApiError(data, 'Reset failed.'));
      }
      setNewPassword('');
      setConfirmNewPassword('');
      setResetToken('');
      setInfo('Password updated. You can now sign in with your new password.');
      setMode('login');
    } catch (err) {
      setError(err instanceof Error ? err.message : 'Unable to reset password.');
    } finally {
      setBusy(false);
    }
  };

  const handleLogout = async () => {
    try {
      await fetch(apiUrl('/api/v1/auth/logout'), {
        method: 'POST',
        credentials: 'include',
      });
    } catch {
      // Ignore network errors
    }
    onLoggedOut();
  };

  return (
    <div className="bg-white text-[#0A0A0A]">
      <section className="blue-wash border-b border-[#E4E4E7]">
        <div className="mx-auto max-w-[1280px] px-5 py-10 sm:px-8 sm:py-12">
          <p className="font-mono text-[11px] font-medium uppercase tracking-[0.14em] text-[#52525B]">
            {currentUser ? `Authenticated · ${currentUser.role}` : 'Account & Session Security'}
          </p>
          <h1 className="mt-2 text-[clamp(2rem,3.5vw,3rem)] font-bold leading-[1.08] tracking-[-0.03em] text-[#0A0A0A]">
            {currentUser ? `Welcome, ${currentUser.full_name}` : 'ScamScanner Account Access'}
          </h1>
        </div>
      </section>

      <main className="mx-auto max-w-[1280px] px-5 py-10 sm:px-8 sm:py-14">
        {currentUser ? (
          /* 4. Authenticated User Account Dashboard */
          <div className="space-y-10">
            <section className="flex flex-wrap items-center justify-between gap-4 border border-[#E4E4E7] bg-[#FAFAFA] p-6">
              <div>
                <div className="inline-flex items-center gap-1.5 font-mono text-[11px] font-semibold uppercase tracking-[0.1em] text-emerald-700">
                  <UserCheck size={14} />
                  <span>Active HttpOnly Cookie Session</span>
                </div>
                <p className="mt-2 font-mono text-[13px] text-[#52525B]">
                  {currentUser.email} · {currentUser.mobile} · ID: {currentUser.user_id}
                </p>
              </div>
              <button
                type="button"
                onClick={() => void handleLogout()}
                className="btn-secondary !px-4 !py-2 !text-[13px]"
              >
                <LogOut size={14} />
                <span>Sign Out</span>
              </button>
            </section>

            <div className="grid grid-cols-1 gap-8 lg:grid-cols-2">
              <section className="border border-[#E4E4E7] bg-white p-6 space-y-4">
                <div className="flex items-center justify-between">
                  <h2 className="text-[20px] font-bold tracking-[-0.02em] text-[#0A0A0A]">
                    Your Submitted Scam Reports
                  </h2>
                  <button
                    type="button"
                    onClick={onOpenForum}
                    className="text-[12px] font-semibold text-[#0A0A0A] underline underline-offset-4 cursor-pointer"
                  >
                    Open Scam Forum
                  </button>
                </div>
                <div className="divide-y divide-[#E4E4E7] border-t border-[#E4E4E7] text-[13px]">
                  {submittedReports.length === 0 ? (
                    <div className="py-6 text-[#71717A]">
                      No scam reports submitted under this account yet.
                    </div>
                  ) : (
                    submittedReports.map((r) => (
                      <div key={r.id} className="flex items-center justify-between py-3">
                        <div>
                          <div className="font-mono font-semibold text-[#0A0A0A]">{r.vpa}</div>
                          <div className="text-[12px] text-[#71717A]">{r.category}</div>
                        </div>
                        <span className="border border-[#E4E4E7] bg-[#FAFAFA] px-2.5 py-0.5 font-mono text-[11px] font-semibold text-[#52525B]">
                          {r.status}
                        </span>
                      </div>
                    ))
                  )}
                </div>
              </section>

              <section className="border border-[#E4E4E7] bg-white p-6 space-y-4">
                <div className="flex items-center justify-between">
                  <h2 className="text-[20px] font-bold tracking-[-0.02em] text-[#0A0A0A]">
                    Your Generated Incident Dossiers
                  </h2>
                  <button
                    type="button"
                    onClick={onOpenDossier}
                    className="text-[12px] font-semibold text-[#0A0A0A] underline underline-offset-4 cursor-pointer"
                  >
                    Create 1930 Dossier
                  </button>
                </div>
                <div className="divide-y divide-[#E4E4E7] border-t border-[#E4E4E7] text-[13px]">
                  {incidentDossiers.length === 0 ? (
                    <div className="py-6 text-[#71717A]">
                      No incident dossiers linked to this account yet.
                    </div>
                  ) : (
                    incidentDossiers.map((d) => (
                      <div key={d.id} className="flex items-center justify-between py-3">
                        <div>
                          <div className="font-mono font-semibold text-[#0A0A0A]">{d.id}</div>
                          <div className="font-mono text-[12px] text-[#71717A]">
                            {d.vpa} · {formatINR(d.amount)}
                          </div>
                        </div>
                        <span className="inline-flex items-center gap-1 border border-[#E4E4E7] bg-[#FAFAFA] px-2.5 py-0.5 font-mono text-[11px] font-semibold text-[#0A0A0A]">
                          <FileText size={11} />
                          {d.status}
                        </span>
                      </div>
                    ))
                  )}
                </div>
              </section>
            </div>
          </div>
        ) : (
          /* 1, 2, 3. Login / Registration / Password Recovery */
          <CornerBrackets
            size="sm"
            className="mx-auto max-w-md panel-outline bg-[#FAFAFA] p-7 sm:p-8"
          >
            <div className="flex items-center justify-between border-b border-[#E4E4E7] pb-4">
              <div className="flex items-center gap-2 font-mono text-[11px] font-medium uppercase tracking-[0.1em] text-[#71717A]">
                <KeyRound size={14} />
                <span>
                  {mode === 'login'
                    ? 'Account Sign-In'
                    : mode === 'register'
                      ? 'Create Account'
                      : 'Password Recovery'}
                </span>
              </div>
              <div className="flex gap-1.5 text-[11px] font-semibold">
                <button
                  type="button"
                  onClick={() => {
                    setError(null);
                    setMode('login');
                  }}
                  className={`border px-3 py-1 cursor-pointer ${
                    mode === 'login'
                      ? 'border-[#0A0A0A] bg-[#0A0A0A] text-white'
                      : 'border-[#D4D4D8] bg-white text-[#52525B]'
                  }`}
                >
                  Login
                </button>
                <button
                  type="button"
                  onClick={() => {
                    setError(null);
                    setMode('register');
                  }}
                  className={`border px-3 py-1 cursor-pointer ${
                    mode === 'register'
                      ? 'border-[#0A0A0A] bg-[#0A0A0A] text-white'
                      : 'border-[#D4D4D8] bg-white text-[#52525B]'
                  }`}
                >
                  Register
                </button>
              </div>
            </div>

            {error && (
              <div className="mt-4 border border-red-200 bg-red-50 px-3 py-2 text-[12px] text-red-700">
                {error}
              </div>
            )}
            {info && (
              <div className="mt-4 border border-emerald-200 bg-emerald-50 px-3 py-2 text-[12px] text-emerald-800">
                {info}
              </div>
            )}

            {mode === 'login' && (
              <form onSubmit={handleLogin} className="mt-5 space-y-4">
                <h2 className="text-[24px] font-bold tracking-[-0.02em] text-[#0A0A0A]">
                  Sign in to ScamScanner
                </h2>
                <div>
                  <label htmlFor="l-id" className="mb-1.5 block text-[12px] font-semibold text-[#0A0A0A]">
                    Email or Mobile Number
                  </label>
                  <input
                    id="l-id"
                    type="text"
                    required
                    value={loginIdentifier}
                    onChange={(e) => setLoginIdentifier(e.target.value)}
                    placeholder="name@example.com or 98XXXXXXXX"
                    className="input-minimal"
                  />
                </div>
                <div>
                  <label htmlFor="l-pw" className="mb-1.5 block text-[12px] font-semibold text-[#0A0A0A]">
                    Password
                  </label>
                  <div className="relative">
                    <input
                      id="l-pw"
                      type={showLoginPw ? 'text' : 'password'}
                      required
                      value={loginPassword}
                      onChange={(e) => setLoginPassword(e.target.value)}
                      className="input-minimal pr-10"
                    />
                    <button
                      type="button"
                      onClick={() => setShowLoginPw((v) => !v)}
                      aria-label="Toggle password visibility"
                      className="absolute right-2.5 top-1/2 -translate-y-1/2 text-[#71717A] hover:text-[#0A0A0A] cursor-pointer"
                    >
                      {showLoginPw ? <EyeOff size={16} /> : <Eye size={16} />}
                    </button>
                  </div>
                </div>
                <div className="flex items-center justify-between text-[12px]">
                  <label className="flex items-center gap-2 text-[#52525B] cursor-pointer">
                    <input
                      type="checkbox"
                      checked={rememberMe}
                      onChange={(e) => setRememberMe(e.target.checked)}
                      className="h-4 w-4 accent-[#0A0A0A]"
                    />
                    <span>Remember me</span>
                  </label>
                  <button
                    type="button"
                    onClick={() => {
                      setError(null);
                      setMode('forgot');
                    }}
                    className="font-semibold text-[#0A0A0A] underline underline-offset-4 cursor-pointer"
                  >
                    Forgot password?
                  </button>
                </div>
                <button type="submit" disabled={busy} className="btn-primary w-full justify-center">
                  {busy ? 'Signing in...' : 'Login'}
                </button>
                <p className="text-center text-[12px] text-[#71717A]">
                  New to ScamScanner?{' '}
                  <button
                    type="button"
                    onClick={() => setMode('register')}
                    className="font-semibold text-[#0A0A0A] underline underline-offset-4 cursor-pointer"
                  >
                    Create an account
                  </button>
                </p>
              </form>
            )}

            {mode === 'register' && (
              <form onSubmit={handleRegister} className="mt-5 space-y-3.5">
                <h2 className="text-[24px] font-bold tracking-[-0.02em] text-[#0A0A0A]">
                  Create ScamScanner Account
                </h2>
                <div>
                  <label htmlFor="r-name" className="mb-1.5 block text-[12px] font-semibold text-[#0A0A0A]">
                    Full Name
                  </label>
                  <input
                    id="r-name"
                    type="text"
                    required
                    value={fullName}
                    onChange={(e) => setFullName(e.target.value)}
                    className="input-minimal"
                  />
                </div>
                <div>
                  <label htmlFor="r-email" className="mb-1.5 block text-[12px] font-semibold text-[#0A0A0A]">
                    Email Address
                  </label>
                  <input
                    id="r-email"
                    type="email"
                    required
                    value={email}
                    onChange={(e) => setEmail(e.target.value)}
                    className="input-minimal"
                  />
                </div>
                <div>
                  <label htmlFor="r-mobile" className="mb-1.5 block text-[12px] font-semibold text-[#0A0A0A]">
                    Mobile Number
                  </label>
                  <input
                    id="r-mobile"
                    type="tel"
                    required
                    value={mobile}
                    onChange={(e) => setMobile(e.target.value)}
                    placeholder="98XXXXXXXX"
                    className="input-minimal"
                  />
                </div>
                <div>
                  <label htmlFor="r-pw" className="mb-1.5 block text-[12px] font-semibold text-[#0A0A0A]">
                    Password (min 8 chars)
                  </label>
                  <div className="relative">
                    <input
                      id="r-pw"
                      type={showRegPw ? 'text' : 'password'}
                      required
                      minLength={8}
                      value={regPassword}
                      onChange={(e) => setRegPassword(e.target.value)}
                      className="input-minimal pr-10"
                    />
                    <button
                      type="button"
                      onClick={() => setShowRegPw((v) => !v)}
                      aria-label="Toggle password visibility"
                      className="absolute right-2.5 top-1/2 -translate-y-1/2 text-[#71717A] hover:text-[#0A0A0A] cursor-pointer"
                    >
                      {showRegPw ? <EyeOff size={16} /> : <Eye size={16} />}
                    </button>
                  </div>
                </div>
                <div>
                  <label htmlFor="r-cpw" className="mb-1.5 block text-[12px] font-semibold text-[#0A0A0A]">
                    Confirm Password
                  </label>
                  <input
                    id="r-cpw"
                    type="password"
                    required
                    minLength={8}
                    value={confirmPassword}
                    onChange={(e) => setConfirmPassword(e.target.value)}
                    className="input-minimal"
                  />
                </div>
                <label className="flex items-start gap-2 text-[12px] text-[#52525B] cursor-pointer">
                  <input
                    type="checkbox"
                    checked={acceptTerms}
                    onChange={(e) => setAcceptTerms(e.target.checked)}
                    className="mt-0.5 h-4 w-4 accent-[#0A0A0A]"
                  />
                  <span>I accept the Terms of Service and Privacy Policy.</span>
                </label>
                <button type="submit" disabled={busy} className="btn-primary w-full justify-center">
                  {busy ? 'Creating Account...' : 'Create Account'}
                </button>
              </form>
            )}

            {mode === 'forgot' && (
              <form onSubmit={handleForgotPassword} className="mt-5 space-y-4">
                <h2 className="text-[22px] font-bold tracking-[-0.02em] text-[#0A0A0A]">
                  Recover Password
                </h2>
                <div>
                  <label htmlFor="f-id" className="mb-1.5 block text-[12px] font-semibold text-[#0A0A0A]">
                    Registered Email or Mobile Number
                  </label>
                  <input
                    id="f-id"
                    type="text"
                    required
                    value={recoveryIdentifier}
                    onChange={(e) => setRecoveryIdentifier(e.target.value)}
                    className="input-minimal"
                  />
                </div>
                <button type="submit" disabled={busy} className="btn-primary w-full justify-center">
                  {busy ? 'Sending...' : 'Request Password Reset'}
                </button>
              </form>
            )}

            {mode === 'reset' && (
              <form onSubmit={handleResetPassword} className="mt-5 space-y-3.5">
                <h2 className="text-[22px] font-bold tracking-[-0.02em] text-[#0A0A0A]">
                  Set New Password
                </h2>
                <input
                  type="text"
                  required
                  value={resetToken}
                  onChange={(e) => setResetToken(e.target.value)}
                  placeholder="Enter reset token"
                  className="input-minimal font-mono"
                />
                <input
                  type="password"
                  required
                  minLength={8}
                  value={newPassword}
                  onChange={(e) => setNewPassword(e.target.value)}
                  placeholder="New password (min 8 chars)"
                  className="input-minimal"
                />
                <input
                  type="password"
                  required
                  minLength={8}
                  value={confirmNewPassword}
                  onChange={(e) => setConfirmNewPassword(e.target.value)}
                  placeholder="Confirm new password"
                  className="input-minimal"
                />
                <button type="submit" disabled={busy} className="btn-primary w-full justify-center">
                  {busy ? 'Updating...' : 'Reset Password'}
                </button>
              </form>
            )}

            <p className="mt-6 flex items-center gap-1.5 border-t border-[#E4E4E7] pt-4 text-[11px] text-[#71717A]">
              <ShieldAlert size={13} className="shrink-0" />
              <span>
                Passwords are PBKDF2-HMAC-SHA256 hashed on the server; sessions use HttpOnly
                cookies (never localStorage).
              </span>
            </p>
          </CornerBrackets>
        )}
      </main>
    </div>
  );
}
