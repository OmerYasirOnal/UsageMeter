/* UsageMeter Share Page Renderer
 * Fetches /s/<shareId> from Firestore REST API or renders built-in demo themes.
 * Zero external dependencies. Inline SVG charts + pure Canvas 2D PNG export.
 */
(function () {
  "use strict";

  const PROJECT_ID = window.USAGEMETER_FIREBASE_PROJECT_ID || "usagemeter-social";
  const VALID_THEMES = ["daily_pulse", "weekly_flex", "model_clash", "efficiency_score"];
  const THEME_LABELS = {
    daily_pulse: "Daily Pulse",
    weekly_flex: "Weekly Flex",
    model_clash: "Model Clash",
    efficiency_score: "Efficiency Score"
  };

  const PROVIDERS = [
    { key: "claude", label: "Claude", short: "Claude", cssClass: "claude" },
    { key: "chatgpt", label: "ChatGPT", short: "ChatGPT", cssClass: "chatgpt" },
    { key: "antigravity", label: "AGY", short: "AGY", cssClass: "agy" }
  ];

  // Built-in preview payloads for ?demo=<theme> and root preview mode
  const DEMO_PAYLOADS = {
    daily_pulse: {
      schemaVersion: 1,
      theme: "daily_pulse",
      displayName: "Alex Rivera",
      createdAt: "2026-12-22T18:30:00Z",
      periodLabel: "Today · Dec 22",
      totalTokens: 94200000,
      todayTokens: 14800000,
      cacheHitPercent: 81,
      efficiencyScore: 88,
      activeDays: 14,
      sessions: 9,
      providers: { claude: 78, chatgpt: 46, antigravity: 62 },
      topModels: [
        { name: "claude-sonnet-4-5", provider: "claude", tokens: 8200000, sharePercent: 55, cacheHitPercent: 84 },
        { name: "gemini-2.5-pro", provider: "antigravity", tokens: 4100000, sharePercent: 28, cacheHitPercent: 79 },
        { name: "gpt-5-codex", provider: "chatgpt", tokens: 2500000, sharePercent: 17, cacheHitPercent: 72 }
      ],
      insightHighlight: "Prompt caching carried 81% of today's context volume, keeping latency crisp across 9 coding sessions.",
      dailySparkline: [4200000, 6800000, 5100000, 8900000, 7400000, 3200000, 2900000, 9600000, 11200000, 8400000, 12600000, 6900000, 9800000, 14800000]
    },
    weekly_flex: {
      schemaVersion: 1,
      theme: "weekly_flex",
      displayName: "Maya Chen",
      createdAt: "2026-12-22T19:00:00Z",
      periodLabel: "Dec 16 - Dec 22",
      totalTokens: 128400000,
      todayTokens: 19200000,
      cacheHitPercent: 84,
      efficiencyScore: 91,
      activeDays: 7,
      sessions: 46,
      providers: { claude: 54, chatgpt: 26, antigravity: 20 },
      topModels: [
        { name: "claude-opus-4-1", provider: "claude", tokens: 46200000, sharePercent: 36, cacheHitPercent: 86 },
        { name: "claude-sonnet-4-5", provider: "claude", tokens: 23100000, sharePercent: 18, cacheHitPercent: 85 },
        { name: "gpt-5-codex", provider: "chatgpt", tokens: 33400000, sharePercent: 26, cacheHitPercent: 79 },
        { name: "gemini-2.5-pro", provider: "antigravity", tokens: 25700000, sharePercent: 20, cacheHitPercent: 81 }
      ],
      insightHighlight: "Seven straight days shipped with a 19.2M peak today and 84% cache reuse across all active repos.",
      dailySparkline: [11200000, 14500000, 9800000, 16200000, 12900000, 7400000, 8800000, 15100000, 17400000, 13800000, 18100000, 12200000, 16700000, 19200000]
    },
    model_clash: {
      schemaVersion: 1,
      theme: "model_clash",
      displayName: "Samir Patel",
      createdAt: "2026-12-22T20:10:00Z",
      periodLabel: "Last 14 Days",
      totalTokens: 164900000,
      todayTokens: 12400000,
      cacheHitPercent: 77,
      efficiencyScore: 84,
      activeDays: 12,
      sessions: 58,
      providers: { claude: 48, chatgpt: 29, antigravity: 23 },
      topModels: [
        { name: "claude-sonnet-4-5", provider: "claude", tokens: 56000000, sharePercent: 34, cacheHitPercent: 83 },
        { name: "gpt-5-codex", provider: "chatgpt", tokens: 47800000, sharePercent: 29, cacheHitPercent: 74 },
        { name: "gemini-2.5-pro", provider: "antigravity", tokens: 37900000, sharePercent: 23, cacheHitPercent: 78 },
        { name: "claude-opus-4-1", provider: "claude", tokens: 23200000, sharePercent: 14, cacheHitPercent: 71 }
      ],
      insightHighlight: "Claude led total share at 48% while ChatGPT and AGY handled rapid iteration and parallel review passes.",
      dailySparkline: [8400000, 10200000, 13100000, 11800000, 14200000, 6100000, 7900000, 12500000, 15900000, 14400000, 13700000, 11200000, 13100000, 12400000]
    },
    efficiency_score: {
      schemaVersion: 1,
      theme: "efficiency_score",
      displayName: "Jordan Kim",
      createdAt: "2026-12-22T21:05:00Z",
      periodLabel: "30-Day Index",
      totalTokens: 218500000,
      todayTokens: 9600000,
      cacheHitPercent: 91,
      efficiencyScore: 93,
      activeDays: 24,
      sessions: 82,
      providers: { claude: 86, chatgpt: 72, antigravity: 89 },
      topModels: [
        { name: "claude-sonnet-4-5", provider: "claude", tokens: 112000000, sharePercent: 51, cacheHitPercent: 93 },
        { name: "gemini-2.5-pro", provider: "antigravity", tokens: 68500000, sharePercent: 31, cacheHitPercent: 90 },
        { name: "gpt-5-codex", provider: "chatgpt", tokens: 38000000, sharePercent: 18, cacheHitPercent: 86 }
      ],
      insightHighlight: "Elite cache discipline: 91% of tokens reused warm context with focused 2.7M-token sessions.",
      dailySparkline: [6200000, 8100000, 7900000, 9400000, 8800000, 4100000, 5200000, 9100000, 8600000, 10200000, 7400000, 8900000, 9300000, 9600000]
    }
  };

  // DOM References
  const els = {
    demoPill: document.getElementById("demo-pill"),
    appearanceToggle: document.getElementById("appearance-toggle"),
    themeSwitcher: document.getElementById("theme-switcher"),
    loadingState: document.getElementById("loading-state"),
    errorState: document.getElementById("error-state"),
    errorTitle: document.getElementById("error-title"),
    errorMessage: document.getElementById("error-message"),
    retryBtn: document.getElementById("retry-btn"),
    shareCard: document.getElementById("share-card"),
    actionBar: document.getElementById("action-bar"),
    copyBtn: document.getElementById("copy-link-btn"),
    copyLabel: document.getElementById("copy-link-label"),
    downloadBtn: document.getElementById("download-png-btn"),
    downloadLabel: document.getElementById("download-png-label"),
    toast: document.getElementById("toast")
  };

  const state = {
    isDemo: false,
    shareId: null,
    data: null,
    toastTimer: null,
    copyTimer: null
  };

  // ---------- Utility helpers ----------

  function escapeHtml(value) {
    return String(value ?? "")
      .replace(/&/g, "&amp;")
      .replace(/</g, "&lt;")
      .replace(/>/g, "&gt;")
      .replace(/"/g, "&quot;")
      .replace(/'/g, "&#39;");
  }

  function clamp(num, min, max) {
    const n = Number(num);
    if (!Number.isFinite(n)) return min;
    return Math.min(max, Math.max(min, n));
  }

  function safeInt(val, fallback = 0) {
    const n = Number(val);
    return Number.isFinite(n) ? Math.max(0, Math.round(n)) : fallback;
  }

  function formatTokens(count) {
    const n = Math.max(0, Number(count) || 0);
    if (n >= 1_000_000_000) return `${(n / 1_000_000_000).toFixed(2).replace(/\.00$/, "")}B`;
    if (n >= 1_000_000) {
      const m = n / 1_000_000;
      return m >= 100 ? `${Math.round(m)}M` : `${m.toFixed(1).replace(/\.0$/, "")}M`;
    }
    if (n >= 1_000) return `${(n / 1_000).toFixed(n >= 100_000 ? 0 : 1).replace(/\.0$/, "")}K`;
    return `${Math.round(n)}`;
  }

  function normalizeProviderKey(raw) {
    const s = String(raw || "").trim().toLowerCase();
    if (s.includes("claude") || s.includes("anthropic")) return "claude";
    if (s.includes("chatgpt") || s.includes("openai") || s.includes("codex") || s.includes("gpt")) return "chatgpt";
    if (s.includes("antigravity") || s === "agy" || s.includes("gemini")) return "antigravity";
    return "claude";
  }

  function providerMeta(key) {
    const normalized = normalizeProviderKey(key);
    return PROVIDERS.find((p) => p.key === normalized) || PROVIDERS[0];
  }

  function initials(name) {
    const clean = String(name || "UM").trim();
    const parts = clean.split(/\s+/).filter(Boolean);
    if (parts.length >= 2) return (parts[0][0] + parts[1][0]).toUpperCase();
    return clean.slice(0, 2).toUpperCase() || "UM";
  }

  function getScoreTier(score) {
    const s = clamp(score, 0, 100);
    if (s >= 90) return { label: "Elite", colorVar: "var(--tier-elite)", key: "elite" };
    if (s >= 75) return { label: "High", colorVar: "var(--tier-high)", key: "high" };
    if (s >= 55) return { label: "Balanced", colorVar: "var(--tier-balanced)", key: "balanced" };
    return { label: "Warming Up", colorVar: "var(--tier-warm)", key: "warm" };
  }

  function getActiveColorMode() {
    const explicit = document.documentElement.getAttribute("data-color-mode");
    if (explicit === "light" || explicit === "dark") return explicit;
    return window.matchMedia && window.matchMedia("(prefers-color-scheme: light)").matches ? "light" : "dark";
  }

  function getPalette(mode) {
    if (mode === "light") {
      return {
        mode: "light",
        canvas: "#F3F4F8",
        card: "#FFFFFF",
        cardStroke: "rgba(15, 23, 42, 0.11)",
        inset: "rgba(15, 23, 42, 0.036)",
        insetStroke: "rgba(15, 23, 42, 0.09)",
        track: "rgba(15, 23, 42, 0.09)",
        grid: "rgba(15, 23, 42, 0.08)",
        textPrimary: "#0F1117",
        textSecondary: "#475061",
        textMuted: "#667085",
        accent: "#6D28D9",
        dataTop: "#C026D3",
        dataBottom: "#86198F",
        claude: "#86198F",
        chatgpt: "#0D9488",
        agy: "#2563EB",
        claudeGlow: "rgba(168, 85, 247, 0.13)",
        chatgptGlow: "rgba(16, 185, 129, 0.12)",
        agyGlow: "rgba(59, 130, 246, 0.12)",
        tierElite: "#0D9488",
        tierHigh: "#6D28D9",
        tierBalanced: "#2563EB",
        tierWarm: "#B45309",
        sheen: "rgba(255, 255, 255, 0.9)"
      };
    }
    return {
      mode: "dark",
      canvas: "#08090D",
      card: "#11121A",
      cardStroke: "rgba(255, 255, 255, 0.10)",
      inset: "rgba(255, 255, 255, 0.045)",
      insetStroke: "rgba(255, 255, 255, 0.09)",
      track: "rgba(255, 255, 255, 0.09)",
      grid: "rgba(255, 255, 255, 0.065)",
      textPrimary: "#F5F5F7",
      textSecondary: "#A4A9B6",
      textMuted: "#767C8A",
      accent: "#A78BFA",
      dataTop: "#F0A8F5",
      dataBottom: "#A855F7",
      claude: "#A855F7",
      chatgpt: "#10B981",
      agy: "#3B82F6",
      claudeGlow: "rgba(168, 85, 247, 0.24)",
      chatgptGlow: "rgba(16, 185, 129, 0.20)",
      agyGlow: "rgba(59, 130, 246, 0.22)",
      tierElite: "#10B981",
      tierHigh: "#A855F7",
      tierBalanced: "#3B82F6",
      tierWarm: "#F59E0B",
      sheen: "rgba(255, 255, 255, 0.14)"
    };
  }

  function showToast(message) {
    els.toast.textContent = message;
    els.toast.hidden = false;
    clearTimeout(state.toastTimer);
    state.toastTimer = setTimeout(() => {
      els.toast.hidden = true;
    }, 2200);
  }

  // ---------- Firestore REST API Parser ----------

  function parseFirestoreValue(valueObj) {
    if (!valueObj || typeof valueObj !== "object") return null;
    if ("stringValue" in valueObj) return String(valueObj.stringValue);
    if ("integerValue" in valueObj) return parseInt(valueObj.integerValue, 10);
    if ("doubleValue" in valueObj) return Number(valueObj.doubleValue);
    if ("booleanValue" in valueObj) return Boolean(valueObj.booleanValue);
    if ("nullValue" in valueObj) return null;
    if ("timestampValue" in valueObj) return String(valueObj.timestampValue);
    if ("arrayValue" in valueObj) {
      const values = valueObj.arrayValue && Array.isArray(valueObj.arrayValue.values)
        ? valueObj.arrayValue.values
        : [];
      return values.map(parseFirestoreValue);
    }
    if ("mapValue" in valueObj) {
      const fields = valueObj.mapValue && valueObj.mapValue.fields ? valueObj.mapValue.fields : {};
      const out = {};
      for (const [k, v] of Object.entries(fields)) {
        out[k] = parseFirestoreValue(v);
      }
      return out;
    }
    return null;
  }

  function parseFirestoreDocument(doc) {
    if (!doc || typeof doc !== "object" || !doc.fields) {
      throw new Error("Invalid Firestore document payload.");
    }
    const raw = {};
    for (const [key, val] of Object.entries(doc.fields)) {
      raw[key] = parseFirestoreValue(val);
    }
    return normalizeShare(raw);
  }

  function normalizeShare(raw) {
    const theme = VALID_THEMES.includes(raw.theme) ? raw.theme : "daily_pulse";
    const providersRaw = raw.providers && typeof raw.providers === "object" ? raw.providers : {};
    const providers = {
      claude: clamp(providersRaw.claude ?? 0, 0, 100),
      chatgpt: clamp(providersRaw.chatgpt ?? 0, 0, 100),
      antigravity: clamp(providersRaw.antigravity ?? providersRaw.agy ?? 0, 0, 100)
    };

    const topModelsRaw = Array.isArray(raw.topModels) ? raw.topModels : [];
    const topModels = topModelsRaw.slice(0, 5).map((m) => ({
      name: String((m && m.name) || "Unknown model"),
      provider: normalizeProviderKey(m && m.provider),
      tokens: safeInt(m && m.tokens, 0),
      sharePercent: clamp((m && m.sharePercent) ?? 0, 0, 100),
      cacheHitPercent: clamp((m && m.cacheHitPercent) ?? 0, 0, 100)
    }));

    const sparkRaw = Array.isArray(raw.dailySparkline) ? raw.dailySparkline : [];
    const dailySparkline = sparkRaw.slice(-14).map((v) => safeInt(v, 0));

    return {
      schemaVersion: safeInt(raw.schemaVersion, 1),
      theme,
      displayName: String(raw.displayName || "UsageMeter User").slice(0, 80),
      createdAt: String(raw.createdAt || ""),
      periodLabel: String(raw.periodLabel || "Recent Activity").slice(0, 60),
      totalTokens: safeInt(raw.totalTokens, 0),
      todayTokens: safeInt(raw.todayTokens, 0),
      cacheHitPercent: clamp(raw.cacheHitPercent ?? 0, 0, 100),
      efficiencyScore: clamp(raw.efficiencyScore ?? 0, 0, 100),
      activeDays: safeInt(raw.activeDays, 0),
      sessions: safeInt(raw.sessions, 0),
      providers,
      topModels,
      insightHighlight: String(raw.insightHighlight || "").slice(0, 260),
      dailySparkline
    };
  }

  // Computes proportional shares for stacked bar (sums to 100%)
  function getProviderMix(providers) {
    const entries = PROVIDERS.map((p) => ({
      ...p,
      raw: Math.max(0, Number(providers[p.key]) || 0)
    }));
    const sum = entries.reduce((acc, e) => acc + e.raw, 0);
    if (sum <= 0) {
      return entries.map((e, i) => ({ ...e, share: i === 0 ? 100 : 0 }));
    }
    return entries.map((e) => ({ ...e, share: Math.round((e.raw / sum) * 100) }));
  }

  // ---------- Inline SVG Chart Generators ----------

  function degToRad(deg) {
    return (deg * Math.PI) / 180;
  }

  function polarPoint(cx, cy, r, mathDeg) {
    const rad = degToRad(mathDeg);
    return {
      x: cx + r * Math.cos(rad),
      y: cy - r * Math.sin(rad)
    };
  }

  function svgArcPath(cx, cy, r, startDeg, endDeg) {
    const start = polarPoint(cx, cy, r, startDeg);
    const end = polarPoint(cx, cy, r, endDeg);
    const delta = Math.abs(startDeg - endDeg);
    const largeArc = delta > 180 ? 1 : 0;
    const sweep = startDeg > endDeg ? 1 : 0;
    return `M ${start.x.toFixed(2)} ${start.y.toFixed(2)} A ${r} ${r} 0 ${largeArc} ${sweep} ${end.x.toFixed(2)} ${end.y.toFixed(2)}`;
  }

  // Mirrors UsageMeterKit GaugeGeometry.segmentSpans(count: 3, gapDegrees: 22)
  function getSegmentSpans(count, gapDegrees) {
    const slot = 360 / count;
    const arc = Math.max(1, slot - gapDegrees);
    const halfGap = gapDegrees / 2;
    const spans = [];
    for (let i = 0; i < count; i++) {
      const startDeg = 90 - i * slot - halfGap;
      spans.push({ startDeg, endDeg: startDeg - arc });
    }
    return spans;
  }

  function buildProviderRingSVG(providers, options = {}) {
    const size = options.size || 150;
    const cx = size / 2;
    const cy = size / 2;
    const r = size * 0.39;
    const strokeWidth = options.strokeWidth || size * 0.088;
    const spans = getSegmentSpans(3, 22);
    const colorMap = {
      claude: "var(--claude)",
      chatgpt: "var(--chatgpt)",
      antigravity: "var(--agy)"
    };

    const tracks = [];
    const fills = [];
    const summaryParts = [];

    PROVIDERS.forEach((p, idx) => {
      const span = spans[idx];
      const pct = clamp(providers[p.key] ?? 0, 0, 100);
      summaryParts.push(`${p.label} ${pct}%`);
      tracks.push(
        `<path d="${svgArcPath(cx, cy, r, span.startDeg, span.endDeg)}" fill="none" stroke="var(--track)" stroke-width="${strokeWidth.toFixed(1)}" stroke-linecap="round"/>`
      );
      if (pct > 0) {
        const filledEnd = span.startDeg + (span.endDeg - span.startDeg) * (pct / 100);
        fills.push(
          `<path d="${svgArcPath(cx, cy, r, span.startDeg, filledEnd)}" fill="none" stroke="${colorMap[p.key]}" stroke-width="${strokeWidth.toFixed(1)}" stroke-linecap="round"/>`
        );
      }
    });

    const centerContent = options.compact
      ? `<text x="${cx}" y="${cy + 1}" text-anchor="middle" fill="var(--text-primary)" font-family="var(--font-mono)" font-size="14" font-weight="720">${escapeHtml(options.centerValue || "")}</text>
         <text x="${cx}" y="${cy + 13}" text-anchor="middle" fill="var(--text-muted)" font-size="6.8" font-weight="650" letter-spacing="0.08em">${escapeHtml(options.centerLabel || "SESS")}</text>`
      : `<text x="${cx}" y="${cy - 1}" text-anchor="middle" fill="var(--text-primary)" font-family="var(--font-mono)" font-size="${Math.round(size * 0.165)}" font-weight="720" letter-spacing="-0.03em">${escapeHtml(options.centerValue || "")}</text>
         <text x="${cx}" y="${cy + 16}" text-anchor="middle" fill="var(--text-muted)" font-size="${Math.round(size * 0.068)}" font-weight="600" letter-spacing="0.08em">${escapeHtml(options.centerLabel || "TOTAL")}</text>`;

    return `
      <svg class="${options.className || "provider-ring-svg"}" viewBox="0 0 ${size} ${size}" role="img" aria-label="Provider ring chart: ${escapeHtml(summaryParts.join(", "))}">
        ${tracks.join("")}
        ${fills.join("")}
        ${centerContent}
      </svg>
    `;
  }

  function buildSparklineSVG(values, options = {}) {
    const series = values.length > 0 ? values.slice(-14) : [0];
    const width = 620;
    const height = options.height || 108;
    const padTop = options.showPeakBadge ? 30 : 10;
    const padBottom = 18;
    const plotH = height - padTop - padBottom;
    const maxVal = Math.max(...series, 1);
    const peakIndex = series.indexOf(Math.max(...series));
    const count = series.length;
    const gap = count > 10 ? 8 : 10;
    const barW = Math.max(8, (width - gap * (count - 1)) / count);
    const gradId = options.gradId || "um-spark-grad";
    const peakGradId = `${gradId}-peak`;

    const bars = series.map((val, idx) => {
      const x = idx * (barW + gap);
      const ratio = val > 0 ? val / maxVal : 0;
      const barH = val > 0 ? Math.max(6, ratio * plotH) : 3;
      const y = padTop + plotH - barH;
      const rx = Math.min(barW / 2, 7);
      const isLast = idx === count - 1;
      const isPeak = idx === peakIndex && val > 0;
      const fill = isLast
        ? `url(#${peakGradId})`
        : isPeak
          ? `url(#${gradId})`
          : val > 0
            ? "var(--claude-soft)"
            : "var(--track)";
      const stroke = isLast || isPeak ? "none" : val > 0 ? "var(--claude)" : "none";
      const strokeOpacity = isLast || isPeak ? 0 : 0.35;

      let badge = "";
      if (options.showPeakBadge && isPeak) {
        const label = formatTokens(val);
        const pillW = Math.max(46, label.length * 8 + 16);
        const pillX = clamp(x + barW / 2 - pillW / 2, 0, width - pillW);
        badge = `
          <g>
            <rect x="${pillX.toFixed(1)}" y="1" width="${pillW}" height="18" rx="9" fill="var(--claude-soft)" stroke="var(--claude)" stroke-opacity="0.35" stroke-width="1"/>
            <text x="${(pillX + pillW / 2).toFixed(1)}" y="13.5" text-anchor="middle" fill="var(--text-primary)" font-family="var(--font-mono)" font-size="10" font-weight="680">${escapeHtml(label)}</text>
          </g>
        `;
      }

      return `${badge}<rect x="${x.toFixed(1)}" y="${y.toFixed(1)}" width="${barW.toFixed(1)}" height="${barH.toFixed(1)}" rx="${rx.toFixed(1)}" fill="${fill}" stroke="${stroke}" stroke-opacity="${strokeOpacity}" stroke-width="1"/>`;
    });

    const baseY = padTop + plotH + 1;
    const midY = padTop + plotH * 0.5;
    const aria = `14-day token sparkline, peak ${formatTokens(Math.max(...series))}, latest ${formatTokens(series[series.length - 1])}`;

    return `
      <svg class="sparkline-svg" viewBox="0 0 ${width} ${height}" role="img" aria-label="${escapeHtml(aria)}">
        <defs>
          <linearGradient id="${gradId}" x1="0" y1="0" x2="0" y2="1">
            <stop offset="0%" stop-color="var(--claude)" stop-opacity="0.92"/>
            <stop offset="100%" stop-color="var(--claude)" stop-opacity="0.45"/>
          </linearGradient>
          <linearGradient id="${peakGradId}" x1="0" y1="0" x2="0" y2="1">
            <stop offset="0%" stop-color="var(--data-ink-top)"/>
            <stop offset="100%" stop-color="var(--data-ink-bottom)"/>
          </linearGradient>
        </defs>
        <line x1="0" y1="${midY.toFixed(1)}" x2="${width}" y2="${midY.toFixed(1)}" stroke="var(--grid-line)" stroke-width="1" stroke-dasharray="3 4"/>
        <line x1="0" y1="${baseY.toFixed(1)}" x2="${width}" y2="${baseY.toFixed(1)}" stroke="var(--border-hairline)" stroke-width="1"/>
        ${bars.join("")}
        <text x="0" y="${height - 2}" fill="var(--text-muted)" font-size="10.5" font-weight="560">${count}d ago</text>
        <text x="${width}" y="${height - 2}" text-anchor="end" fill="var(--text-secondary)" font-size="10.5" font-weight="620">Today</text>
      </svg>
    `;
  }

  function buildEfficiencyGaugeSVG(score) {
    const val = clamp(score, 0, 100);
    const tier = getScoreTier(val);
    const w = 260;
    const h = 212;
    const cx = 130;
    const cy = 126;
    const r = 92;
    const startDeg = 210;
    const endDeg = -30;
    const sweep = 240;
    const fillEndDeg = startDeg - sweep * (val / 100);

    // Calibrated tick marks inside perimeter
    const ticks = [];
    const tickCount = 32;
    for (let i = 0; i <= tickCount; i++) {
      const a = startDeg - (sweep * i) / tickCount;
      const major = i % 8 === 0;
      const p1 = polarPoint(cx, cy, r - 17, a);
      const p2 = polarPoint(cx, cy, r - (major ? 25 : 21), a);
      const lit = (i / tickCount) * 100 <= val;
      ticks.push(
        `<line x1="${p1.x.toFixed(1)}" y1="${p1.y.toFixed(1)}" x2="${p2.x.toFixed(1)}" y2="${p2.y.toFixed(1)}" stroke="${lit ? tier.colorVar : "var(--grid-line)"}" stroke-opacity="${lit ? (major ? "0.9" : "0.52") : "0.9"}" stroke-width="${major ? "2" : "1.2"}" stroke-linecap="round"/>`
      );
    }

    const activeArc = val > 0
      ? `<path d="${svgArcPath(cx, cy, r, startDeg, fillEndDeg)}" fill="none" stroke="${tier.colorVar}" stroke-width="15" stroke-linecap="round"/>`
      : "";

    return `
      <svg class="ef-gauge-svg" viewBox="0 0 ${w} ${h}" role="img" aria-label="Efficiency score ${val} out of 100, ${tier.label}">
        <path d="${svgArcPath(cx, cy, r, startDeg, endDeg)}" fill="none" stroke="var(--track)" stroke-width="15" stroke-linecap="round"/>
        ${ticks.join("")}
        ${activeArc}
        <text x="${cx}" y="${cy + 10}" text-anchor="middle" fill="var(--text-primary)" font-family="var(--font-mono)" font-size="56" font-weight="760" letter-spacing="-0.04em">${val}</text>
        <text x="${cx}" y="${cy + 34}" text-anchor="middle" fill="var(--text-muted)" font-family="var(--font-mono)" font-size="13" font-weight="600">/ 100</text>
        <text x="${cx}" y="${h - 10}" text-anchor="middle" fill="${tier.colorVar}" font-size="11" font-weight="700" letter-spacing="0.12em">EFFICIENCY SCORE</text>
      </svg>
    `;
  }

  function sparkleGlyph() {
    return `<svg class="insight-glyph" viewBox="0 0 24 24" width="15" height="15" fill="none" stroke="currentColor" stroke-width="1.9" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><path d="M12 3l1.8 5.2L19 10l-5.2 1.8L12 17l-1.8-5.2L5 10l5.2-1.8L12 3z"/></svg>`;
  }

  function renderInsight(text) {
    if (!text) return "";
    return `
      <div class="insight-box">
        ${sparkleGlyph()}
        <span>${escapeHtml(text)}</span>
      </div>
    `;
  }

  function renderHeader(data, badgeText, rightOverride) {
    const badge = rightOverride || `
      <span class="theme-badge">
        <span class="theme-badge-dot" aria-hidden="true"></span>
        ${escapeHtml(badgeText)}
      </span>
    `;
    return `
      <header class="card-header">
        <div class="identity-cluster">
          <div class="avatar-monogram" aria-hidden="true">${escapeHtml(initials(data.displayName))}</div>
          <div class="identity-meta">
            <h1 class="display-name">${escapeHtml(data.displayName)}</h1>
            <div class="period-label">${escapeHtml(data.periodLabel)}</div>
          </div>
        </div>
        ${badge}
      </header>
    `;
  }

  // ---------- Theme Renderers (HTML + Inline SVG) ----------

  function renderDailyPulse(data) {
    const topChips = data.topModels.slice(0, 2).map((m) => {
      const p = providerMeta(m.provider);
      return `
        <span class="micro-chip">
          <span class="dot bg-${p.cssClass}" aria-hidden="true"></span>
          <span class="chip-name">${escapeHtml(m.name)}</span>
          <span class="mono">${escapeHtml(formatTokens(m.tokens))}</span>
        </span>
      `;
    }).join("");

    const ringLegend = PROVIDERS.map((p) => {
      const pct = clamp(data.providers[p.key] ?? 0, 0, 100);
      return `
        <span class="ring-legend-item">
          <span class="ring-legend-name"><span class="dot bg-${p.cssClass}" aria-hidden="true"></span>${p.short}</span>
          <span class="mono">${pct}%</span>
        </span>
      `;
    }).join("");

    const peakVal = data.dailySparkline.length ? Math.max(...data.dailySparkline) : 0;

    return `
      ${renderHeader(data, "Daily Pulse")}
      <section class="dp-hero-grid">
        <div>
          <div class="dp-metric-eyebrow">Tokens Today</div>
          <p class="dp-hero-value">${escapeHtml(formatTokens(data.todayTokens))}</p>
          <div class="dp-hero-sub">${escapeHtml(formatTokens(data.totalTokens))} total tracked in period</div>
          <div class="dp-stat-pills">
            <span class="stat-pill"><strong>${data.activeDays}d</strong> active</span>
            <span class="stat-pill"><strong>${data.sessions}</strong> sessions</span>
            <span class="stat-pill"><strong>${data.cacheHitPercent}%</strong> cache</span>
          </div>
        </div>
        <div class="ring-panel">
          ${buildProviderRingSVG(data.providers, {
            size: 150,
            centerValue: `${data.efficiencyScore}`,
            centerLabel: "SCORE"
          })}
          <div class="ring-legend-inline">${ringLegend}</div>
        </div>
      </section>

      <section class="sparkline-section">
        <div class="section-head">
          <span class="kicker">14-Day Cadence</span>
          <span class="section-meta">Peak ${escapeHtml(formatTokens(peakVal))}</span>
        </div>
        ${buildSparklineSVG(data.dailySparkline, { height: 102, gradId: "dp-spark" })}
      </section>

      <section class="dp-footer-stack">
        ${renderInsight(data.insightHighlight)}
        ${topChips ? `<div class="chip-row">${topChips}</div>` : ""}
      </section>
    `;
  }

  function renderWeeklyFlex(data) {
    const mix = getProviderMix(data.providers);
    const stackedSegs = mix.filter((m) => m.share > 0).map((m) =>
      `<div class="stacked-seg bg-${m.cssClass}" style="width:${m.share}%" title="${escapeHtml(m.label)}: ${m.share}%"></div>`
    ).join("");

    const legend = mix.map((m) => `
      <span class="provider-legend-chip">
        <span class="dot bg-${m.cssClass}" aria-hidden="true"></span>
        <span>${m.label}</span>
        <strong>${m.share}%</strong>
      </span>
    `).join("");

    const avgPerDay = data.activeDays > 0 ? Math.round(data.totalTokens / data.activeDays) : data.totalTokens;

    return `
      <header class="wf-masthead">
        <span class="kicker wf-kicker">Weekly Flex · ${escapeHtml(data.periodLabel)}</span>
        <span class="wf-identity">
          <span class="dot bg-claude" aria-hidden="true"></span>
          ${escapeHtml(data.displayName)}
        </span>
      </header>

      <section class="wf-hero">
        <div class="wf-hero-caption">Total Tokens Processed</div>
        <p class="wf-monumental">${escapeHtml(formatTokens(data.totalTokens))}</p>
        <div class="wf-hero-delta">
          <span class="wf-delta-pill">+${escapeHtml(formatTokens(data.todayTokens))} today</span>
          <span>Avg ${escapeHtml(formatTokens(avgPerDay))} / active day</span>
        </div>
      </section>

      <section class="kpi-hairline-strip">
        <div class="kpi-cell">
          <span class="kpi-num">${data.activeDays}</span>
          <span class="kpi-label">Active Days</span>
        </div>
        <div class="kpi-cell">
          <span class="kpi-num">${data.sessions}</span>
          <span class="kpi-label">Sessions</span>
        </div>
        <div class="kpi-cell">
          <span class="kpi-num">${data.cacheHitPercent}%</span>
          <span class="kpi-label">Cache Hit</span>
        </div>
      </section>

      <section class="wf-chart-wrap">
        <div class="section-head">
          <span class="kicker">14-Day Momentum</span>
          <span class="section-meta">Score ${data.efficiencyScore}/100</span>
        </div>
        ${buildSparklineSVG(data.dailySparkline, { height: 138, showPeakBadge: true, gradId: "wf-spark" })}
      </section>

      <section class="wf-provider-bar-wrap">
        <div class="stacked-bar" role="img" aria-label="Provider split: ${mix.map((m) => `${m.label} ${m.share}%`).join(", ")}">
          ${stackedSegs}
        </div>
        <div class="provider-legend-row">${legend}</div>
      </section>

      ${renderInsight(data.insightHighlight)}
    `;
  }

  function renderModelClash(data) {
    const mix = getProviderMix(data.providers);
    const arenaSegs = mix.filter((m) => m.share > 0).map((m) => `
      <div class="stacked-seg bg-${m.cssClass}" style="width:${m.share}%">
        ${m.share >= 14 ? `${m.share}%` : ""}
      </div>
    `).join("");

    const legendCards = mix.map((m) => `
      <div class="mc-provider-card">
        <span class="mc-provider-top">
          <span class="dot bg-${m.cssClass}" aria-hidden="true"></span>
          <span>${m.label}</span>
        </span>
        <span class="mc-provider-pct">${m.share}%</span>
      </div>
    `).join("");

    const maxModelShare = Math.max(...data.topModels.map((m) => m.sharePercent || 0), 1);
    const rows = data.topModels.map((m, idx) => {
      const p = providerMeta(m.provider);
      const widthPct = Math.max(6, Math.round((m.sharePercent / maxModelShare) * 100));
      const cachePct = clamp(m.cacheHitPercent, 0, 100);
      return `
        <div class="model-row">
          <div class="model-row-head">
            <div class="model-row-left">
              <span class="model-rank">${String(idx + 1).padStart(2, "0")}</span>
              <span class="dot bg-${p.cssClass}" aria-hidden="true"></span>
              <span class="model-name">${escapeHtml(m.name)}</span>
              <span class="model-provider-tag">${p.short}</span>
            </div>
            <div class="model-row-stats">
              <span class="model-tokens">${escapeHtml(formatTokens(m.tokens))}</span>
              <span class="model-share">${m.sharePercent}%</span>
              <span class="model-cache-badge">${cachePct}% cache</span>
            </div>
          </div>
          <div class="model-track" role="img" aria-label="${escapeHtml(m.name)}: ${m.sharePercent}% share, ${cachePct}% cache hit">
            <div class="model-fill bg-${p.cssClass}" style="width:${widthPct}%">
              <div class="model-cache-inner" style="width:${cachePct}%"></div>
            </div>
          </div>
        </div>
      `;
    }).join("");

    return `
      ${renderHeader(data, "Model Clash")}

      <section class="mc-arena-block">
        <div class="section-head">
          <span class="kicker">Provider Share Arena</span>
          <span class="section-meta">${escapeHtml(formatTokens(data.totalTokens))} total</span>
        </div>
        <div class="stacked-bar arena" role="img" aria-label="Provider arena balance: ${mix.map((m) => `${m.label} ${m.share}%`).join(", ")}">
          ${arenaSegs}
        </div>
        <div class="mc-legend-grid">${legendCards}</div>
      </section>

      <section class="mc-leaderboard">
        <div class="section-head" style="margin-bottom:2px">
          <span class="kicker">Top Models</span>
          <span class="section-meta">Inner highlight = cache hit</span>
        </div>
        ${rows || `<div class="insight-box"><span>No model breakdown recorded for this snapshot.</span></div>`}
      </section>

      <div class="mc-foot-summary">
        <span>Today <strong>${escapeHtml(formatTokens(data.todayTokens))}</strong></span>
        <span>Sessions <strong>${data.sessions}</strong></span>
        <span>Cache Hit <strong>${data.cacheHitPercent}%</strong></span>
      </div>

      ${renderInsight(data.insightHighlight)}
    `;
  }

  function renderEfficiencyScore(data) {
    const tier = getScoreTier(data.efficiencyScore);
    const tierBadge = `<span class="tier-pill" style="color:${tier.colorVar}">${escapeHtml(tier.label)}</span>`;
    const tokensPerSession = Math.round(data.totalTokens / Math.max(1, data.sessions));
    const topModel = data.topModels[0];
    const topChip = topModel ? (() => {
      const p = providerMeta(topModel.provider);
      return `
        <div class="chip-row">
          <span class="micro-chip">
            <span class="dot bg-${p.cssClass}" aria-hidden="true"></span>
            <span>Top model:</span>
            <span class="chip-name">${escapeHtml(topModel.name)}</span>
            <span class="mono">${topModel.cacheHitPercent}% cache</span>
          </span>
        </div>
      `;
    })() : "";

    return `
      ${renderHeader(data, "Efficiency", tierBadge)}

      <section class="ef-gauge-stage">
        ${buildEfficiencyGaugeSVG(data.efficiencyScore)}
      </section>

      <section class="ef-triad">
        <div class="ef-metric-box">
          <span class="kicker">Cache Hit</span>
          <span class="ef-metric-val">${data.cacheHitPercent}%</span>
          <div class="mini-progress-track">
            <div class="mini-progress-fill" style="width:${data.cacheHitPercent}%"></div>
          </div>
        </div>
        <div class="ef-metric-box">
          <span class="kicker">Tokens / Session</span>
          <span class="ef-metric-val">${escapeHtml(formatTokens(tokensPerSession))}</span>
        </div>
        <div class="ef-metric-box">
          <span class="kicker">Active Days</span>
          <span class="ef-metric-val">${data.activeDays}d</span>
        </div>
      </section>

      <section class="ef-context-row">
        ${buildProviderRingSVG(data.providers, {
          size: 92,
          strokeWidth: 9.5,
          compact: true,
          className: "ef-mini-ring-svg",
          centerValue: `${data.sessions}`,
          centerLabel: "SESS"
        })}
        <div class="ef-context-right">
          ${renderInsight(data.insightHighlight)}
          ${topChip}
        </div>
      </section>
    `;
  }

  function renderShareCard(data) {
    state.data = data;
    const theme = VALID_THEMES.includes(data.theme) ? data.theme : "daily_pulse";
    document.body.setAttribute("data-active-theme", theme);
    els.shareCard.setAttribute("data-theme", theme);
    document.title = `${data.displayName} · ${THEME_LABELS[theme]} | UsageMeter`;

    let html = "";
    switch (theme) {
      case "weekly_flex":
        html = renderWeeklyFlex(data);
        break;
      case "model_clash":
        html = renderModelClash(data);
        break;
      case "efficiency_score":
        html = renderEfficiencyScore(data);
        break;
      case "daily_pulse":
      default:
        html = renderDailyPulse(data);
        break;
    }

    els.shareCard.classList.remove("card-enter");
    els.shareCard.innerHTML = html;
    // Trigger gentle entrance animation
    void els.shareCard.offsetWidth;
    els.shareCard.classList.add("card-enter");

    els.loadingState.hidden = true;
    els.errorState.hidden = true;
    els.shareCard.hidden = false;
    els.actionBar.hidden = false;

    // Update theme switcher pressed states if visible
    const buttons = els.themeSwitcher.querySelectorAll(".switcher-btn");
    buttons.forEach((btn) => {
      btn.setAttribute("aria-pressed", btn.dataset.themeChoice === theme ? "true" : "false");
    });
  }

  function showError(title, message) {
    els.loadingState.hidden = true;
    els.shareCard.hidden = true;
    els.actionBar.hidden = true;
    els.errorTitle.textContent = title;
    els.errorMessage.textContent = message;
    els.errorState.hidden = false;
  }

  function showLoading() {
    els.errorState.hidden = true;
    els.shareCard.hidden = true;
    els.actionBar.hidden = true;
    els.loadingState.hidden = false;
  }

  // ---------- Pure Canvas 2D PNG Export (1200 x 880, taint-free) ----------

  function drawRoundRect(ctx, x, y, w, h, r) {
    const radius = Math.min(r, w / 2, h / 2);
    ctx.beginPath();
    ctx.moveTo(x + radius, y);
    ctx.arcTo(x + w, y, x + w, y + h, radius);
    ctx.arcTo(x + w, y + h, x, y + h, radius);
    ctx.arcTo(x, y + h, x, y, radius);
    ctx.arcTo(x, y, x + w, y, radius);
    ctx.closePath();
  }

  function canvasArc(ctx, cx, cy, r, startMathDeg, endMathDeg) {
    ctx.beginPath();
    ctx.arc(cx, cy, r, -degToRad(startMathDeg), -degToRad(endMathDeg), false);
  }

  function wrapText(ctx, text, maxWidth, maxLines) {
    const words = String(text || "").split(/\s+/).filter(Boolean);
    const lines = [];
    let current = "";
    for (const word of words) {
      const test = current ? `${current} ${word}` : word;
      if (ctx.measureText(test).width > maxWidth && current) {
        lines.push(current);
        current = word;
        if (lines.length === maxLines) {
          lines[maxLines - 1] = lines[maxLines - 1].replace(/[.,;:\s]*$/, "") + "...";
          return lines;
        }
      } else {
        current = test;
      }
    }
    if (current) lines.push(current);
    return lines.slice(0, maxLines);
  }

  function drawBrandMark(ctx, x, y, size) {
    ctx.save();
    drawRoundRect(ctx, x, y, size, size, size * 0.25);
    const grad = ctx.createLinearGradient(x, y, x, y + size);
    grad.addColorStop(0, "#E8A6F0");
    grad.addColorStop(0.52, "#A855F7");
    grad.addColorStop(1, "#6B21A8");
    ctx.fillStyle = grad;
    ctx.fill();

    const cx = x + size * 0.5;
    const cy = y + size * 0.55;
    const r = size * 0.275;
    ctx.lineCap = "round";
    ctx.lineWidth = size * 0.09;

    ctx.strokeStyle = "rgba(255,255,255,0.3)";
    canvasArc(ctx, cx, cy, r, 210, -30);
    ctx.stroke();

    ctx.strokeStyle = "#FFFFFF";
    canvasArc(ctx, cx, cy, r, 210, 46.8);
    ctx.stroke();

    const tipRad = -degToRad(46.8);
    ctx.beginPath();
    ctx.moveTo(cx, cy);
    ctx.lineTo(cx + r * 0.68 * Math.cos(tipRad), cy + r * 0.68 * Math.sin(tipRad));
    ctx.lineWidth = size * 0.068;
    ctx.stroke();

    ctx.fillStyle = "#FFFFFF";
    ctx.beginPath();
    ctx.arc(cx, cy, size * 0.06, 0, Math.PI * 2);
    ctx.fill();
    ctx.fillStyle = "#A855F7";
    ctx.beginPath();
    ctx.arc(cx, cy, size * 0.024, 0, Math.PI * 2);
    ctx.fill();
    ctx.restore();
  }

  function drawCanvasProviderRing(ctx, cx, cy, r, lineW, providers, palette, centerVal, centerSub) {
    const spans = getSegmentSpans(3, 22);
    const colors = [palette.claude, palette.chatgpt, palette.agy];
    ctx.save();
    ctx.lineCap = "round";
    ctx.lineWidth = lineW;

    PROVIDERS.forEach((p, idx) => {
      const span = spans[idx];
      ctx.strokeStyle = palette.track;
      canvasArc(ctx, cx, cy, r, span.startDeg, span.endDeg);
      ctx.stroke();

      const pct = clamp(providers[p.key] ?? 0, 0, 100);
      if (pct > 0) {
        const end = span.startDeg + (span.endDeg - span.startDeg) * (pct / 100);
        ctx.strokeStyle = colors[idx];
        canvasArc(ctx, cx, cy, r, span.startDeg, end);
        ctx.stroke();
      }
    });

    ctx.textAlign = "center";
    ctx.textBaseline = "middle";
    ctx.fillStyle = palette.textPrimary;
    ctx.font = `700 ${Math.round(r * 0.56)}px ui-monospace, "SF Mono", Menlo, monospace`;
    ctx.fillText(centerVal, cx, centerSub ? cy - 8 : cy);
    if (centerSub) {
      ctx.fillStyle = palette.textMuted;
      ctx.font = `650 ${Math.round(r * 0.19)}px -apple-system, BlinkMacSystemFont, "SF Pro Display", sans-serif`;
      ctx.fillText(centerSub, cx, cy + r * 0.34);
    }
    ctx.restore();
  }

  function drawCanvasSparkline(ctx, x, y, w, h, series, palette, showPeak) {
    const vals = series.length > 0 ? series.slice(-14) : [0];
    const maxVal = Math.max(...vals, 1);
    const peakIdx = vals.indexOf(Math.max(...vals));
    const padTop = showPeak ? 28 : 8;
    const padBottom = 22;
    const plotH = h - padTop - padBottom;
    const gap = 12;
    const barW = Math.max(10, (w - gap * (vals.length - 1)) / vals.length);

    ctx.save();
    // Midline + baseline
    ctx.strokeStyle = palette.grid;
    ctx.lineWidth = 1;
    ctx.setLineDash([4, 6]);
    ctx.beginPath();
    ctx.moveTo(x, y + padTop + plotH * 0.5);
    ctx.lineTo(x + w, y + padTop + plotH * 0.5);
    ctx.stroke();
    ctx.setLineDash([]);

    ctx.strokeStyle = palette.insetStroke;
    ctx.beginPath();
    ctx.moveTo(x, y + padTop + plotH + 1);
    ctx.lineTo(x + w, y + padTop + plotH + 1);
    ctx.stroke();

    vals.forEach((v, idx) => {
      const bx = x + idx * (barW + gap);
      const bh = v > 0 ? Math.max(8, (v / maxVal) * plotH) : 4;
      const by = y + padTop + plotH - bh;
      const isLast = idx === vals.length - 1;
      const isPeak = idx === peakIdx && v > 0;

      if (isLast) {
        const g = ctx.createLinearGradient(bx, by, bx, by + bh);
        g.addColorStop(0, palette.dataTop);
        g.addColorStop(1, palette.dataBottom);
        ctx.fillStyle = g;
      } else if (isPeak) {
        ctx.fillStyle = palette.claude;
      } else if (v > 0) {
        ctx.fillStyle = palette.mode === "dark" ? "rgba(168,85,247,0.34)" : "rgba(134,25,143,0.22)";
      } else {
        ctx.fillStyle = palette.track;
      }

      drawRoundRect(ctx, bx, by, barW, bh, Math.min(8, barW / 2));
      ctx.fill();

      if (showPeak && isPeak) {
        const lbl = formatTokens(v);
        ctx.font = '680 13px ui-monospace, "SF Mono", Menlo, monospace';
        const pw = Math.max(58, ctx.measureText(lbl).width + 20);
        const px = clamp(bx + barW / 2 - pw / 2, x, x + w - pw);
        drawRoundRect(ctx, px, y, pw, 22, 11);
        ctx.fillStyle = palette.mode === "dark" ? "rgba(168,85,247,0.2)" : "rgba(134,25,143,0.12)";
        ctx.fill();
        ctx.strokeStyle = palette.claude;
        ctx.globalAlpha = 0.45;
        ctx.stroke();
        ctx.globalAlpha = 1;
        ctx.fillStyle = palette.textPrimary;
        ctx.textAlign = "center";
        ctx.textBaseline = "middle";
        ctx.fillText(lbl, px + pw / 2, y + 11.5);
      }
    });

    ctx.textBaseline = "bottom";
    ctx.font = '560 13px -apple-system, BlinkMacSystemFont, "SF Pro Display", sans-serif';
    ctx.fillStyle = palette.textMuted;
    ctx.textAlign = "left";
    ctx.fillText(`${vals.length}d ago`, x, y + h);
    ctx.fillStyle = palette.textSecondary;
    ctx.textAlign = "right";
    ctx.fillText("Today", x + w, y + h);
    ctx.restore();
  }

  function drawCanvasInsight(ctx, x, y, w, text, palette) {
    if (!text) return;
    ctx.save();
    drawRoundRect(ctx, x, y, w, 74, 16);
    ctx.fillStyle = palette.inset;
    ctx.fill();
    ctx.strokeStyle = palette.insetStroke;
    ctx.lineWidth = 1;
    ctx.stroke();

    ctx.fillStyle = palette.accent;
    ctx.font = '600 18px -apple-system, BlinkMacSystemFont, "SF Pro Display", sans-serif';
    ctx.textAlign = "left";
    ctx.textBaseline = "middle";
    ctx.fillText("✦", x + 22, y + 37);

    ctx.fillStyle = palette.textSecondary;
    ctx.font = '480 18px -apple-system, BlinkMacSystemFont, "SF Pro Display", sans-serif';
    const lines = wrapText(ctx, text, w - 76, 2);
    const startY = lines.length === 1 ? y + 37 : y + 25;
    lines.forEach((line, i) => {
      ctx.fillText(line, x + 50, startY + i * 24);
    });
    ctx.restore();
  }

  function drawCanvasCardToPNG(data) {
    const W = 1200;
    const H = 880;
    const canvas = document.createElement("canvas");
    canvas.width = W;
    canvas.height = H;
    const ctx = canvas.getContext("2d");
    if (!ctx) {
      throw new Error("Canvas 2D context unavailable.");
    }
    const pal = getPalette(getActiveColorMode());
    const sans = '-apple-system, BlinkMacSystemFont, "SF Pro Display", Inter, sans-serif';
    const mono = 'ui-monospace, "SF Mono", Menlo, monospace';
    const theme = VALID_THEMES.includes(data.theme) ? data.theme : "daily_pulse";
    const provColor = (k) => (k === "chatgpt" ? pal.chatgpt : k === "antigravity" ? pal.agy : pal.claude);

    // Outer ambient canvas
    ctx.fillStyle = pal.canvas;
    ctx.fillRect(0, 0, W, H);

    const g1 = ctx.createRadialGradient(220, 120, 20, 220, 120, 560);
    g1.addColorStop(0, pal.claudeGlow);
    g1.addColorStop(1, "transparent");
    ctx.fillStyle = g1;
    ctx.fillRect(0, 0, W, H);

    const g2 = ctx.createRadialGradient(990, 240, 20, 990, 240, 520);
    g2.addColorStop(0, theme === "efficiency_score" ? pal.chatgptGlow : pal.agyGlow);
    g2.addColorStop(1, "transparent");
    ctx.fillStyle = g2;
    ctx.fillRect(0, 0, W, H);

    // Inner Card frame
    const pad = 56;
    const cx = pad;
    const cy = pad;
    const cw = W - pad * 2;
    const ch = H - pad * 2;

    ctx.save();
    ctx.shadowColor = pal.mode === "dark" ? "rgba(0,0,0,0.58)" : "rgba(15,23,42,0.14)";
    ctx.shadowBlur = 48;
    ctx.shadowOffsetY = 20;
    drawRoundRect(ctx, cx, cy, cw, ch, 32);
    ctx.fillStyle = pal.card;
    ctx.fill();
    ctx.restore();

    ctx.save();
    drawRoundRect(ctx, cx, cy, cw, ch, 32);
    ctx.clip();

    // Top specular accent bar
    const topGrad = ctx.createLinearGradient(cx, cy, cx + cw, cy);
    if (theme === "model_clash") {
      topGrad.addColorStop(0, pal.claude);
      topGrad.addColorStop(0.5, pal.chatgpt);
      topGrad.addColorStop(1, pal.agy);
    } else if (theme === "efficiency_score") {
      topGrad.addColorStop(0, "transparent");
      topGrad.addColorStop(0.5, pal.tierElite);
      topGrad.addColorStop(1, "transparent");
    } else if (theme === "weekly_flex") {
      topGrad.addColorStop(0, "transparent");
      topGrad.addColorStop(0.5, pal.dataTop);
      topGrad.addColorStop(1, "transparent");
    } else {
      topGrad.addColorStop(0, pal.claude);
      topGrad.addColorStop(0.5, pal.chatgpt);
      topGrad.addColorStop(1, pal.agy);
    }
    ctx.fillStyle = topGrad;
    ctx.fillRect(cx, cy, cw, 4);

    // Card inner coordinates
    const ix = cx + 64;
    const iw = cw - 128;

    // Top Header
    const avGrad = ctx.createLinearGradient(ix, cy + 56, ix + 52, cy + 108);
    avGrad.addColorStop(0, "#A855F7");
    avGrad.addColorStop(1, "#6D28D9");
    drawRoundRect(ctx, ix, cy + 56, 52, 52, 15);
    ctx.fillStyle = avGrad;
    ctx.fill();
    ctx.fillStyle = "#FFFFFF";
    ctx.font = `700 20px ${sans}`;
    ctx.textAlign = "center";
    ctx.textBaseline = "middle";
    ctx.fillText(initials(data.displayName), ix + 26, cy + 83);

    ctx.textAlign = "left";
    ctx.fillStyle = pal.textPrimary;
    ctx.font = `680 26px ${sans}`;
    ctx.fillText(data.displayName, ix + 68, cy + 72);
    ctx.fillStyle = pal.textSecondary;
    ctx.font = `500 18px ${sans}`;
    ctx.fillText(data.periodLabel, ix + 68, cy + 98);

    // Right badge
    const badgeText = theme === "efficiency_score" ? getScoreTier(data.efficiencyScore).label.toUpperCase() : THEME_LABELS[theme].toUpperCase();
    ctx.font = `680 14px ${sans}`;
    const bw = ctx.measureText(badgeText).width + 42;
    drawRoundRect(ctx, ix + iw - bw, cy + 65, bw, 34, 17);
    ctx.fillStyle = pal.inset;
    ctx.fill();
    ctx.strokeStyle = pal.insetStroke;
    ctx.lineWidth = 1;
    ctx.stroke();
    ctx.fillStyle = pal.textSecondary;
    ctx.textAlign = "center";
    ctx.fillText(badgeText, ix + iw - bw / 2, cy + 83);

    // Body per theme
    if (theme === "daily_pulse") {
      // Hero numeral with safe max-width fit
      ctx.textAlign = "left";
      ctx.fillStyle = pal.textSecondary;
      ctx.font = `560 19px ${sans}`;
      ctx.fillText("Tokens Today", ix, cy + 190);
      const dpHeroText = formatTokens(data.todayTokens);
      let dpSize = 108;
      ctx.font = `780 ${dpSize}px ${sans}`;
      while (dpSize > 64 && ctx.measureText(dpHeroText).width > iw - 280) {
        dpSize -= 4;
        ctx.font = `780 ${dpSize}px ${sans}`;
      }
      ctx.fillStyle = pal.textPrimary;
      ctx.fillText(dpHeroText, ix - 3, cy + 272);
      ctx.fillStyle = pal.textSecondary;
      ctx.font = `480 19px ${sans}`;
      ctx.fillText(`${formatTokens(data.totalTokens)} total · ${data.activeDays}d active · ${data.sessions} sessions · ${data.cacheHitPercent}% cache`, ix, cy + 332);

      drawCanvasProviderRing(ctx, ix + iw - 132, cy + 246, 94, 20, data.providers, pal, `${data.efficiencyScore}`, "SCORE");

      ctx.textAlign = "left";
      ctx.fillStyle = pal.textMuted;
      ctx.font = `680 14px ${sans}`;
      ctx.fillText("14-DAY CADENCE", ix, cy + 408);
      drawCanvasSparkline(ctx, ix, cy + 426, iw, 165, data.dailySparkline, pal, false);
      drawCanvasInsight(ctx, ix, cy + 616, iw, data.insightHighlight, pal);
    } else if (theme === "weekly_flex") {
      ctx.textAlign = "left";
      ctx.fillStyle = pal.textSecondary;
      ctx.font = `560 20px ${sans}`;
      ctx.fillText("Total Tokens Processed", ix, cy + 172);
      const wfHeroText = formatTokens(data.totalTokens);
      let wfSize = 112;
      ctx.font = `800 ${wfSize}px ${sans}`;
      while (wfSize > 68 && ctx.measureText(wfHeroText).width > 405) {
        wfSize -= 4;
        ctx.font = `800 ${wfSize}px ${sans}`;
      }
      ctx.fillStyle = pal.textPrimary;
      ctx.fillText(wfHeroText, ix - 4, cy + 264);
      ctx.fillStyle = pal.claude;
      ctx.font = `650 20px ${mono}`;
      ctx.fillText(`+${formatTokens(data.todayTokens)} today`, ix, cy + 322);

      // KPI Strip
      const kpis = [
        { k: "Active Days", v: `${data.activeDays}` },
        { k: "Sessions", v: `${data.sessions}` },
        { k: "Cache Hit", v: `${data.cacheHitPercent}%` }
      ];
      kpis.forEach((item, i) => {
        const kx = ix + 462 + i * 168;
        ctx.strokeStyle = pal.insetStroke;
        ctx.beginPath();
        ctx.moveTo(kx - 22, cy + 212);
        ctx.lineTo(kx - 22, cy + 306);
        ctx.stroke();
        ctx.fillStyle = pal.textPrimary;
        ctx.font = `760 44px ${mono}`;
        ctx.fillText(item.v, kx, cy + 250);
        ctx.fillStyle = pal.textMuted;
        ctx.font = `560 15px ${sans}`;
        ctx.fillText(item.k, kx, cy + 292);
      });

      drawCanvasSparkline(ctx, ix, cy + 365, iw, 185, data.dailySparkline, pal, true);

      // Stacked provider bar
      const mix = getProviderMix(data.providers);
      let bx = ix;
      mix.forEach((m, i) => {
        if (m.share <= 0) return;
        const sw = Math.max(8, (m.share / 100) * iw - 3);
        ctx.fillStyle = provColor(m.key);
        drawRoundRect(ctx, bx, cy + 574, sw, 14, 7);
        ctx.fill();
        bx += sw + (i < mix.length - 1 ? 4 : 0);
      });
      drawCanvasInsight(ctx, ix, cy + 616, iw, data.insightHighlight, pal);
    } else if (theme === "model_clash") {
      ctx.textAlign = "left";
      ctx.fillStyle = pal.textMuted;
      ctx.font = `680 14px ${sans}`;
      ctx.fillText("PROVIDER SHARE ARENA", ix, cy + 162);

      const mix = getProviderMix(data.providers);
      let sx = ix;
      mix.forEach((m) => {
        if (m.share <= 0) return;
        const sw = Math.max(12, (m.share / 100) * iw - 4);
        ctx.fillStyle = provColor(m.key);
        drawRoundRect(ctx, sx, cy + 184, sw, 54, 14);
        ctx.fill();
        ctx.fillStyle = "#FFFFFF";
        ctx.font = `720 18px ${mono}`;
        ctx.textAlign = "center";
        const fullLbl = `${m.label} ${m.share}%`;
        const shortLbl = `${m.share}%`;
        if (sw >= ctx.measureText(fullLbl).width + 20) {
          ctx.fillText(fullLbl, sx + sw / 2, cy + 212);
        } else if (sw >= ctx.measureText(shortLbl).width + 14) {
          ctx.fillText(shortLbl, sx + sw / 2, cy + 212);
        }
        sx += sw + 5;
      });

      const maxShare = Math.max(...data.topModels.map((m) => m.sharePercent || 0), 1);
      data.topModels.slice(0, 4).forEach((m, idx) => {
        const ry = cy + 278 + idx * 78;
        drawRoundRect(ctx, ix, ry, iw, 64, 14);
        ctx.fillStyle = pal.inset;
        ctx.fill();
        ctx.strokeStyle = pal.insetStroke;
        ctx.stroke();

        ctx.fillStyle = provColor(m.provider);
        ctx.beginPath();
        ctx.arc(ix + 28, ry + 26, 6, 0, Math.PI * 2);
        ctx.fill();

        ctx.textAlign = "left";
        ctx.fillStyle = pal.textPrimary;
        ctx.font = `650 19px ${sans}`;
        ctx.fillText(m.name, ix + 48, ry + 26);

        ctx.textAlign = "right";
        ctx.font = `680 18px ${mono}`;
        ctx.fillText(`${formatTokens(m.tokens)}  ·  ${m.sharePercent}%`, ix + iw - 22, ry + 26);

        const barX = ix + 48;
        const barW = iw - 70;
        drawRoundRect(ctx, barX, ry + 44, barW, 8, 4);
        ctx.fillStyle = pal.track;
        ctx.fill();

        const fillW = Math.max(10, (m.sharePercent / maxShare) * barW);
        drawRoundRect(ctx, barX, ry + 44, fillW, 8, 4);
        ctx.fillStyle = provColor(m.provider);
        ctx.fill();

        // Inner cache-hit highlight matching live card
        const cacheW = fillW * (clamp(m.cacheHitPercent, 0, 100) / 100);
        if (cacheW > 4) {
          drawRoundRect(ctx, barX, ry + 44, cacheW, 8, 4);
          ctx.fillStyle = "rgba(255, 255, 255, 0.34)";
          ctx.fill();
        }
      });

      drawCanvasInsight(ctx, ix, cy + 616, iw, data.insightHighlight, pal);
    } else {
      // efficiency_score
      const tier = getScoreTier(data.efficiencyScore);
      const tierColor = pal[`tier${tier.key === "warm" ? "Warm" : tier.key[0].toUpperCase() + tier.key.slice(1)}`];
      const gcx = cx + cw / 2;
      const gcy = cy + 295;
      const gr = 128;

      ctx.save();
      ctx.lineCap = "round";
      ctx.lineWidth = 22;
      ctx.strokeStyle = pal.track;
      canvasArc(ctx, gcx, gcy, gr, 210, -30);
      ctx.stroke();

      // 32 calibrated perimeter ticks matching live SVG gauge
      for (let i = 0; i <= 32; i++) {
        const a = 210 - (240 * i) / 32;
        const major = i % 8 === 0;
        const p1 = polarPoint(gcx, gcy, gr - 24, a);
        const p2 = polarPoint(gcx, gcy, gr - (major ? 35 : 29), a);
        const lit = (i / 32) * 100 <= data.efficiencyScore;
        ctx.beginPath();
        ctx.moveTo(p1.x, p1.y);
        ctx.lineTo(p2.x, p2.y);
        ctx.strokeStyle = lit ? tierColor : pal.grid;
        ctx.globalAlpha = lit ? (major ? 0.9 : 0.5) : 0.9;
        ctx.lineWidth = major ? 2.5 : 1.5;
        ctx.stroke();
      }
      ctx.globalAlpha = 1;
      ctx.lineWidth = 22;

      if (data.efficiencyScore > 0) {
        const endDeg = 210 - 240 * (data.efficiencyScore / 100);
        ctx.strokeStyle = tierColor;
        canvasArc(ctx, gcx, gcy, gr, 210, endDeg);
        ctx.stroke();
      }
      ctx.textAlign = "center";
      ctx.textBaseline = "middle";
      ctx.fillStyle = pal.textPrimary;
      ctx.font = `780 96px ${mono}`;
      ctx.fillText(`${data.efficiencyScore}`, gcx, gcy + 2);
      ctx.fillStyle = pal.textMuted;
      ctx.font = `620 20px ${mono}`;
      ctx.fillText("/ 100", gcx, gcy + 58);
      ctx.fillStyle = tierColor;
      ctx.font = `720 15px ${sans}`;
      ctx.fillText("EFFICIENCY SCORE", gcx, gcy + 102);
      ctx.restore();

      const tps = Math.round(data.totalTokens / Math.max(1, data.sessions));
      const metrics = [
        { k: "CACHE HIT", v: `${data.cacheHitPercent}%` },
        { k: "TOKENS / SESSION", v: formatTokens(tps) },
        { k: "ACTIVE DAYS", v: `${data.activeDays}d` }
      ];
      const mw = (iw - 32) / 3;
      metrics.forEach((item, i) => {
        const mx = ix + i * (mw + 16);
        drawRoundRect(ctx, mx, cy + 468, mw, 108, 16);
        ctx.fillStyle = pal.inset;
        ctx.fill();
        ctx.strokeStyle = pal.insetStroke;
        ctx.stroke();
        ctx.textAlign = "left";
        ctx.fillStyle = pal.textMuted;
        ctx.font = `680 13px ${sans}`;
        ctx.fillText(item.k, mx + 24, cy + 502);
        ctx.fillStyle = pal.textPrimary;
        ctx.font = `740 38px ${mono}`;
        ctx.fillText(item.v, mx + 24, cy + 544);
      });

      drawCanvasInsight(ctx, ix, cy + 616, iw, data.insightHighlight, pal);
    }

    // Bottom Brand Footer inside card
    drawBrandMark(ctx, ix, cy + ch - 60, 30);
    ctx.textAlign = "left";
    ctx.textBaseline = "middle";
    ctx.fillStyle = pal.textPrimary;
    ctx.font = `680 17px ${sans}`;
    ctx.fillText("UsageMeter", ix + 40, cy + ch - 45);
    ctx.textAlign = "right";
    ctx.fillStyle = pal.textMuted;
    ctx.font = `500 15px ${sans}`;
    ctx.fillText("Metadata only · never prompts", ix + iw, cy + ch - 45);

    ctx.restore();

    // Crisp outer border
    drawRoundRect(ctx, cx, cy, cw, ch, 32);
    ctx.strokeStyle = pal.cardStroke;
    ctx.lineWidth = 1.5;
    ctx.stroke();

    return canvas;
  }

  function exportPNG() {
    if (!state.data) return;
    els.downloadBtn.disabled = true;
    els.downloadLabel.textContent = "Rendering...";

    try {
      const canvas = drawCanvasCardToPNG(state.data);
      const safeName = state.data.displayName.toLowerCase().replace(/[^a-z0-9]+/g, "-").replace(/^-|-$/g, "") || "share";
      const filename = `usagemeter-${state.data.theme}-${safeName}.png`;

      const triggerDownload = (href) => {
        const a = document.createElement("a");
        a.href = href;
        a.download = filename;
        document.body.appendChild(a);
        a.click();
        a.remove();
      };

      if (typeof canvas.toBlob === "function") {
        canvas.toBlob((blob) => {
          if (blob) {
            const url = URL.createObjectURL(blob);
            triggerDownload(url);
            setTimeout(() => URL.revokeObjectURL(url), 4000);
            showToast("PNG saved");
          } else {
            triggerDownload(canvas.toDataURL("image/png"));
            showToast("PNG saved");
          }
          els.downloadBtn.disabled = false;
          els.downloadLabel.textContent = "Download PNG";
        }, "image/png");
      } else {
        triggerDownload(canvas.toDataURL("image/png"));
        showToast("PNG saved");
        els.downloadBtn.disabled = false;
        els.downloadLabel.textContent = "Download PNG";
      }
    } catch (err) {
      console.error("PNG export failed:", err);
      showToast("Could not export PNG");
      els.downloadBtn.disabled = false;
      els.downloadLabel.textContent = "Download PNG";
    }
  }

  // ---------- Clipboard ----------

  async function copyShareLink() {
    const url = window.location.href;
    let copied = false;
    if (navigator.clipboard && navigator.clipboard.writeText) {
      try {
        await navigator.clipboard.writeText(url);
        copied = true;
      } catch (_) {
        copied = false;
      }
    }
    if (!copied) {
      const area = document.createElement("textarea");
      area.value = url;
      area.setAttribute("readonly", "");
      area.style.position = "fixed";
      area.style.opacity = "0";
      document.body.appendChild(area);
      area.select();
      try {
        copied = document.execCommand("copy");
      } catch (_) {
        copied = false;
      }
      area.remove();
    }

    if (copied) {
      els.copyLabel.textContent = "Copied";
      showToast("Share link copied");
      clearTimeout(state.copyTimer);
      state.copyTimer = setTimeout(() => {
        els.copyLabel.textContent = "Copy Link";
      }, 2000);
    } else {
      showToast("Copy unavailable in this browser");
    }
  }

  // ---------- Routing & Data Loading ----------

  function parseRoute() {
    const params = new URLSearchParams(window.location.search);
    const demoParam = params.get("demo");
    if (demoParam !== null) {
      const chosen = VALID_THEMES.includes(demoParam) ? demoParam : "daily_pulse";
      return { mode: "demo", theme: chosen };
    }

    const pathMatch = window.location.pathname.match(/\/s\/([^/?#]+)\/?$/);
    if (pathMatch && pathMatch[1]) {
      return { mode: "share", shareId: decodeURIComponent(pathMatch[1]) };
    }

    const idParam = params.get("id");
    if (idParam) {
      return { mode: "share", shareId: idParam.trim() };
    }

    // Default to interactive demo gallery when opened at "/" or locally via file://
    return { mode: "demo", theme: "daily_pulse" };
  }

  function enterDemoMode(theme) {
    state.isDemo = true;
    state.shareId = null;
    els.demoPill.hidden = false;
    els.themeSwitcher.hidden = false;
    const chosen = VALID_THEMES.includes(theme) ? theme : "daily_pulse";
    renderShareCard(normalizeShare(DEMO_PAYLOADS[chosen]));
  }

  async function loadShareFromFirestore(shareId) {
    state.isDemo = false;
    state.shareId = shareId;
    els.demoPill.hidden = true;
    els.themeSwitcher.hidden = true;
    showLoading();

    const endpoint = `https://firestore.googleapis.com/v1/projects/${encodeURIComponent(PROJECT_ID)}/databases/(default)/documents/shares/${encodeURIComponent(shareId)}`;

    try {
      const res = await fetch(endpoint, { headers: { Accept: "application/json" } });
      if (res.status === 404) {
        showError("Share card not found", "This snapshot link does not exist or may have been deleted.");
        return;
      }
      if (!res.ok) {
        showError("Unable to load snapshot", `The share service returned status ${res.status}. Please try again shortly.`);
        return;
      }
      const doc = await res.json();
      const normalized = parseFirestoreDocument(doc);
      renderShareCard(normalized);
    } catch (err) {
      console.error("Failed to fetch share card:", err);
      showError("Connection interrupted", "Could not reach the UsageMeter share service. Check your connection and retry.");
    }
  }

  // ---------- Event Wiring ----------

  function initAppearance() {
    try {
      const saved = sessionStorage.getItem("um_color_mode");
      if (saved === "light" || saved === "dark") {
        document.documentElement.setAttribute("data-color-mode", saved);
      }
    } catch (_) {
      // sessionStorage may be blocked in strict private contexts
    }

    els.appearanceToggle.addEventListener("click", () => {
      const next = getActiveColorMode() === "dark" ? "light" : "dark";
      document.documentElement.setAttribute("data-color-mode", next);
      try {
        sessionStorage.setItem("um_color_mode", next);
      } catch (_) {
        // Ignore storage errors
      }
    });
  }

  function initControls() {
    els.copyBtn.addEventListener("click", copyShareLink);
    els.downloadBtn.addEventListener("click", exportPNG);
    els.retryBtn.addEventListener("click", () => {
      if (state.shareId) {
        loadShareFromFirestore(state.shareId);
      } else {
        enterDemoMode("daily_pulse");
      }
    });

    els.themeSwitcher.addEventListener("click", (evt) => {
      const btn = evt.target.closest(".switcher-btn");
      if (!btn) return;
      const theme = btn.dataset.themeChoice;
      if (!VALID_THEMES.includes(theme)) return;

      enterDemoMode(theme);
      try {
        const url = new URL(window.location.href);
        url.searchParams.set("demo", theme);
        url.searchParams.delete("id");
        window.history.replaceState({}, "", url.toString());
      } catch (_) {
        // Ignore history restriction on file:// origins
      }
    });
  }

  function init() {
    initAppearance();
    initControls();
    const route = parseRoute();
    if (route.mode === "share") {
      loadShareFromFirestore(route.shareId);
    } else {
      enterDemoMode(route.theme);
    }
  }

  init();
})();
