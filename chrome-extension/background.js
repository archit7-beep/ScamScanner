// background.js — MV3 Service Worker
// Uses importScripts to load shared/ modules (which attach to globalThis).
// All settings, defaults, and helpers are single-source via globalThis.ScamScannerConfig
// and globalThis.ScamScannerInterventions.

importScripts("shared/config.js", "shared/interventions.js", "jsQR.js");

// -- global defaults (initialised once, read from chrome.storage.local on each use) --
const DEFAULT_API_BASE = "https://scamscanner-kyv4.onrender.com";
const DEFAULT_PORTAL_BASE = "http://localhost:3000";
const CONTENT_SCRIPTS = ["shared/config.js", "shared/interventions.js", "jsQR.js", "content.js"];
const AUTO_PIXEL_MIN_INTERVAL_MS = 1000;
const PASSIVE_URI_DEDUP_MS = 60000;
const PASSIVE_SERVER_COOLDOWN_MS = 15000;
const KEEP_ALIVE_ALARM = "scamscanner-active-scan";

const _lastPixelScanByTab = new Map();
const _pixelScanInFlight = new Set();
const _tabSeenUris = new Map(); // tabId -> Map(uri -> timestamp)
let _lastServerDownAt = 0;

function isScannableUrl(url) {
  if (!url) return false;
  const s = String(url);
  return (s.startsWith("http://") || s.startsWith("https://") || s.startsWith("file://")) &&
    !s.startsWith("https://chrome.google.com/webstore") &&
    !s.startsWith("https://chromewebstore.google.com");
}

function intentSourceForUrl(url) {
  try {
    const host = new URL(url).hostname;
    const mapper = (globalThis.ScamScannerConfig && globalThis.ScamScannerConfig.INTENT_SOURCE_MAPPER) || {};
    return mapper[host] || "chrome_dom";
  } catch (_) {
    return "chrome_dom";
  }
}

function markTabUriSeen(tabId, uri) {
  if (!tabId || !uri) return;
  let m = _tabSeenUris.get(tabId);
  if (!m) {
    m = new Map();
    _tabSeenUris.set(tabId, m);
  }
  m.set(uri, Date.now());
  if (m.size > 200) m.delete(m.keys().next().value);
}

function wasTabUriSeenRecently(tabId, uri, ttlMs = PASSIVE_URI_DEDUP_MS) {
  const m = _tabSeenUris.get(tabId);
  if (!m) return false;
  const ts = m.get(uri);
  if (!ts) return false;
  if (Date.now() - ts > ttlMs) {
    m.delete(uri);
    return false;
  }
  return true;
}

function ensureContextMenus() {
  if (!chrome.contextMenus) return;
  chrome.contextMenus.removeAll(() => {
    if (chrome.runtime.lastError) return;
    chrome.contextMenus.create({
      id: "scan-link",
      title: "Scan with ScamScanner UPI Firewall",
      contexts: ["link", "image", "selection"]
    });
    chrome.contextMenus.create({
      id: "scan-qr",
      title: "Scan QR Code with ScamScanner",
      contexts: ["image"]
    });
  });
}

function ensureKeepAliveAlarm() {
  if (chrome.alarms && typeof chrome.alarms.create === "function") {
    chrome.alarms.create(KEEP_ALIVE_ALARM, { periodInMinutes: 1 });
  }
}

async function ensureTabInjected(tabId, url) {
  if (!tabId || !isScannableUrl(url)) return false;
  try {
    const probe = await chrome.scripting.executeScript({
      target: { tabId },
      func: () => Boolean(window.__scamscannerListenerReady)
    });
    if (probe && probe[0] && probe[0].result === true) return true;
  } catch (_) {
    return false; // restricted tab or frame
  }
  try {
    await chrome.scripting.executeScript({
      target: { tabId },
      files: CONTENT_SCRIPTS
    });
    return true;
  } catch (_) {
    return false;
  }
}

async function triggerTabScan(tabId, url, withPixelScan = false) {
  if (!tabId) return;
  let targetUrl = url;
  if (!targetUrl) {
    try {
      const tab = await chrome.tabs.get(tabId);
      if (!tab || !tab.url) return;
      targetUrl = tab.url;
    } catch (_) {
      return;
    }
  }
  if (!isScannableUrl(targetUrl)) return;
  const ready = await ensureTabInjected(tabId, targetUrl);
  if (ready) {
    chrome.tabs.sendMessage(tabId, { type: "ACTIVE_SCAN_TICK" }).catch(() => { });
  }
  if (withPixelScan) {
    autoScanVisibleTab(tabId).catch(() => { });
  }
}

function scanAllOpenTabs() {
  chrome.tabs.query({})
    .then((tabs) => {
      if (!Array.isArray(tabs)) return;
      for (const tab of tabs) {
        if (tab && tab.id && isScannableUrl(tab.url)) {
          triggerTabScan(tab.id, tab.url, Boolean(tab.active)).catch(() => { });
        }
      }
    })
    .catch(() => { });
}

// Decode ALL visible upi:// QR codes on screen (never stop at the first QR if multiple QRs exist!).
async function decodeAllUpisFromBitmap(bitmap) {
  if (typeof OffscreenCanvas !== "function" || typeof jsQR !== "function") return [];
  const bw = bitmap.width;
  const bh = bitmap.height;
  if (!bw || !bh) return [];

  const foundByUri = new Map();

  const tryRegion = (sx, sy, sw, sh, maxDim) => {
    if (sw < 40 || sh < 40) return;
    const scale = Math.min(1, maxDim / Math.max(sw, sh));
    const cw = Math.max(1, Math.round(sw * scale));
    const ch = Math.max(1, Math.round(sh * scale));
    const canvas = new OffscreenCanvas(cw, ch);
    const ctx = canvas.getContext("2d", { willReadFrequently: true });
    if (!ctx) return;
    ctx.fillStyle = "#ffffff"; // ensure transparent QRs get a crisp white backing
    ctx.fillRect(0, 0, cw, ch);
    ctx.drawImage(bitmap, sx, sy, sw, sh, 0, 0, cw, ch);
    const imgData = ctx.getImageData(0, 0, cw, ch);
    const res = jsQR(imgData.data, cw, ch, { inversionAttempts: "attemptBoth" });
    if (!res || !res.data || !/^upi:\/\//i.test(res.data.trim())) return;
    const uri = res.data.trim();

    let bounds = null;
    if (res.location) {
      const pts = [
        res.location.topLeftCorner,
        res.location.topRightCorner,
        res.location.bottomRightCorner,
        res.location.bottomLeftCorner
      ].filter(Boolean);
      if (pts.length === 4) {
        const minX = Math.min(...pts.map((p) => p.x));
        const maxX = Math.max(...pts.map((p) => p.x));
        const minY = Math.min(...pts.map((p) => p.y));
        const maxY = Math.max(...pts.map((p) => p.y));
        const rawLeft = (sx + minX / scale) / bw;
        const rawTop = (sy + minY / scale) / bh;
        const rawRight = (sx + maxX / scale) / bw;
        const rawBottom = (sy + maxY / scale) / bh;
        const pad = 0.015;
        const left = Math.max(0, rawLeft - pad);
        const top = Math.max(0, rawTop - pad);
        const right = Math.min(1, rawRight + pad);
        const bottom = Math.min(1, rawBottom + pad);
        bounds = { left, top, width: Math.max(0.04, right - left), height: Math.max(0.04, bottom - top) };
      }
    }
    if (!foundByUri.has(uri) || (!foundByUri.get(uri).bounds && bounds)) {
      foundByUri.set(uri, { uri, bounds });
    }
  };

  // 1) Full viewport (sharper 1200px scale for high-DPI displays)
  tryRegion(0, 0, bw, bh, 1200);

  // 2) Center crop (WhatsApp lightbox / payment modal)
  tryRegion(bw * 0.2, bh * 0.1, bw * 0.6, bh * 0.8, 1000);

  // 3) 2x2 overlapping quadrants (catches multiple QRs on one screen!)
  const qw = bw * 0.56;
  const qh = bh * 0.56;
  for (const [rx, ry] of [[0, 0], [bw - qw, 0], [0, bh - qh], [bw - qw, bh - qh]]) {
    tryRegion(rx, ry, qw, qh, 900);
  }

  // 4) Left / center / right vertical thirds if still nothing found (small QRs inside wide cards)
  if (foundByUri.size === 0) {
    const tw = bw * 0.42;
    for (const rx of [0, bw * 0.29, bw - tw]) {
      tryRegion(rx, 0, tw, bh, 900);
    }
  }

  return Array.from(foundByUri.values());
}

async function autoScanVisibleTab(tabId, force = false) {
  if (!tabId || _pixelScanInFlight.has(tabId)) return false;
  const lastAt = _lastPixelScanByTab.get(tabId) || 0;
  if (!force && Date.now() - lastAt < AUTO_PIXEL_MIN_INTERVAL_MS) return false;
  if (typeof OffscreenCanvas !== "function" || typeof createImageBitmap !== "function" || typeof jsQR !== "function") {
    return false;
  }

  let tab;
  try {
    tab = await chrome.tabs.get(tabId);
  } catch (_) {
    return false;
  }
  if (!tab || !tab.active || !isScannableUrl(tab.url)) return false;

  _pixelScanInFlight.add(tabId);
  _lastPixelScanByTab.set(tabId, Date.now());

  let bitmap = null;
  let foundAny = false;
  try {
    const dataUrl = await chrome.tabs.captureVisibleTab(tab.windowId, { format: "png" });
    if (!dataUrl) return false;
    const blob = await (await fetch(dataUrl)).blob();
    bitmap = await createImageBitmap(blob);
    const decodedList = await decodeAllUpisFromBitmap(bitmap);
    for (const decoded of decodedList) {
      if (!decoded || !decoded.uri) continue;
      foundAny = true;
      // If we already have a finding for this URI on this tab, re-send fresh qrBounds
      // (zero network call!) so the [BLOCKED]/[CAUTION] overlay snaps right onto the visible QR.
      const existing = Object.values(tabScanLedger[tabId] || {}).find((f) => f && f.upi_uri === decoded.uri);
      if (existing) {
        if (decoded.bounds) {
          chrome.tabs.sendMessage(tabId, {
            type: "ANALYZE_RESULT",
            finding: existing,
            qrBounds: decoded.bounds
          }).catch(() => { });
        }
        continue;
      }
      if (!wasTabUriSeenRecently(tabId, decoded.uri)) {
        const res = await analyzeUpiUri({
          upi_uri: decoded.uri,
          intent_source: intentSourceForUrl(tab.url),
          tabId,
          passive: true,
          qrBounds: decoded.bounds
        });
        if (res && res.finding) {
          markTabUriSeen(tabId, decoded.uri);
        }
      }
    }
  } catch (_) {
    // Window unfocused, minimized, or tab restricted — skip quietly.
  } finally {
    if (bitmap && typeof bitmap.close === "function") bitmap.close();
    _pixelScanInFlight.delete(tabId);
  }
  return foundAny;
}

// -- onInstalled / onStartup: initialise defaults, context menus, alarm & inject open tabs --
chrome.runtime.onInstalled.addListener((details) => {
  if (details && (details.reason === "install" || details.reason === "update")) {
    chrome.storage.local.get(["reporterId"], (res) => {
      if (!res.reporterId) {
        const rid = "ext_" + crypto.randomUUID().slice(0, 12);
        chrome.storage.local.set({ reporterId: rid });
      }
    });
    chrome.storage.local.get(["settings"], (res) => {
      if (!res.settings) {
        chrome.storage.local.set({ settings: JSON.stringify(globalThis.ScamScannerConfig.DEFAULTS) });
      }
    });
    ensureContextMenus();
    ensureKeepAliveAlarm();
    scanAllOpenTabs();
  }
});

if (chrome.runtime.onStartup) {
  chrome.runtime.onStartup.addListener(() => {
    ensureKeepAliveAlarm();
    scanAllOpenTabs();
  });
}

if (chrome.alarms && chrome.alarms.onAlarm) {
  chrome.alarms.onAlarm.addListener((alarm) => {
    if (!alarm || alarm.name !== KEEP_ALIVE_ALARM) return;
    chrome.tabs.query({ active: true, lastFocusedWindow: true })
      .then((tabs) => {
        const tab = tabs && tabs[0];
        if (tab && tab.id && isScannableUrl(tab.url)) {
          triggerTabScan(tab.id, tab.url, true).catch(() => { });
        }
      })
      .catch(() => { });
  });
}

// Attach to currently open tabs immediately whenever the service worker starts/reloads
ensureKeepAliveAlarm();
setTimeout(scanAllOpenTabs, 200);

// -- per-tab scan ledger: tabId → { [transaction_id]: finding } — backed by
//    chrome.storage.session so findings survive MV3 service worker sleep. --
const tabScanLedger = {};

function _persistLedger() {
  if (chrome.storage && chrome.storage.session) {
    chrome.storage.session.set({ tabScanLedger, lastScannedTabId, lastWebTabId }).catch(() => { });
  }
}

const _ledgerReady = (chrome.storage && chrome.storage.session)
  ? chrome.storage.session.get(["tabScanLedger", "lastScannedTabId", "lastWebTabId"])
    .then((res) => {
      if (res && res.tabScanLedger && typeof res.tabScanLedger === "object") {
        Object.assign(tabScanLedger, res.tabScanLedger);
      }
      if (res && typeof res.lastScannedTabId === "number") lastScannedTabId = res.lastScannedTabId;
      if (res && typeof res.lastWebTabId === "number") lastWebTabId = res.lastWebTabId;
    })
    .catch(() => { })
  : Promise.resolve();

// Which tab should pages without a real browsing tab (full-screen mode) talk to?
let lastScannedTabId = null; // tab that produced findings most recently
let lastWebTabId = null;     // last non-extension tab the user was on

function rememberWebTab(tabId) {
  if (!tabId) return;
  chrome.tabs.get(tabId)
    .then((tab) => {
      if (tab && tab.url && !String(tab.url).startsWith("chrome-extension://")) {
        lastWebTabId = tabId;
      }
    })
    .catch(() => { });
}

chrome.tabs.onActivated.addListener((activeInfo) => {
  rememberWebTab(activeInfo.tabId);
  updateToolbarBadge(activeInfo.tabId).catch(() => { });
  triggerTabScan(activeInfo.tabId, null, true).catch(() => { });
});

if (chrome.windows && chrome.windows.onFocusChanged) {
  chrome.windows.onFocusChanged.addListener((windowId) => {
    if (windowId === chrome.windows.WINDOW_ID_NONE) return;
    chrome.tabs.query({ active: true, windowId })
      .then((tabs) => {
        const tab = tabs && tabs[0];
        if (tab && tab.id && isScannableUrl(tab.url)) {
          rememberWebTab(tab.id);
          triggerTabScan(tab.id, tab.url, true).catch(() => { });
        }
      })
      .catch(() => { });
  });
}

function saveTabFinding(tabId, finding) {
  if (!tabId || !finding || !finding.transaction_id) return;
  if (!tabScanLedger[tabId]) tabScanLedger[tabId] = {};
  // Deduplicate by upi_uri so re-scanning updates the row instead of piling up duplicates
  if (finding.upi_uri) {
    for (const [k, existing] of Object.entries(tabScanLedger[tabId])) {
      if (existing && existing.upi_uri === finding.upi_uri) {
        delete tabScanLedger[tabId][k];
      }
    }
  }
  tabScanLedger[tabId][finding.transaction_id] = finding;
  lastScannedTabId = tabId;
  lastWebTabId = tabId;
  _persistLedger();
  pushScanHistory(finding);
}

// Bounded activity log (last 12 scans) so the home page can show recent
// activity without re-querying every tab. Stored locally, never synced.
const SCAN_HISTORY_MAX = 12;

function pushScanHistory(finding) {
  const fields = (finding.parsed_upi && finding.parsed_upi.fields) || {};
  const entry = {
    vpa: fields.pa || "",
    tier: finding.tier || "SERVER_UNAVAILABLE",
    risk_score: typeof finding.risk_score === "number" ? finding.risk_score : null,
    uri: finding.upi_uri || "",
    at: finding.analyzed_at || new Date().toISOString()
  };

  chrome.storage.local.get("scanHistory")
    .then((stored) => {
      const history = (stored && stored.scanHistory) || [];
      const next = [entry].concat(
        history.filter((h) => !(h && h.uri && h.uri === entry.uri && h.vpa === entry.vpa))
      ).slice(0, SCAN_HISTORY_MAX);
      return chrome.storage.local.set({ scanHistory: next });
    })
    .catch(() => { /* storage unavailable — history is a nicety, not critical */ });
}

// Always hand back an array — callers (popup / tab page) render lists.
function tabFindings(tabId) {
  const value = tabScanLedger[tabId];
  if (!value) return [];
  if (Array.isArray(value)) return value;
  if (value.tier || value.transaction_id) return [value]; // legacy single-finding shape
  return Object.values(value);
}

const SERVER_WAKE_MSG = "Server may be waking up. Try again in a while.";

// -- broadcast a finished analysis: to the tab (page UI) and to open extension pages --
function broadcastFinding(finding, tabId, qrBounds) {
  if (tabId) {
    chrome.tabs.sendMessage(tabId, { type: "ANALYZE_RESULT", finding, qrBounds: qrBounds || null }).catch(() => { });
  }
  chrome.runtime.sendMessage({ type: "ANALYZE_RESULT", finding, tabId: tabId || null }).catch(() => { });
}

function broadcastServerUnavailable(tabId) {
  chrome.runtime.sendMessage({ type: "SERVER_UNAVAILABLE", error: SERVER_WAKE_MSG, tabId: tabId || null }).catch(() => { });
}

// -- TTL response cache (5s with demo overrides, 30s otherwise) --
const responseCache = new Map();
const RESPONSE_CACHE_MAX = 200;

function cacheGet(key, ttlMs) {
  const entry = responseCache.get(key);
  if (!entry) return null;
  if (Date.now() - entry.timestamp > ttlMs) {
    responseCache.delete(key);
    return null;
  }
  return entry.finding;
}

function cacheSet(key, finding) {
  responseCache.set(key, { finding, timestamp: Date.now() });
  if (responseCache.size > RESPONSE_CACHE_MAX) {
    responseCache.delete(responseCache.keys().next().value); // FIFO eviction
  }
}

// -- toolbar badge update — red / amber / green —
function updateToolbarBadge(tabId) {
  return chrome.tabs.get(tabId).then((tab) => {
    if (!tab || !tab.id) return;
    const findings = tabScanLedger[tab.id] || {};
    const hasHigh = Object.values(findings).some(f => f.tier === "HIGH_BLOCK_ESCROW");
    const hasMedium = Object.values(findings).some(f => f.tier === "MEDIUM_PAUSE_30S");
    const hasLow = Object.values(findings).some(f => f.tier === "LOW_SAFE_HANDOFF");

    if (hasHigh) {
      chrome.action.setBadgeText({ tabId, text: "!" });
      chrome.action.setBadgeBackgroundColor({ tabId, color: "#DC2626" });
    } else if (hasMedium) {
      chrome.action.setBadgeText({ tabId, text: "30" });
      chrome.action.setBadgeBackgroundColor({ tabId, color: "#D97706" });
    } else if (hasLow) {
      chrome.action.setBadgeText({ tabId, text: "✓" });
      chrome.action.setBadgeBackgroundColor({ tabId, color: "#16A34A" });
    } else {
      chrome.action.setBadgeText({ tabId, text: "" });
      chrome.action.setBadgeBackgroundColor({ tabId, color: "#00000000" });
    }
  }).catch(() => {
    // tab already closed — nothing to badge
  });
}

// -- clear tab ledger on tab removal / top-level navigation; actively scan on load/SPA URL change --
chrome.tabs.onRemoved.addListener((tabId) => {
  delete tabScanLedger[tabId];
  _tabSeenUris.delete(tabId);
  _lastPixelScanByTab.delete(tabId);
  _pixelScanInFlight.delete(tabId);
  _persistLedger();
});
chrome.tabs.onUpdated.addListener((tabId, changeInfo, tab) => {
  if (changeInfo.status === "loading") {
    // top-level navigation clears the ledger for that tab
    delete tabScanLedger[tabId];
    _tabSeenUris.delete(tabId);
    _persistLedger();
    updateToolbarBadge(tabId).catch(() => { });
  } else if (changeInfo.status === "complete" || changeInfo.url) {
    const url = changeInfo.url || (tab && tab.url) || "";
    if (isScannableUrl(url)) {
      triggerTabScan(tabId, url, Boolean(tab && tab.active)).catch(() => { });
    }
  }
});

function normalizeApiBase(raw) {
  let base = String(raw || "").trim();
  if (!base) return DEFAULT_API_BASE;
  if (!/^https?:\/\//i.test(base)) base = "https://" + base;
  // Strip trailing slashes and an accidental trailing /api/v1 suffix
  return base.replace(/\/+$/, "").replace(/\/api\/v1$/i, "");
}

// -- read apiBaseUrl + apiKey from chrome.storage.local (single source) --
function getApiConfig() {
  return chrome.storage.local.get(["apiBaseUrl", "apiKey"]).then((res) => {
    const apiBase = normalizeApiBase(res.apiBaseUrl);
    const apiKey = String(res.apiKey || "").trim();
    return { apiBase, apiKey };
  });
}

// -- central API helper: read apiBaseUrl + apiKey from storage, build URL via new URL() —
// Never use chrome.extension.getURL (removed in MV3). Safe JSON parsing & longer timeout
// for remote/Render cold starts. Attach X-API-Key header only when apiKey is non-empty.
function apiFetch(path, options = {}) {
  return getApiConfig().then(({ apiBase, apiKey }) => {
    let url;
    try {
      url = new URL(path, apiBase + "/").href;
    } catch (e) {
      return {
        ok: false,
        status: 0,
        apiBase,
        data: null,
        error: { message: "Invalid API URL: " + apiBase }
      };
    }

    const timeoutMs = typeof options.timeoutMs === "number" ? options.timeoutMs : 15000;
    const controller = new AbortController();
    const timeoutId = setTimeout(() => controller.abort(), timeoutMs);

    const fetchOptions = {
      method: options.method || "GET",
      headers: {
        "Accept": "application/json",
        ...(options.body ? { "Content-Type": "application/json" } : {}),
        ...(apiKey && { "X-API-Key": apiKey }) // only attach when non-empty
      },
      signal: controller.signal
    };

    if (options.body) {
      fetchOptions.body = JSON.stringify(options.body);
    }

    return fetch(url, fetchOptions)
      .then(async (response) => {
        clearTimeout(timeoutId);
        let data = {};
        const contentType = response.headers.get("content-type") || "";
        try {
          if (contentType.includes("application/json")) {
            data = await response.json();
          } else {
            const text = await response.text();
            data = text ? JSON.parse(text) : {};
          }
        } catch (_) {
          // Proxy/gateway returned non-JSON (e.g. HTML wake-up or 502 page)
          data = {};
        }
        return {
          ok: response.ok,
          status: response.status,
          apiBase,
          data,
          error: response.ok
            ? null
            : {
              message: (data && (data.detail || data.error)) || ("HTTP " + response.status),
              status: response.status
            }
        };
      })
      .catch((err) => {
        clearTimeout(timeoutId);
        const isAbort = err && err.name === "AbortError";
        return {
          ok: false,
          status: 0,
          apiBase,
          data: null,
          error: {
            message: isAbort
              ? "Timed out after " + Math.round(timeoutMs / 1000) + "s"
              : (err && err.message) || "Network error"
          }
        };
      });
  });
}

// -- cross-origin QR image proxy: fetch, validate, convert Uint8Array → base64 in chunks --
function fetchImageDataUrl(imgUrl) {
  if (!imgUrl || !(imgUrl.startsWith("http://") || imgUrl.startsWith("https://"))) {
    return Promise.resolve({ ok: false, error: "Invalid URL scheme" });
  }

  const controller = new AbortController();
  const timeoutId = setTimeout(() => controller.abort(), 4000);

  return fetch(imgUrl, {
    method: "GET",
    signal: controller.signal,
    headers: { Accept: "image/*" }
  })
    .then((response) => {
      clearTimeout(timeoutId);
      const contentType = response.headers.get("content-type") || ""; // CRITICAL: BEFORE arrayBuffer()
      if (!response.ok) throw new Error(`HTTP ${response.status}`);
      if (!contentType.startsWith("image/")) throw new Error("Not an image");
      const ab = response.arrayBuffer();
      return ab.then((buffer) => {
        // enforce max 3 MB
        if (buffer.byteLength > 3 * 1024 * 1024) throw new Error("Image too large");
        // Convert Uint8Array to binary string in 0x8000-byte chunks (NO spread operator!)
        const bytes = new Uint8Array(buffer);
        let binary = "";
        const chunkSize = 8192; // 0x8000 = 32768, using 8192 for safety
        for (let i = 0; i < bytes.length; i += chunkSize) {
          const chunk = bytes.subarray(i, Math.min(i + chunkSize, bytes.length));
          for (let j = 0; j < chunk.length; j++) {
            binary += String.fromCharCode(chunk[j]);
          }
        }
        const base64 = btoa(binary);
        return { ok: true, dataUrl: `data:${contentType};base64,${base64}` };
      });
    })
    .catch((err) => {
      clearTimeout(timeoutId);
      return { ok: false, error: err.message };
    });
}

// Local offline scanning is intentionally disabled: all verdicts come strictly from the server.

// Shared server-side analysis helper used by both ANALYZE_UPI messages and passive pixel scans.
function analyzeUpiUri({ upi_uri, intent_source, demoOverrides, tabId, passive, qrBounds }) {
  // Respect short cooldown after server-down so passive scanning never hammers a sleeping server.
  if (passive && _lastServerDownAt && (Date.now() - _lastServerDownAt < PASSIVE_SERVER_COOLDOWN_MS)) {
    return Promise.resolve({
      ok: false,
      offline: true,
      status: 0,
      error: SERVER_WAKE_MSG
    });
  }

  const cacheSig = upi_uri + "|" + intent_source + "|" + (demoOverrides ? JSON.stringify(demoOverrides) : "");
  const cacheTTL = (demoOverrides && demoOverrides.enabled) ? 5000 : 30000;

  const cachedFinding = cacheGet(cacheSig, cacheTTL);
  if (cachedFinding) {
    if (tabId) {
      markTabUriSeen(tabId, upi_uri);
      saveTabFinding(tabId, cachedFinding);
      updateToolbarBadge(tabId);
      if (cachedFinding.explanation_status === "PENDING" && cachedFinding.transaction_id) {
        chrome.tabs.sendMessage(tabId, {
          type: "SHAP_POLL_START",
          tx_id: cachedFinding.transaction_id
        }).catch(() => { });
      }
    }
    broadcastFinding(cachedFinding, tabId, qrBounds);
    return Promise.resolve({ cached: true, finding: cachedFinding });
  }

  const txId = "EXT_" + crypto.randomUUID().replace(/-/g, "").slice(0, 12);
  const analyzeBody = {
    upi_uri,
    transaction_id: txId,
    intent_source: intent_source || "chrome_dom"
  };

  if (demoOverrides && demoOverrides.enabled) {
    if (demoOverrides.amount !== undefined && String(demoOverrides.amount).trim() !== "") {
      const amt = Number(demoOverrides.amount);
      if (!Number.isNaN(amt) && amt >= 0) analyzeBody.amount = amt;
    }
    if (demoOverrides.is_new_vpa !== undefined) analyzeBody.is_new_vpa = Boolean(demoOverrides.is_new_vpa);
    if (demoOverrides.sim_changed_24h !== undefined) analyzeBody.sim_changed_24h = Boolean(demoOverrides.sim_changed_24h);
    if (demoOverrides.is_new_device !== undefined) analyzeBody.is_new_device = Boolean(demoOverrides.is_new_device);
    if (demoOverrides.is_odd_hour !== undefined) analyzeBody.is_odd_hour = Boolean(demoOverrides.is_odd_hour);
  } else {
    analyzeBody.is_new_vpa = null;
    analyzeBody.sim_changed_24h = null;
    analyzeBody.is_new_device = null;
    analyzeBody.is_odd_hour = null;
    analyzeBody.amount = null;
  }

  return apiFetch("/api/v1/analyze", {
    method: "POST",
    body: analyzeBody
  }).then((result) => {
    if (!result.ok) {
      const status = result.status || 0;
      const isWakingOrDown = status === 0 || status === 502 || status === 503 || status === 504;
      if (isWakingOrDown) {
        _lastServerDownAt = Date.now();
        broadcastServerUnavailable(tabId);
        return {
          ok: false,
          offline: true,
          status,
          apiBase: result.apiBase,
          error: SERVER_WAKE_MSG
        };
      }
      const httpMsg = status === 401 || status === 403
        ? "Server online, but X-API-Key is missing or invalid (HTTP " + status + "). Check Settings."
        : ((result.error && result.error.message) || ("HTTP " + status));
      return {
        ok: false,
        offline: false,
        status,
        apiBase: result.apiBase,
        error: httpMsg
      };
    }

    _lastServerDownAt = 0;
    const data = result.data;
    const finding = {
      transaction_id: data.transaction_id,
      upi_uri: upi_uri,
      intent_source: intent_source,
      risk_score: data.risk_score,
      risk_level: data.risk_level,
      firewall_decision: data.firewall_decision,
      triggered_rules: data.triggered_rules || [],
      explanations: data.explanations || [],
      ml_prediction: data.ml_prediction,
      explanation_status: data.explanation_status,
      parsed_upi: data.parsed_upi,
      vpa_validation: data.vpa_validation,
      brand_analysis: data.brand_analysis,
      reputation: data.reputation,
      transaction_intelligence: data.transaction_intelligence,
      gemini_intelligence: data.gemini_intelligence,
      latency_ms: data.latency_ms,
      analyzed_at: data.analyzed_at,
      tier: (() => {
        if (data.firewall_decision === "BLOCK" || data.risk_level === "CRITICAL" || data.risk_score > 0.75) return "HIGH_BLOCK_ESCROW";
        if (data.firewall_decision === "WARN" || (data.risk_score >= 0.40 && data.risk_score <= 0.75)) return "MEDIUM_PAUSE_30S";
        if (data.firewall_decision === "ALLOW" && data.risk_score < 0.40) return "LOW_SAFE_HANDOFF";
        return "SERVER_UNAVAILABLE";
      })()
    };
    cacheSet(cacheSig, finding);

    if (tabId) {
      markTabUriSeen(tabId, upi_uri);
      saveTabFinding(tabId, finding);
      updateToolbarBadge(tabId);
    }

    broadcastFinding(finding, tabId, qrBounds);

    if (data.explanation_status === "PENDING" && tabId) {
      chrome.tabs.sendMessage(tabId, { type: "SHAP_POLL_START", tx_id: data.transaction_id }).catch(() => { });
    }

    return { cached: false, finding };
  });
}

// -- chrome.runtime.onMessage handlers (MV3, return true when replying asynchronously) --
chrome.runtime.onMessage.addListener((message, sender, sendResponse) => {
  // IMPORTANT: return true when we plan to call sendResponse later (async)

  // REQUEST_PIXEL_SCAN -> passive visible-tab QR scan triggered by active page observer
  if (message.type === "REQUEST_PIXEL_SCAN") {
    const tabId = message.tabId || (sender && sender.tab ? sender.tab.id : null);
    if (tabId) {
      autoScanVisibleTab(tabId, Boolean(message.force)).then((found) => {
        if (sendResponse) sendResponse({ ok: true, found });
      });
    } else if (sendResponse) {
      sendResponse({ ok: false, found: false });
    }
    return true;
  }

  // HEALTH_CHECK -> GET /api/v1/health (fallback to /health if 404)
  if (message.type === "HEALTH_CHECK") {
    apiFetch("/api/v1/health", { method: "GET", timeoutMs: 12000 })
      .then((result) => {
        if (!result.ok && result.status === 404) {
          return apiFetch("/health", { method: "GET", timeoutMs: 12000 });
        }
        return result;
      })
      .then((result) => {
        if (sendResponse) sendResponse(result);
      });
    return true; // async reply
  }

  // ANALYZE_UPI -> checks TTL cache, calls POST /api/v1/analyze, saves finding, badge, SHAP poll
  if (message.type === "ANALYZE_UPI") {
    const { upi_uri, intent_source, demoOverrides, passive } = message;
    const tabId = message.tabId || (sender && sender.tab ? sender.tab.id : null);
    if (passive && tabId && wasTabUriSeenRecently(tabId, upi_uri)) {
      const existing = Object.values(tabScanLedger[tabId] || {}).find((f) => f && f.upi_uri === upi_uri) || null;
      if (sendResponse) sendResponse({ skipped: true, finding: existing });
      return true;
    }
    analyzeUpiUri({ upi_uri, intent_source, demoOverrides, tabId, passive: Boolean(passive) })
      .then((res) => {
        if (sendResponse) sendResponse(res);
      });
    return true; // keep MV3 message channel open for async sendResponse
  }

  // FETCH_SHAP -> GET /api/v1/intelligence/shap/{tx_id} with backoff (300/800/1500/2500ms)
  if (message.type === "FETCH_SHAP") {
    const { tx_id } = message;
    const delays = [0, 300, 800, 1500, 2500];
    const maxAttempts = delays.length;

    const attempt = (n) => {
      setTimeout(() => {
        apiFetch(`/api/v1/intelligence/shap/${encodeURIComponent(tx_id)}`, { method: "GET" })
          .then((result) => {
            const ready = result.ok && result.data && Array.isArray(result.data.top_features);
            if (ready) {
              if (sendResponse) sendResponse(result);
            } else if (n + 1 >= maxAttempts) {
              if (sendResponse) {
                sendResponse({ ok: false, status: result.status || 404, data: null, error: "SHAP explanation not ready" });
              }
            } else {
              attempt(n + 1);
            }
          })
          .catch((e) => {
            if (sendResponse) sendResponse({ ok: false, status: 0, data: null, error: e.message });
          });
      }, delays[n]);
    };

    attempt(0);
    return true; // async
  }

  // SUBMIT_REPORT -> POST /api/v1/threat-intelligence/reports (include stored stable reporterId, strip query strings from page_origin)
  if (message.type === "SUBMIT_REPORT") {
    const { vpa, scam_category, description, transaction_ref, evidence_metadata } = message;
    // stable reporterId from storage, generated on install
    const defaultReporterId = "ext_" + crypto.randomUUID().slice(0, 12);

    // strip query strings/fragments from page_origin (privacy)
    let pageOrigin = "";
    if (evidence_metadata && evidence_metadata.page_origin) {
      try {
        const p = new URL(evidence_metadata.page_origin);
        pageOrigin = p.origin + p.pathname; // origin + pathname only
      } catch (e) {
        pageOrigin = String(evidence_metadata.page_origin).split(/[?#]/)[0];
      }
    }

    const reportBody = {
      vpa,
      scam_category,
      description,
      transaction_ref,
      reporter_id: evidence_metadata && evidence_metadata.reporter_id ? evidence_metadata.reporter_id : defaultReporterId,
      evidence_metadata: {
        source: evidence_metadata && evidence_metadata.source || "chrome_extension",
        page_origin: pageOrigin,
        intent_type: evidence_metadata && evidence_metadata.intent_type || "UNKNOWN",
        risk_score: evidence_metadata && evidence_metadata.risk_score,
        risk_level: evidence_metadata && evidence_metadata.risk_level,
        triggered_rules: evidence_metadata && evidence_metadata.triggered_rules || [],
        matched_brand: evidence_metadata && evidence_metadata.matched_brand
      }
    };

    apiFetch("/api/v1/threat-intelligence/reports", {
      method: "POST",
      body: reportBody
    }).then((result) => {
      if (sendResponse) sendResponse(result);
    });
    return true;
  }

  // FETCH_THREAT_FEED -> GET /api/v1/threat-intelligence/feed?limit=15
  if (message.type === "FETCH_THREAT_FEED") {
    apiFetch("/api/v1/threat-intelligence/feed?limit=15", { method: "GET" })
      .then((result) => {
        if (sendResponse) sendResponse(result);
      });
    return true; // async
  }

  // LOOKUP_THREAT -> GET /api/v1/threat-intelligence/lookup/{vpa}
  if (message.type === "LOOKUP_THREAT") {
    const { vpa } = message;
    apiFetch(`/api/v1/threat-intelligence/lookup/${encodeURIComponent(vpa || "")}`, { method: "GET" })
      .then((result) => {
        if (sendResponse) sendResponse(result);
      });
    return true; // async
  }

  // CAPTURE_VISIBLE_TAB -> screenshot current active tab pixels so Scan This Tab
  // can decode QRs rendered in WhatsApp Web lightbox, PDFs, CSS backgrounds, or iframes.
  if (message.type === "CAPTURE_VISIBLE_TAB") {
    const captureOpts = { format: "png" };
    const capturePromise = (sender && sender.tab && typeof sender.tab.windowId === "number")
      ? chrome.tabs.captureVisibleTab(sender.tab.windowId, captureOpts)
      : chrome.tabs.captureVisibleTab(captureOpts);
    capturePromise
      .then((dataUrl) => {
        if (sendResponse) sendResponse({ ok: true, dataUrl });
      })
      .catch((err) => {
        if (sendResponse) sendResponse({ ok: false, error: (err && err.message) || "capture failed" });
      });
    return true;
  }

  // OPEN_URL -> safely open tabs from content scripts (chrome.windows is unavailable there)
  if (message.type === "OPEN_URL" && message.url) {
    chrome.tabs.create({ url: message.url }).catch(() => { });
    if (sendResponse) sendResponse({ ok: true });
    return true;
  }

  // FETCH_IMAGE_DATA_URL -> calls fixed fetchImageDataUrl
  if (message.type === "FETCH_IMAGE_DATA_URL") {
    const { imgUrl } = message;
    fetchImageDataUrl(imgUrl).then((result) => {
      if (sendResponse) sendResponse(result);
    });
    return true; // async
  }

  // GET_SCAN_CONTEXT -> wait for session restore so SW wakeups don't lose last tab
  if (message.type === "GET_SCAN_CONTEXT") {
    _ledgerReady.then(() => {
      if (sendResponse) sendResponse({ tabId: lastScannedTabId || lastWebTabId || null });
    });
    return true;
  }

  // GET_TAB_FINDINGS -> always an array of findings for that tab (restored from session)
  if (message.type === "GET_TAB_FINDINGS") {
    _ledgerReady.then(() => {
      const targetTabId = message.tabId || (sender && sender.tab ? sender.tab.id : null);
      const findings = tabFindings(targetTabId);
      if (sendResponse) sendResponse({ findings });
    });
    return true; // async
  }

  // SHOW_REPORT_FORM -> "Report to Forum" clicked inside a page overlay:
  // open the extension's report page with the payee VPA pre-filled.
  if (message.type === "SHOW_REPORT_FORM") {
    const vpa = message.vpa || "";
    const url = chrome.runtime.getURL("feed.html") + (vpa ? "?vpa=" + encodeURIComponent(vpa) : "");
    chrome.tabs.create({ url }).catch(() => { });
    if (sendResponse) sendResponse({ ok: true });
    return true;
  }

  // INVALIDATE_CACHE -> clears responseCache and tabScanLedger[tabId]
  if (message.type === "INVALIDATE_CACHE") {
    responseCache.clear();
    if (message.tabId) {
      delete tabScanLedger[message.tabId];
      _tabSeenUris.delete(message.tabId);
      _lastPixelScanByTab.delete(message.tabId);
      _persistLedger();
      updateToolbarBadge(message.tabId).catch(() => { });
    }
    if (sendResponse) sendResponse({ ok: true });
    return true; // async
  }

  // GET_SETTINGS / SAVE_SETTINGS -> read/write chrome.storage.local
  if (message.type === "GET_SETTINGS") {
    chrome.storage.local.get(null).then((res) => {
      if (sendResponse) sendResponse(res);
    });
    return true; // async
  }

  if (message.type === "SAVE_SETTINGS") {
    chrome.storage.local.set(message.settings).then(() => {
      if (sendResponse) sendResponse({ ok: true });
    });
    return true; // async
  }

  // Default: if we didn't handle the message type
  if (sendResponse) sendResponse({ error: "unknown message type" });
  return true; // keep channel open (we always reply async)
});

// -- per-tab scan ledger cleanup on full navigation --
// Already handled via chrome.tabs.onUpdated status="loading" above.

// Expose global config for content scripts / popup
globalThis.ScamScannerConfig = globalThis.ScamScannerConfig || {
  DEFAULTS: {
    apiBaseUrl: "https://scamscanner-kyv4.onrender.com",
    portalBaseUrl: "http://localhost:3000",
    apiKey: ""
  },
  INTENT_SOURCE_MAPPER: {
    "web.whatsapp.com": "whatsapp_web",
    "web.telegram.org": "telegram_web",
    "mail.google.com": "email_webmail",
    "outlook.live.com": "email_webmail",
    "outlook.office.com": "email_webmail",
    "mail.yahoo.com": "email_webmail",
    "mail.proton.me": "email_webmail",
    "mail.googlemail.com": "email_webmail"
  },
  getIntentSource: function () { const h = typeof window !== 'undefined' ? window.location.hostname : ''; return globalThis.ScamScannerConfig.INTENT_SOURCE_MAPPER[h] || "chrome_dom"; }
};