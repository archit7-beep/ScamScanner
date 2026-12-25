import React, { useState } from 'react';
import { AnimatePresence, motion } from 'framer-motion';
import { ArrowUpRight, ChevronDown, Github, Users } from 'lucide-react';
import logoImg from '../assets/logo-transparent.png';
import type { AppRoute } from './Navbar.tsx';

interface FooterProps {
  onNavigate: (route: AppRoute) => void;
}

const TEAM_MEMBERS = [
  { num: '01', name: 'Archit Sali', role: 'Lead, Backend + AI' },
  { num: '02', name: 'Pranav Dongardive', role: 'ML Model & Dataset' },
  { num: '03', name: 'Jatin Watwani', role: 'Full App (Frontend & Backend)' },
  { num: '04', name: 'Sarthak Jadhav', role: 'Web Extension' },
  { num: '05', name: 'Raj Fulsundar', role: 'Web Frontend' },
  { num: '06', name: 'Anushka Gajbhiye', role: 'Creative Design / Moral Support' },
];

export function Footer({ onNavigate }: FooterProps) {
  const [teamOpen, setTeamOpen] = useState(false);
  const [footerHovered, setFooterHovered] = useState(false);

  return (
    <footer
      onMouseEnter={() => setFooterHovered(true)}
      onMouseLeave={() => setFooterHovered(false)}
      className="blue-wash relative overflow-hidden border-t border-[#E4E4E7] text-[#0A0A0A]"
    >
      {/* Giant Left & Right "S" Monograms That Glow on Hover */}
      <div
        aria-hidden="true"
        className={`pointer-events-none absolute -bottom-8 -left-4 z-0 select-none text-[170px] font-black leading-none tracking-tighter transition-all duration-500 sm:text-[220px] ${
          footerHovered ? 'scale-[1.03] text-[#3285FF] opacity-35' : 'text-[#0A0A0A] opacity-[0.07]'
        }`}
        style={{
          textShadow: footerHovered
            ? '0 0 40px rgba(50, 133, 255, 0.55), 0 0 85px rgba(250, 204, 21, 0.35)'
            : 'none',
        }}
      >
        S
      </div>
      <div
        aria-hidden="true"
        className={`pointer-events-none absolute -bottom-8 -right-4 z-0 select-none text-[170px] font-black leading-none tracking-tighter transition-all duration-500 sm:text-[220px] ${
          footerHovered ? 'scale-[1.03] text-[#3285FF] opacity-35' : 'text-[#0A0A0A] opacity-[0.07]'
        }`}
        style={{
          textShadow: footerHovered
            ? '0 0 40px rgba(50, 133, 255, 0.55), 0 0 85px rgba(250, 204, 21, 0.35)'
            : 'none',
        }}
      >
        S
      </div>

      <div className="relative z-10 mx-auto max-w-[1280px] px-5 py-14 sm:px-8 sm:py-16">
        <div className="flex flex-col justify-between gap-10 md:flex-row md:items-center">
          <div>
            <div className="flex items-center gap-3">
              <img
                src={logoImg}
                alt="ScamScanner"
                className="h-10 w-auto object-contain"
              />
              <span className="text-[20px] font-bold tracking-[-0.02em] text-[#0A0A0A]">
                ScamScanner
              </span>
            </div>
            <p className="mt-3.5 max-w-lg text-[14px] leading-[1.65] text-[#52525B]">
              Real-Time UPI Fraud Detection, Intervention &amp; Crowdsourced Threat Intelligence
              Ecosystem. Independent cybersecurity prototype—not affiliated with NPCI, RBI, or any
              bank.
            </p>
          </div>

          <div className="flex flex-col items-start gap-5 md:items-end">
            <nav
              aria-label="Footer"
              className="flex flex-wrap gap-x-7 gap-y-2.5 text-[15px] font-semibold text-[#0A0A0A]"
            >
              {(
                [
                  ['landing', 'Home'],
                  ['check', 'Fraud Detection'],
                  ['forum', 'Forum'],
                  ['report1930', 'Report'],
                  ['intel', 'Threat Intel'],
                  ['admin', 'Admin'],
                ] as Array<[AppRoute, string]>
              ).map(([route, label]) => (
                <button
                  key={route}
                  type="button"
                  onClick={() => onNavigate(route)}
                  className="transition-colors hover:text-[#2563EB] cursor-pointer"
                >
                  {label}
                </button>
              ))}
            </nav>

            <div className="flex flex-wrap items-center gap-3">
              <a
                href="https://github.com/archit7-beep/ScamScanner"
                target="_blank"
                rel="noopener noreferrer"
                className="btn-primary !rounded-full !px-5 !py-2 !text-[13px]"
              >
                <Github size={15} />
                <span>GitHub</span>
                <ArrowUpRight size={15} />
              </a>

              <button
                type="button"
                onClick={() => setTeamOpen((v) => !v)}
                className="btn-secondary !rounded-full !px-5 !py-2 !text-[13px]"
              >
                <Users size={15} className="text-[#D97706]" />
                <span>Built By</span>
                <ChevronDown
                  size={15}
                  className={`transition-transform duration-200 ${teamOpen ? 'rotate-180' : ''}`}
                />
              </button>
            </div>
          </div>
        </div>

        {/* Clean Editorial Built By Roster */}
        <AnimatePresence>
          {teamOpen && (
            <motion.div
              initial={{ opacity: 0, height: 0, y: -6 }}
              animate={{ opacity: 1, height: 'auto', y: 0 }}
              exit={{ opacity: 0, height: 0, y: -6 }}
              transition={{ duration: 0.25, ease: 'easeOut' }}
              className="overflow-hidden"
            >
              <div className="mt-8 grid grid-cols-1 gap-x-10 gap-y-4 border-t border-black/10 pt-7 sm:grid-cols-2 lg:grid-cols-3">
                {TEAM_MEMBERS.map((member) => (
                  <div
                    key={member.num}
                    className="flex items-baseline justify-between gap-3 border-b border-black/[0.08] pb-3"
                  >
                    <div className="flex items-baseline gap-2.5">
                      <span className="font-mono text-[12px] font-semibold text-[#D97706]">
                        {member.num}
                      </span>
                      <span className="text-[15px] font-bold text-[#0A0A0A]">
                        {member.name}
                      </span>
                    </div>
                    <span className="text-right font-mono text-[12px] text-[#52525B]">
                      {member.role}
                    </span>
                  </div>
                ))}
              </div>
            </motion.div>
          )}
        </AnimatePresence>

        <div className="mt-10 flex flex-wrap items-center justify-between gap-4 pt-2 text-[13px] text-[#52525B]">
          <span>ScamScanner · Pre-Payment Security &amp; 1930 Documentation</span>
          <span className="font-mono">
            Deterministic Firewall · ONNX LightGBM · Redis · Gemini AI
          </span>
        </div>
      </div>
    </footer>
  );
}
