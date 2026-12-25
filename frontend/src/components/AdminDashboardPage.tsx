import React, { useCallback, useEffect, useState } from 'react';
import { motion } from 'framer-motion';
import {
  CheckCircle2,
  Eye,
  KeyRound,
  Lock,
  RefreshCw,
  Search,
  ShieldAlert,
  X,
  XCircle,
} from 'lucide-react';
import type { AdminSession } from '../App.tsx';
import { apiUrl } from '../lib/api.ts';
import { CornerBrackets } from './CornerBrackets.tsx';

interface AdminDashboardPageProps {
  onGoHome: () => void;
  adminSession: AdminSession | null;
  onAdminAuthenticated: (session: AdminSession) => void;
  onAdminLoggedOut: () => void;
}

interface ModerationReport {
  id: number;
  vpa: string;
  scam_category: string;
  created_at: string;
  reporter_handle: string;
  moderation_status: string;
  description: string;
  suspicious_votes: number;
  legitimate_votes: number;
}

interface BlacklistEntry {
  vpa: string;
  reason: string;
  status: string;
  addedAt: string;
  source: string;
}

interface AuditLogEntry {
  id: string;
  timestamp: string;
  actor: string;
  action: string;
  target: string;
  reason: string;
}

function maskVpa(vpa: string): string {
  const parts = vpa.split('@');
  if (parts.length !== 2) return '***';
  const local = parts[0];
  const visible = local.length > 3 ? local.slice(0, 3) : local.slice(0, 1);
  return `${visible}***@${parts[1]}`;
}

export function AdminDashboardPage({
  adminSession,
  onAdminAuthenticated,
  onAdminLoggedOut,
}: AdminDashboardPageProps) {
  const [moderatorKey, setModeratorKey] = useState(adminSession?.apiKey || '');
  const [moderatorId, setModeratorId] = useState(
    adminSession?.moderatorId || 'admin_moderator'
  );
  const [authLoading, setAuthLoading] = useState(false);
  const [authError, setAuthError] = useState<string | null>(null);
  const [syncing, setSyncing] = useState(false);
  const [lastSyncedAt, setLastSyncedAt] = useState<string | null>(null);

  const [pendingReports, setPendingReports] = useState<ModerationReport[]>([]);
  const [selectedReport, setSelectedReport] = useState<ModerationReport | null>(null);
  const [moderationNotes, setModerationNotes] = useState('');
  const [actionBusyId, setActionBusyId] = useState<number | null>(null);
  const [actionFeedback, setActionFeedback] = useState<{
    type: 'success' | 'error';
    message: string;
  } | null>(null);

  const [blacklist, setBlacklist] = useState<BlacklistEntry[]>([]);
  const [blacklistSearch, setBlacklistSearch] = useState('');
  const [newBlacklistVpa, setNewBlacklistVpa] = useState('');
  const [newBlacklistReason, setNewBlacklistReason] = useState('');
  const [vpaHistoryResult, setVpaHistoryResult] = useState<string | null>(null);

  const [stats, setStats] = useState<{
    total_reports?: number;
    pending_reports?: number;
    verified_reports?: number;
    rejected_reports?: number;
    blacklisted_vpas?: number;
    total_transactions?: number;
  }>({});

  const [healthData, setHealthData] = useState<{
    status?: string;
    dependencies?: {
      database?: { healthy: boolean; detail: string };
      redis?: { healthy: boolean; detail: string };
      ml_model?: {
        healthy: boolean;
        detail: string;
        metadata?: {
          model_version?: string;
          n_features?: number;
          decision_threshold?: number;
        };
      };
      shap?: { healthy: boolean; detail: string };
    };
  } | null>(null);

  const [auditLogs, setAuditLogs] = useState<AuditLogEntry[]>([]);

  const authenticated = Boolean(adminSession);

  const pushAudit = useCallback(
    (action: string, target: string, reason: string, actorOverride?: string) => {
      setAuditLogs((prev) => [
        {
          id: `AUD-${Date.now()}-${prev.length}`,
          timestamp: new Date().toLocaleString(),
          actor: actorOverride || adminSession?.moderatorId || moderatorId || 'admin_moderator',
          action,
          target,
          reason,
        },
        ...prev,
      ]);
    },
    [adminSession?.moderatorId, moderatorId]
  );

  const loadAdminData = useCallback(async (key: string) => {
    setSyncing(true);
    try {
      const headers: Record<string, string> = { 'X-API-Key': key };

      const [pendingRes, healthRes, statsRes, feedRes] = await Promise.all([
        fetch(apiUrl('/api/v1/threat-intelligence/moderation/pending?limit=50'), { headers }),
        fetch(apiUrl('/api/v1/health')),
        fetch(apiUrl('/api/v1/intelligence/stats')).catch(() => null),
        fetch(apiUrl('/api/v1/threat-intelligence/feed?limit=30')).catch(() => null),
      ]);

      if (pendingRes.status === 401 || pendingRes.status === 403 || pendingRes.status === 503) {
        const errBody = await pendingRes.json().catch(() => ({}));
        throw new Error(
          errBody.detail || 'Moderator authentication failed on backend (401/403).'
        );
      }

      if (pendingRes.ok) {
        const pendingJson = await pendingRes.json();
        setPendingReports(Array.isArray(pendingJson) ? pendingJson : []);
      }

      if (healthRes.ok) {
        setHealthData(await healthRes.json());
      }

      if (statsRes && statsRes.ok) {
        setStats(await statsRes.json());
      }

      if (feedRes && feedRes.ok) {
        const feedJson = await feedRes.json();
        const items = Array.isArray(feedJson?.items)
          ? feedJson.items
          : Array.isArray(feedJson)
            ? feedJson
            : [];
        setBlacklist(
          items.map((it: any) => ({
            vpa: String(it.vpa || ''),
            reason: String(it.scam_category || it.reason || 'Moderator approved threat'),
            status: 'CONFIRMED_THREAT',
            addedAt: it.approved_at
              ? new Date(Number(it.approved_at) * 1000).toLocaleString()
              : 'Synced in Redis',
            source: 'community_moderated',
          }))
        );
      }

      setLastSyncedAt(new Date().toLocaleTimeString());
    } finally {
      setSyncing(false);
    }
  }, []);

  // Auto-load live data when returning to Admin Dashboard while session is active
  useEffect(() => {
    if (!adminSession) return;
    setModeratorKey(adminSession.apiKey);
    setModeratorId(adminSession.moderatorId);
    void loadAdminData(adminSession.apiKey).catch((err) => {
      setActionFeedback({
        type: 'error',
        message: err instanceof Error ? err.message : 'Unable to sync with backend.',
      });
    });
  }, [adminSession, loadAdminData]);

  const handleAdminLogin = async (e: React.FormEvent) => {
    e.preventDefault();
    setAuthError(null);
    const cleanKey = moderatorKey.trim();
    const cleanId = moderatorId.trim() || 'admin_moderator';
    if (!cleanKey) {
      setAuthError('Enter your Moderator API Key (X-API-Key).');
      return;
    }
    setAuthLoading(true);
    try {
      await loadAdminData(cleanKey);
      onAdminAuthenticated({ moderatorId: cleanId, apiKey: cleanKey });
      pushAudit('ADMIN_LOGIN', 'moderation_console', 'Verified via backend X-API-Key', cleanId);
    } catch (err) {
      setAuthError(err instanceof Error ? err.message : 'Unable to authenticate moderator.');
    } finally {
      setAuthLoading(false);
    }
  };

  const handleModerate = async (
    report: ModerationReport,
    action: 'APPROVE' | 'REJECT' | 'NEEDS_REVIEW'
  ) => {
    const activeKey = adminSession?.apiKey || moderatorKey.trim();
    const activeActor = adminSession?.moderatorId || moderatorId.trim() || 'admin_moderator';
    setActionBusyId(report.id);
    setActionFeedback(null);
    const reasonText =
      moderationNotes.trim() || `Moderator action ${action} via Admin Dashboard`;

    try {
      const res = await fetch(
        apiUrl(`/api/v1/threat-intelligence/moderation/${report.id}`),
        {
          method: 'POST',
          headers: {
            'Content-Type': 'application/json',
            'X-API-Key': activeKey,
          },
          body: JSON.stringify({
            action,
            moderator_id: activeActor,
            notes: reasonText,
          }),
        }
      );
      if (!res.ok) {
        const err = await res.json().catch(() => ({}));
        throw new Error(err.detail || `Moderation failed (HTTP ${res.status})`);
      }

      if (action === 'NEEDS_REVIEW') {
        setPendingReports((prev) =>
          prev.map((r) =>
            r.id === report.id ? { ...r, moderation_status: 'NEEDS_REVIEW' } : r
          )
        );
        setActionFeedback({
          type: 'success',
          message: `RPT-${report.id} (${report.vpa}) marked as NEEDS_REVIEW and remains in the moderation queue.`,
        });
      } else {
        setPendingReports((prev) => prev.filter((r) => r.id !== report.id));
        setActionFeedback({
          type: 'success',
          message:
            action === 'APPROVE'
              ? `RPT-${report.id} (${report.vpa}) APPROVED and synced to Redis blacklist.`
              : `RPT-${report.id} (${report.vpa}) REJECTED and removed from pending queue.`,
        });
      }

      pushAudit(`REPORT_${action}`, `RPT-${report.id} (${report.vpa})`, reasonText, activeActor);
      setModerationNotes('');
      setSelectedReport(null);

      // Re-sync live stats and Redis feed from backend
      await loadAdminData(activeKey);
    } catch (err) {
      setActionFeedback({
        type: 'error',
        message: err instanceof Error ? err.message : 'Moderation error.',
      });
    } finally {
      setActionBusyId(null);
    }
  };

  const handleLookupVpaHistory = async (vpa: string) => {
    try {
      const res = await fetch(
        apiUrl(`/api/v1/threat-intelligence/lookup/${encodeURIComponent(vpa)}`)
      );
      if (res.ok) {
        const data = await res.json();
        setVpaHistoryResult(
          `${vpa}: ${data.classification || 'UNKNOWN'} · ${data.community_report_count ?? 0} report(s)`
        );
      }
    } catch {
      setVpaHistoryResult(`Could not fetch report history for ${vpa}.`);
    }
  };

  const handleAddBlacklistEntry = (e: React.FormEvent) => {
    e.preventDefault();
    if (!newBlacklistVpa.trim() || !newBlacklistReason.trim()) return;
    const entry: BlacklistEntry = {
      vpa: newBlacklistVpa.trim().toLowerCase(),
      reason: newBlacklistReason.trim(),
      status: 'LOCAL_ADMIN_QUEUE',
      addedAt: new Date().toLocaleString(),
      source: 'admin_manual_review',
    };
    setBlacklist((prev) => [entry, ...prev]);
    pushAudit('BLACKLIST_ADD_REQUEST', entry.vpa, entry.reason);
    setNewBlacklistVpa('');
    setNewBlacklistReason('');
  };

  const filteredBlacklist = blacklist.filter((b) => {
    const q = blacklistSearch.trim().toLowerCase();
    if (!q) return true;
    return `${b.vpa} ${b.reason} ${b.source}`.toLowerCase().includes(q);
  });

  return (
    <div className="bg-white text-[#0A0A0A]">
      <section className="blue-wash border-b border-[#E4E4E7]">
        <div className="mx-auto max-w-[1280px] px-5 py-10 sm:px-8 sm:py-12">
          <div className="flex flex-wrap items-end justify-between gap-4">
            <div>
              <p className="inline-flex items-center gap-2 font-mono text-[11px] font-medium uppercase tracking-[0.14em] text-[#52525B]">
                {authenticated && (
                  <span className="h-2 w-2 animate-pulse rounded-full bg-emerald-500" />
                )}
                <span>
                  {authenticated
                    ? `Authenticated as ${adminSession?.moderatorId} · Live Sync`
                    : 'Restricted Console'}
                </span>
              </p>
              <h1 className="mt-2 text-[clamp(2rem,3.5vw,3rem)] font-bold leading-[1.08] tracking-[-0.03em] text-[#0A0A0A]">
                Admin Threat Control Panel
              </h1>
            </div>

            {authenticated && (
              <div className="flex items-center gap-2.5">
                {lastSyncedAt && (
                  <span className="font-mono text-[11px] text-[#71717A]">
                    Synced {lastSyncedAt}
                  </span>
                )}
                <button
                  type="button"
                  disabled={syncing}
                  onClick={() => adminSession && void loadAdminData(adminSession.apiKey)}
                  className="btn-secondary !px-3.5 !py-2 !text-[12px]"
                >
                  <RefreshCw size={13} className={syncing ? 'animate-spin' : ''} />
                  <span>{syncing ? 'Syncing...' : 'Refresh Live'}</span>
                </button>
                <button
                  type="button"
                  onClick={() => {
                    onAdminLoggedOut();
                    setModeratorKey('');
                  }}
                  className="btn-secondary !px-3.5 !py-2 !text-[12px]"
                >
                  Lock Session
                </button>
              </div>
            )}
          </div>

          {authenticated && (
            <div className="mt-8 flex flex-wrap items-center gap-8 border-t border-black/10 pt-6 sm:gap-12">
              {[
                { label: 'Total Reports', val: stats.total_reports ?? pendingReports.length },
                { label: 'Pending Queue', val: pendingReports.length },
                { label: 'Verified', val: stats.verified_reports ?? blacklist.length },
                { label: 'Rejected', val: stats.rejected_reports ?? 0 },
                { label: 'Blacklisted VPAs', val: stats.blacklisted_vpas ?? blacklist.length },
                { label: 'Analyzed', val: stats.total_transactions ?? 'Live DB' },
              ].map((m) => (
                <div key={m.label}>
                  <div className="text-[32px] font-bold leading-none tracking-[-0.03em] tabular-nums text-[#0A0A0A] sm:text-[38px]">
                    {m.val}
                  </div>
                  <div className="mt-1 font-mono text-[10px] uppercase tracking-wider text-[#52525B]">
                    {m.label}
                  </div>
                </div>
              ))}
            </div>
          )}
        </div>
      </section>

      <main className="mx-auto max-w-[1280px] space-y-12 px-5 py-10 sm:px-8 sm:py-12">
        {!authenticated ? (
          <CornerBrackets
            size="sm"
            className="mx-auto max-w-lg panel-outline bg-[#FAFAFA] p-7 sm:p-8"
          >
            <div className="flex items-center gap-2 font-mono text-[11px] font-medium uppercase tracking-[0.12em] text-[#71717A]">
              <Lock size={14} />
              <span>Backend RBAC Verification Required</span>
            </div>
            <h2 className="mt-2 text-[26px] font-bold tracking-[-0.02em] text-[#0A0A0A]">
              Moderator &amp; Admin Sign-In
            </h2>
            <p className="mt-2 text-[13px] leading-[1.6] text-[#52525B]">
              Admin operations are enforced by the FastAPI backend (`verify_moderator_key` via
              `X-API-Key`). Frontend views never grant access without backend verification.
            </p>

            <form onSubmit={handleAdminLogin} className="mt-6 space-y-4">
              <div>
                <label htmlFor="adm-id" className="mb-1.5 block text-[12px] font-semibold text-[#0A0A0A]">
                  Moderator Identity
                </label>
                <input
                  id="adm-id"
                  type="text"
                  value={moderatorId}
                  onChange={(e) => setModeratorId(e.target.value)}
                  className="input-minimal font-mono"
                />
              </div>
              <div>
                <label htmlFor="adm-key" className="mb-1.5 block text-[12px] font-semibold text-[#0A0A0A]">
                  Moderator API Key (`MODERATOR_API_KEY`)
                </label>
                <input
                  id="adm-key"
                  type="password"
                  required
                  value={moderatorKey}
                  onChange={(e) => setModeratorKey(e.target.value)}
                  placeholder="Enter X-API-Key"
                  className="input-minimal font-mono"
                />
              </div>

              {authError && (
                <div className="border border-red-200 bg-red-50 px-3 py-2 text-[12px] text-red-700">
                  {authError}
                </div>
              )}

              <button
                type="submit"
                disabled={authLoading}
                className="btn-primary w-full justify-center"
              >
                <KeyRound size={15} />
                <span>{authLoading ? 'Verifying with Backend...' : 'Authenticate Admin Session'}</span>
              </button>
            </form>
          </CornerBrackets>
        ) : (
          <motion.div
            initial={{ opacity: 0, y: 10 }}
            animate={{ opacity: 1, y: 0 }}
            className="space-y-12"
          >
            {/* 2. Report Management */}
            <section className="space-y-4">
              <div className="flex flex-wrap items-center justify-between gap-3">
                <h2 className="text-[22px] font-bold tracking-[-0.02em] text-[#0A0A0A]">
                  Pending Report Management
                </h2>
                <input
                  type="text"
                  value={moderationNotes}
                  onChange={(e) => setModerationNotes(e.target.value)}
                  placeholder="Moderation note / reason (optional)..."
                  className="input-minimal max-w-xs text-[12px]"
                />
              </div>

              {actionFeedback && (
                <div
                  className={`rounded-xl border px-4 py-3 text-[12px] font-medium ${
                    actionFeedback.type === 'error'
                      ? 'border-red-200 bg-red-50 text-red-700'
                      : 'border-emerald-200 bg-emerald-50 text-emerald-800'
                  }`}
                >
                  {actionFeedback.message}
                </div>
              )}

              <div className="overflow-x-auto rounded-2xl border border-[#E4E4E7] bg-white">
                <table className="w-full text-left text-[13px]">
                  <thead>
                    <tr className="border-b border-[#E4E4E7] bg-[#FAFAFA] font-mono text-[11px] uppercase tracking-wider text-[#71717A]">
                      <th className="px-4 py-3">Report ID</th>
                      <th className="px-4 py-3">Suspicious VPA</th>
                      <th className="px-4 py-3">Scam Category</th>
                      <th className="px-4 py-3">Submitted</th>
                      <th className="px-4 py-3">Submitted By</th>
                      <th className="px-4 py-3">Status</th>
                      <th className="px-4 py-3">Actions</th>
                    </tr>
                  </thead>
                  <tbody className="divide-y divide-[#E4E4E7]">
                    {pendingReports.length === 0 ? (
                      <tr>
                        <td colSpan={7} className="py-10 text-center text-[13px] text-[#71717A]">
                          No pending reports in moderation queue.
                        </td>
                      </tr>
                    ) : (
                      pendingReports.map((r) => (
                        <tr key={r.id} className="transition-colors hover:bg-[#FAFAFA]">
                          <td className="px-4 py-3 font-mono font-semibold">RPT-{r.id}</td>
                          <td className="px-4 py-3 font-mono">{r.vpa}</td>
                          <td className="px-4 py-3">{r.scam_category}</td>
                          <td className="px-4 py-3 text-[#71717A]">
                            {new Date(r.created_at).toLocaleDateString()}
                          </td>
                          <td className="px-4 py-3 font-mono text-[#71717A]">
                            {r.reporter_handle || 'anonymous'}
                          </td>
                          <td className="px-4 py-3 font-mono text-[11px] font-semibold">
                            {r.moderation_status}
                          </td>
                          <td className="px-4 py-3">
                            <div className="flex flex-wrap gap-1.5">
                              <button
                                type="button"
                                onClick={() => setSelectedReport(r)}
                                className="inline-flex items-center gap-1 rounded-full border border-[#D4D4D8] bg-white px-2.5 py-1 text-[11px] font-medium text-[#0A0A0A] hover:border-[#0A0A0A] cursor-pointer"
                              >
                                <Eye size={12} /> View
                              </button>
                              <button
                                type="button"
                                disabled={actionBusyId === r.id}
                                onClick={() => void handleModerate(r, 'APPROVE')}
                                className="inline-flex items-center gap-1 rounded-full border border-emerald-200 bg-emerald-50 px-2.5 py-1 text-[11px] font-semibold text-emerald-700 hover:bg-emerald-100 disabled:opacity-50 cursor-pointer"
                              >
                                <CheckCircle2 size={12} /> Approve
                              </button>
                              <button
                                type="button"
                                disabled={actionBusyId === r.id}
                                onClick={() => void handleModerate(r, 'REJECT')}
                                className="inline-flex items-center gap-1 rounded-full border border-red-200 bg-red-50 px-2.5 py-1 text-[11px] font-semibold text-red-700 hover:bg-red-100 disabled:opacity-50 cursor-pointer"
                              >
                                <XCircle size={12} /> Reject
                              </button>
                              <button
                                type="button"
                                disabled={actionBusyId === r.id}
                                onClick={() => void handleModerate(r, 'NEEDS_REVIEW')}
                                className="rounded-full border border-amber-200 bg-amber-50 px-2.5 py-1 text-[11px] font-semibold text-amber-800 hover:bg-amber-100 disabled:opacity-50 cursor-pointer"
                              >
                                Request Info
                              </button>
                            </div>
                          </td>
                        </tr>
                      ))
                    )}
                  </tbody>
                </table>
              </div>
            </section>

            {/* 3. VPA Blacklist Management */}
            <section className="grid grid-cols-1 gap-8 border-t border-[#E4E4E7] pt-10 lg:grid-cols-12">
              <div className="space-y-4 lg:col-span-8">
                <div className="flex flex-wrap items-center justify-between gap-3">
                  <h2 className="text-[22px] font-bold tracking-[-0.02em] text-[#0A0A0A]">
                    VPA Blacklist Management
                  </h2>
                  <div className="relative">
                    <Search
                      size={14}
                      className="pointer-events-none absolute left-3 top-1/2 -translate-y-1/2 text-[#71717A]"
                    />
                    <input
                      type="text"
                      value={blacklistSearch}
                      onChange={(e) => setBlacklistSearch(e.target.value)}
                      placeholder="Filter blacklist..."
                      style={{ paddingLeft: '2.25rem' }}
                      className="input-minimal text-[12px]"
                    />
                  </div>
                </div>

                {vpaHistoryResult && (
                  <div className="rounded-xl border border-[#0A0A0A] bg-[#FAFAFA] px-3.5 py-2.5 font-mono text-[12px]">
                    {vpaHistoryResult}
                  </div>
                )}

                <div className="overflow-x-auto rounded-2xl border border-[#E4E4E7] bg-white">
                  <table className="w-full text-left text-[12px]">
                    <thead>
                      <tr className="border-b border-[#E4E4E7] bg-[#FAFAFA] font-mono text-[11px] uppercase text-[#71717A]">
                        <th className="px-4 py-2.5">VPA</th>
                        <th className="px-4 py-2.5">Reason</th>
                        <th className="px-4 py-2.5">Status</th>
                        <th className="px-4 py-2.5">Date Added</th>
                        <th className="px-4 py-2.5">Source</th>
                        <th className="px-4 py-2.5">History</th>
                      </tr>
                    </thead>
                    <tbody className="divide-y divide-[#E4E4E7]">
                      {filteredBlacklist.length === 0 ? (
                        <tr>
                          <td colSpan={6} className="py-6 text-center text-[#71717A]">
                            No blacklisted VPAs loaded.
                          </td>
                        </tr>
                      ) : (
                        filteredBlacklist.map((b) => (
                          <tr key={`${b.vpa}-${b.addedAt}`} className="hover:bg-[#FAFAFA]">
                            <td className="px-4 py-2.5 font-mono font-semibold text-[#0A0A0A]">
                              {b.vpa}
                            </td>
                            <td className="px-4 py-2.5 text-[#52525B]">{b.reason}</td>
                            <td className="px-4 py-2.5 font-mono text-[11px]">{b.status}</td>
                            <td className="px-4 py-2.5 text-[#71717A]">{b.addedAt}</td>
                            <td className="px-4 py-2.5 font-mono text-[#71717A]">{b.source}</td>
                            <td className="px-4 py-2.5">
                              <button
                                type="button"
                                onClick={() => void handleLookupVpaHistory(b.vpa)}
                                className="font-semibold text-[#0A0A0A] underline underline-offset-4 cursor-pointer"
                              >
                                Lookup
                              </button>
                            </td>
                          </tr>
                        ))
                      )}
                    </tbody>
                  </table>
                </div>
              </div>

              <CornerBrackets
                size="sm"
                className="panel-outline bg-[#FAFAFA] p-6 space-y-3.5 lg:col-span-4 self-start"
              >
                <form onSubmit={handleAddBlacklistEntry} className="space-y-3.5">
                  <h3 className="text-[18px] font-bold tracking-[-0.01em] text-[#0A0A0A]">
                    Add Verified Suspicious VPA
                  </h3>
                  <p className="text-[12px] text-[#52525B]">
                    Requires a documented justification for audit logs.
                  </p>
                  <input
                    type="text"
                    required
                    value={newBlacklistVpa}
                    onChange={(e) => setNewBlacklistVpa(e.target.value)}
                    placeholder="scammer@okaxis"
                    className="input-minimal font-mono text-[12px]"
                  />
                  <textarea
                    rows={2}
                    required
                    value={newBlacklistReason}
                    onChange={(e) => setNewBlacklistReason(e.target.value)}
                    placeholder="Documented reason (e.g. Verified 1930 complaint UTR match)..."
                    className="input-minimal text-[12px]"
                  />
                  <button type="submit" className="btn-primary w-full justify-center !text-[12px]">
                    Log &amp; Queue Blacklist Addition
                  </button>
                </form>
              </CornerBrackets>
            </section>

            {/* 4. Transaction Monitoring & 5. Model Monitoring */}
            <section className="grid grid-cols-1 gap-8 border-t border-[#E4E4E7] pt-10 lg:grid-cols-12">
              <div className="space-y-3 lg:col-span-7">
                <h2 className="text-[22px] font-bold tracking-[-0.02em] text-[#0A0A0A]">
                  Transaction Monitoring (Masked)
                </h2>
                <div className="divide-y divide-[#E4E4E7] rounded-2xl border border-[#E4E4E7] bg-white text-[12px]">
                  {[
                    {
                      vpa: maskVpa('besc0m.billdesk@okaxis'),
                      score: '91/100',
                      tier: 'HIGH',
                      indicators: 'HIGH_BRAND_SIMILARITY, UNTRUSTED_COLLECT',
                    },
                    {
                      vpa: maskVpa('quickstay@okhdfcbank'),
                      score: '54/100',
                      tier: 'MEDIUM',
                      indicators: 'NEW_RECEIVER, BROWSER_INTENT',
                    },
                  ].map((tx) => (
                    <div
                      key={tx.vpa}
                      className="flex flex-wrap items-center justify-between gap-2 px-4 py-3.5"
                    >
                      <div>
                        <span className="font-mono font-semibold text-[#0A0A0A]">{tx.vpa}</span>{' '}
                        <span className="text-[#71717A]">(Demo Sample)</span>
                        <div className="mt-0.5 font-mono text-[11px] text-[#71717A]">
                          {tx.indicators}
                        </div>
                      </div>
                      <span className="font-mono font-semibold text-[#0A0A0A]">
                        {tx.score} · {tx.tier}
                      </span>
                    </div>
                  ))}
                </div>
              </div>

              <CornerBrackets
                size="sm"
                className="blue-wash p-6 space-y-3 lg:col-span-5"
              >
                <div className="flex items-center justify-between">
                  <h2 className="text-[20px] font-bold tracking-[-0.02em] text-[#0A0A0A]">
                    Model &amp; Service Monitoring
                  </h2>
                  <span
                    className={`h-2.5 w-2.5 rounded-full ${
                      healthData?.status === 'healthy' ? 'bg-emerald-500' : 'bg-amber-500'
                    }`}
                  />
                </div>
                <div className="divide-y divide-black/10 text-[12px]">
                  <div className="flex justify-between py-2.5">
                    <span className="text-[#52525B]">Overall Health</span>
                    <span className="font-mono font-semibold text-[#0A0A0A]">
                      {healthData?.status || 'Checking...'}
                    </span>
                  </div>
                  <div className="flex justify-between py-2.5">
                    <span className="text-[#52525B]">Model Version</span>
                    <span className="font-mono text-[#0A0A0A]">
                      {healthData?.dependencies?.ml_model?.metadata?.model_version || 'Unavailable'}
                    </span>
                  </div>
                  <div className="flex justify-between py-2.5">
                    <span className="text-[#52525B]">ONNX Features / Threshold</span>
                    <span className="font-mono text-[#0A0A0A]">
                      {healthData?.dependencies?.ml_model?.metadata?.n_features ?? '—'} features ·{' '}
                      {healthData?.dependencies?.ml_model?.metadata?.decision_threshold ?? '—'}
                    </span>
                  </div>
                  <div className="flex justify-between py-2.5">
                    <span className="text-[#52525B]">Supabase / Upstash Redis</span>
                    <span className="font-mono text-[#0A0A0A]">
                      {healthData?.dependencies?.database?.detail || '—'} /{' '}
                      {healthData?.dependencies?.redis?.detail || '—'}
                    </span>
                  </div>
                  <div className="flex justify-between py-2.5">
                    <span className="text-[#52525B]">SHAP Worker</span>
                    <span className="font-mono text-[#0A0A0A]">
                      {healthData?.dependencies?.shap?.detail || '—'}
                    </span>
                  </div>
                </div>
              </CornerBrackets>
            </section>

            {/* 6. Audit Logs */}
            <section className="border-t border-[#E4E4E7] pt-10">
              <h2 className="text-[22px] font-bold tracking-[-0.02em] text-[#0A0A0A]">
                Administrative Audit Logs (Session)
              </h2>
              <div className="mt-4 divide-y divide-[#E4E4E7] rounded-2xl border border-[#E4E4E7] bg-white text-[12px]">
                {auditLogs.length === 0 ? (
                  <div className="px-4 py-6 text-center text-[#71717A]">
                    No administrative actions recorded in this session yet.
                  </div>
                ) : (
                  auditLogs.map((log) => (
                    <div
                      key={log.id}
                      className="flex flex-wrap items-center justify-between gap-2 px-4 py-3"
                    >
                      <div>
                        <span className="font-mono font-semibold text-[#0A0A0A]">{log.action}</span>{' '}
                        <span className="font-mono text-[#52525B]">→ {log.target}</span>
                        <div className="mt-0.5 text-[#71717A]">
                          Actor: {log.actor} · Reason: {log.reason}
                        </div>
                      </div>
                      <span className="font-mono text-[11px] text-[#71717A]">{log.timestamp}</span>
                    </div>
                  ))
                )}
              </div>
            </section>
          </motion.div>
        )}

        {/* Report Detail Modal */}
        {selectedReport && (
          <div
            className="fixed inset-0 z-50 flex items-center justify-center bg-[#0A0A0A]/50 p-4 backdrop-blur-[2px]"
            role="dialog"
            aria-modal="true"
          >
            <CornerBrackets
              size="md"
              className="w-full max-w-lg border border-[#0A0A0A] bg-white p-6 shadow-2xl sm:p-8"
            >
              <div className="flex items-start justify-between border-b border-[#E4E4E7] pb-4">
                <div>
                  <div className="font-mono text-[11px] uppercase tracking-[0.08em] text-[#71717A]">
                    RPT-{selectedReport.id} · {selectedReport.moderation_status}
                  </div>
                  <h3 className="mt-1 font-mono text-[18px] font-bold text-[#0A0A0A]">
                    {selectedReport.vpa}
                  </h3>
                </div>
                <button
                  type="button"
                  onClick={() => setSelectedReport(null)}
                  aria-label="Close report detail"
                  className="p-1 text-[#71717A] hover:text-[#0A0A0A] cursor-pointer"
                >
                  <X size={18} />
                </button>
              </div>
              <p className="mt-4 text-[13px] leading-[1.6] text-[#52525B]">
                {selectedReport.description}
              </p>
              <div className="mt-4 flex items-center gap-2 text-[12px] text-[#71717A]">
                <ShieldAlert size={14} />
                <span>
                  Votes: {selectedReport.suspicious_votes} suspicious /{' '}
                  {selectedReport.legitimate_votes} legitimate
                </span>
              </div>
            </CornerBrackets>
          </div>
        )}
      </main>
    </div>
  );
}
