// content.js — Live DOM & QR Firewall
// Scripts-loaded on every webpage. Detects UPI links, QR codes, plain-text URIs.
// Communicates with background.js via chrome.runtime.sendMessage.
// ALL DOM modifications use document.createElement + textContent (ZERO innerHTML with API data).
// Wrapped in an IIFE + ready flag so re-injection after extension reload never collides on consts.
(() => {
  if (window.__scamscannerListenerReady) return;

  // === 1. Initialisation (called at bottom of file after all consts & listeners are ready) ===
  function onLoad() {
    if (window.__scamscannerStarted) return;
    if (!document.body) {
      setTimeout(onLoad, 50);
      return;
    }
    window.__scamscannerStarted = true;
    loadOverlayCSS();
    startScanning();
    // Restore overlays for any findings already stored for this tab (e.g. after script re-injection).
    chrome.runtime.sendMessage({ type: "GET_TAB_FINDINGS" })
      .then((res) => {
        if (res && Array.isArray(res.findings)) {
          res.findings.forEach((f) => {
            if (f && f.tier) applyFindingBadge(f);
          });
        }
      })
      .catch(() => { });
  }

  // === 2. Host → intent_source Classifier (from ScamScannerConfig) ===
  function classifyIntentSource(host) {
    if (typeof globalThis.ScamScannerConfig !== "undefined" && globalThis.ScamScannerConfig.getIntentSource) {
      // if called from a page context, use the page's host
      // but content.js runs in the page context, so we determine from the page's hostname
      // We'll use the direct mapper; the spec mapping is in background.js shared config
      // For content.js, we do a simple lookup:
      const mapper = {
        "web.whatsapp.com": "whatsapp_web",
        "web.telegram.org": "telegram_web",
        "mail.google.com": "email_webmail",
        "outlook.live.com": "email_webmail",
        "outlook.office.com": "email_webmail",
        "mail.yahoo.com": "email_webmail",
        "mail.proton.me": "email_webmail"
      };
      return mapper[host] || "chrome_dom";
    }
    // fallback using the spec's exact mapping
    const hostBasedMapper = {
      "web.whatsapp.com": "whatsapp_web",
      "web.telegram.org": "telegram_web",
      "mail.google.com": "email_webmail",
      "outlook.live.com": "email_webmail",
      "outlook.office.com": "email_webmail",
      "mail.yahoo.com": "email_webmail",
      "mail.proton.me": "email_webmail",
      "mail.googlemail.com": "email_webmail"
    };
    return hostBasedMapper[host] || "chrome_dom";
  }

  // === 3. DOM Discovery + MutationObserver + Continuous Active Watcher ===
  const MIN_QR_DIMENSION = 80;
  const MAX_IMAGES_PER_BATCH = 40;
  const ACTIVE_SCAN_INTERVAL_MS = 2000;
  const REPORTED_URI_TTL_MS = 60000;
  const PIXEL_SCAN_REQUEST_COOLDOWN_MS = 1200;
  const QR_CONCURRENCY = 4;
  const MAX_CANVAS_RETRIES = 3;
  const REPORTED_URIS = new Map(); // uri -> last timestamp successfully analyzed
  const IN_FLIGHT_URIS = new Set();
  const IN_FLIGHT_ELEMENTS = new WeakSet();
  const CANVAS_RETRIES = new WeakMap(); // canvas -> attempts count
  let _lastPixelScanRequestAt = 0;

  function makeScanSig(src, href, width, height) {
    return `${src || ""}||${href || ""}||${width || ""}||${height || ""}`;
  }
  function shouldSkipNode(node, sig) {
    // Re-scan if an element's src/href/size changed (crucial for SPAs, carousels & WhatsApp lightboxes!)
    return Boolean(node.dataset && node.dataset.scamscannerSig === sig);
  }
  function stampSig(node, sig) {
    node.dataset.scamscannerSig = sig;
  }
  function isUriRecentlyReported(uri) {
    const ts = REPORTED_URIS.get(uri) || 0;
    if (!ts) return false;
    if (Date.now() - ts > REPORTED_URI_TTL_MS) {
      REPORTED_URIS.delete(uri);
      return false;
    }
    return true;
  }
  function requestPassivePixelScan(force = false) {
    if (document.visibilityState !== "visible") return;
    if (!force && Date.now() - _lastPixelScanRequestAt < PIXEL_SCAN_REQUEST_COOLDOWN_MS) return;
    _lastPixelScanRequestAt = Date.now();
    chrome.runtime.sendMessage({ type: "REQUEST_PIXEL_SCAN", force }).catch(() => {});
  }

  // Initial scan + MutationObserver + SPA navigation + scroll settle + visibility + periodic active scan
  function startScanning() {
    // initial batch + passive pixel check on active visible tab
    scanNodeBatch();
    setTimeout(() => requestPassivePixelScan(true), 450);

    const observer = new MutationObserver(() => {
      clearTimeout(window._scanner_to);
      window._scanner_to = setTimeout(() => {
        scanNodeBatch();
        repositionBadges();
      }, 180);
    });
    observer.observe(document.body, {
      childList: true, subtree: true, characterData: true, attributes: true,
      attributeFilter: ["href", "src", "srcset", "style", "class"]
    });

    // Debounced rescan whenever ANY movement or UI transition happens on the page
    const scheduleMovementScan = (delay = 250) => {
      clearTimeout(window._scanner_scroll_to);
      window._scanner_scroll_to = setTimeout(() => {
        if (document.visibilityState === "visible") {
          scanNodeBatch();
          repositionBadges();
          requestPassivePixelScan(false);
        }
      }, delay);
    };

    // Catch QRs & VPAs revealed by scrolling, wheel, touch, animations, transitions, or UI clicks
    window.addEventListener("scroll", () => {
      clearPixelOverlays();
      ensureTrackingLoop();
      scheduleMovementScan(280);
    }, { passive: true, capture: true });
    window.addEventListener("wheel", () => { ensureTrackingLoop(); scheduleMovementScan(320); }, { passive: true });
    window.addEventListener("touchmove", () => { ensureTrackingLoop(); scheduleMovementScan(320); }, { passive: true });
    document.addEventListener("transitionend", () => { repositionBadges(); scheduleMovementScan(200); }, { passive: true, capture: true });
    document.addEventListener("animationend", () => { repositionBadges(); scheduleMovementScan(200); }, { passive: true, capture: true });
    document.addEventListener("pointerup", () => { scheduleMovementScan(260); }, { passive: true, capture: true });

    // SPA route transitions (WhatsApp Web, Gmail, React/Next apps)
    const onNavChange = () => {
      clearPixelOverlays();
      ensureTrackingLoop();
      setTimeout(() => {
        scanNodeBatch();
        repositionBadges();
        requestPassivePixelScan(true);
      }, 250);
    };
    window.addEventListener("hashchange", onNavChange, { passive: true });
    window.addEventListener("popstate", onNavChange, { passive: true });

    // Re-scan & resume 60fps overlay tracking whenever user returns to this tab or refocuses window
    document.addEventListener("visibilitychange", () => {
      if (document.visibilityState === "visible") {
        ensureTrackingLoop();
        scanNodeBatch();
        repositionBadges();
        requestPassivePixelScan(true);
      }
    });
    window.addEventListener("focus", () => {
      ensureTrackingLoop();
      scanNodeBatch();
      repositionBadges();
      requestPassivePixelScan(true);
    }, { passive: true });

    // Continuous gentle active poll while tab is visible (classifies links, VPAs, canvas redraws & QRs)
    let pollTick = 0;
    setInterval(() => {
      if (document.visibilityState === "visible") {
        pollTick++;
        scanNodeBatch();
        repositionBadges();
        ensureTrackingLoop();
        if (pollTick % 2 === 0) requestPassivePixelScan(false);
      }
    }, ACTIVE_SCAN_INTERVAL_MS);
  }

  // Scan a batch of nodes — collect all candidates, prioritize links & visible/largest QRs first,
  // and ONLY stamp sig on items we actually dispatch so overflow items (#41+) still get scanned next tick!
  function scanNodeBatch() {
    if (!document.body) return;
    const linkCandidates = [];
    const mediaCandidates = [];

    function walk(node) {
      if (!node || node.nodeType !== Node.ELEMENT_NODE) return;
      if (node.dataset && node.dataset.scamscannerUi === "true") return; // skip our own UI

      // QR Images (>= 80x80 natural dims; skip until loaded so late images get retried)
      if (node.tagName === "IMG") {
        if (!node.complete || node.naturalWidth === 0) {
          if (!node.dataset.scamscannerLoadHook) {
            node.dataset.scamscannerLoadHook = "1";
            node.addEventListener("load", () => scanNodeBatch(), { once: true });
          }
        } else if (node.naturalWidth >= MIN_QR_DIMENSION && node.naturalHeight >= MIN_QR_DIMENSION) {
          const nw = node.naturalWidth;
          const nh = node.naturalHeight;
          const imgSrc = node.currentSrc || node.src || "";
          // Instantly re-attach overlay if SPA/virtual-scroll mounted a fresh <img> with a known QR src
          if (imgSrc && URI_BY_IMAGE_SRC.has(imgSrc)) {
            rememberElementForUri(URI_BY_IMAGE_SRC.get(imgSrc), node);
          }
          const sig = makeScanSig(imgSrc, null, nw, nh);
          if (!shouldSkipNode(node, sig) && !IN_FLIGHT_ELEMENTS.has(node)) {
            const rect = node.getBoundingClientRect ? node.getBoundingClientRect() : { width: nw, height: nh };
            const area = Math.max(rect.width * rect.height, 0);
            mediaCandidates.push({ element: node, area, src: imgSrc, sig });
          }
        }
      }

      // CANVAS elements (>= 80x80; retry up to MAX_CANVAS_RETRIES in case QR draws asynchronously)
      if (node.tagName === "CANVAS") {
        const w = node.width || node.clientWidth;
        const h = node.height || node.clientHeight;
        if (w >= MIN_QR_DIMENSION && h >= MIN_QR_DIMENSION) {
          const sig = makeScanSig("canvas", null, w, h);
          const tries = CANVAS_RETRIES.get(node) || 0;
          if ((!shouldSkipNode(node, sig) || tries < MAX_CANVAS_RETRIES) && !IN_FLIGHT_ELEMENTS.has(node)) {
            const rect = node.getBoundingClientRect ? node.getBoundingClientRect() : { width: w, height: h };
            mediaCandidates.push({ element: node, area: rect.width * rect.height, w, h, sig, isCanvas: true });
          }
        }
      }

      // Inline SVG QR codes (>= 80x80)
      if (node.tagName === "SVG" || node.tagName === "svg") {
        const rect = node.getBoundingClientRect ? node.getBoundingClientRect() : { width: 0, height: 0 };
        const w = rect.width || node.clientWidth || 0;
        const h = rect.height || node.clientHeight || 0;
        if (w >= MIN_QR_DIMENSION && h >= MIN_QR_DIMENSION) {
          const sig = makeScanSig("svg", null, Math.round(w), Math.round(h));
          if (!shouldSkipNode(node, sig) && !IN_FLIGHT_ELEMENTS.has(node)) {
            mediaCandidates.push({ element: node, area: w * h, isSvg: true, sig });
          }
        }
      }

      // UPI deep links in <a> tags
      if (node.tagName === "A" && node.href) {
        const upiMatch = node.href.match(/upi:\/\/(?:pay|collect|mandate)[^\s<>"']+/i);
        if (upiMatch) {
          const sig = makeScanSig(null, node.href, 0, 0);
          if (!shouldSkipNode(node, sig) || !isUriRecentlyReported(node.href)) {
            linkCandidates.push({ element: node, href: node.href, intentType: upiMatch[0].toUpperCase(), sig });
          }
        }
      }

      for (const child of node.children) walk(child);
    }

    walk(document.body);

    // Vector C & D: Plain-text upi:// strings AND bare VPAs (e.g. name@okaxis, scam@invalidbank)
    // inside visible DOM text nodes. Skips standard emails (@gmail.com, @company.co.in, etc.).
    const KNOWN_UPI_HANDLES = new Set([
      "okaxis", "oksbi", "okicici", "okhdfcbank", "okbizaxis", "ybl", "ibl", "axl",
      "paytm", "apl", "upi", "sbi", "hdfcbank", "icici", "kotak", "pnb", "axisbank",
      "fbl", "fedbank", "barodampay", "canarabank", "indianbank", "unionbank", "idbi",
      "indus", "rbl", "yesbank", "hsbc", "citi", "sc", "jupiteraxis", "sliceaxis",
      "naviaxis", "freecharge", "airtel", "airtelpaymentsbank", "jio", "jiofinance",
      "postbank", "ippb", "boi", "bom", "cbin", "cnrb", "kvb", "sib", "tmb", "cub",
      "bandhan", "au", "equitas", "ujjivan", "fi", "niyo", "payzapp", "amazonpay",
      "fam", "idfcbank", "idfc", "idfcfirst", "psb", "pockets", "kbl", "dbs",
      "standardchartered", "federal", "southindianbank", "bajaj", "bajajfinserv",
      "cred", "super", "supermoney", "groww", "mobikwik", "mbk", "phonepe", "gpay",
      "bhim", "waicici", "wahdfcbank", "wasbi", "waaxis", "okpay", "ptsbi", "ptaxis",
      "pthdfc", "pticici", "pthdfcbank", "ptyes"
    ]);
    const VPA_HANDLE_SUFFIX_RE = /(?:bank|pay|upi|axis|sbi|hdfc|icici|kotak|pnb|ybl|ibl|axl|wallet|cash|fin|escrow|verify|refund|guard)$/i;
    const IGNORED_HANDLES = new Set(["localhost", "example", "domain", "webpack", "babel", "types", "react", "angular", "media", "keyframes"]);
    const upiTextRegex = /upi:\/\/(?:pay|collect|mandate)\?[^\s<>"')]+/gi;
    // Matches ASCII + Unicode homoglyph usernames (e.g. Cyrillic с) while excluding email domains (no dot after handle)
    const bareVpaRegex = /([^\s<>"'()@,;:\/]{2,64})@([a-zA-Z][a-zA-Z0-9-]{1,40})(?![.\w-])/g;
    const MAX_BARE_VPAS_PER_TICK = 20;
    const seenBareVpasThisTick = new Set();

    const walker = document.createTreeWalker(document.body, NodeFilter.SHOW_TEXT, {
      acceptNode(textNode) {
        const parent = textNode.parentElement;
        if (!parent) return NodeFilter.FILTER_REJECT;
        const tag = parent.tagName;
        if (tag === "SCRIPT" || tag === "STYLE" || tag === "NOSCRIPT" || tag === "TEXTAREA" || tag === "INPUT") {
          return NodeFilter.FILTER_REJECT;
        }
        if (parent.closest('[data-scamscanner-ui="true"], .escrow-modal, [contenteditable="true"]')) {
          return NodeFilter.FILTER_REJECT;
        }
        const val = textNode.nodeValue || "";
        return (/upi:\/\//i.test(val) || val.includes("@"))
          ? NodeFilter.FILTER_ACCEPT
          : NodeFilter.FILTER_SKIP;
      }
    });
    let textNode;
    while ((textNode = walker.nextNode())) {
      const parent = textNode.parentElement;
      if (!parent) continue;
      const rawText = textNode.nodeValue || "";

      // Vector C: full upi:// URIs
      const upiMatches = rawText.match(upiTextRegex);
      let remainderText = rawText;
      if (upiMatches) {
        for (const rawUri of upiMatches) {
          const cleanUri = rawUri.replace(/[.,;:]+$/, "");
          remainderText = remainderText.replace(rawUri, " ");
          if (isUriRecentlyReported(cleanUri) || IN_FLIGHT_URIS.has(cleanUri)) continue;
          linkCandidates.push({ element: parent, href: cleanUri, intentType: cleanUri.toUpperCase() });
        }
      }

      // Vector D: bare VPAs not already inside a upi:// URI
      if (remainderText.includes("@") && seenBareVpasThisTick.size < MAX_BARE_VPAS_PER_TICK) {
        bareVpaRegex.lastIndex = 0;
        let m;
        while ((m = bareVpaRegex.exec(remainderText)) !== null) {
          const user = m[1];
          const handle = m[2].toLowerCase();
          if (IGNORED_HANDLES.has(handle)) continue;
          if (!KNOWN_UPI_HANDLES.has(handle) && !VPA_HANDLE_SUFFIX_RE.test(handle)) continue;
          // Skip leading/trailing punctuation artifacts around username
          const cleanUser = user.replace(/^['"`\[\]{}]+|['"`\[\]{}]+$/g, "");
          if (cleanUser.length < 2) continue;
          const vpa = (cleanUser + "@" + handle).toLowerCase();
          const wrappedUri = "upi://pay?pa=" + vpa;
          rememberElementForUri(wrappedUri, parent);
          if (seenBareVpasThisTick.has(vpa)) continue;
          seenBareVpasThisTick.add(vpa);
          if (seenBareVpasThisTick.size >= MAX_BARE_VPAS_PER_TICK) break;
          if (isUriRecentlyReported(wrappedUri) || IN_FLIGHT_URIS.has(wrappedUri)) continue;
          linkCandidates.push({ element: parent, href: wrappedUri, intentType: "PAY" });
        }
      }
    }

    // Dispatch links immediately, and media sorted largest-visible first with bounded batch.
    // Overflow media stay unstamped so the next tick picks them up automatically.
    const pageHost = window.location.hostname;
    const intentSource = classifyIntentSource(pageHost);

    for (const cand of linkCandidates) {
      if (cand.sig) stampSig(cand.element, cand.sig);
      analyzeUpilink(cand, intentSource);
    }

    if (mediaCandidates.length > 0) {
      mediaCandidates.sort((a, b) => (b.area || 0) - (a.area || 0));
      const batch = mediaCandidates.slice(0, MAX_IMAGES_PER_BATCH);
      for (const cand of batch) {
        IN_FLIGHT_ELEMENTS.add(cand.element);
        if (cand.sig && !cand.isCanvas) stampSig(cand.element, cand.sig);
      }
      processMediaBatch(batch, intentSource);
    }
  }

  // === 4. Three Detection Vectors + background.js communication ===

  // Decode QR media candidates with bounded concurrency so one slow cross-origin image
  // never stalls other QRs or links on the page.
  async function processMediaBatch(candidates, intentSource) {
    let idx = 0;
    const workerCount = Math.min(QR_CONCURRENCY, candidates.length);
    const workers = Array.from({ length: workerCount }, async () => {
      while (idx < candidates.length) {
        const cand = candidates[idx++];
        try {
          await decodeQRCandidate(cand, intentSource);
        } finally {
          IN_FLIGHT_ELEMENTS.delete(cand.element);
        }
      }
    });
    await Promise.all(workers);
  }

  // Helper: decode ImageData pixels via real jsQR (supports normal + inverted QRs)
  // with optional multi-scale fallback (helps very large or crisp small QR screenshots).
  async function decodeCanvasPixels(canvas, elem) {
    const ctx = canvas.getContext("2d", { willReadFrequently: true });
    if (!ctx) return null;
    const imgData = ctx.getImageData(0, 0, canvas.width, canvas.height);
    if (typeof jsQR === "function") {
      const res = jsQR(imgData.data, canvas.width, canvas.height, { inversionAttempts: "attemptBoth" });
      if (res && res.data) return res.data;

      // Second pass at reduced scale smooths pixel moiré from photographed phone screens
      if (Math.max(canvas.width, canvas.height) > 520) {
        const scale = 480 / Math.max(canvas.width, canvas.height);
        const sw = Math.max(1, Math.round(canvas.width * scale));
        const sh = Math.max(1, Math.round(canvas.height * scale));
        const small = document.createElement("canvas");
        small.width = sw;
        small.height = sh;
        const sctx = small.getContext("2d", { willReadFrequently: true });
        if (sctx) {
          sctx.drawImage(canvas, 0, 0, sw, sh);
          const sdata = sctx.getImageData(0, 0, sw, sh);
          const r2 = jsQR(sdata.data, sw, sh, { inversionAttempts: "attemptBoth" });
          if (r2 && r2.data) return r2.data;
        }
      }
    }
    // Chrome native BarcodeDetector fallback (great for tilted / photographed QRs)
    if (typeof BarcodeDetector === "function") {
      try {
        const detector = new BarcodeDetector({ formats: ["qr_code"] });
        const codes = await detector.detect(elem || canvas);
        if (codes && codes.length && codes[0].rawValue) return codes[0].rawValue;
      } catch (_) { /* unsupported or tainted */ }
    }
    return null;
  }

  // Helper: decode a data/blob URL image offscreen without modifying the page DOM
  function decodeImageUrlOffscreen(url, maxDim = 900) {
    return new Promise((resolve) => {
      const proxyImg = new Image();
      proxyImg.onload = async () => {
        try {
          const nw = proxyImg.naturalWidth || 300;
          const nh = proxyImg.naturalHeight || 300;
          const scale = Math.min(1, maxDim / Math.max(nw, nh));
          const c2 = document.createElement("canvas");
          c2.width = Math.max(1, Math.round(nw * scale));
          c2.height = Math.max(1, Math.round(nh * scale));
          const c2ctx = c2.getContext("2d", { willReadFrequently: true });
          c2ctx.fillStyle = "#ffffff"; // ensure transparent QRs get a white quiet zone
          c2ctx.fillRect(0, 0, c2.width, c2.height);
          c2ctx.drawImage(proxyImg, 0, 0, c2.width, c2.height);
          resolve(await decodeCanvasPixels(c2, proxyImg));
        } catch (_) {
          resolve(null);
        }
      };
      proxyImg.onerror = () => resolve(null);
      proxyImg.src = url;
    });
  }

  // Decode QR from image/canvas/svg candidate
  async function decodeQRCandidate(candidate, intentSource) {
    const elem = candidate.element;
    let decodedText = null;

    try {
      if (candidate.isSvg) {
        const xml = new XMLSerializer().serializeToString(elem);
        const dataUrl = "data:image/svg+xml;charset=utf-8," + encodeURIComponent(xml);
        decodedText = await decodeImageUrlOffscreen(dataUrl, 800);
      } else if (elem.tagName === "CANVAS") {
        try {
          decodedText = await decodeCanvasPixels(elem, elem);
        } catch (_) {
          decodedText = null; // tainted canvas
        }
      } else {
        // <img> element — try drawing to offscreen canvas (with white bg for transparent PNG QRs);
        // on cross-origin SecurityError, fetch bytes via background.js proxy.
        const img = elem;
        if (img.naturalWidth < MIN_QR_DIMENSION || img.naturalHeight < MIN_QR_DIMENSION) return;

        const scale = Math.min(1, 900 / Math.max(img.naturalWidth, img.naturalHeight));
        const canvas = document.createElement("canvas");
        canvas.width = Math.max(1, Math.round(img.naturalWidth * scale));
        canvas.height = Math.max(1, Math.round(img.naturalHeight * scale));
        const ctx = canvas.getContext("2d", { willReadFrequently: true });
        if (!ctx) return;

        let tainted = false;
        try {
          ctx.fillStyle = "#ffffff";
          ctx.fillRect(0, 0, canvas.width, canvas.height);
          ctx.drawImage(img, 0, 0, canvas.width, canvas.height);
          decodedText = await decodeCanvasPixels(canvas, img);
        } catch (e) {
          tainted = true;
        }

        if (tainted) {
          try {
            const result = await chrome.runtime.sendMessage({
              type: "FETCH_IMAGE_DATA_URL",
              imgUrl: img.currentSrc || img.src
            });
            if (result && result.ok && result.dataUrl) {
              decodedText = await decodeImageUrlOffscreen(result.dataUrl, 900);
            }
          } catch (_) {
            decodedText = null;
          }
        }
      }

      if (decodedText && /^upi:\/\//i.test(decodedText.trim())) {
        const cleanUri = decodedText.trim();
        if (candidate.src) {
          URI_BY_IMAGE_SRC.set(candidate.src, cleanUri);
          if (URI_BY_IMAGE_SRC.size > 300) URI_BY_IMAGE_SRC.delete(URI_BY_IMAGE_SRC.keys().next().value);
        }
        if (candidate.isCanvas && candidate.sig) {
          stampSig(elem, candidate.sig);
          CANVAS_RETRIES.set(elem, MAX_CANVAS_RETRIES);
        }
        const intentType = /mandate/i.test(cleanUri) ? "MANDATE" : /collect/i.test(cleanUri) ? "COLLECT" : "PAY";
        await analyzeUpilink({ href: cleanUri, element: elem, intentType, intentSource });
      } else {
        if (candidate.isCanvas) {
          const nextTry = (CANVAS_RETRIES.get(elem) || 0) + 1;
          CANVAS_RETRIES.set(elem, nextTry);
          if (nextTry >= MAX_CANVAS_RETRIES && candidate.sig) stampSig(elem, candidate.sig);
        }
        if (elem && elem.getBoundingClientRect) {
          // Large visible media failed DOM decode (e.g., photographed QR / WhatsApp lightbox / CSS layer)
          // → ask background service worker for an automatic passive visible-tab pixel scan.
          const rect = elem.getBoundingClientRect();
          if (rect.width >= 160 && rect.height >= 160) {
            requestPassivePixelScan(false);
          }
        }
      }
    } catch (e) {
      console.error("QR decode error:", e);
    }
  }

  // Analyze a UPI URI link / QR decoded result — sends to background.js
  // Only marks REPORTED_URIS once a real finding comes back so transient errors retry automatically!
  async function analyzeUpilink(linkData, intentSource) {
    const upiUri = linkData.href || linkData;
    if (linkData && linkData.element) rememberElementForUri(upiUri, linkData.element);
    if (isUriRecentlyReported(upiUri) || IN_FLIGHT_URIS.has(upiUri)) return;

    IN_FLIGHT_URIS.add(upiUri);
    try {
      const res = await chrome.runtime.sendMessage({
        type: "ANALYZE_UPI",
        upi_uri: upiUri,
        intent_source: intentSource,
        passive: true
      });
      if (res && (res.finding || res.skipped)) {
        if (res.finding) applyFindingBadge(res.finding);
        REPORTED_URIS.set(upiUri, Date.now());
        if (REPORTED_URIS.size > 300) REPORTED_URIS.delete(REPORTED_URIS.keys().next().value);
      }
    } catch (_) {
      // Service worker sleeping or network hiccup — leave unstamped so next tick retries.
    } finally {
      IN_FLIGHT_URIS.delete(upiUri);
    }
  }

  // === 5. Shadow DOM Overlays, Blur, Badges & Modals ===
  // All built with document.createElement + textContent — ZERO innerHTML with API/webpage data.
  // overlay.css loaded via chrome.runtime.getURL("overlay.css").

  // Maps a detected UPI URI to ALL DOM nodes that produced it (e.g. a QR AND a link
  // sharing the same URI), plus latest findings and pixel-coordinate fallback overlays
  // (for WhatsApp Web lightbox / PDF / canvas / CSS QRs with no matched DOM node).
  const ELEMENTS_BY_URI = new Map(); // uri -> Set<Element>
  const FINDING_BY_URI = new Map();  // uri -> finding
  const URI_BY_IMAGE_SRC = new Map(); // img src -> decoded upi uri (instant re-track after DOM recycling)
  const PIXEL_OVERLAYS_BY_URI = new Map(); // uri -> overlay Element
  const FINDING_BY_ELEMENT = new WeakMap();
  const BADGE_LINKS = []; // { targetEl, overlay, lastKey }
  let _trackingRafId = null;

  function isClippedOutOfView(elNode, rect) {
    const vw = window.innerWidth || document.documentElement.clientWidth || 0;
    const vh = window.innerHeight || document.documentElement.clientHeight || 0;
    if (rect.width <= 0 || rect.height <= 0) return true;
    if (vw > 0 && (rect.right <= 0 || rect.left >= vw)) return true;
    if (vh > 0 && (rect.bottom <= 0 || rect.top >= vh)) return true;
    // Check scrollable/clipping ancestor containers (e.g. WhatsApp Web chat pane)
    let p = elNode.parentElement;
    let depth = 0;
    while (p && p !== document.body && p !== document.documentElement && depth < 12) {
      if (typeof window.getComputedStyle === "function") {
        const cs = window.getComputedStyle(p);
        const ox = cs.overflowX;
        const oy = cs.overflowY;
        const clipsX = ox === "hidden" || ox === "auto" || ox === "scroll" || ox === "clip";
        const clipsY = oy === "hidden" || oy === "auto" || oy === "scroll" || oy === "clip";
        if (clipsX || clipsY) {
          const pr = p.getBoundingClientRect();
          if (pr.width > 0 && pr.height > 0) {
            if (clipsY && (rect.bottom <= pr.top + 1 || rect.top >= pr.bottom - 1)) {
              return true;
            }
            if (clipsX && (rect.right <= pr.left + 1 || rect.left >= pr.right - 1)) {
              return true;
            }
          }
        }
      }
      p = p.parentElement;
      depth++;
    }
    return false;
  }

  function clearPixelOverlays() {
    for (const ov of PIXEL_OVERLAYS_BY_URI.values()) {
      if (ov && ov.isConnected) ov.remove();
    }
    PIXEL_OVERLAYS_BY_URI.clear();
  }

  function removePixelOverlay(uri) {
    const ov = PIXEL_OVERLAYS_BY_URI.get(uri);
    if (ov && ov.isConnected) ov.remove();
    PIXEL_OVERLAYS_BY_URI.delete(uri);
  }

  function syncOverlayPositionsOnly() {
    for (let i = BADGE_LINKS.length - 1; i >= 0; i--) {
      const item = BADGE_LINKS[i];
      if (!item.targetEl.isConnected || !item.overlay.isConnected) {
        BADGE_LINKS.splice(i, 1);
        continue;
      }
      const r = item.targetEl.getBoundingClientRect();
      const hidden = isClippedOutOfView(item.targetEl, r);
      const l = Math.round(r.left);
      const t = Math.round(r.top);
      const w = Math.round(r.width);
      const h = Math.round(r.height);
      const key = hidden ? "H" : `${l},${t},${w},${h}`;
      if (item.lastKey === key) continue; // zero DOM write when stationary!
      item.lastKey = key;
      if (hidden) {
        item.overlay.style.display = "none";
        continue;
      }
      item.overlay.style.display = "";
      item.overlay.style.left = l + "px";
      item.overlay.style.top = t + "px";
      item.overlay.style.width = w + "px";
      item.overlay.style.height = h + "px";
      item.overlay.classList.toggle("is-compact", h < 42 || w < 110);
    }
  }

  function repositionBadges() {
    restoreMissingBadges();
    syncOverlayPositionsOnly();
  }

  function ensureTrackingLoop() {
    if (_trackingRafId !== null) return;
    if (typeof requestAnimationFrame !== "function") return;
    if (document.visibilityState !== "visible") return;
    if (BADGE_LINKS.length === 0) return;

    const tick = () => {
      _trackingRafId = null;
      if (document.visibilityState !== "visible" || BADGE_LINKS.length === 0) return;
      syncOverlayPositionsOnly();
      _trackingRafId = requestAnimationFrame(tick);
    };
    _trackingRafId = requestAnimationFrame(tick);
  }

  window.addEventListener("scroll", () => { ensureTrackingLoop(); repositionBadges(); }, { passive: true, capture: true });
  window.addEventListener("resize", () => { clearPixelOverlays(); ensureTrackingLoop(); repositionBadges(); }, { passive: true });

  function rememberElementForUri(uri, element) {
    if (!uri || !element) return;
    let set = ELEMENTS_BY_URI.get(uri);
    if (!set) {
      set = new Set();
      ELEMENTS_BY_URI.set(uri, set);
      if (ELEMENTS_BY_URI.size > 300) {
        ELEMENTS_BY_URI.delete(ELEMENTS_BY_URI.keys().next().value); // FIFO, keep bounded
      }
    }
    set.add(element);
    // If we already have a finding for this URI, apply the overlay immediately!
    const existing = FINDING_BY_URI.get(uri);
    if (existing) applyFindingToElement(element, existing);
  }

  // Insert overlay CSS into a new Shadow Root (or document head) — once per page load
  function loadOverlayCSS() {
    if (!document.getElementById("scamscanner-styles")) {
      const link = document.createElement("link");
      link.rel = "stylesheet";
      link.href = chrome.runtime.getURL("overlay.css");
      link.id = "scamscanner-styles";
      document.head.appendChild(link);
    }
  }

  // Call on init
  setTimeout(loadOverlayCSS, 100);

  // Modal / overlay DOM creation helpers (all createElement + textContent)
  function el(tag, classes, text) {
    const e = document.createElement(tag);
    if (classes) e.className = classes.join(" ");
    if (text !== undefined) e.textContent = text;
    return e;
  }

  function addClass(e, c) { if (e) e.classList.add(c); }
  function remClass(e, c) { if (e) e.classList.remove(c); }

  // Show a badge + optional blur over the element that produced a UPI URI.
  // Uses overlay.css classes (.link-badge / .qr-blur-overlay) and is stamped
  // data-scamscanner-ui so re-scans can clean it up.
  function showBadgeOverElement(targetEl, badgeText, badgeClass, blur) {
    if (targetEl.__scamscannerBadge && targetEl.__scamscannerBadge.isConnected) {
      targetEl.__scamscannerBadge.remove();
    }
    for (let i = BADGE_LINKS.length - 1; i >= 0; i--) {
      if (BADGE_LINKS[i].targetEl === targetEl || !BADGE_LINKS[i].overlay.isConnected) {
        BADGE_LINKS.splice(i, 1);
      }
    }

    const rect = targetEl.getBoundingClientRect();
    const isCompact = rect.height < 42 || rect.width < 110;
    const overlay = el("div", isCompact ? ["scamscanner-ui", "is-compact"] : ["scamscanner-ui"], "");
    overlay.dataset.scamscannerUi = "true";
    overlay.style.cssText = `
    position: fixed;
    left: ${rect.left}px; top: ${rect.top}px;
    width: ${rect.width}px; height: ${rect.height}px;
    z-index: 2147483646;
    pointer-events: none;
  `;
    if (rect.width === 0 || rect.height === 0) {
      overlay.style.display = "none";
    }

    if (blur) {
      const layer = el("div", ["qr-blur-overlay"], "");
      overlay.appendChild(layer);
    }

    const badge = el("span", ["link-badge", badgeClass], badgeText);
    overlay.appendChild(badge);

    document.body.appendChild(overlay);
    targetEl.__scamscannerBadge = overlay;
    BADGE_LINKS.push({ targetEl, overlay, lastKey: "" });
    ensureTrackingLoop();
    return overlay;
  }

  function tierVisuals(tier) {
    switch (tier) {
      case "HIGH_BLOCK_ESCROW":
        return { badgeText: "[BLOCKED]", badgeClass: "blocked", blur: true };
      case "MEDIUM_PAUSE_30S":
        return { badgeText: "[CAUTION]", badgeClass: "caution", blur: false };
      case "LOW_SAFE_HANDOFF":
        return { badgeText: "[NO KNOWN FLAGS — UNVERIFIED]", badgeClass: "verified", blur: false };
      default:
        return null; // Never render local/offline fallback badges on live pages
    }
  }

  function stampBlockedAttrs(elNode, finding) {
    const fields = (finding.parsed_upi && finding.parsed_upi.fields) || {};
    FINDING_BY_ELEMENT.set(elNode, finding);
    if (finding.tier === "HIGH_BLOCK_ESCROW" || finding.tier === "MEDIUM_PAUSE_30S") {
      elNode.dataset.scamscannerBlocked = "true";
      elNode.dataset.scamscannerTier = finding.tier;
      elNode.dataset.scamscannerReason = (finding.triggered_rules || [])[0] || finding.tier;
      elNode.dataset.scamscannerPa = fields.pa || "";
      elNode.dataset.scamscannerRisk = String(finding.risk_score || 0);
      elNode.dataset.scamscannerRiskLevel = finding.risk_level || "";
      elNode.dataset.scamscannerTxId = finding.transaction_id || "";
    }
  }

  function applyFindingToElement(target, finding) {
    if (!target || !target.isConnected) return false;
    const vis = tierVisuals(finding.tier);
    if (!vis) return false;
    showBadgeOverElement(target, vis.badgeText, vis.badgeClass, vis.blur);
    stampBlockedAttrs(target, finding);
    return true;
  }

  // Fallback overlay placed directly over a pixel-decoded QR's viewport coordinates
  // (used when no DOM element matched, e.g. WhatsApp Web lightbox / PDF / CSS QR).
  function showPixelBoundsOverlay(finding, bounds) {
    if (!finding || !finding.upi_uri || !bounds) return;
    const vis = tierVisuals(finding.tier);
    if (!vis) return;
    removePixelOverlay(finding.upi_uri);

    const vw = window.innerWidth || document.documentElement.clientWidth || 1;
    const vh = window.innerHeight || document.documentElement.clientHeight || 1;
    const left = Math.round(bounds.left * vw);
    const top = Math.round(bounds.top * vh);
    const width = Math.round(bounds.width * vw);
    const height = Math.round(bounds.height * vh);

    const overlay = el("div", ["scamscanner-ui"], "");
    overlay.dataset.scamscannerUi = "true";
    overlay.style.cssText = `
    position: fixed;
    left: ${left}px; top: ${top}px;
    width: ${width}px; height: ${height}px;
    z-index: 2147483646;
    pointer-events: ${(finding.tier === "HIGH_BLOCK_ESCROW" || finding.tier === "MEDIUM_PAUSE_30S") ? "auto" : "none"};
    cursor: ${(finding.tier === "HIGH_BLOCK_ESCROW" || finding.tier === "MEDIUM_PAUSE_30S") ? "pointer" : "default"};
  `;
    if (vis.blur) {
      overlay.appendChild(el("div", ["qr-blur-overlay"], ""));
    }
    overlay.appendChild(el("span", ["link-badge", vis.badgeClass], vis.badgeText));
    stampBlockedAttrs(overlay, finding);

    document.body.appendChild(overlay);
    PIXEL_OVERLAYS_BY_URI.set(finding.upi_uri, overlay);
  }

  // Re-attach any missing floating [BLOCKED] / [CAUTION] / [UNVERIFIED] badge whose element is still in the DOM.
  function restoreMissingBadges() {
    for (const [uri, targets] of ELEMENTS_BY_URI.entries()) {
      const finding = FINDING_BY_URI.get(uri);
      if (!finding) continue;
      for (const target of targets) {
        if (!target || !target.isConnected) {
          targets.delete(target);
          continue;
        }
        if (target.__scamscannerBadge && target.__scamscannerBadge.isConnected) continue;
        applyFindingToElement(target, finding);
      }
      if (targets.size === 0) ELEMENTS_BY_URI.delete(uri);
    }
  }

  // Apply the finished analysis to ALL matching page nodes (or pixel-bounds fallback if none matched).
  function applyFindingBadge(finding, qrBounds) {
    if (!finding || !finding.upi_uri) return;
    if (!tierVisuals(finding.tier)) return;
    FINDING_BY_URI.set(finding.upi_uri, finding);
    if (FINDING_BY_URI.size > 300) FINDING_BY_URI.delete(FINDING_BY_URI.keys().next().value);

    const targets = ELEMENTS_BY_URI.get(finding.upi_uri);
    let paintedAny = false;
    if (targets && targets.size > 0) {
      for (const target of targets) {
        if (applyFindingToElement(target, finding)) paintedAny = true;
      }
    }
    if (paintedAny) {
      removePixelOverlay(finding.upi_uri);
    } else if (qrBounds) {
      showPixelBoundsOverlay(finding, qrBounds);
    }
  }

  function removeScannnerUI() {
    const els = document.querySelectorAll('[data-scamscanner-ui="true"]');
    els.forEach(e => e.remove());
  }

  // Close any intervention modal currently on screen (only one at a time).
  function dismissOpenModals() {
    document.querySelectorAll(".escrow-modal").forEach((m) => m.remove());
  }

  // HIGH_BLOCK_ESCROW: BLOCK / CRITICAL / >0.75 / blacklisted
  function openHighBlockEscrowModal(reasonData) {
    // Keep floating [BLOCKED] / [CAUTION] badges & blur intact behind the modal (z-index 2147483647)
    // so they remain visible after clicking Stay Safe.
    loadOverlayCSS();
    dismissOpenModals();

    const modal = el("div", ["escrow-modal"], "");
    modal.dataset.tier = "HIGH_BLOCK_ESCROW";

    // content card (styled by overlay.css monochrome viewfinder system)
    const card = el("div", ["modal-content"], "");
    const badge = el("div", ["modal-badge"], "High Risk · 4-Hour Escrow Hold");
    const title = el("h2", [], "Payment Blocked");
    card.appendChild(badge);
    card.appendChild(title);

    // section: stripped payee notice
    const section1 = el("div", ["section"], "");
    if (reasonData.strippedNotice) {
      const stripped = el("div", ["stripped-notice"], reasonData.strippedNotice);
      section1.appendChild(stripped);
    }

    // section: raw VPA
    const section2 = el("div", ["section"], "");
    const rawLabel = el("h3", ["section-title"], "Raw Payee VPA");
    const rawPa = el("p", ["raw-pa"], reasonData.rawPa || "—");
    section2.appendChild(rawLabel);
    section2.appendChild(rawPa);

    // section: Unicode codepoints from vpa_validation.suspicious_characters
    const section3 = el("div", ["section"], "");
    if (reasonData.suspiciousCharCodepoints && reasonData.suspiciousCharCodepoints.length) {
      const codeLabel = el("h3", ["section-title"], "Suspicious Unicode Codepoints");
      const codeList = el("ul", [], "");
      reasonData.suspiciousCharCodepoints.forEach(code => {
        const li = el("li", [], `U+${code.codepoint.toString(16).toUpperCase()} ${code.name}`);
        const tooltip = el("span", ["tooltip"], `(🡱 ${code.reason})`);
        li.appendChild(tooltip);
        codeList.appendChild(li);
      });
      section3.appendChild(codeLabel);
      section3.appendChild(codeList);
    }

    // section: triggered rules
    const section4 = el("div", ["section"], "");
    const rulesLabel = el("h3", ["section-title"], "Triggered Rules");
    const rulesList = el("ul", [], "");
    (reasonData.triggeredRules || []).forEach(r => {
      const li = el("li", [], r);
      rulesList.appendChild(li);
    });
    section4.appendChild(rulesLabel);
    section4.appendChild(rulesList);

    // section: ML / Gemini / SHAP summary
    const section5 = el("div", ["section"], "");
    const summaryLabel = el("h3", ["section-title"], "Risk Summary");
    const summaryText = el("p", [], reasonData.geminiSummary || reasonData.mlSummary || "—");
    section5.appendChild(summaryLabel);
    section5.appendChild(summaryText);

    // buttons
    const btnsDiv = el("div", ["modal-actions"], "");

    const btnCancel = el("button", ["btn-secondary"], "Stay Safe");
    const btnReport = el("button", ["btn-primary"], "Report to Forum");
    const btnDossier = el("button", ["btn-secondary"], "1930 Dossier");
    btnsDiv.appendChild(btnReport);
    btnsDiv.appendChild(btnDossier);
    btnsDiv.appendChild(btnCancel);

    // Report to Forum inline click (will be handled by background message later)
    btnReport.addEventListener("click", () => {
      // dispatch to background for SUBMIT_REPORT
      chrome.runtime.sendMessage({
        type: "SHOW_REPORT_FORM",
        vpa: reasonData.rawPa,
        tier: "HIGH_BLOCK_ESCROW"
      });
    });

    // Open 1930 Dossier via background.js (chrome.windows is unavailable in content scripts)
    const portalBase = typeof globalThis !== "undefined" && globalThis.ScamScannerConfig && globalThis.ScamScannerConfig.DEFAULTS
      ? globalThis.ScamScannerConfig.DEFAULTS.portalBaseUrl : "http://localhost:3000";
    btnDossier.addEventListener("click", () => {
      const vpa = encodeURIComponent(reasonData.rawPa || "unknown");
      const amount = encodeURIComponent(reasonData.amount || "");
      const txId = encodeURIComponent(reasonData.transactionId || "");
      const url = `${portalBase}/report-1930?vpa=${vpa}&amount=${amount}&tx_id=${txId}`;
      chrome.runtime.sendMessage({ type: "OPEN_URL", url }).catch(() => { });
    });

    btnCancel.addEventListener("click", () => { modal.remove(); restoreMissingBadges(); repositionBadges(); });

    card.appendChild(section1); card.appendChild(section2);
    card.appendChild(section3); card.appendChild(section4);
    card.appendChild(section5);
    card.appendChild(btnsDiv);
    modal.appendChild(card);
    document.body.appendChild(modal);
  }

  // MEDIUM_PAUSE_30S: WARN / 0.40–0.75
  function openMediumPauseModal(reasonData) {
    // Keep floating [BLOCKED] / [CAUTION] badges & blur intact behind the modal.
    loadOverlayCSS();
    dismissOpenModals();

    const modal = el("div", ["escrow-modal"], "");
    modal.dataset.tier = "MEDIUM_PAUSE_30S";

    const card = el("div", ["modal-content"], "");
    const badge = el("div", ["modal-badge"], "Medium Risk · 30-Second Pause");
    const title = el("h2", [], "Verify Payee Before Paying");
    const desc = el("p", [], `Risk score: ${reasonData.riskScore.toFixed(3)}. ${reasonData.riskLevel}.`);
    const warning = el("p", [], "Are you on a phone call with someone instructing you to scan this QR or claim a refund?");

    const countdownContainer = el("div", [], "");
    const countdown = el("div", ["countdown"], "30");
    countdownContainer.appendChild(countdown);

    const actions = el("div", ["modal-actions"], "");
    const proceedBtn = el("button", ["btn-primary"], "I understand — Proceed");
    proceedBtn.disabled = true; // disabled until countdown reaches 0

    const btnCancel = el("button", ["btn-secondary"], "Stay Safe");
    actions.appendChild(proceedBtn);
    actions.appendChild(btnCancel);

    // Countdown logic
    let remaining = 30;
    const intervalId = setInterval(() => {
      remaining--;
      countdown.textContent = remaining;
      if (remaining <= 0) {
        clearInterval(intervalId);
        proceedBtn.disabled = false;
      }
    }, 1000);

    proceedBtn.addEventListener("click", () => {
      clearInterval(intervalId);
      // allow handoff (in a real implementation, this would trigger the UPI app intent)
      modal.remove();
    });

    btnCancel.addEventListener("click", () => {
      clearInterval(intervalId);
      modal.remove();
    });

    card.appendChild(badge); card.appendChild(title); card.appendChild(desc);
    card.appendChild(warning); card.appendChild(countdownContainer);
    card.appendChild(actions);
    modal.appendChild(card);
    document.body.appendChild(modal);
  }

  // LOW_SAFE_HANDOFF: ALLOW & <0.40 (shown as subtle badge only, no modal block)
  function showLowSafeBadge(targetEl) {
    // Just add a subtle green badge via CSS — no click interception, clean handoff
    const existing = targetEl.querySelector('.scamscanner-badge-ver');
    if (existing) return;
    const badge = el("span", ["pill-verified", "scamscanner-badge-ver"], "[VERIFIED SOURCE RECORD]");
    badge.style.cssText = `
    position: absolute; top: 6px; left: 6px; padding: 2px 6px; border-radius: 10px;
    background: #10b981; color: white; font-size: 0.65rem; font-weight: 600;
  `;
    targetEl.appendChild(badge);
  }

  // Local/offline scanning is disabled — verdicts come strictly from the server.

  // === 6. Click Interception (Capture Phase) ===
  document.addEventListener("click", function handler(event) {
    // handle clicks on our own flagged elements
    const flagged = event.target.closest('[data-scamscanner-blocked]');
    if (flagged) {
      event.preventDefault();
      event.stopPropagation();
      const reason = flagged.dataset.scamscannerBlockedReason || "UNKNOWN";
      // determine tier from the flagged element's data
      const tier = flagged.dataset.scamscannerTier;
      if (tier === "HIGH_BLOCK_ESCROW") {
        const f = FINDING_BY_ELEMENT.get(flagged) || {};
        const vpaVal = f.vpa_validation || (f.parsed_upi && f.parsed_upi.vpa_validation);
        const strippedNotice =
          f.parsed_upi && f.parsed_upi.pn_trusted === false && f.parsed_upi.fields
            ? 'Untrusted display name stripped: "' + (f.parsed_upi.fields.pn || "") + '"'
            : flagged.dataset.scamscannerPnStripped || "";
        openHighBlockEscrowModal({
          rawPa: (f.parsed_upi && f.parsed_upi.fields && f.parsed_upi.fields.pa) || flagged.dataset.scamscannerPa || "—",
          strippedNotice,
          suspiciousCharCodepoints: (vpaVal && vpaVal.suspicious_characters
            ? vpaVal.suspicious_characters.map((c) => ({ codepoint: c.codepoint, name: c.unicode_name, reason: c.reason }))
            : []),
          triggeredRules: f.triggered_rules || [],
          geminiSummary: (f.gemini_intelligence && f.gemini_intelligence.explanation) || "",
          mlSummary: f.ml_prediction && f.ml_prediction.status === "SCORED" && typeof f.ml_prediction.fraud_probability === "number"
            ? "Fraud probability: " + f.ml_prediction.fraud_probability.toFixed(3)
            : (f.explanations || []).join(" · ") || "Blocked by ScamScanner",
          transactionId: f.transaction_id || flagged.dataset.scamscannerTxId || "—",
          amount: (f.parsed_upi && f.parsed_upi.fields && f.parsed_upi.fields.am) || flagged.dataset.scamscannerAmount || "—"
        });
      } else if (tier === "MEDIUM_PAUSE_30S") {
        const f = FINDING_BY_ELEMENT.get(flagged) || {};
        openMediumPauseModal({
          riskScore: typeof f.risk_score === "number" ? f.risk_score : parseFloat(flagged.dataset.scamscannerRisk || "0"),
          riskLevel: f.risk_level || flagged.dataset.scamscannerRiskLevel || "MEDIUM",
          rawPa: (f.parsed_upi && f.parsed_upi.fields && f.parsed_upi.fields.pa) || flagged.dataset.scamscannerPa || "—",
          explanations: f.explanations || []
        });
      }
    }
  }, true);

  // === 7. RESCAN_TAB & ACTIVE_SCAN_TICK handlers (from popup / background) ===
  chrome.runtime.onMessage.addListener((message, sender, sendResponse) => {
    if (message.type === "ACTIVE_SCAN_TICK") {
      // Non-destructive passive scan (keeps existing badges/modals intact)
      scanNodeBatch();
      repositionBadges();
      if (sendResponse) sendResponse({ ok: true });
      return false;
    }
    if (message.type === "RESCAN_TAB") {
      // clear scan signatures (do NOT remove the page's own elements!),
      // drop our badges/UI, forget cached element mappings, re-run the scan
      document.querySelectorAll("[data-scamscanner-sig]").forEach((e) => e.removeAttribute("data-scamscanner-sig"));
      REPORTED_URIS.clear();
      IN_FLIGHT_URIS.clear();
      ELEMENTS_BY_URI.clear();
      FINDING_BY_URI.clear();
      URI_BY_IMAGE_SRC.clear();
      clearPixelOverlays();
      BADGE_LINKS.length = 0;
      removeScannnerUI();
      document.querySelectorAll(".escrow-modal").forEach((m) => m.remove());
      scanNodeBatch();
      requestPassivePixelScan(true);
      if (sendResponse) sendResponse({ ok: true });
      return false;
    }
    if (message.type === "ANALYZE_RESULT") {
      // Badge/blur the element (or exact pixel QR bounds) in place whenever visible.
      // Clicking the flagged link or QR opens the 4h Escrow / 30s Pause modal with full details.
      const finding = message.finding;
      if (!finding || !finding.tier) return true;
      applyFindingBadge(finding, message.qrBounds || null);
    }
    return true;
  });

  // Mark listener ready so popup.js knows this exact isolated-world script can answer RESCAN_TAB.
  window.__scamscannerListenerReady = true;

  // Start scanning only AFTER every const declaration and message listener is registered.
  if (document.readyState === "loading") {
    document.addEventListener("DOMContentLoaded", onLoad, { once: true });
  } else {
    onLoad();
  }
})();