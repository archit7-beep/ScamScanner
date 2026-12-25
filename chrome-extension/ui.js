// ui.js — shared bootstrap for EVERY extension page
// (popup.html, tab.html, check.html, feed.html, settings.html, help.html).
//
// Responsibilities:
//   1. Detect popup vs full-screen mode and set html[data-mode].
//   2. Update the header status pill (window.updateStatus).
//   3. Wire buttons that need chrome.* APIs (Full Screen ↗).
//   4. Toasts, relative-time formatting and small UI utilities shared by
//      popup.js so every page behaves the same way.
//
// Page-to-page navigation is plain <a href="..."> in the HTML so it keeps
// working even if this script never runs.

const urlParams = new URLSearchParams(window.location.search);

function detectPopupMode() {
  // Explicit opt-in: opened in its own tab via the Full Screen button.
  if (urlParams.get("mode") === "full") return false;

  // Best signal: are we literally the popup window?
  try {
    if (chrome.runtime && chrome.extension && typeof chrome.extension.getViews === "function") {
      const popupViews = chrome.extension.getViews({ type: "popup" });
      if (Array.isArray(popupViews) && popupViews.length > 0) {
        return popupViews.indexOf(window) !== -1;
      }
    }
  } catch (e) { /* API unavailable — fall through to width heuristic */ }

  // Fallback: popups are 440px wide, full-screen pages are not.
  return window.innerWidth <= 620;
}

function applyMode() {
  document.documentElement.dataset.mode = detectPopupMode() ? "popup" : "full";
}

const WEBSITE_URL = "https://scam-scanner5.vercel.app/";

// Set early (before first paint) to avoid a layout flash, then confirm once
// the document has been laid out — popup windows can report a stale width.
applyMode();
document.addEventListener("DOMContentLoaded", () => {
  applyMode();
  const websiteBtn = document.getElementById("headerWebsiteBtn");
  if (websiteBtn) {
    websiteBtn.addEventListener("click", () => {
      if (chrome && chrome.tabs && typeof chrome.tabs.create === "function") {
        chrome.tabs.create({ url: WEBSITE_URL }).catch(() => {
          window.open(WEBSITE_URL, "_blank", "noopener");
        });
      } else {
        window.open(WEBSITE_URL, "_blank", "noopener");
      }
    });
  }
});

// ---- Status pill (called by popup.js before & after every HEALTH_CHECK) ----
window.updateStatus = function (state) {
  const pill = document.querySelector(".app-status-pill");
  if (!pill) return;
  if (state === "checking") {
    pill.textContent = "Checking…";
    pill.className = "app-status-pill checking";
  } else if (state) {
    pill.textContent = "Online";
    pill.className = "app-status-pill healthy";
  } else {
    pill.textContent = "Offline";
    pill.className = "app-status-pill offline";
  }
};

/* ============================================================
   Toasts — transient feedback for actions (submit, save, scan…)
   ============================================================ */

function ensureToastHost() {
  let host = document.getElementById("appToasts");
  if (host || !document.body) return host;
  host = document.createElement("div");
  host.id = "appToasts";
  host.className = "app-toasts";
  host.setAttribute("role", "status");
  host.setAttribute("aria-live", "polite");
  document.body.appendChild(host);
  return host;
}

/**
 * window.toast(message, kind?, opts?)
 *   kind: "info" | "success" | "error" | "warn"
 */
window.toast = function (message, kind, opts) {
  const host = ensureToastHost();
  if (!host) return;
  const options = opts || {};
  const duration = typeof options.duration === "number" ? options.duration : 3200;

  const node = document.createElement("div");
  node.className = "app-toast " + (kind || "info");

  const dot = document.createElement("span");
  dot.className = "app-toast-dot";
  const text = document.createElement("span");
  text.className = "app-toast-text";
  text.textContent = String(message || "");

  node.appendChild(dot);
  node.appendChild(text);
  host.appendChild(node);

  // entrance
  requestAnimationFrame(() => node.classList.add("in"));

  const dismiss = () => {
    node.classList.remove("in");
    node.classList.add("out");
    setTimeout(() => node.remove(), 260);
  };
  const timer = setTimeout(dismiss, duration);
  node.addEventListener("click", () => { clearTimeout(timer); dismiss(); });

  // keep the stack short in the tiny popup viewport
  while (host.children.length > 3) host.removeChild(host.firstChild);

  return node;
};

/* ============================================================
   Small shared utilities
   ============================================================ */

/** "just now" / "3m ago" / "2h ago" / "yesterday" / date */
window.appRelTime = function (ts) {
  if (!ts) return "—";
  const then = new Date(ts).getTime();
  if (isNaN(then)) return "—";
  const diff = Math.max(0, Date.now() - then);
  const s = Math.floor(diff / 1000);
  if (s < 5) return "just now";
  if (s < 60) return s + "s ago";
  const m = Math.floor(s / 60);
  if (m < 60) return m + "m ago";
  const h = Math.floor(m / 60);
  if (h < 24) return h + "h ago";
  const d = Math.floor(h / 24);
  if (d === 1) return "yesterday";
  if (d < 7) return d + "d ago";
  return new Date(ts).toLocaleDateString();
};

/** Paint a "updated X ago" element and keep it fresh every 15s. */
window.appLiveUpdated = function (el, ts) {
  if (!el) return;
  const paint = () => { el.textContent = window.appRelTime(ts || Date.now()); };
  paint();
  clearInterval(el.__liveTimer);
  el.__liveTimer = setInterval(paint, 15000);
};

/** Toggle a button into its busy state (spinner + disabled). */
window.appSetBusy = function (btn, busy, label) {
  if (!btn) return;
  const target = btn.querySelector(".btn-label") || btn;
  if (busy) {
    if (!btn.__idleLabel) btn.__idleLabel = target.textContent;
    btn.classList.add("is-busy");
    btn.disabled = true;
    target.textContent = label || "Working…";
  } else {
    btn.classList.remove("is-busy");
    btn.disabled = false;
    target.textContent = btn.__idleLabel || label || target.textContent;
  }
};

