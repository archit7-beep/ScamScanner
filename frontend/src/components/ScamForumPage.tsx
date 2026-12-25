import React, { useEffect, useMemo, useState } from 'react';
import { AnimatePresence, motion } from 'framer-motion';
import {
  ArrowBigUp,
  CheckCircle2,
  ChevronLeft,
  ChevronRight,
  Eye,
  Flag,
  MessageSquare,
  Repeat2,
  Search,
  Send,
  ShieldAlert,
  Upload,
} from 'lucide-react';
import { apiUrl } from '../lib/api.ts';
import { formatINR } from '../types.ts';
import { CornerBrackets } from './CornerBrackets.tsx';

interface ScamForumPageProps {
  onGoHome: () => void;
  onCheckVpa: (vpa: string) => void;
}

type VerificationStatus = 'PENDING' | 'UNDER REVIEW' | 'VERIFIED' | 'REJECTED';

const SCAM_CATEGORIES = [
  'Digital Arrest',
  'QR Code Fraud',
  'Fake Electricity Bill',
  'KYC Update Scam',
  'Task Scam',
  'Investment Scam',
  'Other',
] as const;

interface ForumReportItem {
  id: number;
  refId: string;
  vpa: string;
  category: string;
  description: string;
  createdAt: string;
  votes: number;
  status: VerificationStatus;
  amount?: number | null;
  utr?: string | null;
  evidenceName?: string | null;
  evidenceImageUrl?: string | null;
  additionalNotes: string[];
  flaggedAbusive?: boolean;
  isDemo?: boolean;
}

const DEMO_REPORTS: ForumReportItem[] = [
  {
    id: 9001,
    refId: 'DEMO-9001',
    vpa: 'besc0m.billdesk@okaxis',
    category: 'Fake Electricity Bill',
    description:
      'Demo record: Urgent SMS threatening same-night power disconnection with lookalike utility VPA.',
    createdAt: '2026-12-24T14:20:00Z',
    votes: 14,
    status: 'UNDER REVIEW',
    amount: 14500,
    utr: '********4720',
    additionalNotes: ['Lookalike "0" for "o" in BESCOM handle.'],
    isDemo: true,
  },
  {
    id: 9002,
    refId: 'DEMO-9002',
    vpa: 'cbi.cyberescrow@ybl',
    category: 'Digital Arrest',
    description:
      'Demo record: Video-call impersonation claiming parcel seizure and demanding escrow verification.',
    createdAt: '2026-12-24T11:05:00Z',
    votes: 9,
    status: 'PENDING',
    amount: 48000,
    additionalNotes: [],
    isDemo: true,
  },
  {
    id: 9003,
    refId: 'DEMO-9003',
    vpa: 'refund.claim-desk@paytm',
    category: 'QR Code Fraud',
    description:
      'Demo record: Marketplace buyer sent QR claiming instant refund; scanning triggered debit prompt.',
    createdAt: '2026-12-23T18:30:00Z',
    votes: 6,
    status: 'PENDING',
    amount: 5500,
    additionalNotes: [],
    isDemo: true,
  },
];

function mapBackendStatus(rawStatus: string | undefined, verified: boolean | undefined): VerificationStatus {
  if (verified) return 'VERIFIED';
  const s = String(rawStatus || '').toUpperCase();
  if (s === 'REJECTED') return 'REJECTED';
  if (s === 'UNDER_REVIEW' || s === 'UNDER REVIEW' || s === 'NEEDS_REVIEW') return 'UNDER REVIEW';
  if (s === 'APPROVED' || s === 'VERIFIED') return 'VERIFIED';
  return 'PENDING';
}

export function ScamForumPage({ onGoHome, onCheckVpa }: ScamForumPageProps) {
  const [reports, setReports] = useState<ForumReportItem[]>(DEMO_REPORTS);
  const [loadingFeed, setLoadingFeed] = useState(true);
  const [feedNotice, setFeedNotice] = useState<string | null>(null);

  // Search & Filtering
  const [searchQuery, setSearchQuery] = useState('');
  const [categoryFilter, setCategoryFilter] = useState<string>('ALL');
  const [statusFilter, setStatusFilter] = useState<string>('ALL');
  const [sortBy, setSortBy] = useState<'newest' | 'most_reported'>('newest');

  // Submit Report Form
  const [vpaInput, setVpaInput] = useState('');
  const [categoryInput, setCategoryInput] = useState<string>(SCAM_CATEGORIES[0]);
  const [descInput, setDescInput] = useState('');
  const [amountInput, setAmountInput] = useState('');
  const [paymentDateInput, setPaymentDateInput] = useState('');
  const [utrInput, setUtrInput] = useState('');
  const [evidenceName, setEvidenceName] = useState<string | null>(null);
  const [evidencePreviewUrl, setEvidencePreviewUrl] = useState<string | null>(null);
  const [submitting, setSubmitting] = useState(false);
  const [submitError, setSubmitError] = useState<string | null>(null);
  const [submitSuccess, setSubmitSuccess] = useState<string | null>(null);

  // Selected Report Detail & Community Verification
  const [selectedReport, setSelectedReport] = useState<ForumReportItem | null>(null);
  const [vpaIntel, setVpaIntel] = useState<{
    report_count?: number;
    verified?: boolean;
    classification?: string;
    risk_indicators?: string[];
  } | null>(null);
  const [extraNote, setExtraNote] = useState('');
  const [votedIds, setVotedIds] = useState<number[]>([]);
  const [composerOpen, setComposerOpen] = useState(false);
  const [expandedComments, setExpandedComments] = useState<number[]>([]);
  const [inlineCommentDrafts, setInlineCommentDrafts] = useState<Record<number, string>>({});

  useEffect(() => {
    let active = true;
    async function loadReports() {
      setLoadingFeed(true);
      try {
        const res = await fetch(apiUrl('/api/v1/forum/reports?limit=50'));
        if (!res.ok) throw new Error(`HTTP ${res.status}`);
        const data = await res.json();
        if (!active || !Array.isArray(data)) return;
        const liveItems: ForumReportItem[] = data.map((r: any) => ({
          id: Number(r.id),
          refId: `RPT-${r.id}`,
          vpa: String(r.vpa || ''),
          category: String(r.category || 'Other'),
          description: String(r.description || ''),
          createdAt: String(r.created_at || new Date().toISOString()),
          votes: Number(r.upvotes ?? 1),
          status: mapBackendStatus(r.status, r.verified),
          amount: r.amount ?? null,
          utr: r.utr ?? null,
          additionalNotes: [],
          isDemo: false,
        }));
        setReports(liveItems.length > 0 ? [...liveItems, ...DEMO_REPORTS] : DEMO_REPORTS);
      } catch {
        if (active) {
          setFeedNotice('Showing local demo records because live forum records could not be loaded.');
        }
      } finally {
        if (active) setLoadingFeed(false);
      }
    }
    void loadReports();
    return () => {
      active = false;
    };
  }, []);

  const stats = useMemo(() => {
    const total = reports.length;
    const verified = reports.filter((r) => r.status === 'VERIFIED').length;
    const underReview = reports.filter(
      (r) => r.status === 'UNDER REVIEW' || r.status === 'PENDING'
    ).length;
    const uniqueVpas = new Set(reports.map((r) => r.vpa.toLowerCase())).size;
    return { total, verified, underReview, uniqueVpas };
  }, [reports]);

  const filteredReports = useMemo(() => {
    const q = searchQuery.trim().toLowerCase();
    return reports
      .filter((r) => {
        if (categoryFilter !== 'ALL' && r.category !== categoryFilter) return false;
        if (statusFilter !== 'ALL' && r.status !== statusFilter) return false;
        if (q) {
          const hay = `${r.vpa} ${r.category} ${r.description} ${r.refId}`.toLowerCase();
          if (!hay.includes(q)) return false;
        }
        return true;
      })
      .sort((a, b) => {
        if (sortBy === 'most_reported') return b.votes - a.votes;
        return new Date(b.createdAt).getTime() - new Date(a.createdAt).getTime();
      });
  }, [reports, searchQuery, categoryFilter, statusFilter, sortBy]);

  const handleSubmitReport = async (e: React.FormEvent) => {
    e.preventDefault();
    setSubmitError(null);
    setSubmitSuccess(null);

    const cleanVpa = vpaInput.trim().toLowerCase();
    if (!/^[a-zA-Z0-9._-]{2,64}@[a-zA-Z0-9]{2,32}$/.test(cleanVpa)) {
      setSubmitError('Enter a valid UPI ID (e.g. suspect@okaxis).');
      return;
    }
    if (descInput.trim().length < 5) {
      setSubmitError('Please provide an incident description (at least 5 characters).');
      return;
    }

    const parsedAmount = amountInput ? Number(amountInput) : undefined;
    const fullDescription = [
      descInput.trim(),
      paymentDateInput ? `Payment Date: ${paymentDateInput}` : null,
      evidenceName ? `Evidence File: ${evidenceName}` : null,
    ]
      .filter(Boolean)
      .join(' | ');

    setSubmitting(true);
    try {
      const res = await fetch(apiUrl('/api/v1/forum/reports'), {
        method: 'POST',
        headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify({
          vpa: cleanVpa,
          category: categoryInput,
          description: fullDescription,
          reporter_handle: 'community_user',
          utr: utrInput.trim() || undefined,
          amount: parsedAmount && parsedAmount > 0 ? parsedAmount : undefined,
        }),
      });
      const data = await res.json().catch(() => ({}));
      if (!res.ok) {
        throw new Error(data.detail || `Failed to submit report (HTTP ${res.status})`);
      }

      const created: ForumReportItem = {
        id: Number(data.id),
        refId: `RPT-${data.id}`,
        vpa: String(data.vpa || cleanVpa),
        category: String(data.category || categoryInput),
        description: String(data.description || fullDescription),
        createdAt: String(data.created_at || new Date().toISOString()),
        votes: Number(data.upvotes ?? 1),
        status: mapBackendStatus(data.status, data.verified),
        amount: data.amount ?? parsedAmount ?? null,
        utr: data.utr ?? (utrInput.trim() || null),
        evidenceName,
        evidenceImageUrl: evidencePreviewUrl,
        additionalNotes: [],
        isDemo: false,
      };
      setReports((prev) => [created, ...prev]);
      setSubmitSuccess(
        `Report ${created.refId} submitted with status PENDING. Community reports require moderator review before blacklisting.`
      );
      setVpaInput('');
      setDescInput('');
      setAmountInput('');
      setPaymentDateInput('');
      setUtrInput('');
      setEvidenceName(null);
      setEvidencePreviewUrl(null);
    } catch (err) {
      setSubmitError(err instanceof Error ? err.message : 'Unable to submit report.');
    } finally {
      setSubmitting(false);
    }
  };

  const handleOpenDetails = async (item: ForumReportItem) => {
    setSelectedReport(item);
    setVpaIntel(null);
    try {
      const res = await fetch(
        apiUrl(`/api/v1/forum/reputation/${encodeURIComponent(item.vpa)}`)
      );
      if (res.ok) {
        const data = await res.json();
        setVpaIntel(data);
      }
    } catch {
      // Graceful fallback
    }
  };

  const handleUpvote = async (item: ForumReportItem) => {
    if (votedIds.includes(item.id)) return;
    setVotedIds((prev) => [...prev, item.id]);
    setReports((prev) =>
      prev.map((r) => (r.id === item.id ? { ...r, votes: r.votes + 1 } : r))
    );
    if (selectedReport?.id === item.id) {
      setSelectedReport({ ...selectedReport, votes: selectedReport.votes + 1 });
    }
    if (!item.isDemo) {
      try {
        await fetch(apiUrl(`/api/v1/forum/reports/${item.id}/vote`), {
          method: 'POST',
          headers: { 'Content-Type': 'application/json' },
          body: JSON.stringify({ voter_id: 'web_community_user', vote_type: 'SUSPICIOUS' }),
        });
      } catch {
        // Ignore network errors on demo/offline
      }
    }
  };

  const handleAddNote = (e: React.FormEvent) => {
    e.preventDefault();
    if (!selectedReport || !extraNote.trim()) return;
    const note = extraNote.trim();
    setReports((prev) =>
      prev.map((r) =>
        r.id === selectedReport.id
          ? { ...r, additionalNotes: [...r.additionalNotes, note] }
          : r
      )
    );
    setSelectedReport({
      ...selectedReport,
      additionalNotes: [...selectedReport.additionalNotes, note],
    });
    setExtraNote('');
  };

  const handleFlagAbusive = (item: ForumReportItem) => {
    setReports((prev) =>
      prev.map((r) => (r.id === item.id ? { ...r, flaggedAbusive: true } : r))
    );
    if (selectedReport?.id === item.id) {
      setSelectedReport({ ...selectedReport, flaggedAbusive: true });
    }
  };

  const toggleComments = (id: number) => {
    setExpandedComments((prev) =>
      prev.includes(id) ? prev.filter((x) => x !== id) : [...prev, id]
    );
  };

  const handleInlineComment = (e: React.FormEvent, item: ForumReportItem) => {
    e.preventDefault();
    const text = (inlineCommentDrafts[item.id] || '').trim();
    if (!text) return;
    setReports((prev) =>
      prev.map((r) =>
        r.id === item.id ? { ...r, additionalNotes: [...r.additionalNotes, text] } : r
      )
    );
    if (selectedReport?.id === item.id) {
      setSelectedReport({
        ...selectedReport,
        additionalNotes: [...selectedReport.additionalNotes, text],
      });
    }
    setInlineCommentDrafts((prev) => ({ ...prev, [item.id]: '' }));
  };

  return (
    <div className="bg-white text-[#0A0A0A]">
      {/* 1. Forum Introduction + Clean Inline Telemetry Strip */}
      <section className="blue-wash border-b border-[#E4E4E7]">
        <div className="mx-auto max-w-[1280px] px-5 py-10 sm:px-8 sm:py-14">
          <div className="flex flex-col gap-10">
            <div>
              <p className="font-mono text-[11px] font-medium uppercase tracking-[0.14em] text-[#52525B]">
                Crowdsourced Threat Reporting
              </p>
              <h1 className="mt-2.5 text-[clamp(2.1rem,3.8vw,3.25rem)] font-bold leading-[1.08] tracking-[-0.03em] text-[#0A0A0A]">
                Community Scam Intelligence
              </h1>
              <p className="mt-3 max-w-xl text-[14px] leading-[1.65] text-[#52525B]">
                Discuss emerging UPI fraud patterns, upvote verified sightings, and submit
                suspicious VPAs for moderator review.
              </p>
            </div>

            {/* Right-Aligned Oversized Inline Telemetry (No Grid Lines) */}
            <div className="flex flex-wrap items-center justify-end gap-8 pt-2 sm:gap-12">
              <div className="text-right">
                <div className="text-[40px] font-bold leading-none tracking-[-0.04em] tabular-nums text-[#0A0A0A] sm:text-[48px]">
                  {stats.total}
                </div>
                <div className="mt-1.5 font-mono text-[11px] uppercase tracking-wider text-[#52525B]">
                  Reports
                </div>
              </div>
              <div className="text-right">
                <div className="text-[40px] font-bold leading-none tracking-[-0.04em] tabular-nums text-emerald-700 sm:text-[48px]">
                  {stats.verified}
                </div>
                <div className="mt-1.5 font-mono text-[11px] uppercase tracking-wider text-[#52525B]">
                  Verified
                </div>
              </div>
              <div className="text-right">
                <div className="text-[40px] font-bold leading-none tracking-[-0.04em] tabular-nums text-[#2563EB] sm:text-[48px]">
                  {stats.underReview}
                </div>
                <div className="mt-1.5 font-mono text-[11px] uppercase tracking-wider text-[#52525B]">
                  In Review
                </div>
              </div>
              <div className="text-right">
                <div className="text-[40px] font-bold leading-none tracking-[-0.04em] tabular-nums text-[#0A0A0A] sm:text-[48px]">
                  {stats.uniqueVpas}
                </div>
                <div className="mt-1.5 font-mono text-[11px] uppercase tracking-wider text-[#52525B]">
                  Unique VPAs
                </div>
              </div>
            </div>
          </div>
        </div>
      </section>

      <main className="mx-auto max-w-[1280px] px-5 py-8 sm:px-8 sm:py-10">
        <div className="flex flex-col gap-6 lg:flex-row lg:items-start">
          {/* Main Feed: X (Twitter) / Reddit Hybrid Stream */}
          <div className="min-w-0 flex-1 space-y-5">
            {/* Search, Filter & Right-Drawer Toggle */}
            <div className="flex flex-wrap items-center gap-2.5">
              <div className="relative min-w-[220px] flex-1">
                <Search
                  size={15}
                  className="pointer-events-none absolute left-3 top-1/2 -translate-y-1/2 text-[#71717A]"
                />
                <input
                  type="text"
                  value={searchQuery}
                  onChange={(e) => setSearchQuery(e.target.value)}
                  placeholder="Search UPI ID or keyword..."
                  style={{ paddingLeft: '2.25rem' }}
                  className="input-minimal"
                />
              </div>
              <select
                aria-label="Filter by scam category"
                value={categoryFilter}
                onChange={(e) => setCategoryFilter(e.target.value)}
                className="input-minimal !w-auto"
              >
                <option value="ALL">All Categories</option>
                {SCAM_CATEGORIES.map((c) => (
                  <option key={c} value={c}>
                    {c}
                  </option>
                ))}
              </select>
              <select
                aria-label="Filter by verification status"
                value={statusFilter}
                onChange={(e) => setStatusFilter(e.target.value)}
                className="input-minimal !w-auto"
              >
                <option value="ALL">All Status</option>
                <option value="PENDING">PENDING</option>
                <option value="UNDER REVIEW">UNDER REVIEW</option>
                <option value="VERIFIED">VERIFIED</option>
                <option value="REJECTED">REJECTED</option>
              </select>
              <select
                aria-label="Sort reports"
                value={sortBy}
                onChange={(e) => setSortBy(e.target.value as 'newest' | 'most_reported')}
                className="input-minimal !w-auto"
              >
                <option value="newest">Newest</option>
                <option value="most_reported">Top Voted</option>
              </select>

              {!composerOpen && (
                <button
                  type="button"
                  onClick={() => setComposerOpen(true)}
                  className="btn-primary shrink-0"
                >
                  <ChevronLeft size={15} />
                  <span>Submit Report</span>
                </button>
              )}
            </div>

            {feedNotice && (
              <div className="rounded-xl border border-[#E4E4E7] bg-[#FAFAFA] px-4 py-2.5 text-[12px] text-[#52525B]">
                {feedNotice}
              </div>
            )}

            {/* X-Style Thread Detail View OR Feed Stream */}
            {selectedReport ? (
              <motion.div
                initial={{ opacity: 0, y: 10 }}
                animate={{ opacity: 1, y: 0 }}
                className="overflow-hidden rounded-2xl border border-[#E4E4E7] bg-white"
              >
                {/* X Thread Back Bar */}
                <div className="flex items-center justify-between border-b border-[#E4E4E7] px-5 py-3.5">
                  <button
                    type="button"
                    onClick={() => setSelectedReport(null)}
                    className="inline-flex items-center gap-2 text-[14px] font-bold text-[#0A0A0A] hover:text-[#2563EB] cursor-pointer"
                  >
                    <ChevronLeft size={18} />
                    <span>Post</span>
                  </button>
                  <span className="font-mono text-[11px] text-[#71717A]">
                    {selectedReport.refId} · {selectedReport.status}
                  </span>
                </div>

                {/* Expanded X Post */}
                <div className="p-5 sm:p-6">
                  <div className="flex flex-wrap items-center justify-between gap-3">
                    <div className="flex items-center gap-3">
                      <span className="grid h-10 w-10 place-items-center rounded-full bg-[#0A0A0A] font-mono text-[12px] font-bold text-white">
                        {selectedReport.vpa.slice(0, 2).toUpperCase()}
                      </span>
                      <div>
                        <div className="flex items-center gap-1.5 font-mono text-[15px] font-bold text-[#0A0A0A]">
                          <span>{selectedReport.vpa}</span>
                          {selectedReport.status === 'VERIFIED' && (
                            <CheckCircle2 size={15} className="text-emerald-600" />
                          )}
                        </div>
                        <div className="font-mono text-[11px] text-[#71717A]">
                          {selectedReport.category} ·{' '}
                          {new Date(selectedReport.createdAt).toLocaleString()}
                        </div>
                      </div>
                    </div>

                    <button
                      type="button"
                      onClick={() => onCheckVpa(selectedReport.vpa)}
                      className="btn-primary !px-3.5 !py-2 !text-[12px]"
                    >
                      Run Fraud Check
                    </button>
                  </div>

                  <p className="mt-4 text-[16px] leading-[1.65] text-[#0A0A0A]">
                    {selectedReport.description}
                  </p>

                  {selectedReport.evidenceImageUrl && (
                    <div className="mt-4 overflow-hidden rounded-2xl border border-[#E4E4E7] bg-[#FAFAFA]">
                      <img
                        src={selectedReport.evidenceImageUrl}
                        alt="Attached scam evidence"
                        className="max-h-[420px] w-full object-contain"
                      />
                    </div>
                  )}

                  {/* Metadata & Backend Reputation Strip */}
                  <div className="mt-4 flex flex-wrap gap-3 border-y border-[#E4E4E7] py-3 font-mono text-[11px] text-[#52525B]">
                    <span>Votes: {selectedReport.votes}</span>
                    <span>·</span>
                    <span>Comments: {selectedReport.additionalNotes.length}</span>
                    {selectedReport.amount && (
                      <>
                        <span>·</span>
                        <span>Amount: {formatINR(selectedReport.amount)}</span>
                      </>
                    )}
                    <span>·</span>
                    <span>
                      Reputation:{' '}
                      {vpaIntel?.classification ||
                        (selectedReport.isDemo ? 'DEMO_ONLY' : 'PENDING_REVIEW')}
                    </span>
                  </div>

                  {/* X Thread Action Bar */}
                  <div className="mt-3 flex flex-wrap items-center justify-between gap-3 border-b border-[#E4E4E7] pb-3 text-[12px]">
                    <div className="flex items-center gap-4">
                      <button
                        type="button"
                        onClick={() => void handleUpvote(selectedReport)}
                        disabled={votedIds.includes(selectedReport.id)}
                        className="inline-flex items-center gap-1.5 font-semibold text-[#0A0A0A] hover:text-[#2563EB] disabled:opacity-50 cursor-pointer"
                      >
                        <ArrowBigUp size={17} />
                        <span>Upvote ({selectedReport.votes})</span>
                      </button>
                      <button
                        type="button"
                        onClick={() => handleFlagAbusive(selectedReport)}
                        disabled={selectedReport.flaggedAbusive}
                        className="inline-flex items-center gap-1.5 text-[#71717A] hover:text-[#0A0A0A] disabled:opacity-50 cursor-pointer"
                      >
                        <Flag size={13} />
                        <span>
                          {selectedReport.flaggedAbusive ? 'Flagged' : 'Flag Incorrect'}
                        </span>
                      </button>
                    </div>
                    <span className="inline-flex items-center gap-1 text-[11px] text-[#71717A]">
                      <ShieldAlert size={13} /> Moderation required for blacklist
                    </span>
                  </div>

                  {/* Reply Composer */}
                  <form onSubmit={handleAddNote} className="mt-4 flex gap-2">
                    <input
                      type="text"
                      value={extraNote}
                      onChange={(e) => setExtraNote(e.target.value)}
                      placeholder="Post your reply or additional evidence..."
                      className="input-minimal flex-1 text-[13px]"
                    />
                    <button type="submit" className="btn-primary !px-4 !py-2 !text-[12px]">
                      <Send size={13} />
                      <span>Reply</span>
                    </button>
                  </form>

                  {/* Replies Thread */}
                  <div className="mt-5 divide-y divide-[#E4E4E7]">
                    {selectedReport.additionalNotes.length === 0 ? (
                      <p className="py-4 text-[12px] text-[#71717A]">
                        No replies yet. Add context or sightings above.
                      </p>
                    ) : (
                      selectedReport.additionalNotes.map((note, idx) => (
                        <div key={idx} className="py-3.5 text-[13px]">
                          <div className="font-mono text-[11px] font-semibold text-[#71717A]">
                            community_member · Reply #{idx + 1}
                          </div>
                          <p className="mt-1 text-[#18181B]">{note}</p>
                        </div>
                      ))
                    )}
                  </div>
                </div>
              </motion.div>
            ) : (
              <div className="divide-y divide-[#E4E4E7] overflow-hidden rounded-2xl border border-[#E4E4E7] bg-white">
                {loadingFeed && reports.length === 0 ? (
                  <div className="py-12 text-center text-[13px] text-[#71717A]">
                    Loading community reports...
                  </div>
                ) : filteredReports.length === 0 ? (
                  <div className="py-12 text-center text-[13px] text-[#71717A]">
                    No reports match your search or filters.
                  </div>
                ) : (
                  filteredReports.map((item) => {
                    const commentsOpen = expandedComments.includes(item.id);
                    const hasVoted = votedIds.includes(item.id);
                    const initials = item.vpa.slice(0, 2).toUpperCase();
                    return (
                      <article
                        key={item.refId}
                        onClick={() => void handleOpenDetails(item)}
                        className="flex cursor-pointer gap-3.5 p-4 transition-colors hover:bg-[#FAFAFA]/80 sm:p-5"
                      >
                        {/* Reddit-style Left Upvote Rail */}
                        <div
                          className="flex flex-col items-center gap-1 pt-0.5"
                          onClick={(e) => e.stopPropagation()}
                        >
                          <button
                            type="button"
                            onClick={() => void handleUpvote(item)}
                            disabled={hasVoted}
                            aria-label="Upvote report"
                            className={`grid h-8 w-8 place-items-center rounded-full border transition-colors cursor-pointer ${
                              hasVoted
                                ? 'border-[#3285FF] bg-[#EFF6FF] text-[#2563EB]'
                                : 'border-[#E4E4E7] bg-white text-[#52525B] hover:border-[#0A0A0A] hover:text-[#0A0A0A]'
                            }`}
                          >
                            <ArrowBigUp size={17} className={hasVoted ? 'fill-current' : ''} />
                          </button>
                          <span className="font-mono text-[12px] font-bold tabular-nums text-[#0A0A0A]">
                            {item.votes}
                          </span>
                        </div>

                        {/* X-style Post Content */}
                        <div className="min-w-0 flex-1">
                          <div className="flex flex-wrap items-center justify-between gap-2">
                            <div className="flex flex-wrap items-center gap-2">
                              <span className="grid h-7 w-7 shrink-0 place-items-center rounded-full bg-[#0A0A0A] font-mono text-[10px] font-bold text-white">
                                {initials}
                              </span>
                              <span className="font-mono text-[14px] font-bold text-[#0A0A0A]">
                                {item.vpa}
                              </span>
                              {item.status === 'VERIFIED' && (
                                <CheckCircle2 size={14} className="text-emerald-600" />
                              )}
                              <span className="font-mono text-[11px] text-[#71717A]">
                                · {item.refId} · {new Date(item.createdAt).toLocaleDateString()}
                              </span>
                            </div>

                            <div className="flex items-center gap-1.5">
                              <span className="rounded-full bg-[#F4F4F5] px-2.5 py-0.5 text-[11px] font-medium text-[#52525B]">
                                {item.category}
                              </span>
                              <span
                                className={`rounded-full border px-2 py-0.5 font-mono text-[10px] font-semibold ${
                                  item.status === 'VERIFIED'
                                    ? 'border-emerald-200 bg-emerald-50 text-emerald-700'
                                    : item.status === 'REJECTED'
                                      ? 'border-red-200 bg-red-50 text-red-700'
                                      : item.status === 'UNDER REVIEW'
                                        ? 'border-amber-200 bg-amber-50 text-amber-800'
                                        : 'border-[#E4E4E7] bg-white text-[#52525B]'
                                }`}
                              >
                                {item.status}
                              </span>
                            </div>
                          </div>

                          <p className="mt-2.5 text-[14px] leading-[1.6] text-[#18181B]">
                            {item.description}
                          </p>

                          {item.evidenceImageUrl && (
                            <div className="mt-3 overflow-hidden rounded-2xl border border-[#E4E4E7] bg-[#FAFAFA]">
                              <img
                                src={item.evidenceImageUrl}
                                alt="Reported scam evidence"
                                className="max-h-72 w-full object-cover"
                              />
                            </div>
                          )}

                        {(item.amount || item.isDemo) && (
                          <div className="mt-2 flex flex-wrap gap-2 font-mono text-[11px] text-[#71717A]">
                            {item.amount && (
                              <span className="rounded-md bg-[#FAFAFA] px-2 py-0.5 border border-[#E4E4E7]">
                                Amount: {formatINR(item.amount)}
                              </span>
                            )}
                            {item.isDemo && (
                              <span className="rounded-md bg-[#FAFAFA] px-2 py-0.5 border border-[#E4E4E7]">
                                DEMO RECORD
                              </span>
                            )}
                          </div>
                        )}

                        {/* X / Reddit Action Bar */}
                        <div
                          className="mt-3.5 flex flex-wrap items-center gap-5 text-[12px] text-[#71717A]"
                          onClick={(e) => e.stopPropagation()}
                        >
                          <button
                            type="button"
                            onClick={() => toggleComments(item.id)}
                            className={`inline-flex items-center gap-1.5 transition-colors hover:text-[#2563EB] cursor-pointer ${
                              commentsOpen ? 'font-semibold text-[#2563EB]' : ''
                            }`}
                          >
                            <MessageSquare size={14} />
                            <span>
                              {item.additionalNotes.length}{' '}
                              {item.additionalNotes.length === 1 ? 'Comment' : 'Comments'}
                            </span>
                          </button>

                          <button
                            type="button"
                            onClick={() => void handleOpenDetails(item)}
                            className="inline-flex items-center gap-1.5 transition-colors hover:text-[#0A0A0A] cursor-pointer"
                          >
                            <Eye size={14} />
                            <span>Inspect VPA</span>
                          </button>

                          <button
                            type="button"
                            onClick={() => {
                              setVpaInput(item.vpa);
                              setCategoryInput(item.category);
                              setComposerOpen(true);
                            }}
                            className="inline-flex items-center gap-1.5 transition-colors hover:text-[#0A0A0A] cursor-pointer"
                          >
                            <Repeat2 size={14} />
                            <span>Report Similar</span>
                          </button>
                        </div>

                        {/* Inline Comment Thread (Reddit/X style) */}
                        <AnimatePresence>
                          {commentsOpen && (
                            <motion.div
                              initial={{ opacity: 0, height: 0 }}
                              animate={{ opacity: 1, height: 'auto' }}
                              exit={{ opacity: 0, height: 0 }}
                              onClick={(e) => e.stopPropagation()}
                              className="mt-4 overflow-hidden border-l-2 border-[#E4E4E7] pl-4"
                            >
                              <div className="space-y-2.5">
                                {item.additionalNotes.length === 0 ? (
                                  <p className="text-[12px] text-[#71717A]">
                                    No community comments yet. Share verified context below.
                                  </p>
                                ) : (
                                  item.additionalNotes.map((comment, idx) => (
                                    <div
                                      key={idx}
                                      className="rounded-xl bg-[#FAFAFA] px-3 py-2 text-[12px] text-[#18181B]"
                                    >
                                      <span className="font-mono text-[10px] font-semibold text-[#71717A]">
                                        community_member · #{idx + 1}
                                      </span>
                                      <p className="mt-0.5">{comment}</p>
                                    </div>
                                  ))
                                )}
                              </div>

                              <form
                                onSubmit={(e) => handleInlineComment(e, item)}
                                className="mt-3 flex gap-2"
                              >
                                <input
                                  type="text"
                                  value={inlineCommentDrafts[item.id] || ''}
                                  onChange={(e) =>
                                    setInlineCommentDrafts((prev) => ({
                                      ...prev,
                                      [item.id]: e.target.value,
                                    }))
                                  }
                                  placeholder="Write a comment or sighting..."
                                  className="input-minimal flex-1 text-[12px]"
                                />
                                <button
                                  type="submit"
                                  className="btn-primary !px-3.5 !py-2 !text-[12px]"
                                >
                                  <Send size={13} />
                                  <span>Reply</span>
                                </button>
                              </form>
                            </motion.div>
                          )}
                        </AnimatePresence>
                      </div>
                    </article>
                  );
                })
              )}
              </div>
            )}
          </div>

          {/* Right Side: Collapsible Report Drawer with Expand/Collapse Arrow */}
          <div className="shrink-0">
            {!composerOpen ? (
              <button
                type="button"
                onClick={() => setComposerOpen(true)}
                aria-label="Expand scam report form"
                className="hidden lg:flex flex-col items-center gap-3 rounded-2xl border border-[#E4E4E7] bg-[#FAFAFA] px-3 py-5 text-[#0A0A0A] transition-all hover:border-[#0A0A0A] hover:bg-white cursor-pointer"
              >
                <ChevronLeft size={18} />
                <span
                  className="font-mono text-[11px] font-semibold uppercase tracking-[0.14em]"
                  style={{ writingMode: 'vertical-rl' }}
                >
                  New Scam Report
                </span>
              </button>
            ) : (
              <AnimatePresence>
                <motion.aside
                  initial={{ opacity: 0, x: 24 }}
                  animate={{ opacity: 1, x: 0 }}
                  exit={{ opacity: 0, x: 24 }}
                  transition={{ type: 'spring', stiffness: 180, damping: 24 }}
                  className="w-full lg:w-[400px]"
                >
                  <CornerBrackets size="sm" className="panel-outline bg-[#FAFAFA] p-6">
                    <div className="flex items-start justify-between gap-2">
                      <div>
                        <p className="font-mono text-[11px] uppercase tracking-[0.12em] text-[#71717A]">
                          New Submission
                        </p>
                        <h2 className="mt-1 text-[22px] font-bold tracking-[-0.02em] text-[#0A0A0A]">
                          Submit a Scam Report
                        </h2>
                      </div>
                      <button
                        type="button"
                        onClick={() => setComposerOpen(false)}
                        aria-label="Collapse scam report form"
                        className="grid h-8 w-8 place-items-center rounded-full border border-[#E4E4E7] bg-white text-[#0A0A0A] hover:border-[#0A0A0A] cursor-pointer"
                      >
                        <ChevronRight size={16} />
                      </button>
                    </div>
                    <p className="mt-1.5 text-[12px] leading-[1.6] text-[#52525B]">
                      Community votes and submissions never automatically blacklist a VPA—moderator
                      verification is required first.
                    </p>

                    <form onSubmit={handleSubmitReport} className="mt-5 space-y-4">
                      <div>
                        <label
                          htmlFor="forum-vpa"
                          className="mb-1.5 block text-[12px] font-semibold text-[#0A0A0A]"
                        >
                          Suspicious UPI ID *
                  </label>
                  <input
                    id="forum-vpa"
                    type="text"
                    required
                    value={vpaInput}
                    onChange={(e) => setVpaInput(e.target.value)}
                    placeholder="suspect@okaxis"
                    className="input-minimal font-mono"
                  />
                </div>

                <div>
                  <label
                    htmlFor="forum-category"
                    className="mb-1.5 block text-[12px] font-semibold text-[#0A0A0A]"
                  >
                    Scam Category *
                  </label>
                  <select
                    id="forum-category"
                    value={categoryInput}
                    onChange={(e) => setCategoryInput(e.target.value)}
                    className="input-minimal"
                  >
                    {SCAM_CATEGORIES.map((c) => (
                      <option key={c} value={c}>
                        {c}
                      </option>
                    ))}
                  </select>
                </div>

                <div>
                  <label
                    htmlFor="forum-desc"
                    className="mb-1.5 block text-[12px] font-semibold text-[#0A0A0A]"
                  >
                    Incident Description *
                  </label>
                  <textarea
                    id="forum-desc"
                    rows={3}
                    required
                    value={descInput}
                    onChange={(e) => setDescInput(e.target.value)}
                    placeholder="Describe how the scam occurred (do not include PINs or passwords)..."
                    className="input-minimal"
                  />
                </div>

                <div className="grid grid-cols-1 gap-3 sm:grid-cols-2">
                  <div>
                    <label
                      htmlFor="forum-amount"
                      className="mb-1.5 block text-[12px] font-semibold text-[#0A0A0A]"
                    >
                      Amount (optional)
                    </label>
                    <input
                      id="forum-amount"
                      type="number"
                      min="0"
                      value={amountInput}
                      onChange={(e) => setAmountInput(e.target.value)}
                      placeholder="INR"
                      className="input-minimal"
                    />
                  </div>
                  <div>
                    <label
                      htmlFor="forum-date"
                      className="mb-1.5 block text-[12px] font-semibold text-[#0A0A0A]"
                    >
                      Payment Date (optional)
                    </label>
                    <input
                      id="forum-date"
                      type="date"
                      value={paymentDateInput}
                      onChange={(e) => setPaymentDateInput(e.target.value)}
                      className="input-minimal"
                    />
                  </div>
                </div>

                <div>
                  <label
                    htmlFor="forum-utr"
                    className="mb-1.5 block text-[12px] font-semibold text-[#0A0A0A]"
                  >
                    UTR / Reference Number (optional)
                  </label>
                  <input
                    id="forum-utr"
                    type="text"
                    value={utrInput}
                    onChange={(e) => setUtrInput(e.target.value)}
                    placeholder="12-digit UTR (masked in public feed)"
                    className="input-minimal font-mono text-[12px]"
                  />
                </div>

                <div>
                  <label
                    htmlFor="forum-evidence"
                    className="flex items-center justify-between gap-2 border border-dashed border-[#D4D4D8] bg-white px-3 py-2.5 text-[12px] text-[#52525B] hover:border-[#0A0A0A] cursor-pointer"
                  >
                    <span className="truncate">
                      {evidenceName
                        ? `Attached: ${evidenceName}`
                        : 'Attach supporting screenshot (optional)'}
                    </span>
                    <Upload size={14} />
                  </label>
                  <input
                    id="forum-evidence"
                    type="file"
                    accept="image/*,.pdf"
                    onChange={(e) => {
                      const file = e.target.files?.[0];
                      setEvidenceName(file?.name || null);
                      if (file && file.type.startsWith('image/')) {
                        const reader = new FileReader();
                        reader.onload = () => setEvidencePreviewUrl(String(reader.result || ''));
                        reader.readAsDataURL(file);
                      } else {
                        setEvidencePreviewUrl(null);
                      }
                    }}
                    className="sr-only"
                  />
                </div>

                {submitError && (
                  <div className="border border-red-200 bg-red-50 px-3 py-2 text-[12px] text-red-700">
                    {submitError}
                  </div>
                )}

                {submitSuccess && (
                  <div className="border border-emerald-200 bg-emerald-50 px-3 py-2 text-[12px] text-emerald-800">
                    {submitSuccess}
                  </div>
                )}

                <button type="submit" disabled={submitting} className="btn-primary w-full justify-center">
                  {submitting ? 'Submitting Report...' : 'Submit Scam Report'}
                </button>
              </form>
                  </CornerBrackets>
                </motion.aside>
              </AnimatePresence>
            )}
          </div>
        </div>

      </main>
    </div>
  );
}
