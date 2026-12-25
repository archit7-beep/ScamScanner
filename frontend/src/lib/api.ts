const STORAGE_KEY = 'fraudshield_api_base';
const rawEnvBase =
  (import.meta.env.VITE_API_URL as string | undefined) ||
  'https://scamscanner-kyv4.onrender.com';
export const DEFAULT_API_BASE = rawEnvBase.trim().replace(/\/+$/, '');

function sanitizeBaseUrl(url: string): string {
  const cleaned = url.trim().replace(/\/+$/, '');
  if (!cleaned) return '';
  try {
    const parsed = new URL(cleaned);
    if (parsed.protocol !== 'http:' && parsed.protocol !== 'https:') {
      return '';
    }
    return parsed.origin + parsed.pathname.replace(/\/+$/, '');
  } catch {
    return '';
  }
}

export function getApiBase(): string {
  if (typeof window !== 'undefined') {
    try {
      const saved = window.localStorage.getItem(STORAGE_KEY);
      if (saved) {
        const safe = sanitizeBaseUrl(saved);
        if (safe) return safe;
      }
    } catch {
      // Ignore storage access errors in restricted iframe contexts
    }
  }
  return DEFAULT_API_BASE;
}

export function isCustomFastApiBaseActive(): boolean {
  return getApiBase().length > 0;
}

export function setApiBaseOverride(url: string): string {
  const safe = sanitizeBaseUrl(url);
  if (typeof window !== 'undefined') {
    try {
      if (safe) {
        window.localStorage.setItem(STORAGE_KEY, safe);
      } else {
        window.localStorage.removeItem(STORAGE_KEY);
      }
    } catch {
      // Ignore storage access errors
    }
  }
  return safe;
}

export function apiUrl(path: string): string {
  const normalized = path.startsWith('/') ? path : `/${path}`;
  return `${getApiBase()}${normalized}`;
}

export function wsUrl(path: string): string {
  const normalized = path.startsWith('/') ? path : `/${path}`;
  const base = getApiBase();
  if (base) {
    return `${base.replace(/^http/i, 'ws')}${normalized}`;
  }
  const protocol = window.location.protocol === 'https:' ? 'wss:' : 'ws:';
  return `${protocol}//${window.location.host}${normalized}`;
}
