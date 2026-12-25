import React, { useEffect, useState } from 'react';
import { MotionConfig } from 'framer-motion';
import { AdminDashboardPage } from './components/AdminDashboardPage.tsx';
import { AuthPage, type AuthUser } from './components/AuthPage.tsx';
import { Footer } from './components/Footer.tsx';
import { FraudDetectionPage } from './components/FraudDetectionPage.tsx';
import { LandingPage } from './components/LandingPage.tsx';
import { Navbar, type AppRoute } from './components/Navbar.tsx';
import { Report1930Page } from './components/Report1930Page.tsx';
import { ScamForumPage } from './components/ScamForumPage.tsx';
import { ThreatIntelPage } from './components/ThreatIntelPage.tsx';
import { apiUrl } from './lib/api.ts';
import type { NavTab } from './types.ts';

export interface AdminSession {
  moderatorId: string;
  apiKey: string;
}

const ADMIN_SESSION_STORAGE_KEY = 'scamscanner_admin_session';

export default function App() {
  const [route, setRoute] = useState<AppRoute>('landing');
  const [prefillInput, setPrefillInput] = useState<string | null>(null);
  const [currentUser, setCurrentUser] = useState<AuthUser | null>(null);
  const [adminSession, setAdminSession] = useState<AdminSession | null>(() => {
    if (typeof window === 'undefined') return null;
    try {
      const raw = window.sessionStorage.getItem(ADMIN_SESSION_STORAGE_KEY);
      if (!raw) return null;
      const parsed = JSON.parse(raw) as Partial<AdminSession>;
      if (parsed.moderatorId && parsed.apiKey) {
        return { moderatorId: parsed.moderatorId, apiKey: parsed.apiKey };
      }
    } catch {
      // Ignore malformed session storage
    }
    return null;
  });

  // Restore user session from HttpOnly cookie on mount
  useEffect(() => {
    let active = true;
    async function restoreUserSession() {
      try {
        const res = await fetch(apiUrl('/api/v1/auth/me'), {
          credentials: 'include',
        });
        if (!res.ok || !active) return;
        const data = await res.json();
        if (data?.user_id && active) {
          setCurrentUser(data as AuthUser);
        }
      } catch {
        // Backend offline or unauthenticated
      }
    }
    void restoreUserSession();
    return () => {
      active = false;
    };
  }, []);

  const handleAdminAuthenticated = (session: AdminSession) => {
    setAdminSession(session);
    if (typeof window !== 'undefined') {
      window.sessionStorage.setItem(ADMIN_SESSION_STORAGE_KEY, JSON.stringify(session));
    }
  };

  const handleAdminLoggedOut = () => {
    setAdminSession(null);
    if (typeof window !== 'undefined') {
      window.sessionStorage.removeItem(ADMIN_SESSION_STORAGE_KEY);
    }
  };

  const handleUserLoggedOut = async () => {
    try {
      await fetch(apiUrl('/api/v1/auth/logout'), {
        method: 'POST',
        credentials: 'include',
      });
    } catch {
      // Ignore network errors
    }
    setCurrentUser(null);
  };

  const handleNavbarLogout = async () => {
    if (adminSession) {
      handleAdminLoggedOut();
    }
    if (currentUser) {
      await handleUserLoggedOut();
    }
    if (route === 'admin' || route === 'auth') {
      setRoute('landing');
    }
  };

  const navigateTo = (nextRoute: AppRoute) => {
    setRoute(nextRoute);
    if (typeof window !== 'undefined') {
      window.scrollTo({ top: 0 });
    }
  };

  const handleLaunchApp = (tab?: NavTab, prefill?: string) => {
    setPrefillInput(prefill || null);
    if (tab === 'forum') {
      navigateTo('forum');
    } else if (tab === 'report1930') {
      navigateTo('report1930');
    } else if (tab === 'deploy') {
      navigateTo('admin');
    } else if (tab === 'profiles') {
      navigateTo('auth');
    } else if (tab === 'overview') {
      navigateTo('intel');
    } else {
      navigateTo('check');
    }
  };

  return (
    <MotionConfig reducedMotion="user">
      <div className="flex min-h-screen flex-col bg-white text-[#0A0A0A]">
        <Navbar
          activeRoute={route}
          onNavigate={navigateTo}
          currentUser={currentUser}
          adminSession={adminSession}
          onLogout={() => void handleNavbarLogout()}
        />

        <div className="flex-1">
          {route === 'check' ? (
            <FraudDetectionPage
              initialInput={prefillInput}
              onReportScam={(vpa) => {
                setPrefillInput(vpa);
                navigateTo('forum');
              }}
            />
          ) : route === 'forum' ? (
            <ScamForumPage
              onGoHome={() => navigateTo('landing')}
              onCheckVpa={(vpa) => {
                setPrefillInput(vpa);
                navigateTo('check');
              }}
            />
          ) : route === 'report1930' ? (
            <Report1930Page onGoHome={() => navigateTo('landing')} />
          ) : route === 'intel' ? (
            <ThreatIntelPage />
          ) : route === 'admin' ? (
            <AdminDashboardPage
              onGoHome={() => navigateTo('landing')}
              adminSession={adminSession}
              onAdminAuthenticated={handleAdminAuthenticated}
              onAdminLoggedOut={handleAdminLoggedOut}
            />
          ) : route === 'auth' ? (
            <AuthPage
              currentUser={currentUser}
              onAuthenticated={(user) => setCurrentUser(user)}
              onLoggedOut={() => setCurrentUser(null)}
              onGoHome={() => navigateTo('landing')}
              onOpenForum={() => navigateTo('forum')}
              onOpenDossier={() => navigateTo('report1930')}
            />
          ) : (
            <LandingPage
              onLaunchApp={handleLaunchApp}
              statsSummary={{
                total: 0,
                flagged: 0,
                baselineSamples: 0,
              }}
            />
          )}
        </div>

        <Footer onNavigate={navigateTo} />
      </div>
    </MotionConfig>
  );
}
