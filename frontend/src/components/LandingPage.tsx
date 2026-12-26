import React, { useRef, useState } from 'react';
import { motion, useMotionValue, useScroll, useSpring, useTransform } from 'framer-motion';
import {
  Area,
  AreaChart,
  CartesianGrid,
  ResponsiveContainer,
  Tooltip,
  XAxis,
  YAxis,
} from 'recharts';
import {
  AlertTriangle,
  ArrowRight,
  ArrowUpRight,
  CheckCircle2,
  Download,
  Folder,
  Globe,
  HelpCircle,
  Home,
  Image as ImageIcon,
  MessageSquare,
  PhoneCall,
  Plus,
  QrCode,
  Settings,
  ShieldAlert,
  Sparkles,
} from 'lucide-react';
import extensionPopupImg from '../assets/extension-popup.png';
import handsOrbImg from '../assets/hands-orb-transparent.png';
import { apiUrl } from '../lib/api.ts';
import type { NavTab } from '../types.ts';
import { CornerBrackets } from './CornerBrackets.tsx';

function ReverseL({ className = '' }: { className?: string }) {
  return (
    <svg
      viewBox="0 0 14 14"
      fill="none"
      aria-hidden="true"
      className={`h-3.5 w-3.5 shrink-0 ${className}`}
    >
      <path
        d="M11.5 2.5V11.5H2.5"
        stroke="currentColor"
        strokeWidth="1.9"
        strokeLinecap="square"
      />
    </svg>
  );
}

interface LandingPageProps {
  onLaunchApp: (tab?: NavTab, prefillInput?: string) => void;
  statsSummary: {
    total: number;
    flagged: number;
    baselineSamples: number;
  };
}

const HEADLINE_WORDS = ['Stop', 'UPI', 'Fraud', 'Before', 'Your', 'Money', 'Moves.'];

const HOW_IT_WORKS = [
  {
    num: '01',
    title: 'Scan',
    description:
      'Capture any UPI QR code, upload a screenshot, or paste a raw upi:// payment link or VPA.',
  },
  {
    num: '02',
    title: 'Analyze',
    description:
      'Run deterministic Unicode & brand checks, Upstash Redis velocity, ONNX LightGBM, and Gemini AI fallback.',
  },
  {
    num: '03',
    title: 'Intervene',
    description:
      'Surface transparent LOW, MEDIUM, or HIGH risk verdicts and cooling pauses before you enter your UPI PIN.',
  },
  {
    num: '04',
    title: 'Report',
    description:
      'Alert the crowdsourced scam forum or export a structured 1930 cybercrime & bank nodal PDF dossier.',
  },
];

const SCAM_AWARENESS = [
  {
    index: '01',
    title: 'Digital Arrest Scam',
    vector: 'Video Call Impersonation · Fake Law Enforcement',
    redFlag: 'Coercive urgency demanding immediate "escrow verification" via UPI.',
    description:
      'Impersonators pose as cyber police, customs, or CBI officials on video calls and coerce victims into urgent "verification" UPI transfers under threat of arrest.',
    sampleUri: 'upi://pay?pa=cbi.cyberescrow@ybl&pn=Cyber%20Cell&am=48000&cu=INR',
  },
  {
    index: '02',
    title: 'Fake Electricity Bill Scam',
    vector: 'SMS Threat · Lookalike Utility VPA',
    redFlag: 'Homoglyph or digit-substituted VPA (e.g. besc0m) with same-night cutoff threat.',
    description:
      'SMS threats of same-night power disconnection direct users to lookalike utility VPAs or remote-access apps.',
    sampleUri: 'upi://pay?pa=besc0m.billdesk@okaxis&pn=BESCOM&am=14500&cu=INR',
  },
  {
    index: '03',
    title: 'QR Code Refund Scam',
    vector: 'Reverse-Flow QR · Marketplace Buyer Trap',
    redFlag: 'Scanning a QR code to "receive" money—UPI PIN always authorizes a debit.',
    description:
      'Fraudsters send a QR code promising a cashback or refund—scanning and entering your UPI PIN debits your account instead of crediting it.',
    sampleUri: 'upi://pay?pa=refund.claim-desk@paytm&pn=Instant%20Refund&am=5500&cu=INR',
  },
  {
    index: '04',
    title: 'Fake KYC Update Scam',
    vector: 'Malicious COLLECT / AutoPay MANDATE',
    redFlag: 'Untrusted COLLECT or recurring MANDATE request disguised as bank KYC.',
    description:
      'Phishing alerts claim your bank account will be blocked unless you approve a malicious COLLECT or AutoPay MANDATE request.',
    sampleUri: 'upi://collect?pa=kyc.verify-desk@okicici&pn=KYC%20Desk&am=19999&cu=INR',
  },
];

const THREAT_CURVE_DATA = [
  { window: '00:00', riskIndex: 22, blocked: 14 },
  { window: '04:00', riskIndex: 18, blocked: 11 },
  { window: '08:00', riskIndex: 41, blocked: 29 },
  { window: '12:00', riskIndex: 68, blocked: 52 },
  { window: '16:00', riskIndex: 59, blocked: 46 },
  { window: '20:00', riskIndex: 84, blocked: 71 },
  { window: '23:59', riskIndex: 48, blocked: 37 },
];

export function LandingPage({ onLaunchApp, statsSummary }: LandingPageProps) {
  const [quickInput, setQuickInput] = useState('');
  const [scanning, setScanning] = useState(false);
  const [scanError, setScanError] = useState<string | null>(null);
  const [activeScamIdx, setActiveScamIdx] = useState(0);
  const [installPanel, setInstallPanel] = useState<'app' | 'chrome' | null>(null);
  const [quickVerdict, setQuickVerdict] = useState<{
    vpa: string;
    score100: number;
    level: string;
    decision: string;
    reason: string;
    latencyMs: number;
    rawUri: string;
  } | null>(null);

  const heroVisualRef = useRef<HTMLDivElement | null>(null);

  // Scroll-linked vertical depth
  const { scrollYProgress } = useScroll({
    target: heroVisualRef,
    offset: ['start end', 'end start'],
  });
  const handsScrollY = useTransform(scrollYProgress, [0, 1], [16, -22]);

  // Mouse-reactive multi-layer spring parallax
  const mouseX = useMotionValue(0);
  const mouseY = useMotionValue(0);
  const smoothX = useSpring(mouseX, { stiffness: 120, damping: 24, mass: 0.8 });
  const smoothY = useSpring(mouseY, { stiffness: 120, damping: 24, mass: 0.8 });

  const orbitX = useTransform(smoothX, [-450, 450], [-10, 10]);
  const orbitY = useTransform(smoothY, [-300, 300], [-10, 10]);
  const handsMouseX = useTransform(smoothX, [-450, 450], [-14, 14]);
  const handsMouseY = useTransform(smoothY, [-300, 300], [-12, 12]);
  const pillsNearX = useTransform(smoothX, [-450, 450], [22, -22]);
  const pillsNearY = useTransform(smoothY, [-300, 300], [18, -18]);
  const pillsFarX = useTransform(smoothX, [-450, 450], [-28, 28]);
  const pillsFarY = useTransform(smoothY, [-300, 300], [-20, 20]);

  const handleHeroMouseMove = (e: React.MouseEvent<HTMLDivElement>) => {
    if (!heroVisualRef.current) return;
    const rect = heroVisualRef.current.getBoundingClientRect();
    mouseX.set(e.clientX - (rect.left + rect.width / 2));
    mouseY.set(e.clientY - (rect.top + rect.height / 2));
  };

  const handleHeroMouseLeave = () => {
    mouseX.set(0);
    mouseY.set(0);
  };

  const handleQuickScan = async (e: React.FormEvent) => {
    e.preventDefault();
    const target = quickInput.trim();
    if (!target) {
      setQuickVerdict(null);
      setScanError('Please enter a UPI ID or upi:// payment link.');
      return;
    }
    const upiUri = target.toLowerCase().startsWith('upi://')
      ? target
      : `upi://pay?pa=${encodeURIComponent(target)}&am=14500&cu=INR`;
    setScanning(true);
    setScanError(null);
    try {
      const res = await fetch(apiUrl('/api/v1/analyze'), {
        method: 'POST',
        headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify({
          upi_uri: upiUri,
          intent_source: 'whatsapp',
          amount: 14500,
        }),
      });
      const raw = await res.json().catch(() => ({}));
      if (!res.ok) throw new Error(raw.detail || 'Could not analyze that UPI link right now.');
      setQuickVerdict({
        vpa: raw.parsed_upi?.fields?.pa || target,
        score100: Math.round((Number(raw.risk_score) || 0) * 100),
        level: String(raw.risk_level || 'MEDIUM'),
        decision: String(raw.firewall_decision || 'WARN'),
        reason: raw.explanations?.[0] || 'Analysis complete.',
        latencyMs: Number(raw.latency_ms) || 0,
        rawUri: upiUri,
      });
    } catch (err) {
      setScanError(err instanceof Error ? err.message : 'Quick scan failed.');
    } finally {
      setScanning(false);
    }
  };

  const activeScam = SCAM_AWARENESS[activeScamIdx];

  return (
    <div className="bg-white text-[#0A0A0A]">
      {/* 1. HERO SECTION */}
      <section className="relative overflow-hidden border-b border-[#E4E4E7] bg-white">
        <div className="mx-auto max-w-[1280px] px-5 pb-10 pt-14 sm:px-8 lg:pt-20">
          {/* Centered Kinetic Editorial Headline */}
          <div className="mx-auto max-w-3xl text-center">
            <h1 className="flex flex-wrap justify-center gap-x-[0.28em] gap-y-1 text-[clamp(2.5rem,5.5vw,4.45rem)] font-bold leading-[1.04] tracking-[-0.038em] text-[#0A0A0A]">
              {HEADLINE_WORDS.map((word, i) => (
                <motion.span
                  key={`${word}-${i}`}
                  initial={{ opacity: 0, y: 24, rotate: 1.5 }}
                  animate={{ opacity: 1, y: 0, rotate: 0 }}
                  transition={{
                    type: 'spring',
                    stiffness: 130,
                    damping: 18,
                    delay: 0.06 + i * 0.045,
                  }}
                  className="inline-block"
                >
                  {word}
                </motion.span>
              ))}
            </h1>

            <motion.p
              initial={{ opacity: 0, y: 12 }}
              animate={{ opacity: 1, y: 0 }}
              transition={{ duration: 0.55, delay: 0.35 }}
              className="mx-auto mt-5 max-w-xl text-[15px] leading-[1.65] text-[#52525B] sm:text-[16px]"
            >
              An intelligent pre-payment protection platform that inspects UPI links, QR codes,
              brand lookalikes, and scam networks before you enter your PIN.
            </motion.p>

            {/* Minimal CTA Buttons */}
            <motion.div
              initial={{ opacity: 0, y: 12 }}
              animate={{ opacity: 1, y: 0 }}
              transition={{ duration: 0.5, delay: 0.44 }}
              className="mt-8 flex flex-wrap items-center justify-center gap-3"
            >
              <button
                type="button"
                onClick={() => onLaunchApp('shield')}
                className="btn-primary"
              >
                <span>Check a UPI ID</span>
                <span className="border-l border-white/25 pl-2.5">
                  <ReverseL />
                </span>
              </button>
              <button
                type="button"
                onClick={() => onLaunchApp('intel')}
                className="btn-secondary"
              >
                <span>Explore Threat Intelligence</span>
                <ReverseL className="text-[#52525B]" />
              </button>
              <button
                type="button"
                onClick={() => {
                  document
                    .getElementById('cross-platform-downloads')
                    ?.scrollIntoView({ behavior: 'smooth', block: 'start' });
                }}
                className="btn-secondary"
              >
                <Download size={14} className="text-[#2563EB]" />
                <span>Download App</span>
                <ReverseL className="text-[#52525B]" />
              </button>
            </motion.div>

            {/* Inline Quick-Scan Bar */}
            <motion.form
              initial={{ opacity: 0, y: 10 }}
              animate={{ opacity: 1, y: 0 }}
              transition={{ duration: 0.5, delay: 0.52 }}
              onSubmit={handleQuickScan}
              className="mx-auto mt-7 max-w-lg"
            >
              <div className="flex flex-col gap-2 sm:flex-row">
                <input
                  type="text"
                  value={quickInput}
                  onChange={(e) => setQuickInput(e.target.value)}
                  placeholder="Paste upi://pay link or VPA (e.g. besc0m.billdesk@okaxis)"
                  className="input-minimal flex-1 font-mono text-[12px]"
                />
                <button
                  type="submit"
                  disabled={scanning}
                  className="btn-secondary shrink-0 font-semibold"
                >
                  {scanning ? 'Scanning…' : 'Quick Scan'}
                </button>
              </div>
              {scanError && (
                <p className="mt-2 text-left text-[12px] text-[#DC2626]">{scanError}</p>
              )}
              {quickVerdict && (
                <motion.div
                  initial={{ opacity: 0, y: 6 }}
                  animate={{ opacity: 1, y: 0 }}
                  className="mt-3 flex flex-wrap items-center justify-between gap-2 rounded-2xl border border-[#0A0A0A]/15 bg-white/95 px-4 py-3 text-left text-[12px] shadow-lg backdrop-blur-md"
                >
                  <div>
                    <span className="font-mono font-semibold">{quickVerdict.vpa}</span>
                    <span className="ml-2 text-[#52525B]">
                      · {quickVerdict.level} ({quickVerdict.score100}/100) · {quickVerdict.latencyMs}ms
                    </span>
                    <div className="mt-0.5 text-[11px] text-[#71717A]">{quickVerdict.reason}</div>
                  </div>
                  <button
                    type="button"
                    onClick={() => onLaunchApp('shield', quickVerdict.rawUri)}
                    className="font-semibold underline underline-offset-4 cursor-pointer"
                  >
                    Full Report ┘
                  </button>
                </motion.div>
              )}
            </motion.form>
          </div>

          {/* KINETIC HERO STAGE: Seamless Stippled Hands + Orbital Rings + Glassmorphic Floating Pills */}
          <div
            ref={heroVisualRef}
            onMouseMove={handleHeroMouseMove}
            onMouseLeave={handleHeroMouseLeave}
            className="relative mx-auto mt-10 max-w-[1120px]"
          >
            <CornerBrackets className="blue-wash relative overflow-hidden px-4 pb-10 pt-10 sm:px-10 sm:pb-14 sm:pt-14">
              {/* Soft radial light-blue atmospheric glow */}
              <div
                aria-hidden="true"
                className="pointer-events-none absolute left-1/2 top-[44%] h-[420px] w-[420px] -translate-x-1/2 -translate-y-1/2 rounded-full bg-[radial-gradient(circle,rgba(50,133,255,0.20)_0%,rgba(147,197,253,0.10)_45%,transparent_72%)] blur-2xl"
              />

              {/* Floating blue dashed orb gliding from left side to right side in the background */}
              <motion.div
                aria-hidden="true"
                initial={{ left: '-14%', opacity: 0 }}
                animate={{
                  left: ['-14%', '50%', '114%'],
                  y: [0, -18, 8],
                  opacity: [0, 0.85, 0],
                }}
                transition={{
                  duration: 16,
                  repeat: Infinity,
                  ease: 'linear',
                  times: [0, 0.5, 1],
                }}
                className="pointer-events-none absolute top-[32%] z-0 -translate-y-1/2"
              >
                <motion.div
                  animate={{ rotate: 360 }}
                  transition={{ duration: 18, repeat: Infinity, ease: 'linear' }}
                  className="relative grid h-36 w-36 place-items-center rounded-full border border-dashed border-[#3285FF]/45 bg-[radial-gradient(circle,rgba(50,133,255,0.22)_0%,rgba(147,197,253,0.08)_55%,transparent_75%)] shadow-[0_0_36px_rgba(50,133,255,0.18)]"
                >
                  <div className="h-20 w-20 rounded-full border border-dashed border-[#3285FF]/35" />
                </motion.div>
              </motion.div>

              {/* LAYER 0: Rotating Concentric Telemetry Orbit Rings + Tether Lines */}
              <motion.svg
                style={{ x: orbitX, y: orbitY }}
                viewBox="0 0 900 500"
                aria-hidden="true"
                className="pointer-events-none absolute inset-0 h-full w-full opacity-60"
              >
                <motion.circle
                  cx="450"
                  cy="235"
                  r="145"
                  fill="none"
                  stroke="#0A0A0A"
                  strokeOpacity="0.12"
                  strokeWidth="1"
                  strokeDasharray="4 6"
                  animate={{ rotate: 360 }}
                  transition={{ duration: 48, repeat: Infinity, ease: 'linear' }}
                  style={{ originX: '450px', originY: '235px' }}
                />
                <motion.circle
                  cx="450"
                  cy="235"
                  r="210"
                  fill="none"
                  stroke="#3285FF"
                  strokeOpacity="0.18"
                  strokeWidth="1"
                  strokeDasharray="2 8"
                  animate={{ rotate: -360 }}
                  transition={{ duration: 64, repeat: Infinity, ease: 'linear' }}
                  style={{ originX: '450px', originY: '235px' }}
                />
                {/* Delicate orbital tether arcs */}
                <path
                  d="M 270 115 Q 355 150 405 195"
                  fill="none"
                  stroke="#0A0A0A"
                  strokeOpacity="0.12"
                  strokeDasharray="3 4"
                />
                <path
                  d="M 635 125 Q 545 155 495 195"
                  fill="none"
                  stroke="#0A0A0A"
                  strokeOpacity="0.12"
                  strokeDasharray="3 4"
                />
                <path
                  d="M 245 270 Q 335 255 385 245"
                  fill="none"
                  stroke="#0A0A0A"
                  strokeOpacity="0.12"
                  strokeDasharray="3 4"
                />
                <path
                  d="M 655 275 Q 565 260 515 245"
                  fill="none"
                  stroke="#0A0A0A"
                  strokeOpacity="0.12"
                  strokeDasharray="3 4"
                />
              </motion.svg>

              {/* LAYER 1: Seamless Stippled Hands & Orb (Radial Edge Mask + Multiply Blend) */}
              <motion.div
                style={{ x: handsMouseX, y: handsScrollY }}
                initial={{ opacity: 0, scale: 0.94 }}
                animate={{ opacity: 1, scale: 1 }}
                transition={{ type: 'spring', stiffness: 85, damping: 18, delay: 0.15 }}
                className="relative z-10 mx-auto max-w-[520px]"
              >
                <motion.div style={{ y: handsMouseY }}>
                  <motion.div
                    animate={{ y: [0, -10, 0], rotate: [-0.45, 0.45, -0.45] }}
                    transition={{ duration: 6, repeat: Infinity, ease: 'easeInOut' }}
                  >
                    <img
                      src={handsOrbImg}
                      alt="Monochrome stippled illustration of two human hands cradling a glowing digital security orb"
                      className="mx-auto h-auto w-full select-none contrast-[1.08]"
                      style={{
                        maskImage:
                          'radial-gradient(ellipse 84% 84% at 50% 48%, black 66%, transparent 98%)',
                        WebkitMaskImage:
                          'radial-gradient(ellipse 84% 84% at 50% 48%, black 66%, transparent 98%)',
                      }}
                      draggable={false}
                    />
                  </motion.div>
                </motion.div>
              </motion.div>

              {/* LAYER 2: 6 Organic Glassmorphic Floating Elements (Mouse Parallax + Continuous Float) */}
              {/* 1. Floating UPI Payment Verification Pill (Top Left) */}
              <motion.div
                style={{ x: pillsNearX, y: pillsNearY }}
                initial={{ opacity: 0, scale: 0.85, x: -30 }}
                animate={{ opacity: 1, scale: 1, x: 0 }}
                transition={{ type: 'spring', stiffness: 110, damping: 18, delay: 0.25 }}
                className="hidden lg:block lg:absolute lg:left-8 lg:top-10 lg:z-20"
              >
                <motion.div
                  animate={{ y: [0, -10, 0], rotate: [-1.2, 0.8, -1.2] }}
                  transition={{ duration: 5.4, repeat: Infinity, ease: 'easeInOut' }}
                  whileHover={{ scale: 1.04 }}
                  className="flex items-center gap-3 rounded-full border border-black/[0.08] bg-white/80 px-4 py-2.5 shadow-[0_18px_40px_rgba(15,23,42,0.07)] backdrop-blur-xl"
                >
                  <span className="grid h-8 w-8 place-items-center rounded-full bg-[#0A0A0A] text-white">
                    <CheckCircle2 size={14} />
                  </span>
                  <div className="pr-1">
                    <div className="font-mono text-[11px] font-semibold text-[#0A0A0A]">
                      merchant@okaxis
                    </div>
                    <div className="text-[10px] text-[#52525B]">
                      Syntax Valid · <span className="font-mono font-semibold">₹2,450</span>
                    </div>
                  </div>
                </motion.div>
              </motion.div>

              {/* 2. Suspicious Transaction Warning Token (Mid Left) */}
              <motion.div
                style={{ x: pillsFarX, y: pillsFarY }}
                initial={{ opacity: 0, scale: 0.85, x: -36 }}
                animate={{ opacity: 1, scale: 1, x: 0 }}
                transition={{ type: 'spring', stiffness: 105, damping: 17, delay: 0.36 }}
                className="hidden lg:block lg:absolute lg:left-4 lg:top-[44%] lg:z-20"
              >
                <motion.div
                  animate={{ y: [0, 12, 0], rotate: [1, -1, 1], scale: [1, 1.02, 1] }}
                  transition={{ duration: 6.2, repeat: Infinity, ease: 'easeInOut', delay: 0.4 }}
                  whileHover={{ scale: 1.04 }}
                  className="rounded-2xl border border-red-500/25 bg-white/85 px-4 py-3 shadow-[0_20px_44px_rgba(220,38,38,0.08)] backdrop-blur-xl"
                >
                  <div className="flex items-center gap-2 font-mono text-[10px] font-semibold text-[#DC2626]">
                    <span className="relative flex h-2 w-2">
                      <span className="absolute inline-flex h-full w-full animate-ping rounded-full bg-red-500 opacity-75" />
                      <span className="relative inline-flex h-2 w-2 rounded-full bg-red-600" />
                    </span>
                    <AlertTriangle size={11} />
                    <span>HOMOGLYPH ALERT · HIGH</span>
                  </div>
                  <div className="mt-1 font-mono text-[12px] font-semibold text-[#0A0A0A]">
                    besc0m.billdesk@ybl
                  </div>
                  <div className="mt-0.5 text-[10px] text-[#71717A]">
                    Brand similarity 92% · &ldquo;0&rdquo; spoof
                  </div>
                </motion.div>
              </motion.div>

              {/* 3. QR Code Scanning Preview Pill (Bottom Left) */}
              <motion.div
                style={{ x: pillsNearX, y: pillsFarY }}
                initial={{ opacity: 0, scale: 0.85, y: 20 }}
                animate={{ opacity: 1, scale: 1, y: 0 }}
                transition={{ type: 'spring', stiffness: 115, damping: 18, delay: 0.48 }}
                className="hidden lg:block lg:absolute lg:bottom-8 lg:left-14 lg:z-20"
              >
                <motion.div
                  animate={{ y: [0, -8, 0], rotate: [-0.6, 1, -0.6] }}
                  transition={{ duration: 4.9, repeat: Infinity, ease: 'easeInOut', delay: 0.7 }}
                  whileHover={{ scale: 1.04 }}
                  className="flex items-center gap-3 rounded-2xl border border-black/[0.08] bg-white/80 px-3.5 py-2.5 shadow-[0_16px_38px_rgba(15,23,42,0.07)] backdrop-blur-xl"
                >
                  <div className="relative grid h-10 w-10 place-items-center rounded-xl bg-[#0A0A0A]/5">
                    <QrCode size={22} className="text-[#0A0A0A]" />
                    <motion.div
                      animate={{ y: [-12, 12, -12] }}
                      transition={{ duration: 2.1, repeat: Infinity, ease: 'easeInOut' }}
                      className="absolute inset-x-1.5 h-[1.5px] rounded-full bg-[#3285FF] shadow-[0_0_8px_#3285FF]"
                    />
                  </div>
                  <div>
                    <div className="font-mono text-[10px] uppercase tracking-wider text-[#71717A]">
                      QR Inspector
                    </div>
                    <div className="text-[12px] font-semibold text-[#0A0A0A]">
                      Local Decode Active
                    </div>
                  </div>
                </motion.div>
              </motion.div>

              {/* 4. Verified Merchant Badge Pill (Top Right) */}
              <motion.div
                style={{ x: pillsFarX, y: pillsNearY }}
                initial={{ opacity: 0, scale: 0.85, x: 30 }}
                animate={{ opacity: 1, scale: 1, x: 0 }}
                transition={{ type: 'spring', stiffness: 110, damping: 18, delay: 0.28 }}
                className="hidden lg:block lg:absolute lg:right-10 lg:top-12 lg:z-20"
              >
                <motion.div
                  animate={{ y: [0, 9, 0], rotate: [0.8, -0.8, 0.8] }}
                  transition={{ duration: 5.7, repeat: Infinity, ease: 'easeInOut', delay: 0.2 }}
                  whileHover={{ scale: 1.04 }}
                  className="flex items-center gap-2.5 rounded-full border border-black/[0.08] bg-white/80 px-4 py-2.5 shadow-[0_18px_40px_rgba(15,23,42,0.07)] backdrop-blur-xl"
                >
                  <span className="h-2 w-2 rounded-full bg-emerald-500" />
                  <span className="font-mono text-[11px] font-semibold text-[#0A0A0A]">
                    Merchant Registry
                  </span>
                  <span className="rounded-full bg-[#0A0A0A]/5 px-2 py-0.5 font-mono text-[10px] text-[#52525B]">
                    Known Handle
                  </span>
                </motion.div>
              </motion.div>

              {/* 5. AI Risk Score Orbital Token (Mid Right) */}
              <motion.div
                style={{ x: pillsNearX, y: pillsFarY }}
                initial={{ opacity: 0, scale: 0.85, x: 36 }}
                animate={{ opacity: 1, scale: 1, x: 0 }}
                transition={{ type: 'spring', stiffness: 105, damping: 17, delay: 0.4 }}
                className="hidden lg:block lg:absolute lg:right-6 lg:top-[41%] lg:z-20"
              >
                <motion.div
                  animate={{ y: [0, -11, 0], scale: [1, 1.025, 1] }}
                  transition={{ duration: 5.1, repeat: Infinity, ease: 'easeInOut', delay: 0.5 }}
                  whileHover={{ scale: 1.04 }}
                  className="flex items-center gap-3.5 rounded-full border border-[#3285FF]/25 bg-white/85 px-4 py-2.5 text-[#0A0A0A] shadow-[0_18px_42px_rgba(50,133,255,0.12)] backdrop-blur-xl"
                >
                  <div className="relative grid h-11 w-11 place-items-center">
                    <svg viewBox="0 0 36 36" className="h-11 w-11 -rotate-90">
                      <circle
                        cx="18"
                        cy="18"
                        r="15"
                        fill="none"
                        stroke="#E4E4E7"
                        strokeWidth="3"
                      />
                      <motion.circle
                        cx="18"
                        cy="18"
                        r="15"
                        fill="none"
                        stroke="#3285FF"
                        strokeWidth="3"
                        strokeLinecap="round"
                        strokeDasharray="94.2"
                        initial={{ strokeDashoffset: 94.2 }}
                        animate={{ strokeDashoffset: 8.5 }}
                        transition={{ duration: 1.4, delay: 0.6, ease: 'easeOut' }}
                      />
                    </svg>
                    <span className="absolute font-mono text-[11px] font-bold tabular-nums text-[#0A0A0A]">
                      0.91
                    </span>
                  </div>
                  <div className="pr-1">
                    <div className="font-mono text-[10px] uppercase tracking-wider text-[#71717A]">
                      ONNX + SHAP
                    </div>
                    <div className="mt-0.5 text-[12px] font-semibold text-[#0A0A0A]">
                      Risk Score · <span className="text-[#2563EB]">18 ms</span>
                    </div>
                  </div>
                </motion.div>
              </motion.div>

              {/* 6. Transaction Protection Notification Pill (Bottom Right) */}
              <motion.div
                style={{ x: pillsFarX, y: pillsNearY }}
                initial={{ opacity: 0, scale: 0.85, y: 20 }}
                animate={{ opacity: 1, scale: 1, y: 0 }}
                transition={{ type: 'spring', stiffness: 112, damping: 18, delay: 0.52 }}
                className="hidden lg:block lg:absolute lg:bottom-9 lg:right-12 lg:z-20"
              >
                <motion.div
                  animate={{ y: [0, 8, 0], rotate: [-0.8, 0.7, -0.8] }}
                  transition={{ duration: 5.9, repeat: Infinity, ease: 'easeInOut', delay: 0.9 }}
                  whileHover={{ scale: 1.04 }}
                  className="flex items-center gap-2.5 rounded-full border border-black/[0.08] bg-white/80 px-4 py-2.5 shadow-[0_18px_40px_rgba(15,23,42,0.07)] backdrop-blur-xl"
                >
                  <span className="grid h-7 w-7 place-items-center rounded-full bg-[#3285FF]/15 text-[#0A0A0A]">
                    <ShieldAlert size={13} />
                  </span>
                  <div className="pr-1">
                    <div className="text-[11px] font-semibold text-[#0A0A0A]">
                      30s Cooling Pause Active
                    </div>
                    <div className="font-mono text-[10px] text-[#71717A]">
                      COLLECT / MANDATE guard
                    </div>
                  </div>
                </motion.div>
              </motion.div>

              {/* MOBILE / TABLET COMPACT PILL CLUSTER */}
              <div className="mt-6 grid grid-cols-1 gap-2.5 sm:grid-cols-2 lg:hidden">
                <div className="rounded-full border border-black/10 bg-white/85 px-4 py-2.5 backdrop-blur-md">
                  <div className="font-mono text-[11px] font-semibold">
                    merchant@okaxis · ₹2,450 · Valid
                  </div>
                </div>
                <div className="rounded-full border border-red-500/25 bg-white/85 px-4 py-2.5 backdrop-blur-md">
                  <div className="font-mono text-[11px] font-semibold text-[#DC2626]">
                    HIGH · besc0m.billdesk@ybl
                  </div>
                </div>
                <div className="rounded-full border border-[#3285FF]/25 bg-white/85 px-4 py-2.5 text-[#0A0A0A] backdrop-blur-md">
                  <div className="font-mono text-[11px] font-semibold">
                    AI Risk 0.91 · ONNX + SHAP · <span className="text-[#2563EB]">18 ms</span>
                  </div>
                </div>
                <div className="rounded-full border border-black/10 bg-white/85 px-4 py-2.5 backdrop-blur-md">
                  <div className="font-mono text-[11px] font-semibold">
                    30s Cooling Pause · Local QR Scan
                  </div>
                </div>
              </div>
            </CornerBrackets>
          </div>
        </div>
      </section>

      {/* 2. ECOSYSTEM ARCHITECTURE STRIP */}
      <section className="border-b border-[#E4E4E7] bg-white">
        <div className="mx-auto max-w-[1280px] px-5 py-6 sm:px-8">
          <CornerBrackets size="sm" className="px-4 py-4">
            <div className="flex flex-wrap items-center justify-between gap-4 font-mono text-[11px] text-[#71717A] sm:text-[12px]">
              <span>UPI URI PARSER</span>
              <span>UNICODE HOMOGLYPH GUARD</span>
              <span>UPSTASH REDIS VELOCITY</span>
              <span>LIGHTGBM ONNX</span>
              <span>ASYNC SHAP</span>
              <span>GEMINI AI FALLBACK</span>
            </div>
          </CornerBrackets>
        </div>
      </section>

      {/* 3. PLATFORM STATISTICS (Oversized Editorial Typography) */}
      <motion.section
        initial={{ opacity: 0, y: 20 }}
        whileInView={{ opacity: 1, y: 0 }}
        viewport={{ once: true, amount: 0.25 }}
        transition={{ duration: 0.55 }}
        className="border-b border-[#E4E4E7] bg-white"
      >
        <div className="mx-auto max-w-[1280px] px-5 py-16 sm:px-8 lg:py-20">
          <div className="grid grid-cols-2 gap-y-10 divide-[#E4E4E7] lg:grid-cols-4 lg:divide-x">
            <div className="pr-6">
              <div className="text-[44px] font-bold leading-none tracking-[-0.04em] tabular-nums text-[#0A0A0A] sm:text-[54px]">
                {(statsSummary.total > 0 ? statsSummary.total : 148920).toLocaleString('en-IN')}
              </div>
              <div className="mt-3 text-[13px] font-medium text-[#52525B]">
                Transactions Analyzed ({statsSummary.total > 0 ? 'Live' : 'Demo'})
              </div>
            </div>
            <div className="lg:px-8">
              <div className="text-[44px] font-bold leading-none tracking-[-0.04em] tabular-nums text-[#0A0A0A] sm:text-[54px]">
                {(statsSummary.flagged > 0 ? statsSummary.flagged : 12480).toLocaleString('en-IN')}
              </div>
              <div className="mt-3 text-[13px] font-medium text-[#52525B]">
                Suspicious VPAs Reported
              </div>
            </div>
            <div className="pr-6 lg:px-8">
              <div className="text-[44px] font-bold leading-none tracking-[-0.04em] tabular-nums text-[#0A0A0A] sm:text-[54px]">
                3,840+
              </div>
              <div className="mt-3 text-[13px] font-medium text-[#52525B]">
                Threats Detected (Demo)
              </div>
            </div>
            <div className="lg:pl-8">
              <div className="text-[44px] font-bold leading-none tracking-[-0.04em] tabular-nums text-[#0A0A0A] sm:text-[54px]">
                18 ms
              </div>
              <div className="mt-3 text-[13px] font-medium text-[#52525B]">
                ML Inference Latency (Illustrative)
              </div>
            </div>
          </div>
        </div>
      </motion.section>

      {/* 4. HOW IT WORKS (Connected Editorial Process) */}
      <section className="border-b border-[#E4E4E7] bg-[#FAFAFA]">
        <div className="mx-auto max-w-[1280px] px-5 py-20 sm:px-8 lg:py-24">
          <div className="flex flex-wrap items-end justify-between gap-6">
            <div className="max-w-xl">
              <div className="font-mono text-[11px] uppercase tracking-[0.14em] text-[#71717A]">
                Pre-Payment Pipeline
              </div>
              <h2 className="mt-2.5 text-[32px] font-bold tracking-[-0.03em] text-[#0A0A0A] sm:text-[38px]">
                Four stages before you authorize any UPI transfer
              </h2>
            </div>
            <p className="max-w-sm text-[13px] leading-[1.6] text-[#52525B]">
              Every scan passes through deterministic security checks, velocity counters, and ML
              scoring in milliseconds.
            </p>
          </div>

          <div className="relative mt-14">
            <div
              aria-hidden="true"
              className="hidden lg:block lg:absolute lg:left-0 lg:right-0 lg:top-4 lg:h-px lg:bg-[#D4D4D8]"
            />
            <div className="grid grid-cols-1 gap-10 md:grid-cols-2 lg:grid-cols-4 lg:gap-8">
              {HOW_IT_WORKS.map((step, idx) => (
                <motion.div
                  key={step.num}
                  initial={{ opacity: 0, y: 18 }}
                  whileInView={{ opacity: 1, y: 0 }}
                  viewport={{ once: true, amount: 0.2 }}
                  transition={{ duration: 0.45, delay: idx * 0.08 }}
                  className="relative pt-1"
                >
                  <div className="relative z-10 inline-flex h-8 items-center rounded-full border border-[#0A0A0A] bg-white px-3.5 font-mono text-[11px] font-semibold text-[#0A0A0A]">
                    {step.num}
                  </div>
                  <h3 className="mt-5 text-[20px] font-bold tracking-[-0.02em] text-[#0A0A0A]">
                    {step.title}
                  </h3>
                  <p className="mt-2 text-[13px] leading-[1.65] text-[#52525B]">
                    {step.description}
                  </p>
                </motion.div>
              ))}
            </div>
          </div>
        </div>
      </section>

      {/* 5. CORE CAPABILITIES (Alternating Asymmetrical Editorial Splits) */}
      <section className="border-b border-[#E4E4E7] bg-white">
        <div className="mx-auto max-w-[1280px] divide-y divide-[#E4E4E7] px-5 sm:px-8">
          {/* Split 1 */}
          <motion.div
            initial={{ opacity: 0, y: 20 }}
            whileInView={{ opacity: 1, y: 0 }}
            viewport={{ once: true, amount: 0.2 }}
            transition={{ duration: 0.5 }}
            className="grid grid-cols-1 items-center gap-10 py-16 lg:grid-cols-12 lg:py-20"
          >
            <div className="lg:col-span-5">
              <div className="font-mono text-[11px] uppercase tracking-[0.14em] text-[#71717A]">
                01 · AI Fraud Detection &amp; Intent Firewall
              </div>
              <h2 className="mt-3 text-[28px] font-bold tracking-[-0.03em] text-[#0A0A0A] sm:text-[34px]">
                Deterministic firewall rules meet 12-feature ONNX &amp; Gemini AI
              </h2>
              <p className="mt-3 text-[14px] leading-[1.65] text-[#52525B]">
                Parses PAY, COLLECT, and MANDATE URIs, detects Cyrillic/Greek homoglyphs and brand
                impersonation, and invokes database-first Gemini AI analysis for unknown VPAs.
              </p>
              <button
                type="button"
                onClick={() => onLaunchApp('shield')}
                className="btn-primary mt-6"
              >
                <span>Open Fraud Detection</span>
                <span className="border-l border-white/25 pl-2.5">
                  <ReverseL />
                </span>
              </button>
            </div>
            <div className="lg:col-span-7">
              <CornerBrackets size="sm" className="blue-wash relative overflow-hidden p-6 sm:p-8">
                <div className="flex items-center justify-between">
                  <div className="inline-flex items-center gap-2 font-mono text-[10px] font-semibold uppercase tracking-[0.14em] text-[#0A0A0A]">
                    <span className="h-2 w-2 animate-pulse rounded-full bg-[#3285FF]" />
                    <span>Signal Flow · besc0m.billdesk@okaxis</span>
                  </div>
                  <span className="font-mono text-[11px] text-[#52525B]">18 ms</span>
                </div>

                {/* Unified Interactive SVG Signal-Flow Schematic + Radial Gauge */}
                <div className="mt-5 grid grid-cols-1 items-center gap-6 sm:grid-cols-12">
                  <div className="sm:col-span-8">
                    <svg
                      viewBox="0 0 420 150"
                      className="h-auto w-full"
                      aria-label="Unified pre-payment firewall signal flow"
                    >
                      {/* Connecting flow paths */}
                      <path
                        d="M 46 42 C 115 42, 115 108, 190 108 C 265 108, 265 42, 340 42"
                        fill="none"
                        stroke="#CBD5E1"
                        strokeWidth="1.5"
                      />
                      <motion.path
                        d="M 46 42 C 115 42, 115 108, 190 108 C 265 108, 265 42, 340 42"
                        fill="none"
                        stroke="#3285FF"
                        strokeWidth="2"
                        strokeDasharray="10 18"
                        animate={{ strokeDashoffset: [0, -56] }}
                        transition={{ duration: 2.2, repeat: Infinity, ease: 'linear' }}
                      />

                      {/* Node 1: URI & Unicode */}
                      <circle cx="46" cy="42" r="18" fill="#FFFFFF" stroke="#0A0A0A" strokeWidth="1.5" />
                      <text x="46" y="46" textAnchor="middle" fill="#0A0A0A" fontSize="9" fontFamily="JetBrains Mono" fontWeight="700">
                        URI
                      </text>
                      <text x="46" y="76" textAnchor="middle" fill="#DC2626" fontSize="9" fontFamily="JetBrains Mono">
                        Homoglyph &quot;0&quot;
                      </text>

                      {/* Node 2: Brand & Redis */}
                      <circle cx="190" cy="108" r="20" fill="#FFFFFF" stroke="#3285FF" strokeWidth="1.75" />
                      <text x="190" y="112" textAnchor="middle" fill="#0A0A0A" fontSize="9" fontFamily="JetBrains Mono" fontWeight="700">
                        92%
                      </text>
                      <text x="190" y="142" textAnchor="middle" fill="#52525B" fontSize="9" fontFamily="JetBrains Mono">
                        BESCOM Brand Match
                      </text>

                      {/* Node 3: ONNX + Gemini */}
                      <circle cx="340" cy="42" r="22" fill="#0A0A0A" />
                      <text x="340" y="46" textAnchor="middle" fill="#FFFFFF" fontSize="10" fontFamily="JetBrains Mono" fontWeight="700">
                        0.89
                      </text>
                      <text x="340" y="78" textAnchor="middle" fill="#0A0A0A" fontSize="9" fontFamily="JetBrains Mono" fontWeight="600">
                        ONNX + Gemini
                      </text>
                    </svg>
                  </div>

                  {/* Radial Risk Score Dial */}
                  <div className="flex flex-col items-center justify-center border-t border-[#E4E4E7] pt-4 sm:col-span-4 sm:border-l sm:border-t-0 sm:pl-5 sm:pt-0">
                    <div className="relative grid h-24 w-24 place-items-center">
                      <svg viewBox="0 0 80 80" className="h-24 w-24 -rotate-90">
                        <circle
                          cx="40"
                          cy="40"
                          r="33"
                          fill="none"
                          stroke="#E4E4E7"
                          strokeWidth="6"
                        />
                        <motion.circle
                          cx="40"
                          cy="40"
                          r="33"
                          fill="none"
                          stroke="#DC2626"
                          strokeWidth="6"
                          strokeLinecap="round"
                          strokeDasharray="207.3"
                          initial={{ strokeDashoffset: 207.3 }}
                          whileInView={{ strokeDashoffset: 22.8 }}
                          viewport={{ once: true }}
                          transition={{ duration: 1.2, ease: 'easeOut' }}
                        />
                      </svg>
                      <div className="absolute text-center">
                        <div className="font-mono text-[18px] font-bold leading-none text-[#0A0A0A]">
                          89
                        </div>
                        <div className="font-mono text-[9px] text-[#DC2626]">HIGH</div>
                      </div>
                    </div>
                    <div className="mt-2 font-mono text-[10px] font-semibold text-[#DC2626]">
                      BLOCK HANDOFF
                    </div>
                  </div>
                </div>
              </CornerBrackets>
            </div>
          </motion.div>

          {/* Split 2 */}
          <motion.div
            initial={{ opacity: 0, y: 20 }}
            whileInView={{ opacity: 1, y: 0 }}
            viewport={{ once: true, amount: 0.2 }}
            transition={{ duration: 0.5 }}
            className="grid grid-cols-1 items-center gap-10 py-16 lg:grid-cols-12 lg:py-20"
          >
            <div className="order-2 lg:order-1 lg:col-span-7">
              <CornerBrackets size="sm" className="blue-wash p-6 sm:p-8">
                <div className="grid grid-cols-1 gap-4 sm:grid-cols-2">
                  {/* Animated QR Scanner Visual */}
                  <div className="rounded-2xl border border-black/[0.08] bg-white/90 p-5 backdrop-blur-md">
                    <div className="flex items-center justify-between font-mono text-[10px] text-[#71717A]">
                      <span>LOCAL QR INSPECTOR</span>
                      <span className="text-[#2563EB]">jsQR</span>
                    </div>
                    <div className="mt-4 flex items-center gap-4">
                      <div className="relative grid h-14 w-14 shrink-0 place-items-center rounded-xl border border-black/15 bg-[#FAFAFA]">
                        <QrCode size={30} className="text-[#0A0A0A]" />
                        <motion.div
                          animate={{ y: [-16, 16, -16] }}
                          transition={{ duration: 2.2, repeat: Infinity, ease: 'easeInOut' }}
                          className="absolute inset-x-2 h-[2px] rounded-full bg-[#3285FF] shadow-[0_0_8px_#3285FF]"
                        />
                      </div>
                      <div className="min-w-0">
                        <div className="truncate font-mono text-[12px] font-semibold text-[#0A0A0A]">
                          refund.claim@paytm
                        </div>
                        <div className="mt-1 text-[11px] text-[#52525B]">
                          Exposes reverse-flow debit before PIN entry.
                        </div>
                      </div>
                    </div>
                  </div>

                  {/* Animated Money Mule Fan-out Visual */}
                  <div className="rounded-2xl border border-black/[0.08] bg-white/90 p-5 backdrop-blur-md">
                    <div className="flex items-center justify-between font-mono text-[10px] text-[#71717A]">
                      <span>MULE FAN-OUT (60S)</span>
                      <Sparkles size={13} className="text-[#3285FF]" />
                    </div>
                    <svg viewBox="0 0 220 72" className="mt-2 h-16 w-full" aria-hidden="true">
                      <motion.line
                        x1="28"
                        y1="36"
                        x2="110"
                        y2="16"
                        stroke="#3285FF"
                        strokeWidth="1.5"
                        strokeDasharray="4 4"
                        animate={{ strokeDashoffset: [0, -16] }}
                        transition={{ duration: 1.5, repeat: Infinity, ease: 'linear' }}
                      />
                      <motion.line
                        x1="28"
                        y1="36"
                        x2="110"
                        y2="56"
                        stroke="#0A0A0A"
                        strokeOpacity="0.35"
                        strokeWidth="1.5"
                        strokeDasharray="4 4"
                        animate={{ strokeDashoffset: [0, -16] }}
                        transition={{ duration: 1.8, repeat: Infinity, ease: 'linear' }}
                      />
                      <motion.line
                        x1="110"
                        y1="16"
                        x2="192"
                        y2="24"
                        stroke="#3285FF"
                        strokeWidth="1.5"
                        strokeDasharray="4 4"
                        animate={{ strokeDashoffset: [0, -16] }}
                        transition={{ duration: 1.4, repeat: Infinity, ease: 'linear' }}
                      />
                      <circle cx="28" cy="36" r="7" fill="#0A0A0A" />
                      <circle cx="110" cy="16" r="6" fill="#3285FF" />
                      <circle cx="110" cy="56" r="5" fill="#71717A" />
                      <circle cx="192" cy="24" r="6" fill="#0A0A0A" />
                    </svg>
                    <div className="font-mono text-[10px] text-[#52525B]">
                      Redis sliding window · Rapid pass-through
                    </div>
                  </div>
                </div>
              </CornerBrackets>
            </div>
            <div className="order-1 lg:order-2 lg:col-span-5">
              <div className="font-mono text-[11px] uppercase tracking-[0.14em] text-[#71717A]">
                02 · QR Security &amp; Money Mule Intelligence
              </div>
              <h2 className="mt-3 text-[28px] font-bold tracking-[-0.03em] text-[#0A0A0A] sm:text-[34px]">
                Catch reverse-flow QRs and rapid money-hopping
              </h2>
              <p className="mt-3 text-[14px] leading-[1.65] text-[#52525B]">
                Verify any QR screenshot locally without uploading sensitive images, and inspect
                60-second velocity anomalies tracked in Upstash Redis.
              </p>
              <button
                type="button"
                onClick={() => onLaunchApp('qr')}
                className="btn-secondary mt-6"
              >
                <span>Inspect QR or Link</span>
                <ReverseL className="text-[#52525B]" />
              </button>
            </div>
          </motion.div>

          {/* Split 3 */}
          <motion.div
            initial={{ opacity: 0, y: 20 }}
            whileInView={{ opacity: 1, y: 0 }}
            viewport={{ once: true, amount: 0.2 }}
            transition={{ duration: 0.5 }}
            className="grid grid-cols-1 items-center gap-10 py-16 lg:grid-cols-12 lg:py-20"
          >
            <div className="lg:col-span-5">
              <div className="font-mono text-[11px] uppercase tracking-[0.14em] text-[#71717A]">
                03 · Community Forum &amp; 1930 Dossier
              </div>
              <h2 className="mt-3 text-[28px] font-bold tracking-[-0.03em] text-[#0A0A0A] sm:text-[34px]">
                From community reporting to 1930 cybercrime PDFs
              </h2>
              <p className="mt-3 text-[14px] leading-[1.65] text-[#52525B]">
                Submit suspicious VPAs for moderator-verified blacklisting, or compile your UTR,
                timestamps, and evidence into a structured supporting dossier for 1930 and your bank.
              </p>
              <div className="mt-6 flex flex-wrap gap-3">
                <button
                  type="button"
                  onClick={() => onLaunchApp('forum')}
                  className="btn-secondary"
                >
                  <span>Scam Forum</span>
                  <ReverseL className="text-[#52525B]" />
                </button>
                <button
                  type="button"
                  onClick={() => onLaunchApp('report1930')}
                  className="btn-primary"
                >
                  <span>1930 Report</span>
                  <span className="border-l border-white/25 pl-2.5">
                    <ReverseL />
                  </span>
                </button>
              </div>
            </div>
            <div className="lg:col-span-7">
              <CornerBrackets size="sm" className="blue-wash p-6 sm:p-8">
                <div className="rounded-2xl border border-black/[0.08] bg-white/90 p-5 shadow-[0_14px_34px_rgba(15,23,42,0.06)] backdrop-blur-md">
                  <div className="flex flex-wrap items-center justify-between gap-2 border-b border-[#E4E4E7] pb-3 font-mono text-[11px]">
                    <span className="font-semibold text-[#0A0A0A]">
                      SUPPORTING INCIDENT DOSSIER · 1930
                    </span>
                    <span className="inline-flex items-center gap-1.5 rounded-full border border-[#3285FF]/30 bg-[#3285FF]/10 px-2.5 py-0.5 text-[10px] font-semibold text-[#2563EB]">
                      SHA-256 TRACKED
                    </span>
                  </div>
                  <div className="mt-4 grid grid-cols-2 gap-3 sm:grid-cols-3">
                    <div className="rounded-xl bg-[#FAFAFA] p-3">
                      <div className="font-mono text-[10px] text-[#71717A]">UTR REFERENCE</div>
                      <div className="mt-1 font-mono text-[12px] font-semibold text-[#0A0A0A]">
                        435298114720
                      </div>
                    </div>
                    <div className="rounded-xl bg-[#FAFAFA] p-3">
                      <div className="font-mono text-[10px] text-[#71717A]">SUSPECT VPA</div>
                      <div className="mt-1 font-mono text-[12px] font-semibold text-[#0A0A0A]">
                        cbi.escrow@ybl
                      </div>
                    </div>
                    <div className="col-span-2 rounded-xl bg-[#FAFAFA] p-3 sm:col-span-1">
                      <div className="font-mono text-[10px] text-[#71717A]">DOCUMENT TYPE</div>
                      <div className="mt-1 font-mono text-[12px] font-semibold text-[#0A0A0A]">
                        Victim-Prepared
                      </div>
                    </div>
                  </div>
                  <p className="mt-3.5 text-[11px] leading-[1.55] text-[#71717A]">
                    Supporting documentation for cybercrime.gov.in and bank nodal officer outreach;
                    does not claim to freeze funds automatically.
                  </p>
                </div>
              </CornerBrackets>
            </div>
          </motion.div>
        </div>
      </section>

      {/* 6. SCAM AWARENESS (Interactive Editorial Index) */}
      <section className="border-b border-[#E4E4E7] bg-[#FAFAFA]">
        <div className="mx-auto max-w-[1280px] px-5 py-20 sm:px-8 lg:py-24">
          <div className="flex flex-wrap items-end justify-between gap-4">
            <div>
              <div className="font-mono text-[11px] uppercase tracking-[0.14em] text-[#71717A]">
                Scam Awareness
              </div>
              <h2 className="mt-2 text-[32px] font-bold tracking-[-0.03em] text-[#0A0A0A]">
                Recognize high-impact UPI fraud patterns
              </h2>
            </div>
            <button
              type="button"
              onClick={() => onLaunchApp('forum')}
              className="btn-secondary"
            >
              <span>Browse Scam Forum</span>
              <ReverseL className="text-[#52525B]" />
            </button>
          </div>

          <div className="mt-10 grid grid-cols-1 gap-8 lg:grid-cols-12">
            <div className="divide-y divide-[#E4E4E7] border-y border-[#E4E4E7] lg:col-span-5">
              {SCAM_AWARENESS.map((scam, idx) => {
                const selected = idx === activeScamIdx;
                return (
                  <button
                    key={scam.index}
                    type="button"
                    onClick={() => setActiveScamIdx(idx)}
                    className={`flex w-full items-center justify-between px-4 py-5 text-left transition-colors cursor-pointer ${
                      selected ? 'bg-white' : 'hover:bg-white/60'
                    }`}
                  >
                    <div className="flex items-center gap-4">
                      <span className="font-mono text-[12px] font-semibold text-[#71717A]">
                        {scam.index}
                      </span>
                      <span
                        className={`text-[16px] font-semibold ${
                          selected ? 'text-[#0A0A0A]' : 'text-[#52525B]'
                        }`}
                      >
                        {scam.title}
                      </span>
                    </div>
                    <ArrowUpRight
                      size={16}
                      className={selected ? 'text-[#0A0A0A]' : 'text-[#A1A1AA]'}
                    />
                  </button>
                );
              })}
            </div>

            <div className="lg:col-span-7">
              <CornerBrackets size="sm" className="panel-outline bg-white p-7 sm:p-9">
                <div className="font-mono text-[11px] uppercase tracking-[0.12em] text-[#71717A]">
                  Pattern {activeScam.index} · {activeScam.vector}
                </div>
                <h3 className="mt-3 text-[26px] font-bold tracking-[-0.02em] text-[#0A0A0A]">
                  {activeScam.title}
                </h3>
                <p className="mt-3 text-[14px] leading-[1.7] text-[#52525B]">
                  {activeScam.description}
                </p>
                <div className="mt-5 border-l-2 border-[#0A0A0A] bg-[#FAFAFA] px-4 py-3 text-[13px] text-[#0A0A0A]">
                  <strong>Key Red Flag:</strong> {activeScam.redFlag}
                </div>
                <div className="mt-6 flex flex-wrap items-center justify-between gap-3 border-t border-[#E4E4E7] pt-5">
                  <span className="max-w-xs truncate font-mono text-[11px] text-[#71717A]">
                    {activeScam.sampleUri}
                  </span>
                  <button
                    type="button"
                    onClick={() => onLaunchApp('shield', activeScam.sampleUri)}
                    className="btn-primary !px-4 !py-2 !text-[12px]"
                  >
                    <span>Test in Fraud Detector</span>
                    <ReverseL />
                  </button>
                </div>
              </CornerBrackets>
            </div>
          </div>
        </div>
      </section>

      {/* 7. THREAT INTELLIGENCE PREVIEW */}
      <section className="blue-wash border-b border-[#E4E4E7]">
        <div className="mx-auto max-w-[1280px] px-5 py-20 sm:px-8 lg:py-24">
          <div className="grid grid-cols-1 items-center gap-10 lg:grid-cols-12">
            <div className="lg:col-span-5">
              <div className="font-mono text-[11px] uppercase tracking-[0.14em] text-[#52525B]">
                Threat Intelligence
              </div>
              <h2 className="mt-2.5 text-[32px] font-bold tracking-[-0.03em] text-[#0A0A0A] sm:text-[36px]">
                Real-time telemetry, SHAP &amp; mule graphs
              </h2>
              <p className="mt-3 text-[14px] leading-[1.65] text-[#52525B]">
                Inspect risk distribution across LOW, MEDIUM, and HIGH decisions, view top-3 SHAP
                feature attributions, and monitor 60-second velocity clusters.
              </p>
              <button
                type="button"
                onClick={() => onLaunchApp('intel')}
                className="btn-primary mt-6"
              >
                <span>Explore Threat Intelligence</span>
                <span className="border-l border-white/25 pl-2.5">
                  <ReverseL />
                </span>
              </button>
            </div>

            <div className="lg:col-span-7">
              <CornerBrackets className="bg-white/95 p-6 sm:p-8 shadow-[0_20px_50px_rgba(15,23,42,0.05)]">
                <div className="flex flex-wrap items-center justify-between gap-3 border-b border-[#E4E4E7] pb-4">
                  <div>
                    <div className="font-mono text-[10px] uppercase tracking-[0.14em] text-[#71717A]">
                      Live Threat Telemetry Wave
                    </div>
                    <div className="mt-1 text-[15px] font-semibold text-[#0A0A0A]">
                      Risk Index &amp; Blocked Interventions (Illustrative)
                    </div>
                  </div>
                  <div className="flex items-center gap-3 font-mono text-[11px]">
                    <span className="inline-flex items-center gap-1.5 text-[#2563EB]">
                      <span className="h-2 w-2 rounded-full bg-[#3285FF]" /> Risk Index
                    </span>
                    <span className="inline-flex items-center gap-1.5 text-[#0A0A0A]">
                      <span className="h-2 w-2 rounded-full bg-[#0A0A0A]" /> Blocked
                    </span>
                  </div>
                </div>

                {/* Proportional Segmented Distribution Strip */}
                <div className="mt-4">
                  <div className="flex h-2 w-full overflow-hidden rounded-full bg-[#F4F4F5]">
                    <div className="h-full bg-[#0A0A0A]" style={{ width: '78%' }} />
                    <div className="h-full bg-[#3285FF]" style={{ width: '14%' }} />
                    <div className="h-full bg-[#DC2626]" style={{ width: '8%' }} />
                  </div>
                  <div className="mt-2 flex justify-between font-mono text-[10px] text-[#52525B]">
                    <span>78% LOW</span>
                    <span>14% MEDIUM</span>
                    <span className="text-[#DC2626]">8% HIGH</span>
                  </div>
                </div>

                {/* Modern Gradient AreaChart */}
                <div className="mt-5 h-52 w-full">
                  <ResponsiveContainer width="100%" height="100%">
                    <AreaChart data={THREAT_CURVE_DATA} margin={{ top: 10, right: 8, left: -24, bottom: 0 }}>
                      <defs>
                        <linearGradient id="riskWaveGrad" x1="0" y1="0" x2="0" y2="1">
                          <stop offset="0%" stopColor="#3285FF" stopOpacity={0.32} />
                          <stop offset="100%" stopColor="#3285FF" stopOpacity={0.0} />
                        </linearGradient>
                        <linearGradient id="blockedWaveGrad" x1="0" y1="0" x2="0" y2="1">
                          <stop offset="0%" stopColor="#0A0A0A" stopOpacity={0.14} />
                          <stop offset="100%" stopColor="#0A0A0A" stopOpacity={0.0} />
                        </linearGradient>
                      </defs>
                      <CartesianGrid strokeDasharray="3 4" stroke="#E4E4E7" vertical={false} />
                      <XAxis
                        dataKey="window"
                        tick={{ fill: '#71717A', fontSize: 10, fontFamily: 'JetBrains Mono' }}
                        axisLine={false}
                        tickLine={false}
                      />
                      <YAxis
                        tick={{ fill: '#71717A', fontSize: 10, fontFamily: 'JetBrains Mono' }}
                        axisLine={false}
                        tickLine={false}
                      />
                      <Tooltip
                        contentStyle={{
                          backgroundColor: 'rgba(255,255,255,0.94)',
                          backdropFilter: 'blur(8px)',
                          border: '1px solid #0A0A0A',
                          borderRadius: '8px',
                          fontSize: '11px',
                          fontFamily: 'JetBrains Mono',
                          boxShadow: '0 12px 30px rgba(15,23,42,0.1)',
                        }}
                      />
                      <Area
                        type="monotone"
                        dataKey="riskIndex"
                        name="Risk Index"
                        stroke="#3285FF"
                        strokeWidth={2.2}
                        fill="url(#riskWaveGrad)"
                        activeDot={{ r: 5, fill: '#3285FF', stroke: '#FFFFFF', strokeWidth: 2 }}
                      />
                      <Area
                        type="monotone"
                        dataKey="blocked"
                        name="Blocked"
                        stroke="#0A0A0A"
                        strokeWidth={1.75}
                        fill="url(#blockedWaveGrad)"
                        activeDot={{ r: 4, fill: '#0A0A0A', stroke: '#FFFFFF', strokeWidth: 2 }}
                      />
                    </AreaChart>
                  </ResponsiveContainer>
                </div>

                <div className="mt-4 grid grid-cols-1 gap-2 border-t border-[#E4E4E7] pt-4 font-mono text-[11px] text-[#52525B] sm:grid-cols-2">
                  <div>TOP SHAP: is_collect_or_mandate (+0.34)</div>
                  <div>GEMINI FALLBACK: Database-first · 6h cache</div>
                </div>
              </CornerBrackets>
            </div>
          </div>
        </div>
      </section>

      {/* 8. CROSS-PLATFORM DOWNLOADS: MOBILE APP & CHROME EXTENSION */}
      <section id="cross-platform-downloads" className="bg-white py-20 lg:py-24">
        <div className="mx-auto max-w-[1280px] px-5 sm:px-8">
          <CornerBrackets className="blue-wash overflow-hidden px-6 py-12 sm:px-12 sm:py-16">
            <div className="grid grid-cols-1 items-center gap-10 lg:grid-cols-12">
              <div className="lg:col-span-6">
                <div className="font-mono text-[11px] uppercase tracking-[0.14em] text-[#52525B]">
                  Cross-Platform Protection
                </div>
                <h2 className="mt-3 text-[32px] font-bold leading-[1.08] tracking-[-0.03em] text-[#0A0A0A] sm:text-[42px]">
                  Take ScamScanner Everywhere You Pay.
                </h2>
                <p className="mt-4 max-w-lg text-[14px] leading-[1.65] text-[#52525B]">
                  Inspect UPI QR codes and payment intents directly on Android, or block
                  suspicious web payment links in real time with our Chrome MV3 extension.
                </p>

                <div className="mt-8 flex flex-wrap items-center gap-3">
                  <a
                    href="/downloads/ScamScanner-release-arm64.apk"
                    download="ScamScanner-release-arm64.apk"
                    onClick={() => setInstallPanel('app')}
                    className="btn-primary"
                  >
                    <Download size={15} />
                    <span>Download App</span>
                    <span className="border-l border-white/25 pl-2.5">
                      <ReverseL />
                    </span>
                  </a>
                  <a
                    href="https://github.com/archit7-beep/ScamScanner/releases/tag/v1.0.0"
                    target="_blank"
                    rel="noopener noreferrer"
                    onClick={() => setInstallPanel('chrome')}
                    className="btn-secondary"
                  >
                    <Globe size={15} className="text-[#2563EB]" />
                    <span>Add to Chrome</span>
                    <ReverseL className="text-[#52525B]" />
                  </a>
                </div>

                {installPanel && (
                  <motion.div
                    initial={{ opacity: 0, y: 8 }}
                    animate={{ opacity: 1, y: 0 }}
                    className="mt-5 rounded-2xl border border-[#3285FF]/25 bg-white/90 p-4 text-[12px] text-[#0A0A0A] shadow-sm backdrop-blur-md"
                  >
                    {installPanel === 'app' ? (
                      <div className="space-y-1.5">
                        <div className="flex items-center justify-between font-mono text-[11px] font-semibold text-[#2563EB]">
                          <span>ANDROID FLUTTER APP (UPI INTENT GUARD)</span>
                          <button
                            type="button"
                            onClick={() => setInstallPanel(null)}
                            className="text-[#71717A] hover:text-[#0A0A0A] cursor-pointer"
                          >
                            Close
                          </button>
                        </div>
                        <p className="text-[#52525B]">
                          Downloading{' '}
                          <span className="font-mono text-[#0A0A0A]">
                            ScamScanner-release-arm64.apk
                          </span>{' '}
                          (Android arm64). Install on your device to inspect UPI links and QR codes
                          before paying.
                        </p>
                      </div>
                    ) : (
                      <div className="space-y-1.5">
                        <div className="flex items-center justify-between font-mono text-[11px] font-semibold text-[#2563EB]">
                          <span>CHROME MV3 EXTENSION INSTALL</span>
                          <button
                            type="button"
                            onClick={() => setInstallPanel(null)}
                            className="text-[#71717A] hover:text-[#0A0A0A] cursor-pointer"
                          >
                            Close
                          </button>
                        </div>
                        <p className="text-[#52525B]">
                          Open <span className="font-mono text-[#0A0A0A]">chrome://extensions</span>,
                          enable <strong>Developer mode</strong>, and click{' '}
                          <strong>Load unpacked</strong> on the repository&apos;s{' '}
                          <span className="font-mono text-[#0A0A0A]">chrome-extension/</span>{' '}
                          directory.
                        </p>
                      </div>
                    )}
                  </motion.div>
                )}
              </div>

              {/* Right: Clean Side-by-Side Phone + Browser Mockups (Zero Overlap) */}
              <div className="lg:col-span-6">
                <div className="flex flex-col items-center gap-6 sm:flex-row sm:items-center sm:justify-end">
                  {/* Tall Realistic Android Phone Mockup (Flutter App Home Screen) */}
                  <motion.div
                    whileHover={{ y: -5 }}
                    transition={{ type: 'spring', stiffness: 260, damping: 20 }}
                    onClick={() => setInstallPanel('app')}
                    className="w-[184px] shrink-0 cursor-pointer rounded-[30px] bg-[#0A0A0A] p-[6px] shadow-[0_22px_50px_rgba(10,10,10,0.20)]"
                  >
                    <div className="flex h-[346px] flex-col justify-between rounded-[24px] bg-[#F5F5F2] px-2.5 pb-3 pt-2 text-[#0A0A0A]">
                      <div>
                        {/* Android Punch-Hole Camera & Status Bar */}
                        <div className="flex items-center justify-between px-1 font-mono text-[7.5px] text-[#71717A]">
                          <span>9:41</span>
                          <span className="h-1.5 w-1.5 rounded-full bg-[#0A0A0A]" />
                          <span>5G</span>
                        </div>

                        {/* App Top Row: ? + Live Pill */}
                        <div className="mt-1.5 flex items-center justify-between">
                          <span className="grid h-5 w-5 place-items-center rounded-full bg-white text-[#0A0A0A] shadow-2xs">
                            <HelpCircle size={10} />
                          </span>
                          <span className="inline-flex items-center gap-1 rounded-full bg-white px-1.5 py-0.5 text-[7.5px] font-semibold text-[#0A0A0A] shadow-2xs">
                            <span className="h-1.5 w-1.5 rounded-full bg-emerald-500" />
                            Live
                          </span>
                        </div>

                        {/* Greeting Heading */}
                        <div className="mt-1.5 leading-[1.12]">
                          <div className="text-[9.5px] font-medium text-[#8A8A82]">ScamScanner,</div>
                          <div className="text-[11px] font-bold tracking-tight text-[#0A0A0A]">
                            What are we checking?
                          </div>
                        </div>

                        {/* 2x2 Action Grid */}
                        <div className="mt-2 grid grid-cols-2 gap-1">
                          <div className="rounded-lg bg-white p-1.5 shadow-2xs">
                            <span className="grid h-4 w-4 place-items-center rounded bg-[#F5F5F2] text-[#0A0A0A]">
                              <QrCode size={9} />
                            </span>
                            <div className="mt-1 text-[8px] font-bold">Scan QR</div>
                            <div className="truncate text-[6.5px] text-[#71717A]">Camera</div>
                          </div>
                          <div className="rounded-lg bg-white p-1.5 shadow-2xs">
                            <span className="grid h-4 w-4 place-items-center rounded bg-[#F5F5F2] text-[#0A0A0A]">
                              <ImageIcon size={9} />
                            </span>
                            <div className="mt-1 text-[8px] font-bold">Check Image</div>
                            <div className="truncate text-[6.5px] text-[#71717A]">QR photos</div>
                          </div>
                          <div className="rounded-lg bg-white p-1.5 shadow-2xs">
                            <span className="grid h-4 w-4 place-items-center rounded bg-[#F5F5F2] text-[#0A0A0A]">
                              <MessageSquare size={9} />
                            </span>
                            <div className="mt-1 text-[8px] font-bold">Check SMS</div>
                            <div className="truncate text-[6.5px] text-[#71717A]">Spoof test</div>
                          </div>
                          <div className="rounded-lg bg-white p-1.5 shadow-2xs">
                            <span className="grid h-4 w-4 place-items-center rounded bg-[#F5F5F2] text-[#0A0A0A]">
                              <Folder size={9} />
                            </span>
                            <div className="mt-1 text-[8px] font-bold">Cases</div>
                            <div className="truncate text-[6.5px] text-[#71717A]">PDF kit</div>
                          </div>
                        </div>

                        {/* Recent checks */}
                        <div className="mt-2 flex items-center justify-between text-[7.5px]">
                          <span className="font-bold text-[#0A0A0A]">Recent checks</span>
                          <span className="text-[#71717A]">See all</span>
                        </div>
                        <div className="mt-1 flex items-center justify-between rounded-lg bg-white px-2 py-1 shadow-2xs">
                          <div className="min-w-0">
                            <div className="truncate text-[7.5px] font-bold text-[#0A0A0A]">
                              Unverified Account
                            </div>
                            <div className="truncate font-mono text-[6.5px] text-[#71717A]">
                              ubedullah...@okaxis
                            </div>
                          </div>
                          <span className="shrink-0 rounded-full bg-emerald-50 px-1.5 py-0.5 text-[6.5px] font-semibold text-emerald-700">
                            Low
                          </span>
                        </div>

                        {/* Lost money? Call 1930 */}
                        <div className="mt-1 flex items-center justify-between rounded-lg bg-white px-2 py-1 shadow-2xs">
                          <span className="inline-flex items-center gap-1 text-[7px] font-semibold text-[#0A0A0A]">
                            <PhoneCall size={8} className="text-orange-600" />
                            Call 1930
                          </span>
                          <span className="text-[6.5px] text-[#71717A]">Recovery ›</span>
                        </div>
                      </div>

                      {/* Paste link input + Floating Bottom Nav */}
                      <div className="space-y-1.5">
                        <div className="flex items-center justify-between rounded-full bg-white py-0.5 pl-2 pr-0.5 shadow-2xs">
                          <span className="truncate text-[6.5px] text-[#71717A]">
                            Paste link, UPI ID...
                          </span>
                          <span className="grid h-4 w-4 shrink-0 place-items-center rounded-full bg-[#0A0A0A] text-white">
                            <ArrowRight size={8} />
                          </span>
                        </div>

                        <div className="flex items-center justify-center gap-1.5 pb-0.5">
                          <div className="flex items-center gap-2 rounded-full bg-[#18181B] px-2 py-1 text-white">
                            <span className="grid h-4 w-4 place-items-center rounded-full bg-white text-[#0A0A0A]">
                              <Home size={8} />
                            </span>
                            <MessageSquare size={8} className="text-[#A1A1AA]" />
                            <Settings size={8} className="text-[#A1A1AA]" />
                          </div>
                          <span className="grid h-6 w-6 place-items-center rounded-full bg-[#18181B] text-white">
                            <Plus size={10} />
                          </span>
                        </div>
                      </div>
                    </div>
                  </motion.div>

                  {/* Chrome Extension Window with Real Extension Screenshot */}
                  <motion.div
                    whileHover={{ y: -4 }}
                    transition={{ type: 'spring', stiffness: 260, damping: 20 }}
                    onClick={() => setInstallPanel('chrome')}
                    className="w-[246px] shrink-0 cursor-pointer overflow-hidden rounded-xl border border-black/15 bg-white shadow-[0_20px_50px_rgba(15,23,42,0.10)]"
                  >
                    <div className="flex items-center justify-between border-b border-[#E4E4E7] bg-[#FAFAFA] px-3 py-2">
                      <div className="flex items-center gap-1.5">
                        <span className="h-2 w-2 rounded-full bg-[#D4D4D8]" />
                        <span className="h-2 w-2 rounded-full bg-[#D4D4D8]" />
                        <span className="h-2 w-2 rounded-full bg-[#D4D4D8]" />
                      </div>
                      <div className="mx-2 flex-1 truncate rounded-full bg-white px-2.5 py-0.5 text-center font-mono text-[9px] text-[#52525B] border border-[#E4E4E7]">
                        MV3 Extension
                      </div>
                    </div>

                    <div className="bg-white p-1.5">
                      <img
                        src={extensionPopupImg}
                        alt="ScamScanner Chrome MV3 Extension Popup"
                        className="h-auto w-full rounded-lg border border-[#F4F4F5] object-contain"
                      />
                    </div>
                  </motion.div>
                </div>
              </div>
            </div>
          </CornerBrackets>
        </div>
      </section>
    </div>
  );
}
