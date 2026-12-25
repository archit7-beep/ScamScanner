import React, { useEffect, useState } from 'react';
import { AnimatePresence, motion } from 'framer-motion';
import jsQR from 'jsqr';
import {
  AlertTriangle,
  CheckCircle2,
  Clock,
  Flag,
  Lock,
  QrCode,
  ScanSearch,
  Sparkles,
  Upload,
} from 'lucide-react';
import { apiUrl } from '../lib/api.ts';
import { formatINR } from '../types.ts';
import { CornerBrackets } from './CornerBrackets.tsx';

interface FraudDetectionPageProps {
  initialInput?: string | null;
  onReportScam?: (vpa: string) => void;
}

type PaymentType = 'PAY' | 'COLLECT' | 'MANDATE';
type SourceContext = 'whatsapp' | 'sms' | 'browser' | 'unknown';
type RiskCategory = 'LOW' | 'MEDIUM' | 'HIGH';

interface AnalysisDisplayResult {
  transactionId: string;
  riskScore: number;
  riskCategory: RiskCategory;
  receiverVpa: string;
  paymentIntent: string;
  brandSimilarity: string;
  receiverReputation: string;
  suspiciousIndicators: string[];
  explanations: string[];
  recommendedIntervention: string;
  latencyMs: number;
  isDemoFallback: boolean;
}

interface HistoryItem {
  id: string;
  vpa: string;
  amount: number;
  timestamp: string;
  score: number;
  category: RiskCategory;
  isDemo?: boolean;
}

const INITIAL_HISTORY: HistoryItem[] = [
  {
    id: 'demo-1',
    vpa: 'besc0m.billdesk@okaxis',
    amount: 14500,
    timestamp: '2026-12-24 19:40',
    score: 91,
    category: 'HIGH',
    isDemo: true,
  },
  {
    id: 'demo-2',
    vpa: 'quickstay.booking@okhdfcbank',
    amount: 9500,
    timestamp: '2026-12-24 19:25',
    score: 54,
    category: 'MEDIUM',
    isDemo: true,
  },
  {
    id: 'demo-3',
    vpa: 'freshmart@okicici',
    amount: 480,
    timestamp: '2026-12-24 19:10',
    score: 12,
    category: 'LOW',
    isDemo: true,
  },
];

function decodeQrImage(file: File): Promise<string> {
  return new Promise((resolve, reject) => {
    const img = new Image();
    const url = URL.createObjectURL(file);
    img.onload = () => {
      try {
        const canvas = document.createElement('canvas');
        canvas.width = img.width;
        canvas.height = img.height;
        const ctx = canvas.getContext('2d');
        if (!ctx) throw new Error('Canvas context unavailable');
        ctx.drawImage(img, 0, 0);
        const imgData = ctx.getImageData(0, 0, canvas.width, canvas.height);
        const decoded = jsQR(imgData.data, imgData.width, imgData.height);
        URL.revokeObjectURL(url);
        if (!decoded?.data) {
          reject(new Error('No QR code detected in the uploaded image.'));
          return;
        }
        resolve(decoded.data);
      } catch (err) {
        URL.revokeObjectURL(url);
        reject(err);
      }
    };
    img.onerror = () => {
      URL.revokeObjectURL(url);
      reject(new Error('Could not read uploaded image file.'));
    };
    img.src = url;
  });
}

function buildSimulatedFallback(
  vpa: string,
  intent: PaymentType,
  amount: number
): AnalysisDisplayResult {
  const lower = vpa.toLowerCase();
  const suspicious =
    lower.includes('0') ||
    lower.includes('refund') ||
    lower.includes('kyc') ||
    lower.includes('besc0m') ||
    intent !== 'PAY';
  const category: RiskCategory =
    suspicious && intent !== 'PAY' ? 'HIGH' : suspicious ? 'MEDIUM' : 'LOW';
  const score = category === 'HIGH' ? 88 : category === 'MEDIUM' ? 55 : 14;
  return {
    transactionId: `DEMO_${Date.now()}`,
    riskScore: score,
    riskCategory: category,
    receiverVpa: vpa,
    paymentIntent: intent,
    brandSimilarity: lower.includes('besc0m')
      ? 'BESCOM (89% similarity · Demo)'
      : 'No known brand impersonation (Demo)',
    receiverReputation: 'UNKNOWN (Demo Mode — Backend Unavailable)',
    suspiciousIndicators:
      category === 'LOW' ? [] : ['DEMO_OFFLINE_HEURISTIC', `INTENT_${intent}`],
    explanations: [
      category === 'HIGH'
        ? 'Simulated demo assessment: suspicious VPA tokens or collect/mandate flow.'
        : category === 'MEDIUM'
          ? 'Simulated demo assessment: verify receiver independently before paying.'
          : `Simulated demo assessment for INR ${amount}: no obvious anomalies detected.`,
    ],
    recommendedIntervention:
      category === 'HIGH'
        ? 'Stop payment handoff and investigate (Advisory demo).'
        : category === 'MEDIUM'
          ? 'Pause for 30 seconds and verify independently.'
          : 'Safe to continue with normal precautions.',
    latencyMs: 12,
    isDemoFallback: true,
  };
}

export function FraudDetectionPage({
  initialInput,
  onReportScam,
}: FraudDetectionPageProps) {
  const [upiId, setUpiId] = useState('besc0m.billdesk@okaxis');
  const [upiLink, setUpiLink] = useState(
    'upi://collect?pa=besc0m.billdesk@okaxis&pn=BESCOM%20Alert&am=14500&cu=INR'
  );
  const [amount, setAmount] = useState('14500');
  const [paymentType, setPaymentType] = useState<PaymentType>('COLLECT');
  const [sourceContext, setSourceContext] = useState<SourceContext>('whatsapp');
  const [qrFileName, setQrFileName] = useState<string | null>(null);
  const [isDraggingQr, setIsDraggingQr] = useState(false);
  const [demoModeOnFailure, setDemoModeOnFailure] = useState(false);

  const [loading, setLoading] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const [reportNotice, setReportNotice] = useState<string | null>(null);
  const [result, setResult] = useState<AnalysisDisplayResult | null>(null);
  const [coolingSeconds, setCoolingSeconds] = useState(30);
  const [history, setHistory] = useState<HistoryItem[]>(INITIAL_HISTORY);

  useEffect(() => {
    if (!initialInput) return;
    if (initialInput.toLowerCase().startsWith('upi://')) {
      setUpiLink(initialInput);
      const paMatch = /[?&]pa=([^&]+)/i.exec(initialInput);
      if (paMatch) setUpiId(decodeURIComponent(paMatch[1]));
      if (initialInput.toLowerCase().startsWith('upi://collect')) {
        setPaymentType('COLLECT');
      } else if (initialInput.toLowerCase().startsWith('upi://mandate')) {
        setPaymentType('MANDATE');
      } else {
        setPaymentType('PAY');
      }
    } else {
      setUpiId(initialInput);
      setUpiLink('');
    }
  }, [initialInput]);

  useEffect(() => {
    if (!result || result.riskCategory !== 'MEDIUM') return;
    setCoolingSeconds(30);
    const timer = window.setInterval(() => {
      setCoolingSeconds((prev) => {
        if (prev <= 1) {
          window.clearInterval(timer);
          return 0;
        }
        return prev - 1;
      });
    }, 1000);
    return () => window.clearInterval(timer);
  }, [result]);

  const processQrFile = async (file: File) => {
    if (!file.type.startsWith('image/')) {
      setError('Please drop or upload a valid image file (PNG, JPG, WEBP).');
      return;
    }
    setQrFileName(file.name);
    setError(null);
    try {
      const decoded = await decodeQrImage(file);
      setUpiLink(decoded);
      const paMatch = /[?&]pa=([^&]+)/i.exec(decoded);
      if (paMatch) setUpiId(decodeURIComponent(paMatch[1]));
      const amMatch = /[?&]am=([^&]+)/i.exec(decoded);
      if (amMatch) setAmount(amMatch[1]);
    } catch (err) {
      setError(err instanceof Error ? err.message : 'Unable to decode QR image.');
    }
  };

  const handleQrUpload = async (e: React.ChangeEvent<HTMLInputElement>) => {
    const file = e.target.files?.[0];
    if (!file) return;
    await processQrFile(file);
  };

  const handleQrDrop = async (e: React.DragEvent<HTMLLabelElement>) => {
    e.preventDefault();
    e.stopPropagation();
    setIsDraggingQr(false);
    const file = e.dataTransfer.files?.[0];
    if (!file) return;
    await processQrFile(file);
  };

  const handleAnalyze = async (e: React.FormEvent) => {
    e.preventDefault();
    setError(null);
    setReportNotice(null);

    const trimmedVpa = upiId.trim();
    const trimmedLink = upiLink.trim();
    if (!trimmedVpa && !trimmedLink) {
      setError('Please enter a UPI ID or a UPI payment link.');
      return;
    }

    const parsedAmount = Number(amount);
    if (!Number.isFinite(parsedAmount) || parsedAmount <= 0) {
      setError('Please enter a valid transaction amount greater than 0.');
      return;
    }

    const scheme = paymentType.toLowerCase();
    const resolvedUri = trimmedLink.toLowerCase().startsWith('upi://')
      ? trimmedLink
      : `upi://${scheme}?pa=${encodeURIComponent(trimmedVpa || trimmedLink)}&am=${parsedAmount}&cu=INR`;

    setLoading(true);
    try {
      const res = await fetch(apiUrl('/api/v1/analyze'), {
        method: 'POST',
        headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify({
          upi_uri: resolvedUri,
          amount: parsedAmount,
          intent_source: sourceContext,
        }),
      });
      const raw = await res.json().catch(() => ({}));
      if (!res.ok) {
        throw new Error(raw.detail || `Backend returned HTTP ${res.status}`);
      }

      const score100 = Math.round((Number(raw.risk_score) || 0) * 100);
      const rawLevel = String(raw.risk_level || 'MEDIUM').toUpperCase();
      const riskCategory: RiskCategory =
        rawLevel === 'CRITICAL' || rawLevel === 'HIGH'
          ? 'HIGH'
          : rawLevel === 'MEDIUM'
            ? 'MEDIUM'
            : 'LOW';

      const receiverVpa = raw.parsed_upi?.fields?.pa || trimmedVpa || resolvedUri;
      const intent = String(raw.parsed_upi?.intent_type || paymentType).toUpperCase();
      const brand = raw.brand_analysis;
      const brandSimilarity = brand?.matched_brand
        ? `${brand.matched_brand} (${Math.round(Number(brand.similarity_score || 0))}% · ${brand.status})`
        : 'No brand impersonation detected';
      const rep = raw.reputation;
      const receiverReputation = rep?.is_blacklisted
        ? 'BLACKLISTED'
        : `${rep?.classification || 'UNKNOWN'}${rep?.community_report_count ? ` (${rep.community_report_count} reports)` : ''}`;

      const mapped: AnalysisDisplayResult = {
        transactionId: raw.transaction_id || `TXN_${Date.now()}`,
        riskScore: score100,
        riskCategory,
        receiverVpa,
        paymentIntent: intent,
        brandSimilarity,
        receiverReputation,
        suspiciousIndicators: Array.isArray(raw.risk_indicators) ? raw.risk_indicators : [],
        explanations: Array.isArray(raw.explanations) ? raw.explanations : [],
        recommendedIntervention: String(raw.firewall_decision || 'WARN'),
        latencyMs: Number(raw.latency_ms) || 0,
        isDemoFallback: false,
      };

      setResult(mapped);
      setHistory((prev) => [
        {
          id: mapped.transactionId,
          vpa: mapped.receiverVpa,
          amount: parsedAmount,
          timestamp: new Date().toLocaleString(),
          score: mapped.riskScore,
          category: mapped.riskCategory,
        },
        ...prev,
      ]);
    } catch (err) {
      if (demoModeOnFailure) {
        const fallback = buildSimulatedFallback(
          trimmedVpa || trimmedLink,
          paymentType,
          parsedAmount
        );
        setResult(fallback);
        setHistory((prev) => [
          {
            id: fallback.transactionId,
            vpa: fallback.receiverVpa,
            amount: parsedAmount,
            timestamp: new Date().toLocaleString(),
            score: fallback.riskScore,
            category: fallback.riskCategory,
            isDemo: true,
          },
          ...prev,
        ]);
      } else {
        setError(
          err instanceof Error
            ? `${err.message}. Enable Demo Mode fallback below if testing offline.`
            : 'Unable to reach the FastAPI backend.'
        );
      }
    } finally {
      setLoading(false);
    }
  };

  return (
    <div className="bg-white text-[#0A0A0A]">
      {/* Page Intro */}
      <section className="blue-wash border-b border-[#E4E4E7]">
        <div className="mx-auto max-w-[1280px] px-5 py-12 sm:px-8 sm:py-14">
          <div className="font-mono text-[11px] uppercase tracking-[0.14em] text-[#52525B]">
            Pre-Payment Fraud Detection
          </div>
          <h1 className="mt-2.5 text-[36px] font-bold tracking-[-0.03em] text-[#0A0A0A] sm:text-[46px]">
            Check Before You Pay
          </h1>
          <p className="mt-2.5 max-w-2xl text-[14px] leading-relaxed text-[#52525B]">
            Analyze suspicious UPI IDs, drop QR screenshots, and inspect payment intents before
            authorizing any transaction.
          </p>
        </div>
      </section>

      <main className="mx-auto max-w-[1280px] space-y-14 px-5 py-10 sm:px-8 sm:py-12">
        <div className="grid grid-cols-1 gap-10 lg:grid-cols-12">
          {/* Input Form */}
          <form onSubmit={handleAnalyze} className="space-y-5 lg:col-span-6">
            {/* Quick Sample Presets */}
            <div className="flex flex-wrap items-center gap-2">
              <span className="font-mono text-[10px] uppercase tracking-wider text-[#71717A]">
                Quick Test:
              </span>
              {[
                {
                  label: 'BESCOM Spoof',
                  vpa: 'besc0m.billdesk@okaxis',
                  uri: 'upi://collect?pa=besc0m.billdesk@okaxis&pn=BESCOM%20Alert&am=14500&cu=INR',
                  amt: '14500',
                  type: 'COLLECT' as PaymentType,
                  src: 'whatsapp' as SourceContext,
                },
                {
                  label: 'QR Refund Trap',
                  vpa: 'refund.claim-desk@paytm',
                  uri: 'upi://pay?pa=refund.claim-desk@paytm&pn=Instant%20Refund&am=5500&cu=INR',
                  amt: '5500',
                  type: 'PAY' as PaymentType,
                  src: 'browser' as SourceContext,
                },
                {
                  label: 'Normal Merchant',
                  vpa: 'freshmart.store@okicici',
                  uri: 'upi://pay?pa=freshmart.store@okicici&pn=FreshMart&am=480&cu=INR',
                  amt: '480',
                  type: 'PAY' as PaymentType,
                  src: 'unknown' as SourceContext,
                },
              ].map((preset) => (
                <button
                  key={preset.label}
                  type="button"
                  onClick={() => {
                    setUpiId(preset.vpa);
                    setUpiLink(preset.uri);
                    setAmount(preset.amt);
                    setPaymentType(preset.type);
                    setSourceContext(preset.src);
                  }}
                  className="rounded-full border border-[#E4E4E7] bg-[#FAFAFA] px-3 py-1 font-mono text-[11px] text-[#0A0A0A] transition-colors hover:border-[#0A0A0A] hover:bg-white cursor-pointer"
                >
                  {preset.label}
                </button>
              ))}
            </div>

            <div className="grid grid-cols-1 gap-4 sm:grid-cols-2">
              <div>
                <label htmlFor="fd-upi-id" className="mb-1.5 block text-[12px] font-semibold text-[#0A0A0A]">
                  UPI ID
                </label>
                <input
                  id="fd-upi-id"
                  type="text"
                  value={upiId}
                  onChange={(e) => setUpiId(e.target.value)}
                  placeholder="example@okaxis"
                  className="input-minimal font-mono"
                />
              </div>

              <div>
                <label htmlFor="fd-amount" className="mb-1.5 block text-[12px] font-semibold text-[#0A0A0A]">
                  Transaction Amount (INR)
                </label>
                <input
                  id="fd-amount"
                  type="number"
                  min="1"
                  max="1000000"
                  value={amount}
                  onChange={(e) => setAmount(e.target.value)}
                  className="input-minimal tabular-nums"
                />
              </div>
            </div>

            <div>
              <label htmlFor="fd-upi-link" className="mb-1.5 block text-[12px] font-semibold text-[#0A0A0A]">
                UPI Payment Link
              </label>
              <textarea
                id="fd-upi-link"
                rows={2}
                value={upiLink}
                onChange={(e) => setUpiLink(e.target.value)}
                placeholder="upi://pay?pa=example@okaxis&pn=Merchant&am=1500&cu=INR"
                className="input-minimal font-mono text-[12px]"
              />
            </div>

            {/* Segmented Pill Selectors */}
            <div className="grid grid-cols-1 gap-4 sm:grid-cols-2">
              <div>
                <span className="mb-1.5 block text-[12px] font-semibold text-[#0A0A0A]">
                  Payment Type
                </span>
                <div className="grid grid-cols-3 gap-1.5">
                  {(['PAY', 'COLLECT', 'MANDATE'] as PaymentType[]).map((t) => (
                    <button
                      key={t}
                      type="button"
                      onClick={() => setPaymentType(t)}
                      className={`rounded-lg border py-2 font-mono text-[11px] font-semibold transition-all cursor-pointer ${
                        paymentType === t
                          ? 'border-[#0A0A0A] bg-[#0A0A0A] text-white'
                          : 'border-[#E4E4E7] bg-white text-[#52525B] hover:border-[#0A0A0A]'
                      }`}
                    >
                      {t}
                    </button>
                  ))}
                </div>
              </div>

              <div>
                <span className="mb-1.5 block text-[12px] font-semibold text-[#0A0A0A]">
                  Source Context
                </span>
                <div className="grid grid-cols-2 gap-1.5">
                  {(
                    [
                      ['whatsapp', 'WhatsApp'],
                      ['sms', 'SMS'],
                      ['browser', 'Browser'],
                      ['unknown', 'Unknown'],
                    ] as const
                  ).map(([val, label]) => (
                    <button
                      key={val}
                      type="button"
                      onClick={() => setSourceContext(val)}
                      className={`rounded-lg border py-1.5 text-[11px] font-medium transition-all cursor-pointer ${
                        sourceContext === val
                          ? 'border-[#3285FF] bg-[#EFF6FF] font-semibold text-[#2563EB]'
                          : 'border-[#E4E4E7] bg-white text-[#52525B] hover:border-[#0A0A0A]'
                      }`}
                    >
                      {label}
                    </button>
                  ))}
                </div>
              </div>
            </div>

            {/* Drag & Drop QR Code Dropzone */}
            <div>
              <span className="mb-1.5 block text-[12px] font-semibold text-[#0A0A0A]">
                QR Code Image (Drag &amp; Drop or Upload)
              </span>
              <label
                htmlFor="fd-qr-upload"
                onDragOver={(e) => {
                  e.preventDefault();
                  setIsDraggingQr(true);
                }}
                onDragLeave={() => setIsDraggingQr(false)}
                onDrop={handleQrDrop}
                className={`flex flex-col items-center justify-center gap-2 rounded-xl border border-dashed px-4 py-5 text-center transition-all cursor-pointer ${
                  isDraggingQr
                    ? 'border-[#3285FF] bg-[#EFF6FF] shadow-[0_0_0_3px_rgba(50,133,255,0.12)]'
                    : 'border-[#D4D4D8] bg-[#FAFAFA] hover:border-[#0A0A0A] hover:bg-white'
                }`}
              >
                <div className="grid h-9 w-9 place-items-center rounded-full bg-white border border-[#E4E4E7] text-[#0A0A0A]">
                  {qrFileName ? <QrCode size={16} className="text-[#2563EB]" /> : <Upload size={16} />}
                </div>
                <div className="text-[12px] font-medium text-[#0A0A0A]">
                  {qrFileName
                    ? `Decoded QR: ${qrFileName}`
                    : isDraggingQr
                      ? 'Drop QR image to extract UPI link'
                      : 'Drag & drop QR screenshot here, or click to browse'}
                </div>
                <div className="font-mono text-[10px] text-[#71717A]">
                  PNG, JPG, WEBP · Decoded locally via jsQR
                </div>
              </label>
              <input
                id="fd-qr-upload"
                type="file"
                accept="image/*"
                onChange={handleQrUpload}
                className="sr-only"
              />
            </div>

            <label className="flex items-center gap-2 text-[12px] text-[#52525B] cursor-pointer">
              <input
                type="checkbox"
                checked={demoModeOnFailure}
                onChange={(e) => setDemoModeOnFailure(e.target.checked)}
                className="h-4 w-4 accent-[#0A0A0A]"
              />
              <span>Allow simulated Demo Mode fallback only if backend is unreachable</span>
            </label>

            {error && (
              <div className="rounded-xl border border-[#DC2626] bg-[#FEF2F2] px-3.5 py-2.5 text-[12px] text-[#991B1B]">
                {error}
              </div>
            )}

            <button type="submit" disabled={loading} className="btn-primary w-full py-3.5">
              <ScanSearch size={15} />
              <span>{loading ? 'Analyzing Payment...' : 'Analyze Payment'}</span>
            </button>
          </form>

          {/* Analysis Results Stage */}
          <div className="lg:col-span-6">
            <CornerBrackets className="blue-wash h-full p-6 sm:p-8">
              <AnimatePresence mode="wait">
              {!result ? (
                <motion.div
                  key="standby"
                  initial={{ opacity: 0, scale: 0.97 }}
                  animate={{ opacity: 1, scale: 1 }}
                  exit={{ opacity: 0, scale: 0.97 }}
                  transition={{ type: 'spring', stiffness: 140, damping: 20 }}
                  className="flex h-full min-h-[380px] flex-col items-center justify-center text-center"
                >
                  {/* Motion.dev-style Orbital Radar & Conic Sweep */}
                  <div className="relative grid h-44 w-44 place-items-center">
                    {/* Expanding Sonar Pulse */}
                    <motion.div
                      animate={{ scale: [0.85, 1.45], opacity: [0.55, 0] }}
                      transition={{ duration: 2.6, repeat: Infinity, ease: 'easeOut' }}
                      className="absolute inset-3 rounded-full border border-[#3285FF]/45"
                    />
                    <motion.div
                      animate={{ scale: [0.85, 1.45], opacity: [0.45, 0] }}
                      transition={{ duration: 2.6, repeat: Infinity, ease: 'easeOut', delay: 1.3 }}
                      className="absolute inset-3 rounded-full border border-[#3285FF]/35"
                    />

                    {/* Rotating Conic Radar Sweep */}
                    <motion.div
                      animate={{ rotate: 360 }}
                      transition={{ duration: 4, repeat: Infinity, ease: 'linear' }}
                      className="absolute inset-4 rounded-full"
                      style={{
                        background:
                          'conic-gradient(from 0deg, rgba(50,133,255,0.22) 0deg, rgba(50,133,255,0) 75deg, transparent 360deg)',
                      }}
                    />

                    {/* Counter-Rotating SVG Telemetry Rings */}
                    <motion.svg
                      viewBox="0 0 160 160"
                      className="absolute inset-0 h-full w-full"
                      animate={{ rotate: -360 }}
                      transition={{ duration: 22, repeat: Infinity, ease: 'linear' }}
                    >
                      <circle
                        cx="80"
                        cy="80"
                        r="72"
                        fill="none"
                        stroke="#0A0A0A"
                        strokeOpacity="0.14"
                        strokeWidth="1"
                        strokeDasharray="6 10"
                      />
                      <circle
                        cx="80"
                        cy="80"
                        r="54"
                        fill="none"
                        stroke="#3285FF"
                        strokeOpacity="0.35"
                        strokeWidth="1.5"
                        strokeDasharray="24 18"
                      />
                    </motion.svg>

                    {/* Orbiting Blue Signal Dot */}
                    <motion.div
                      animate={{ rotate: 360 }}
                      transition={{ duration: 5.5, repeat: Infinity, ease: 'linear' }}
                      className="absolute inset-2"
                    >
                      <span className="block h-2.5 w-2.5 -translate-x-1/2 rounded-full bg-[#3285FF] shadow-[0_0_12px_#3285FF] ml-1/2" />
                    </motion.div>

                    {/* Center Core */}
                    <motion.div
                      animate={{ scale: [1, 1.06, 1] }}
                      transition={{ duration: 2.8, repeat: Infinity, ease: 'easeInOut' }}
                      className="relative z-10 grid h-16 w-16 place-items-center rounded-full border border-black/10 bg-white shadow-[0_12px_30px_rgba(50,133,255,0.18)]"
                    >
                      <Sparkles size={22} className="text-[#2563EB]" />
                    </motion.div>
                  </div>

                  <p className="mt-6 font-mono text-[11px] uppercase tracking-[0.16em] text-[#52525B]">
                    Pre-Payment Firewall Standby
                  </p>
                  <h2 className="mt-2 text-[22px] font-bold tracking-[-0.02em] text-[#0A0A0A]">
                    Submit or drop a QR to inspect
                  </h2>
                  <p className="mx-auto mt-2 max-w-sm text-[13px] leading-[1.6] text-[#52525B]">
                    Evaluates VPA syntax, Unicode lookalikes, brand similarity, Redis reputation,
                    and ONNX ML risk score.
                  </p>
                </motion.div>
              ) : (
                <motion.div
                  key="result"
                  initial={{ opacity: 0, y: 12, scale: 0.98 }}
                  animate={{ opacity: 1, y: 0, scale: 1 }}
                  exit={{ opacity: 0, y: -8 }}
                  transition={{ type: 'spring', stiffness: 150, damping: 20 }}
                  className="space-y-5 rounded-2xl border border-black/[0.08] bg-white/90 p-5 shadow-sm backdrop-blur-md"
                >
                  <div className="flex flex-wrap items-center justify-between gap-4 border-b border-[#E4E4E7] pb-4">
                    <div className="flex items-center gap-4">
                      {/* Animated Radial Score Dial */}
                      <div className="relative grid h-16 w-16 shrink-0 place-items-center">
                        <svg viewBox="0 0 64 64" className="h-16 w-16 -rotate-90">
                          <circle
                            cx="32"
                            cy="32"
                            r="26"
                            fill="none"
                            stroke="#E4E4E7"
                            strokeWidth="5"
                          />
                          <motion.circle
                            cx="32"
                            cy="32"
                            r="26"
                            fill="none"
                            stroke={
                              result.riskCategory === 'HIGH'
                                ? '#DC2626'
                                : result.riskCategory === 'MEDIUM'
                                  ? '#D97706'
                                  : '#16A34A'
                            }
                            strokeWidth="5"
                            strokeLinecap="round"
                            strokeDasharray="163.36"
                            initial={{ strokeDashoffset: 163.36 }}
                            animate={{
                              strokeDashoffset:
                                163.36 - (163.36 * Math.min(100, Math.max(2, result.riskScore))) / 100,
                            }}
                            transition={{ duration: 0.9, ease: 'easeOut' }}
                          />
                        </svg>
                        <span className="absolute font-mono text-[15px] font-bold tabular-nums text-[#0A0A0A]">
                          {result.riskScore}
                        </span>
                      </div>

                      <div>
                        <div className="font-mono text-[10px] text-[#71717A]">
                          {result.transactionId} · {result.latencyMs} ms
                          {result.isDemoFallback ? ' · DEMO FALLBACK' : ''}
                        </div>
                        <h2 className="mt-0.5 text-[24px] font-bold leading-none tracking-tight text-[#0A0A0A]">
                          {result.riskCategory} RISK
                        </h2>
                      </div>
                    </div>

                    <span
                      className={`rounded-full border px-3 py-1 font-mono text-[11px] font-semibold ${
                        result.riskCategory === 'HIGH'
                          ? 'border-[#DC2626] bg-[#FEF2F2] text-[#991B1B]'
                          : result.riskCategory === 'MEDIUM'
                            ? 'border-[#D97706] bg-[#FFFBEB] text-[#92400E]'
                            : 'border-[#16A34A] bg-[#F0FDF4] text-[#166534]'
                      }`}
                    >
                      {result.recommendedIntervention}
                    </span>
                  </div>

                  {result.riskCategory === 'LOW' && (
                    <div className="border-l-2 border-[#16A34A] bg-white p-3.5 text-[12px] text-[#166534]">
                      <div className="flex items-center gap-2 font-semibold">
                        <CheckCircle2 size={14} />
                        <span>Low-Risk Status — Normal Payment Precautions</span>
                      </div>
                      <p className="mt-1 text-[#52525B]">
                        Verify the recipient name inside your UPI app before entering your PIN.
                      </p>
                    </div>
                  )}

                  {result.riskCategory === 'MEDIUM' && (
                    <div className="border-l-2 border-[#D97706] bg-white p-3.5 text-[12px] text-[#92400E]">
                      <div className="flex items-center gap-2 font-semibold">
                        <Clock size={14} />
                        <span>Medium-Risk Status — 30-Second Cooling Pause Demonstration</span>
                      </div>
                      <p className="mt-1 text-[#52525B]">
                        Pause and independently verify the receiver before proceeding.
                      </p>
                      <div className="mt-2 font-mono text-[12px] font-semibold tabular-nums text-[#0A0A0A]">
                        {coolingSeconds > 0
                          ? `Cooling pause active: ${coolingSeconds}s remaining`
                          : '30s cooling pause complete — verify carefully before continuing'}
                      </div>
                    </div>
                  )}

                  {result.riskCategory === 'HIGH' && (
                    <div className="border-l-2 border-[#DC2626] bg-white p-3.5 text-[12px] text-[#991B1B]">
                      <div className="flex items-center gap-2 font-semibold">
                        <Lock size={14} />
                        <span>High-Risk Status — Blocked Payment Handoff Demonstration</span>
                      </div>
                      <p className="mt-1 text-[#52525B]">
                        Payment handoff is stopped in this interface for your safety. ScamScanner is
                        advisory and does not control or freeze an actual bank account or transaction.
                      </p>
                      <div className="mt-3 flex flex-wrap items-center gap-3">
                        <button
                          type="button"
                          onClick={() => {
                            if (onReportScam) {
                              onReportScam(result.receiverVpa);
                            } else {
                              setReportNotice(`Prepared scam report for ${result.receiverVpa}.`);
                            }
                          }}
                          className="btn-primary py-1.5 px-3.5 text-[12px]"
                        >
                          <Flag size={12} />
                          <span>Report This Scam</span>
                        </button>
                        {reportNotice && (
                          <span className="text-[12px] text-[#0A0A0A]">{reportNotice}</span>
                        )}
                      </div>
                    </div>
                  )}

                  <div className="divide-y divide-[#E4E4E7] border-t border-[#E4E4E7] text-[12px]">
                    <div className="flex justify-between gap-4 py-2.5">
                      <span className="text-[#71717A]">Receiver VPA</span>
                      <span className="font-mono font-semibold">{result.receiverVpa}</span>
                    </div>
                    <div className="flex justify-between gap-4 py-2.5">
                      <span className="text-[#71717A]">Payment Intent</span>
                      <span className="font-mono font-semibold">{result.paymentIntent}</span>
                    </div>
                    <div className="flex justify-between gap-4 py-2.5">
                      <span className="text-[#71717A]">Brand Similarity</span>
                      <span className="text-right font-medium">{result.brandSimilarity}</span>
                    </div>
                    <div className="flex justify-between gap-4 py-2.5">
                      <span className="text-[#71717A]">Receiver Reputation</span>
                      <span className="text-right font-mono">{result.receiverReputation}</span>
                    </div>
                  </div>

                  {result.suspiciousIndicators.length > 0 && (
                    <div>
                      <div className="text-[11px] font-semibold uppercase tracking-wider text-[#71717A]">
                        Suspicious Indicators
                      </div>
                      <div className="mt-2 flex flex-wrap gap-1.5">
                        {result.suspiciousIndicators.map((ind) => (
                          <span
                            key={ind}
                            className="border border-[#D4D4D8] bg-white px-2 py-0.5 font-mono text-[11px] text-[#0A0A0A]"
                          >
                            {ind}
                          </span>
                        ))}
                      </div>
                    </div>
                  )}

                  {result.explanations.length > 0 && (
                    <ul className="space-y-1 border-t border-[#E4E4E7] pt-3 text-[12px] text-[#52525B]">
                      {result.explanations.map((exp, idx) => (
                        <li key={`${idx}-${exp}`} className="flex items-start gap-2">
                          <AlertTriangle size={13} className="mt-0.5 shrink-0 text-[#0A0A0A]" />
                          <span>{exp}</span>
                        </li>
                      ))}
                    </ul>
                  )}
                </motion.div>
              )}
              </AnimatePresence>
            </CornerBrackets>
          </div>
        </div>

        {/* Analysis History */}
        <section className="border-t border-[#E4E4E7] pt-10">
          <div className="flex items-baseline justify-between gap-4">
            <div>
              <h2 className="text-[22px] font-semibold text-[#0A0A0A]">Analysis History</h2>
              <p className="text-[12px] text-[#71717A]">
                Session checks and illustrative demo transactions.
              </p>
            </div>
            <span className="font-mono text-[11px] text-[#71717A]">
              {history.length} record(s)
            </span>
          </div>

          <div className="mt-4 overflow-x-auto border border-[#E4E4E7]">
            <table className="w-full text-left text-[12px]">
              <thead>
                <tr className="border-b border-[#E4E4E7] bg-[#FAFAFA] text-[11px] uppercase tracking-wider text-[#71717A]">
                  <th className="px-4 py-3 font-medium">Receiver VPA</th>
                  <th className="px-4 py-3 font-medium">Amount</th>
                  <th className="px-4 py-3 font-medium">Date &amp; Time</th>
                  <th className="px-4 py-3 font-medium">Risk Score</th>
                  <th className="px-4 py-3 font-medium">Risk Category</th>
                </tr>
              </thead>
              <tbody className="divide-y divide-[#E4E4E7]">
                {history.map((item) => (
                  <tr key={item.id} className="hover:bg-[#FAFAFA]">
                    <td className="px-4 py-3 font-mono font-semibold">{item.vpa}</td>
                    <td className="px-4 py-3 font-mono tabular-nums text-[#52525B]">
                      {formatINR(item.amount)}
                    </td>
                    <td className="px-4 py-3 text-[#71717A]">
                      {item.timestamp} {item.isDemo ? '(Demo)' : ''}
                    </td>
                    <td className="px-4 py-3 font-mono font-semibold tabular-nums">
                      {item.score}/100
                    </td>
                    <td className="px-4 py-3">
                      <span
                        className={`inline-block border px-2 py-0.5 font-mono text-[10px] font-semibold ${
                          item.category === 'HIGH'
                            ? 'border-[#DC2626] bg-[#FEF2F2] text-[#991B1B]'
                            : item.category === 'MEDIUM'
                              ? 'border-[#D97706] bg-[#FFFBEB] text-[#92400E]'
                              : 'border-[#16A34A] bg-[#F0FDF4] text-[#166534]'
                        }`}
                      >
                        {item.category}
                      </span>
                    </td>
                  </tr>
                ))}
              </tbody>
            </table>
          </div>
        </section>
      </main>
    </div>
  );
}
