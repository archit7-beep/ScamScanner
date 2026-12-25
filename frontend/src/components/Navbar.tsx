import React, { useState } from 'react';
import { ChevronDown, LogOut, Menu, ShieldCheck, User, X } from 'lucide-react';
import type { AdminSession } from '../App.tsx';
import logoImg from '../assets/logo-transparent.png';
import type { AuthUser } from './AuthPage.tsx';

export type AppRoute =
  | 'landing'
  | 'check'
  | 'forum'
  | 'report1930'
  | 'intel'
  | 'admin'
  | 'auth';

interface NavbarProps {
  activeRoute: AppRoute;
  onNavigate: (route: AppRoute) => void;
  currentUser: AuthUser | null;
  adminSession: AdminSession | null;
  onLogout: () => void;
}

const NAV_ITEMS: Array<{ route: AppRoute; label: string }> = [
  { route: 'landing', label: 'Home' },
  { route: 'check', label: 'Fraud Detection' },
  { route: 'forum', label: 'Forum' },
  { route: 'report1930', label: 'Report' },
  { route: 'intel', label: 'Threat Intel' },
];

export function Navbar({
  activeRoute,
  onNavigate,
  currentUser,
  adminSession,
  onLogout,
}: NavbarProps) {
  const [mobileOpen, setMobileOpen] = useState(false);
  const [profileOpen, setProfileOpen] = useState(false);

  const go = (route: AppRoute) => {
    onNavigate(route);
    setMobileOpen(false);
    setProfileOpen(false);
  };

  const isAuthenticated = Boolean(adminSession || currentUser);
  const displayName = adminSession
    ? adminSession.moderatorId
    : currentUser
      ? currentUser.full_name.split(' ')[0]
      : '';

  return (
    <header className="relative z-40 bg-white">
      <div className="mx-auto flex h-20 w-full max-w-[1440px] items-center justify-between gap-4 px-5 sm:px-8 lg:grid lg:grid-cols-[1fr_auto_1fr]">
        {/* Left: Minimalist Nav Links */}
        <nav aria-label="Primary" className="hidden items-center gap-2 lg:flex lg:justify-self-start">
          {NAV_ITEMS.map((item) => {
            const active = activeRoute === item.route;
            return (
              <button
                key={item.route}
                type="button"
                onClick={() => go(item.route)}
                className={`rounded-full px-3 py-1.5 text-[14px] text-black transition-all duration-150 cursor-pointer whitespace-nowrap hover:-translate-y-[1px] hover:bg-[#F4F4F5] ${
                  active ? 'font-bold' : 'font-semibold'
                }`}
              >
                {`( ${item.label} )`}
              </button>
            );
          })}
        </nav>

        {/* Center / Mobile Left: Custom Logo */}
        <button
          type="button"
          onClick={() => go('landing')}
          aria-label="ScamScanner Home"
          className="flex items-center justify-center transition-transform duration-150 hover:scale-[1.03] cursor-pointer lg:justify-self-center"
        >
          <img
            src={logoImg}
            alt="ScamScanner"
            className="h-11 w-auto object-contain sm:h-13"
          />
        </button>

        {/* Right: Profile Menu (when logged in) OR Admin / Login */}
        <div className="hidden items-center gap-2 lg:flex lg:justify-self-end">
          {isAuthenticated ? (
            <div className="relative">
              <button
                type="button"
                onClick={() => setProfileOpen((v) => !v)}
                className="inline-flex items-center gap-2 rounded-full border border-[#E4E4E7] bg-[#FAFAFA] px-3.5 py-1.5 text-[13px] font-semibold text-[#0A0A0A] transition-all hover:border-[#0A0A0A] hover:bg-white cursor-pointer"
              >
                <span className="grid h-6 w-6 place-items-center rounded-full bg-[#0A0A0A] text-white">
                  {adminSession ? <ShieldCheck size={13} /> : <User size={13} />}
                </span>
                <span>{adminSession ? `Admin · ${displayName}` : displayName}</span>
                <ChevronDown size={14} className="text-[#71717A]" />
              </button>

              {profileOpen && (
                <div className="absolute right-0 mt-2 w-48 overflow-hidden rounded-xl border border-[#E4E4E7] bg-white py-1.5 shadow-[0_18px_40px_rgba(15,23,42,0.12)]">
                  <button
                    type="button"
                    onClick={() => go(adminSession ? 'admin' : 'auth')}
                    className="flex w-full items-center gap-2 px-4 py-2 text-left text-[13px] font-medium text-[#0A0A0A] hover:bg-[#F4F4F5] cursor-pointer"
                  >
                    {adminSession ? <ShieldCheck size={14} /> : <User size={14} />}
                    <span>{adminSession ? 'Admin Console' : 'My Profile'}</span>
                  </button>
                  <div className="my-1 border-t border-[#F4F4F5]" />
                  <button
                    type="button"
                    onClick={() => {
                      setProfileOpen(false);
                      onLogout();
                    }}
                    className="flex w-full items-center gap-2 px-4 py-2 text-left text-[13px] font-medium text-[#DC2626] hover:bg-[#FEF2F2] cursor-pointer"
                  >
                    <LogOut size={14} />
                    <span>Logout</span>
                  </button>
                </div>
              )}
            </div>
          ) : (
            <>
              <button
                type="button"
                onClick={() => go('admin')}
                className={`rounded-full px-3 py-1.5 text-[14px] transition-all duration-150 cursor-pointer hover:-translate-y-[1px] hover:bg-[#F4F4F5] hover:text-[#0A0A0A] ${
                  activeRoute === 'admin'
                    ? 'font-semibold text-[#0A0A0A]'
                    : 'text-[#52525B]'
                }`}
              >
                Admin
              </button>
              <span aria-hidden="true" className="h-4 w-[1px] bg-[#E4E4E7]" />
              <button
                type="button"
                onClick={() => go('auth')}
                className={`rounded-full px-3 py-1.5 text-[14px] transition-all duration-150 cursor-pointer hover:-translate-y-[1px] hover:bg-[#F4F4F5] hover:text-[#0A0A0A] ${
                  activeRoute === 'auth'
                    ? 'font-semibold text-[#0A0A0A]'
                    : 'text-[#52525B]'
                }`}
              >
                Login
              </button>
            </>
          )}
        </div>

        {/* Mobile Menu Button */}
        <button
          type="button"
          onClick={() => setMobileOpen((v) => !v)}
          aria-label="Toggle navigation"
          className="grid h-9 w-9 place-items-center border border-[#D4D4D8] text-[#0A0A0A] lg:hidden cursor-pointer"
        >
          {mobileOpen ? <X size={16} /> : <Menu size={16} />}
        </button>
      </div>

      {mobileOpen && (
        <div className="border-t border-[#E4E4E7] bg-white px-5 py-4 lg:hidden">
          <div className="flex flex-col gap-2">
            {NAV_ITEMS.map((item) => (
              <button
                key={item.route}
                type="button"
                onClick={() => go(item.route)}
                className={`py-2 text-left text-[13px] ${
                  activeRoute === item.route
                    ? 'font-semibold text-[#0A0A0A]'
                    : 'text-[#52525B]'
                }`}
              >
                {item.label}
              </button>
            ))}
            <div className="mt-2 flex items-center gap-3 border-t border-[#E4E4E7] pt-3">
              {isAuthenticated ? (
                <>
                  <button
                    type="button"
                    onClick={() => go(adminSession ? 'admin' : 'auth')}
                    className="btn-secondary flex-1 py-2 text-[12px]"
                  >
                    {adminSession ? `Admin (${displayName})` : displayName}
                  </button>
                  <button
                    type="button"
                    onClick={() => {
                      setMobileOpen(false);
                      onLogout();
                    }}
                    className="btn-primary flex-1 py-2 text-[12px]"
                  >
                    Logout
                  </button>
                </>
              ) : (
                <>
                  <button
                    type="button"
                    onClick={() => go('admin')}
                    className="btn-secondary flex-1 py-2 text-[12px]"
                  >
                    Admin
                  </button>
                  <button
                    type="button"
                    onClick={() => go('auth')}
                    className="btn-primary flex-1 py-2 text-[12px]"
                  >
                    Login
                  </button>
                </>
              )}
            </div>
          </div>
        </div>
      )}
    </header>
  );
}
