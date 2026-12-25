import React, { useEffect, useState } from 'react';
import {
  Bar,
  BarChart,
  CartesianGrid,
  Cell,
  ResponsiveContainer,
  Tooltip,
  XAxis,
  YAxis,
} from 'recharts';
import { apiUrl } from '../lib/api.ts';
import { CornerBrackets } from './CornerBrackets.tsx';

const DISTRIBUTION_DEMO = [
  { tier: 'LOW', pct: 78, fill: '#0A0A0A' },
  { tier: 'MEDIUM', pct: 14, fill: '#52525B' },
  { tier: 'HIGH', pct: 8, fill: '#A1A1AA' },
];

const SHAP_PREVIEW = [
  {
    feature: 'is_collect_or_mandate',
    impact: '+0.34',
    detail: 'Untrusted COLLECT or MANDATE intent initiated externally',
  },
  {
    feature: 'vpa_brand_similarity_score',
    impact: '+0.28',
    detail: 'Homoglyph or leetspeak resemblance to known brand handle',
  },
  {
    feature: 'unique_receivers_60s',
    impact: '+0.19',
    detail: 'Elevated 60-second receiver fan-out velocity',
  },
];

export function ThreatIntelPage() {
  const [health, setHealth] = useState<any>(null);
  const [stats, setStats] = useState<any>(null);
  const [feed, setFeed] = useState<Array<{ vpa: string; scam_category: string; approved_at?: number }>>([]);
  const [simResult, setSimResult] = useState<string | null>(null);
  const [simBusy, setSimBusy] = useState(false);

  useEffect(() => {
    let active = true;
    async function load() {
      const [h, s, f] = await Promise.all([
        fetch(apiUrl('/api/v1/health')).then((r) => (r.ok ? r.json() : null)).catch(() => null),
        fetch(apiUrl('/api/v1/intelligence/stats')).then((r) => (r.ok ? r.json() : null)).catch(() => null),
        fetch(apiUrl('/api/v1/threat-intelligence/feed?limit=8')).then((r) => (r.ok ? r.json() : null)).catch(() => null),
      ]);
      if (!active) return;
      if (h) setHealth(h);
      if (s) setStats(s);
      if (f) {
        const items = Array.isArray(f.items) ? f.items : Array.isArray(f) ? f : [];
        setFeed(items);
      }
    }
    void load();
    return () => {
      active = false;
    };
  }, []);

  const handleRunSimulation = async () => {
    setSimBusy(true);
    setSimResult(null);
    try {
      const res = await fetch(apiUrl('/api/v1/analyze'), {
        method: 'POST',
        headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify({
          upi_uri: 'upi://collect?pa=besc0m.billdesk@okaxis&pn=BESCOM&am=14500&cu=INR',
          intent_source: 'whatsapp',
          amount: 14500,
        }),
      });
      const data = await res.json();
      setSimResult(
        `Simulated probe -> ${data.risk_level} (${Math.round((Number(data.risk_score) || 0) * 100)}/100) · ${data.firewall_decision} · ${data.latency_ms}ms`
      );
    } catch {
      setSimResult('Simulation probe failed: backend unreachable.');
    } finally {
      setSimBusy(false);
    }
  };

  return (
    <div className="bg-white text-[#0A0A0A]">
      <section className="blue-wash border-b border-[#E4E4E7]">
        <div className="mx-auto flex max-w-[1280px] flex-wrap items-end justify-between gap-4 px-5 py-12 sm:px-8">
          <div>
            <div className="font-mono text-[11px] uppercase tracking-wider text-[#52525B]">
              Threat Intelligence Dashboard
            </div>
            <h1 className="mt-2 text-[36px] font-semibold tracking-[-0.03em] text-[#0A0A0A] sm:text-[44px]">
              Ecosystem Telemetry &amp; Risk Intelligence
            </h1>
            <p className="mt-2 max-w-2xl text-[14px] text-[#52525B]">
              Monitor fraud detection statistics, risk distribution, SHAP explanations, and
              60-second velocity graphs.
            </p>
          </div>
          <button
            type="button"
            disabled={simBusy}
            onClick={() => void handleRunSimulation()}
            className="btn-primary"
          >
            <span>{simBusy ? 'Running Probe...' : 'Run Live Simulation Probe'}</span>
            <span className="border-l border-white/25 pl-2 font-mono text-[11px]">┘</span>
          </button>
        </div>
      </section>

      <main className="mx-auto max-w-[1280px] space-y-12 px-5 py-12 sm:px-8">
        {simResult && (
          <div className="border border-[#0A0A0A] bg-[#FAFAFA] px-4 py-3 font-mono text-[12px]">
            {simResult}
          </div>
        )}

        {/* Key Statistics */}
        <section className="grid grid-cols-2 divide-y divide-[#E4E4E7] border border-[#E4E4E7] lg:grid-cols-4 lg:divide-x lg:divide-y-0">
          <div className="p-6">
            <div className="text-[28px] font-semibold tabular-nums">
              {stats?.total_reports ?? 'Live DB'}
            </div>
            <div className="mt-1 text-[12px] text-[#71717A]">Total Threat Reports</div>
          </div>
          <div className="p-6">
            <div className="text-[28px] font-semibold tabular-nums">
              {stats?.blacklisted_vpas ?? feed.length}
            </div>
            <div className="mt-1 text-[12px] text-[#71717A]">Confirmed Blacklisted VPAs</div>
          </div>
          <div className="p-6">
            <div className="text-[28px] font-semibold tabular-nums">
              {health?.dependencies?.ml_model?.healthy ? '18 ms' : 'Fallback'}
            </div>
            <div className="mt-1 text-[12px] text-[#71717A]">Illustrative Inference Latency</div>
          </div>
          <div className="p-6">
            <div className="text-[28px] font-semibold tabular-nums">
              {health?.status ? String(health.status).toUpperCase() : 'UNKNOWN'}
            </div>
            <div className="mt-1 text-[12px] text-[#71717A]">Backend Service Status</div>
          </div>
        </section>

        {/* Charts & Graphs */}
        <section className="grid grid-cols-1 gap-8 lg:grid-cols-12">
          <CornerBrackets className="panel-outline p-6 lg:col-span-6">
            <div className="mb-4 flex items-center justify-between">
              <div>
                <h2 className="text-[17px] font-semibold">Fraud Risk Distribution (Demo)</h2>
                <p className="text-[12px] text-[#71717A]">Percentage share across decision tiers</p>
              </div>
              <span className="font-mono text-[11px] text-[#71717A]">ONNX + Rules</span>
            </div>
            <div className="h-56 w-full">
              <ResponsiveContainer width="100%" height="100%">
                <BarChart data={DISTRIBUTION_DEMO}>
                  <CartesianGrid strokeDasharray="3 3" stroke="#E4E4E7" />
                  <XAxis dataKey="tier" stroke="#52525B" fontSize={12} />
                  <YAxis stroke="#52525B" fontSize={12} />
                  <Tooltip />
                  <Bar dataKey="pct">
                    {DISTRIBUTION_DEMO.map((d) => (
                      <Cell key={d.tier} fill={d.fill} />
                    ))}
                  </Bar>
                </BarChart>
              </ResponsiveContainer>
            </div>
          </CornerBrackets>

          <CornerBrackets className="panel-outline p-6 lg:col-span-6">
            <div className="mb-4 flex items-center justify-between">
              <div>
                <h2 className="text-[17px] font-semibold">Mule Network Graph (Simulated)</h2>
                <p className="text-[12px] text-[#71717A]">60-second multi-hop velocity topology</p>
              </div>
              <span className="font-mono text-[11px] text-[#71717A]">Redis Graph</span>
            </div>
            <div className="flex h-56 items-center justify-center border border-[#E4E4E7] bg-[#FAFAFA] p-4">
              <svg viewBox="0 0 380 160" className="h-full w-full max-w-[380px]">
                <line x1="60" y1="80" x2="180" y2="80" stroke="#0A0A0A" strokeWidth="1.5" />
                <line x1="180" y1="80" x2="310" y2="36" stroke="#0A0A0A" strokeDasharray="4 4" strokeWidth="1.5" />
                <line x1="180" y1="80" x2="310" y2="124" stroke="#0A0A0A" strokeDasharray="4 4" strokeWidth="1.5" />
                <rect x="24" y="64" width="72" height="32" fill="#FFFFFF" stroke="#0A0A0A" />
                <text x="60" y="84" textAnchor="middle" fontSize="10" fontFamily="JetBrains Mono">SOURCE</text>
                <rect x="140" y="64" width="80" height="32" fill="#0A0A0A" />
                <text x="180" y="84" textAnchor="middle" fill="#FFFFFF" fontSize="10" fontFamily="JetBrains Mono">HOPPER-1</text>
                <rect x="274" y="20" width="72" height="32" fill="#FFFFFF" stroke="#0A0A0A" />
                <text x="310" y="40" textAnchor="middle" fontSize="10" fontFamily="JetBrains Mono">MULE A</text>
                <rect x="274" y="108" width="72" height="32" fill="#FFFFFF" stroke="#0A0A0A" />
                <text x="310" y="128" textAnchor="middle" fontSize="10" fontFamily="JetBrains Mono">MULE B</text>
              </svg>
            </div>
          </CornerBrackets>
        </section>

        {/* SHAP Explanations & Recent Threat Activity */}
        <section className="grid grid-cols-1 gap-8 lg:grid-cols-12">
          <div className="panel-outline p-6 lg:col-span-6">
            <h2 className="text-[17px] font-semibold">SHAP Explanation Preview</h2>
            <p className="mt-1 text-[12px] text-[#71717A]">
              Top feature attributions computed asynchronously by the LightGBM TreeExplainer.
            </p>
            <div className="mt-4 divide-y divide-[#E4E4E7] border-t border-[#E4E4E7]">
              {SHAP_PREVIEW.map((item) => (
                <div key={item.feature} className="py-3">
                  <div className="flex items-center justify-between font-mono text-[12px] font-semibold">
                    <span>{item.feature}</span>
                    <span>{item.impact}</span>
                  </div>
                  <p className="mt-1 text-[12px] text-[#52525B]">{item.detail}</p>
                </div>
              ))}
            </div>
          </div>

          <div className="panel-outline p-6 lg:col-span-6">
            <h2 className="text-[17px] font-semibold">Recent Threat Activity</h2>
            <p className="mt-1 text-[12px] text-[#71717A]">
              Moderator-approved threats synchronized to Redis (`GET /api/v1/threat-intelligence/feed`).
            </p>
            <div className="mt-4 divide-y divide-[#E4E4E7] border-t border-[#E4E4E7] text-[12px]">
              {feed.length === 0 ? (
                <div className="py-6 text-[#71717A]">
                  No recently approved feed entries returned yet.
                </div>
              ) : (
                feed.map((item, idx) => (
                  <div key={`${item.vpa}-${idx}`} className="flex items-center justify-between py-3">
                    <span className="font-mono font-semibold">{item.vpa}</span>
                    <span className="border border-[#E4E4E7] bg-[#FAFAFA] px-2 py-0.5 font-mono text-[11px]">
                      {item.scam_category}
                    </span>
                  </div>
                ))
              )}
            </div>
          </div>
        </section>
      </main>
    </div>
  );
}
