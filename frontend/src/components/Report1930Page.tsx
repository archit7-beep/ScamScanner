import React, { useState } from 'react';
import { jsPDF } from 'jspdf';
import {
  AlertTriangle,
  CheckCircle2,
  Download,
  Eye,
  FilePlus2,
  FileText,
  PhoneCall,
  Trash2,
  Upload,
  X,
} from 'lucide-react';
import { apiUrl } from '../lib/api.ts';
import { formatINR } from '../types.ts';
import { CornerBrackets } from './CornerBrackets.tsx';

interface Report1930PageProps {
  onGoHome: () => void;
}

const SCAM_CATEGORIES = [
  'Digital Arrest',
  'QR Code Scam',
  'Fake Customer Support',
  'KYC Fraud',
  'Investment Scam',
  'Other',
] as const;

const ALLOWED_TYPES = new Set([
  'image/png',
  'image/jpeg',
  'image/webp',
  'application/pdf',
  'text/plain',
]);
const MAX_EVIDENCE_BYTES = 5 * 1024 * 1024;

interface EvidenceItem {
  id: string;
  label: string;
  fileName: string;
  sizeBytes: number;
  mimeType: string;
}

interface GeneratedDossier {
  dossierNumber: string;
  downloadUrl: string | null;
  generatedAt: string;
  isLocalFallback: boolean;
  disclaimer: string;
  summary: {
    victimName: string;
    mobile: string;
    email: string;
    state: string;
    city: string;
    bankName: string;
    accountHolder: string;
    amount: number;
    txDate: string;
    txTime: string;
    utr: string;
    receiverVpa: string;
    paymentType: string;
    txStatus: string;
    scamCategory: string;
    description: string;
    howItHappened: string;
    discoveredDate: string;
    alreadyReported: string;
    evidence: EvidenceItem[];
  };
}

export function Report1930Page({ onGoHome }: Report1930PageProps) {
  // 2. Victim Information
  const [victimName, setVictimName] = useState('');
  const [mobile, setMobile] = useState('');
  const [email, setEmail] = useState('');
  const [stateName, setStateName] = useState('');
  const [city, setCity] = useState('');

  // 3. Transaction Information
  const [bankName, setBankName] = useState('');
  const [accountHolder, setAccountHolder] = useState('');
  const [amount, setAmount] = useState('');
  const [txDate, setTxDate] = useState('');
  const [txTime, setTxTime] = useState('');
  const [utr, setUtr] = useState('');
  const [receiverVpa, setReceiverVpa] = useState('');
  const [paymentType, setPaymentType] = useState<'PAY' | 'COLLECT' | 'MANDATE'>('PAY');
  const [txStatus, setTxStatus] = useState<'DEBITED' | 'PENDING' | 'FAILED'>('DEBITED');

  // 4. Incident Information
  const [scamCategory, setScamCategory] = useState<string>(SCAM_CATEGORIES[0]);
  const [description, setDescription] = useState('');
  const [howItHappened, setHowItHappened] = useState('');
  const [discoveredDate, setDiscoveredDate] = useState('');
  const [alreadyReported, setAlreadyReported] = useState<'No' | 'Yes - 1930' | 'Yes - Bank'>('No');

  // 5. Supporting Evidence
  const [evidenceLabel, setEvidenceLabel] = useState('Bank Debit SMS Screenshot');
  const [evidenceItems, setEvidenceItems] = useState<EvidenceItem[]>([]);
  const [evidenceError, setEvidenceError] = useState<string | null>(null);

  // 6 & 7. Generation State
  const [submitting, setSubmitting] = useState(false);
  const [submitError, setSubmitError] = useState<string | null>(null);
  const [generated, setGenerated] = useState<GeneratedDossier | null>(null);
  const [previewOpen, setPreviewOpen] = useState(false);

  const handleEvidenceUpload = (e: React.ChangeEvent<HTMLInputElement>) => {
    setEvidenceError(null);
    const file = e.target.files?.[0];
    if (!file) return;
    if (!ALLOWED_TYPES.has(file.type)) {
      setEvidenceError('Unsupported file type. Upload PNG, JPG, WEBP, PDF, or TXT.');
      return;
    }
    if (file.size > MAX_EVIDENCE_BYTES) {
      setEvidenceError('File exceeds 5 MB limit.');
      return;
    }
    setEvidenceItems((prev) => [
      ...prev,
      {
        id: `${Date.now()}-${file.name}`,
        label: evidenceLabel,
        fileName: file.name,
        sizeBytes: file.size,
        mimeType: file.type,
      },
    ]);
    e.target.value = '';
  };

  const buildLocalPdf = (dossier: GeneratedDossier) => {
    const doc = new jsPDF();
    const s = dossier.summary;
    let y = 18;
    const addLine = (text: string, bold = false) => {
      if (y > 275) {
        doc.addPage();
        y = 18;
      }
      doc.setFont('helvetica', bold ? 'bold' : 'normal');
      const lines = doc.splitTextToSize(text, 180);
      doc.text(lines, 15, y);
      y += lines.length * 6;
    };

    doc.setFontSize(14);
    addLine('SCAMSCANNER — SUPPORTING CYBER FRAUD INCIDENT DOSSIER', true);
    doc.setFontSize(10);
    addLine(`Reference: ${dossier.dossierNumber} | Generated: ${dossier.generatedAt}`);
    addLine(`Disclaimer: ${dossier.disclaimer}`);
    y += 4;
    addLine('VICTIM INFORMATION', true);
    addLine(`Name: ${s.victimName} | Mobile: ${s.mobile} | Email: ${s.email || 'N/A'}`);
    addLine(`Location: ${[s.city, s.state].filter(Boolean).join(', ') || 'N/A'}`);
    y += 3;
    addLine('TRANSACTION DETAILS', true);
    addLine(`Bank: ${s.bankName || 'N/A'} | Account Holder: ${s.accountHolder || 'N/A'}`);
    addLine(`Amount: INR ${s.amount} | Date/Time: ${s.txDate} ${s.txTime || ''}`);
    addLine(`UTR / Ref: ${s.utr} | Receiver VPA: ${s.receiverVpa}`);
    addLine(`Payment Type: ${s.paymentType} | Status: ${s.txStatus}`);
    y += 3;
    addLine('INCIDENT DETAILS', true);
    addLine(`Category: ${s.scamCategory} | Discovered: ${s.discoveredDate || 'N/A'} | Already Reported: ${s.alreadyReported}`);
    addLine(`Description: ${s.description}`);
    if (s.howItHappened) addLine(`How it happened: ${s.howItHappened}`);
    y += 3;
    addLine('EVIDENCE INVENTORY', true);
    if (s.evidence.length === 0) {
      addLine('No supporting files attached.');
    } else {
      s.evidence.forEach((ev, idx) => {
        addLine(`${idx + 1}. [${ev.label}] ${ev.fileName} (${Math.round(ev.sizeBytes / 1024)} KB)`);
      });
    }
    doc.save(`${dossier.dossierNumber}_supporting_dossier.pdf`);
  };

  const handleGenerateDossier = async (e: React.FormEvent) => {
    e.preventDefault();
    setSubmitError(null);

    const parsedAmount = Number(amount);
    if (!victimName.trim() || !mobile.trim()) {
      setSubmitError('Please enter your Full Name and Mobile Number.');
      return;
    }
    if (!Number.isFinite(parsedAmount) || parsedAmount <= 0) {
      setSubmitError('Please enter a valid Transaction Amount.');
      return;
    }
    if (!receiverVpa.trim() || !utr.trim() || utr.trim().length < 6) {
      setSubmitError('Please enter a valid Receiver UPI ID and UTR / Reference Number.');
      return;
    }
    if (description.trim().length < 5) {
      setSubmitError('Please enter an Incident Description (at least 5 characters).');
      return;
    }

    const timestampStr = [txDate || new Date().toISOString().slice(0, 10), txTime]
      .filter(Boolean)
      .join(' ');
    const combinedDesc = [
      description.trim(),
      howItHappened.trim() ? `How it happened: ${howItHappened.trim()}` : null,
      discoveredDate ? `Discovered: ${discoveredDate}` : null,
      `Already reported: ${alreadyReported}`,
    ]
      .filter(Boolean)
      .join(' | ');

    const summarySnapshot: GeneratedDossier['summary'] = {
      victimName: victimName.trim(),
      mobile: mobile.trim(),
      email: email.trim(),
      state: stateName.trim(),
      city: city.trim(),
      bankName: bankName.trim(),
      accountHolder: accountHolder.trim(),
      amount: parsedAmount,
      txDate: txDate || new Date().toISOString().slice(0, 10),
      txTime: txTime || '',
      utr: utr.trim(),
      receiverVpa: receiverVpa.trim().toLowerCase(),
      paymentType,
      txStatus,
      scamCategory,
      description: description.trim(),
      howItHappened: howItHappened.trim(),
      discoveredDate,
      alreadyReported,
      evidence: evidenceItems,
    };

    setSubmitting(true);
    try {
      const res = await fetch(apiUrl('/api/v1/reports/1930'), {
        method: 'POST',
        headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify({
          incident_description: combinedDesc,
          amount: parsedAmount,
          receiver_vpa: summarySnapshot.receiverVpa,
          utr: summarySnapshot.utr,
          incident_timestamp: timestampStr,
          evidence_references: evidenceItems.map((ev) => `${ev.label}: ${ev.fileName}`),
          risk_indicators: [`PAYMENT_TYPE_${paymentType}`, `STATUS_${txStatus}`],
          scam_category: scamCategory,
          victim_name: summarySnapshot.victimName,
          victim_phone: summarySnapshot.mobile,
          victim_email: summarySnapshot.email || undefined,
          bank_name: summarySnapshot.bankName || undefined,
        }),
      });
      const data = await res.json().catch(() => ({}));
      if (!res.ok) {
        throw new Error(data.detail || `Server returned HTTP ${res.status}`);
      }
      setGenerated({
        dossierNumber: data.dossier_number || `DOS-${Date.now()}`,
        downloadUrl: data.download_url ? apiUrl(data.download_url) : null,
        generatedAt: data.created_at
          ? new Date(data.created_at).toLocaleString()
          : new Date().toLocaleString(),
        isLocalFallback: false,
        disclaimer:
          data.disclaimer ||
          'Supporting incident dossier only; not an official government-issued complaint or bank lien order.',
        summary: summarySnapshot,
      });
    } catch {
      // Fallback to local client-side PDF generation if backend is unreachable
      setGenerated({
        dossierNumber: `LOCAL-1930-${Date.now().toString().slice(-6)}`,
        downloadUrl: null,
        generatedAt: new Date().toLocaleString(),
        isLocalFallback: true,
        disclaimer:
          'Supporting incident dossier only; not an official government-issued complaint or bank lien order.',
        summary: summarySnapshot,
      });
    } finally {
      setSubmitting(false);
    }
  };

  const handleDownloadPdf = () => {
    if (!generated) return;
    if (generated.downloadUrl) {
      window.open(generated.downloadUrl, '_blank', 'noopener,noreferrer');
      return;
    }
    buildLocalPdf(generated);
  };

  return (
    <div className="bg-white text-[#0A0A0A]">
      {/* 1. Page Introduction */}
      <section className="blue-wash border-b border-[#E4E4E7]">
        <div className="mx-auto max-w-[1280px] px-5 py-12 sm:px-8 sm:py-16">
          <p className="font-mono text-[11px] font-medium uppercase tracking-[0.14em] text-[#52525B]">
            1930 Incident Documentation
          </p>
          <h1 className="mt-3 text-[clamp(2.25rem,4vw,3.5rem)] font-bold leading-[1.08] tracking-[-0.03em] text-[#0A0A0A]">
            Cyber Fraud Incident Report
          </h1>
          <p className="mt-4 max-w-2xl text-[15px] leading-[1.65] text-[#52525B]">
            Organize your transaction details and generate a structured incident dossier to support
            your cybercrime complaint and bank communication.
          </p>
          <div className="mt-6 flex max-w-3xl items-start gap-3 border border-[#D4D4D8] bg-white px-4 py-3.5 text-[13px] text-[#0A0A0A]">
            <PhoneCall size={16} className="mt-0.5 shrink-0 text-[#0A0A0A]" />
            <span>
              <strong>Act immediately:</strong> Report financial cyber fraud promptly by calling
              India&apos;s <strong>1930</strong> helpline and filing on the official{' '}
              <strong>National Cyber Crime Reporting Portal (cybercrime.gov.in)</strong>.
            </span>
          </div>
        </div>
      </section>

      <main className="mx-auto max-w-[1280px] space-y-10 px-5 py-10 sm:px-8 sm:py-12">
        <div className="grid grid-cols-1 gap-10 lg:grid-cols-12">
          {/* Left Forms: Sections 2, 3, 4, 5 */}
          <form onSubmit={handleGenerateDossier} className="space-y-8 lg:col-span-7">
            {/* 2. Victim Information */}
            <section className="space-y-4 border-b border-[#E4E4E7] pb-8">
              <div className="flex items-center justify-between">
                <h2 className="text-[20px] font-bold tracking-[-0.02em] text-[#0A0A0A]">
                  1. Victim Information
                </h2>
                <span className="font-mono text-[11px] text-[#71717A]">STEP 01</span>
              </div>
              <div className="grid grid-cols-1 gap-4 sm:grid-cols-2">
                <div>
                  <label htmlFor="v-name" className="mb-1.5 block text-[12px] font-semibold text-[#0A0A0A]">
                    Full Name *
                  </label>
                  <input
                    id="v-name"
                    type="text"
                    required
                    value={victimName}
                    onChange={(e) => setVictimName(e.target.value)}
                    placeholder="Full legal name"
                    className="input-minimal"
                  />
                </div>
                <div>
                  <label htmlFor="v-phone" className="mb-1.5 block text-[12px] font-semibold text-[#0A0A0A]">
                    Mobile Number *
                  </label>
                  <input
                    id="v-phone"
                    type="tel"
                    required
                    value={mobile}
                    onChange={(e) => setMobile(e.target.value)}
                    placeholder="+91 98XXXXXXXX"
                    className="input-minimal"
                  />
                </div>
                <div>
                  <label htmlFor="v-email" className="mb-1.5 block text-[12px] font-semibold text-[#0A0A0A]">
                    Email Address
                  </label>
                  <input
                    id="v-email"
                    type="email"
                    value={email}
                    onChange={(e) => setEmail(e.target.value)}
                    placeholder="name@example.com"
                    className="input-minimal"
                  />
                </div>
                <div className="grid grid-cols-2 gap-3">
                  <div>
                    <label htmlFor="v-state" className="mb-1.5 block text-[12px] font-semibold text-[#0A0A0A]">
                      State
                    </label>
                    <input
                      id="v-state"
                      type="text"
                      value={stateName}
                      onChange={(e) => setStateName(e.target.value)}
                      placeholder="Maharashtra"
                      className="input-minimal"
                    />
                  </div>
                  <div>
                    <label htmlFor="v-city" className="mb-1.5 block text-[12px] font-semibold text-[#0A0A0A]">
                      City
                    </label>
                    <input
                      id="v-city"
                      type="text"
                      value={city}
                      onChange={(e) => setCity(e.target.value)}
                      placeholder="Pune"
                      className="input-minimal"
                    />
                  </div>
                </div>
              </div>
            </section>

            {/* 3. Transaction Information */}
            <section className="space-y-4 border-b border-[#E4E4E7] pb-8">
              <div className="flex items-center justify-between">
                <h2 className="text-[20px] font-bold tracking-[-0.02em] text-[#0A0A0A]">
                  2. Transaction Information
                </h2>
                <span className="font-mono text-[11px] text-[#71717A]">STEP 02</span>
              </div>
              <div className="grid grid-cols-1 gap-4 sm:grid-cols-2">
                <div>
                  <label htmlFor="t-bank" className="mb-1.5 block text-[12px] font-semibold text-[#0A0A0A]">
                    Bank Name
                  </label>
                  <input
                    id="t-bank"
                    type="text"
                    value={bankName}
                    onChange={(e) => setBankName(e.target.value)}
                    placeholder="e.g. State Bank of India"
                    className="input-minimal"
                  />
                </div>
                <div>
                  <label htmlFor="t-holder" className="mb-1.5 block text-[12px] font-semibold text-[#0A0A0A]">
                    Account Holder Name
                  </label>
                  <input
                    id="t-holder"
                    type="text"
                    value={accountHolder}
                    onChange={(e) => setAccountHolder(e.target.value)}
                    placeholder="Account holder name"
                    className="input-minimal"
                  />
                </div>
                <div>
                  <label htmlFor="t-amount" className="mb-1.5 block text-[12px] font-semibold text-[#0A0A0A]">
                    Transaction Amount (INR) *
                  </label>
                  <input
                    id="t-amount"
                    type="number"
                    min="1"
                    required
                    value={amount}
                    onChange={(e) => setAmount(e.target.value)}
                    placeholder="14500"
                    className="input-minimal tabular-nums"
                  />
                </div>
                <div className="grid grid-cols-2 gap-3">
                  <div>
                    <label htmlFor="t-date" className="mb-1.5 block text-[12px] font-semibold text-[#0A0A0A]">
                      Date
                    </label>
                    <input
                      id="t-date"
                      type="date"
                      value={txDate}
                      onChange={(e) => setTxDate(e.target.value)}
                      className="input-minimal"
                    />
                  </div>
                  <div>
                    <label htmlFor="t-time" className="mb-1.5 block text-[12px] font-semibold text-[#0A0A0A]">
                      Time
                    </label>
                    <input
                      id="t-time"
                      type="time"
                      value={txTime}
                      onChange={(e) => setTxTime(e.target.value)}
                      className="input-minimal"
                    />
                  </div>
                </div>
                <div>
                  <label htmlFor="t-utr" className="mb-1.5 block text-[12px] font-semibold text-[#0A0A0A]">
                    UTR / Transaction Reference (12 digits) *
                  </label>
                  <input
                    id="t-utr"
                    type="text"
                    required
                    value={utr}
                    onChange={(e) => setUtr(e.target.value)}
                    placeholder="435298114720"
                    className="input-minimal font-mono"
                  />
                </div>
                <div>
                  <label htmlFor="t-vpa" className="mb-1.5 block text-[12px] font-semibold text-[#0A0A0A]">
                    Receiver UPI ID *
                  </label>
                  <input
                    id="t-vpa"
                    type="text"
                    required
                    value={receiverVpa}
                    onChange={(e) => setReceiverVpa(e.target.value)}
                    placeholder="suspect@okaxis"
                    className="input-minimal font-mono"
                  />
                </div>
                <div>
                  <label htmlFor="t-ptype" className="mb-1.5 block text-[12px] font-semibold text-[#0A0A0A]">
                    Payment Type
                  </label>
                  <select
                    id="t-ptype"
                    value={paymentType}
                    onChange={(e) => setPaymentType(e.target.value as 'PAY' | 'COLLECT' | 'MANDATE')}
                    className="input-minimal"
                  >
                    <option value="PAY">PAY</option>
                    <option value="COLLECT">COLLECT</option>
                    <option value="MANDATE">MANDATE</option>
                  </select>
                </div>
                <div>
                  <label htmlFor="t-status" className="mb-1.5 block text-[12px] font-semibold text-[#0A0A0A]">
                    Transaction Status
                  </label>
                  <select
                    id="t-status"
                    value={txStatus}
                    onChange={(e) => setTxStatus(e.target.value as 'DEBITED' | 'PENDING' | 'FAILED')}
                    className="input-minimal"
                  >
                    <option value="DEBITED">DEBITED</option>
                    <option value="PENDING">PENDING</option>
                    <option value="FAILED">FAILED</option>
                  </select>
                </div>
              </div>
            </section>

            {/* 4. Incident Information */}
            <section className="space-y-4 border-b border-[#E4E4E7] pb-8">
              <div className="flex items-center justify-between">
                <h2 className="text-[20px] font-bold tracking-[-0.02em] text-[#0A0A0A]">
                  3. Incident Information
                </h2>
                <span className="font-mono text-[11px] text-[#71717A]">STEP 03</span>
              </div>
              <div className="grid grid-cols-1 gap-4 sm:grid-cols-3">
                <div>
                  <label htmlFor="i-cat" className="mb-1.5 block text-[12px] font-semibold text-[#0A0A0A]">
                    Scam Category
                  </label>
                  <select
                    id="i-cat"
                    value={scamCategory}
                    onChange={(e) => setScamCategory(e.target.value)}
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
                  <label htmlFor="i-disc" className="mb-1.5 block text-[12px] font-semibold text-[#0A0A0A]">
                    Date Discovered
                  </label>
                  <input
                    id="i-disc"
                    type="date"
                    value={discoveredDate}
                    onChange={(e) => setDiscoveredDate(e.target.value)}
                    className="input-minimal"
                  />
                </div>
                <div>
                  <label htmlFor="i-rep" className="mb-1.5 block text-[12px] font-semibold text-[#0A0A0A]">
                    Already Reported?
                  </label>
                  <select
                    id="i-rep"
                    value={alreadyReported}
                    onChange={(e) => setAlreadyReported(e.target.value as 'No' | 'Yes - 1930' | 'Yes - Bank')}
                    className="input-minimal"
                  >
                    <option value="No">No</option>
                    <option value="Yes - 1930">Yes - 1930</option>
                    <option value="Yes - Bank">Yes - Bank</option>
                  </select>
                </div>
              </div>

              <div>
                <label htmlFor="i-desc" className="mb-1.5 block text-[12px] font-semibold text-[#0A0A0A]">
                  Incident Description *
                </label>
                <textarea
                  id="i-desc"
                  rows={3}
                  required
                  value={description}
                  onChange={(e) => setDescription(e.target.value)}
                  placeholder="Summary of the incident..."
                  className="input-minimal"
                />
              </div>

              <div>
                <label htmlFor="i-how" className="mb-1.5 block text-[12px] font-semibold text-[#0A0A0A]">
                  How the Scam Happened
                </label>
                <textarea
                  id="i-how"
                  rows={2}
                  value={howItHappened}
                  onChange={(e) => setHowItHappened(e.target.value)}
                  placeholder="Sequence of messages, calls, QR codes, or links..."
                  className="input-minimal"
                />
              </div>
            </section>

            {/* 5. Supporting Evidence */}
            <section className="space-y-4">
              <div className="flex items-center justify-between">
                <h2 className="text-[20px] font-bold tracking-[-0.02em] text-[#0A0A0A]">
                  4. Supporting Evidence
                </h2>
                <span className="font-mono text-[11px] text-[#71717A]">STEP 04</span>
              </div>
              <div className="grid grid-cols-1 gap-3 sm:grid-cols-12">
                <select
                  aria-label="Evidence type"
                  value={evidenceLabel}
                  onChange={(e) => setEvidenceLabel(e.target.value)}
                  className="input-minimal sm:col-span-5"
                >
                  <option>Bank Debit SMS Screenshot</option>
                  <option>Payment Screenshot</option>
                  <option>Suspicious QR Image</option>
                  <option>Scam Messages</option>
                  <option>Other Supporting Document</option>
                </select>
                <label
                  htmlFor="ev-file"
                  className="flex items-center justify-between gap-2 border border-dashed border-[#D4D4D8] bg-[#FAFAFA] px-3.5 py-2.5 text-[13px] text-[#0A0A0A] hover:border-[#0A0A0A] sm:col-span-7 cursor-pointer"
                >
                  <span>Attach PNG, JPG, WEBP, PDF, or TXT (max 5 MB)</span>
                  <Upload size={15} />
                </label>
                <input
                  id="ev-file"
                  type="file"
                  accept=".png,.jpg,.jpeg,.webp,.pdf,.txt"
                  onChange={handleEvidenceUpload}
                  className="sr-only"
                />
              </div>

              {evidenceError && (
                <div className="border border-red-200 bg-red-50 px-3 py-2 text-[12px] text-red-700">
                  {evidenceError}
                </div>
              )}

              {evidenceItems.length > 0 && (
                <ul className="divide-y divide-[#E4E4E7] border border-[#E4E4E7] bg-white text-[12px]">
                  {evidenceItems.map((ev) => (
                    <li key={ev.id} className="flex items-center justify-between px-3.5 py-2.5">
                      <span>
                        <strong>{ev.label}:</strong>{' '}
                        <span className="font-mono">{ev.fileName}</span> (
                        {Math.round(ev.sizeBytes / 1024)} KB)
                      </span>
                      <button
                        type="button"
                        onClick={() =>
                          setEvidenceItems((prev) => prev.filter((x) => x.id !== ev.id))
                        }
                        aria-label="Remove evidence"
                        className="p-1 text-[#71717A] hover:text-red-700 cursor-pointer"
                      >
                        <Trash2 size={14} />
                      </button>
                    </li>
                  ))}
                </ul>
              )}

              {submitError && (
                <div className="border border-red-200 bg-red-50 px-4 py-3 text-[13px] text-red-700">
                  {submitError}
                </div>
              )}

              <button
                type="submit"
                disabled={submitting}
                className="btn-primary w-full justify-center py-3.5 text-[14px]"
              >
                <FileText size={16} />
                <span>{submitting ? 'Generating Dossier...' : 'Generate PDF'}</span>
              </button>
            </section>
          </form>

          {/* Right Column: 6. Review Summary, 7. Generated Document & 8. Reporting Instructions */}
          <aside className="space-y-6 lg:col-span-5">
            {/* Review Summary / Generated Result */}
            <CornerBrackets size="sm" className="panel-outline bg-[#FAFAFA] p-6 sm:p-7">
              {!generated ? (
                <div className="space-y-4">
                  <div className="font-mono text-[11px] font-medium uppercase tracking-[0.12em] text-[#71717A]">
                    Dossier Review Summary
                  </div>
                  <h2 className="text-[22px] font-bold tracking-[-0.02em] text-[#0A0A0A]">
                    Preview Before PDF Generation
                  </h2>
                  <div className="divide-y divide-[#E4E4E7] border-y border-[#E4E4E7] text-[13px]">
                    <div className="flex justify-between py-2.5">
                      <span className="text-[#71717A]">Victim</span>
                      <span className="font-semibold text-[#0A0A0A]">{victimName || '—'}</span>
                    </div>
                    <div className="flex justify-between py-2.5">
                      <span className="text-[#71717A]">Receiver VPA</span>
                      <span className="font-mono font-semibold text-[#0A0A0A]">
                        {receiverVpa || '—'}
                      </span>
                    </div>
                    <div className="flex justify-between py-2.5">
                      <span className="text-[#71717A]">Amount</span>
                      <span className="font-mono font-semibold text-[#0A0A0A]">
                        {amount ? formatINR(Number(amount)) : '—'}
                      </span>
                    </div>
                    <div className="flex justify-between py-2.5">
                      <span className="text-[#71717A]">UTR / Ref</span>
                      <span className="font-mono text-[#0A0A0A]">{utr || '—'}</span>
                    </div>
                    <div className="flex justify-between py-2.5">
                      <span className="text-[#71717A]">Category</span>
                      <span className="text-[#0A0A0A]">{scamCategory}</span>
                    </div>
                    <div className="flex justify-between py-2.5">
                      <span className="text-[#71717A]">Evidence Attached</span>
                      <span className="font-mono text-[#0A0A0A]">
                        {evidenceItems.length} file(s)
                      </span>
                    </div>
                  </div>
                </div>
              ) : (
                <div className="space-y-4">
                  <div className="flex items-center gap-2 text-[13px] font-semibold text-emerald-700">
                    <CheckCircle2 size={16} />
                    <span>Supporting Incident Dossier Ready</span>
                  </div>
                  <div className="font-mono text-[16px] font-bold text-[#0A0A0A]">
                    {generated.dossierNumber}
                  </div>
                  <div className="text-[12px] text-[#71717A]">
                    Generated on {generated.generatedAt}
                    {generated.isLocalFallback ? ' (Client-side PDF)' : ''}
                  </div>

                  <div className="border border-red-200 bg-red-50 p-3.5 text-[12px] leading-[1.6] text-red-900">
                    <AlertTriangle size={14} className="mb-0.5 mr-1.5 inline" />
                    {generated.disclaimer} Generating this PDF does not automatically file a
                    complaint or freeze funds.
                  </div>

                  <div className="flex flex-wrap gap-2.5 pt-2">
                    <button
                      type="button"
                      onClick={handleDownloadPdf}
                      className="btn-primary flex-1 justify-center"
                    >
                      <Download size={14} />
                      <span>Download PDF</span>
                    </button>
                    <button
                      type="button"
                      onClick={() => setPreviewOpen(true)}
                      className="btn-secondary"
                    >
                      <Eye size={14} />
                      <span>View Report</span>
                    </button>
                  </div>

                  <button
                    type="button"
                    onClick={() => setGenerated(null)}
                    className="btn-secondary w-full justify-center !text-[12px]"
                  >
                    <FilePlus2 size={13} />
                    <span>Create Another Report</span>
                  </button>
                </div>
              )}
            </CornerBrackets>

            {/* 8. Reporting Instructions */}
            <div className="border border-[#E4E4E7] bg-white p-6 space-y-3 text-[13px]">
              <h3 className="text-[16px] font-bold tracking-[-0.01em] text-[#0A0A0A]">
                Official Reporting Instructions
              </h3>
              <ol className="list-decimal space-y-2.5 pl-5 text-[#52525B] leading-[1.6]">
                <li>
                  <strong className="text-[#0A0A0A]">Call 1930 immediately</strong> in case of
                  financial cyber fraud so the cybercrime helpline can initiate timely action.
                </li>
                <li>
                  Submit a formal complaint at{' '}
                  <strong className="text-[#0A0A0A]">cybercrime.gov.in</strong> (National Cyber
                  Crime Reporting Portal) and attach this supporting dossier.
                </li>
                <li>
                  Contact your{' '}
                  <strong className="text-[#0A0A0A]">
                    bank&apos;s official customer care or nodal officer
                  </strong>{' '}
                  with your 12-digit UTR and transaction timestamp.
                </li>
                <li>
                  Preserve all original SMS alerts, payment screenshots, QR images, and chat logs.
                </li>
              </ol>
            </div>
          </aside>
        </div>

        {/* View Report Modal */}
        {previewOpen && generated && (
          <div
            className="fixed inset-0 z-50 flex items-center justify-center bg-[#0A0A0A]/50 p-4 backdrop-blur-[2px]"
            role="dialog"
            aria-modal="true"
            aria-labelledby="dossier-preview-title"
          >
            <CornerBrackets
              size="md"
              className="max-h-[85vh] w-full max-w-xl overflow-y-auto border border-[#0A0A0A] bg-white p-6 shadow-2xl sm:p-8"
            >
              <div className="flex items-start justify-between border-b border-[#E4E4E7] pb-4">
                <div>
                  <div className="font-mono text-[11px] uppercase tracking-[0.08em] text-[#71717A]">
                    {generated.dossierNumber}
                  </div>
                  <h3
                    id="dossier-preview-title"
                    className="mt-1 text-[20px] font-bold tracking-[-0.02em] text-[#0A0A0A]"
                  >
                    Supporting Incident Dossier Preview
                  </h3>
                </div>
                <button
                  type="button"
                  onClick={() => setPreviewOpen(false)}
                  aria-label="Close preview"
                  className="p-1 text-[#71717A] hover:text-[#0A0A0A] cursor-pointer"
                >
                  <X size={18} />
                </button>
              </div>
              <div className="mt-5 space-y-3 text-[13px] text-[#52525B]">
                <p>
                  <strong className="text-[#0A0A0A]">Victim:</strong>{' '}
                  {generated.summary.victimName} ({generated.summary.mobile})
                </p>
                <p>
                  <strong className="text-[#0A0A0A]">Bank:</strong>{' '}
                  {generated.summary.bankName || 'N/A'} ·{' '}
                  <strong className="text-[#0A0A0A]">Holder:</strong>{' '}
                  {generated.summary.accountHolder || 'N/A'}
                </p>
                <p>
                  <strong className="text-[#0A0A0A]">Amount:</strong>{' '}
                  {formatINR(generated.summary.amount)} ·{' '}
                  <strong className="text-[#0A0A0A]">UTR:</strong> {generated.summary.utr}
                </p>
                <p>
                  <strong className="text-[#0A0A0A]">Receiver VPA:</strong>{' '}
                  <span className="font-mono text-[#0A0A0A]">{generated.summary.receiverVpa}</span>
                </p>
                <p>
                  <strong className="text-[#0A0A0A]">Category:</strong>{' '}
                  {generated.summary.scamCategory}
                </p>
                <p>
                  <strong className="text-[#0A0A0A]">Description:</strong>{' '}
                  {generated.summary.description}
                </p>
                <p className="border-t border-[#E4E4E7] pt-3 text-[12px] text-[#71717A]">
                  {generated.disclaimer}
                </p>
              </div>
            </CornerBrackets>
          </div>
        )}
      </main>
    </div>
  );
}
