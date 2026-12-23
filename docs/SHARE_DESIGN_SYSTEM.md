# UsageMeter Share Card Design System

Visual specification for UsageMeter's live social share pages (`/s/<shareId>`) and PNG exports across the 4 base themes. Built to extend the native macOS app's **Kiln** visual language to the web with zero external CDN dependencies.

## 1. Design Principles

- **Editorial restraint:** Generous breathing room, crisp 1px hairlines, and strong scale contrast between hero numerals and metadata labels.
- **Data is color, chrome stays quiet:** Neutral slate surfaces keep buttons and borders understated so provider identities (Violet, Emerald, Cobalt) carry the visual meaning.
- **Dark-first with native light adaptation:** Deep obsidian glass surfaces are primary; `@media (prefers-color-scheme: light)` automatically resolves calibrated high-contrast daylight surfaces without fading data ink.
- **Zero visual clutter:** One dominant visual artifact per theme (ring, monumental metric, balance bar, or precision dial). No nested boxes where a hairline divider suffices.
- **Honest preview states:** Demo mode explicitly displays a subtle `Preview data` pill so synthetic numbers are never mistaken for live usage.
- **Self-contained rendering:** System font stack, inline SVG data visualizations, and pure HTML5 Canvas 2D export (1200 x 880 px) ensure instant loading and taint-free downloads in all browsers.

## 2. Color System

### Provider Identity Triad

Each AI provider owns a paired dark-first and light-safe value aligned with `Sources/UsageMeter/App/Theme.swift`:

| Provider | Key | Dark / Vibrant | Light / Deep | Soft Tint (Dark) | Soft Tint (Light) |
| --- | --- | --- | --- | --- | --- |
| Claude | `claude` | `#A855F7` | `#86198F` | `rgba(168, 85, 247, 0.16)` | `rgba(134, 25, 143, 0.10)` |
| ChatGPT | `chatgpt` | `#10B981` | `#0D9488` | `rgba(16, 185, 129, 0.16)` | `rgba(13, 148, 136, 0.10)` |
| AGY (Antigravity) | `antigravity` | `#3B82F6` | `#2563EB` | `rgba(59, 130, 246, 0.16)` | `rgba(37, 99, 235, 0.10)` |

### Brand Signature ("Kiln")

- App mark gradient: `#E8A6F0` (top) -> `#A855F7` (mid) -> `#6B21A8` (bottom)
- Interactive accent: `#A78BFA` (dark) / `#6D28D9` (light)
- Data highlight ink (sparklines & peak bar): `#E879F9` (dark) / `#86198F` (light)

### Efficiency Score Tier Ramp

| Range | Tier Label | Dark Color | Light Color |
| --- | --- | --- | --- |
| `90..100` | `Elite` | `#10B981` | `#0D9488` |
| `75..89` | `High` | `#A855F7` | `#6D28D9` |
| `55..74` | `Balanced` | `#3B82F6` | `#2563EB` |
| `0..54` | `Warming Up` | `#F59E0B` | `#B45309` |

### Surface & Typography Tokens

| Token | Dark Mode | Light Mode | Usage |
| --- | --- | --- | --- |
| `--bg-canvas` | `#08090D` | `#F4F4F8` | Page background |
| `--bg-card` | `rgba(17, 18, 26, 0.86)` | `rgba(255, 255, 255, 0.90)` | Primary share card surface |
| `--bg-inset` | `rgba(255, 255, 255, 0.04)` | `rgba(17, 18, 26, 0.035)` | Subtle inset rows and pills |
| `--border-hairline` | `rgba(255, 255, 255, 0.09)` | `rgba(15, 23, 42, 0.10)` | Outer card and divider lines |
| `--border-highlight` | `rgba(255, 255, 255, 0.16)` | `rgba(255, 255, 255, 0.90)` | Top inner edge sheen |
| `--text-primary` | `#F5F5F7` | `#0F1117` | Headings and hero numerals |
| `--text-secondary` | `#A1A6B3` | `#4B5563` | Supporting copy and labels |
| `--text-muted` | `#6B7280` | `#6B7280` | Footers, ticks, and micro-labels |

## 3. Typography

Zero external fonts are loaded. The system stack delivers native rendering on macOS/iOS and crisp fallbacks elsewhere.

- **Display / UI stack:** `-apple-system, BlinkMacSystemFont, "SF Pro Display", Inter, "Segoe UI", Roboto, sans-serif`
- **Numeric / Mono stack:** `ui-monospace, "SF Mono", SFMono-Regular, Menlo, Monaco, Consolas, monospace`
- **Tabular numerals:** Every token figure, percentage, day count, and chart label enforces `font-variant-numeric: tabular-nums`.

| Role | Size | Weight | Tracking | Notes |
| --- | --- | --- | --- | --- |
| Monumental Hero (`weekly_flex`) | `clamp(3.3rem, 9vw, 4.9rem)` | `750` | `-0.045em` | Line height `0.98` |
| Standard Hero (`daily_pulse`, gauge) | `clamp(2.6rem, 7vw, 3.6rem)` | `720` | `-0.04em` | Line height `1.0` |
| Card Title / Name | `1.05rem` | `650` | `-0.015em` | Display name |
| Theme Kicker | `0.6875rem` (11px) | `650` | `0.09em` | Uppercase |
| KPI Value | `1.35rem` | `700` | `-0.025em` | Mono + tabular |
| Row / Insight Body | `0.875rem` (14px) | `450` | `-0.005em` | Line height `1.45` |
| Micro Label / Axis Tick | `0.6875rem` (11px) | `550` | `0.04em` | Muted contrast |

## 4. Spacing, Radii, and Geometry

- **Page container max width:** `680px` centered with `20px` mobile horizontal padding (`32px` desktop).
- **Card padding:** `32px` desktop, `22px` mobile (`<= 520px`).
- **Base spacing scale:** `4 / 8 / 12 / 16 / 20 / 24 / 32 px`.
- **Corner radii:**
  - Card container: `24px` (continuous macOS feel)
  - Inner inset strip / insight callout: `14px`
  - Model rows / provider chips: `12px`
  - Buttons / segmented switcher / pills: `999px` (capsule)
- **Brand mark:** `gaugefill` silhouette inside a violet gradient squircle (`210deg` to `-30deg` track arc, `68%` filled arc, tapered needle, pivot hub).
- **3-Segment Provider Ring geometry:** Mirrors `GaugeGeometry.segmentSpans(count: 3, gapDegrees: 22)` from `UsageMeterKit`. Three equal 120-degree slots starting near 12 o'clock clockwise with `22deg` gaps between neighbors (`98deg` max arc per slot).
- **Sparkline geometry:** Up to 14 vertical rounded-capsule bars (`rx=4`). Missing/zero days preserve a subtle `3px` baseline pill so the cadence remains readable. The final (today) bar receives vibrant Kiln highlight ink.
- **PNG Export canvas:** `1200 x 880 px` (2x Retina clarity, clean social aspect ratio for X, Slack, Discord, and LinkedIn) rendered directly via HTML5 2D Canvas matching active light/dark appearance.

## 5. Theme Anatomies

### 1. `daily_pulse` (Daily Pulse)
- **Role:** Ambient daily velocity snapshot balancing today's output with provider mix.
- **Hero accent:** Soft triad ambient aura (Violet top-left, Emerald mid-right, Cobalt bottom-right).
- **Structure:**
  1. Header: Monogram badge + `displayName` + `periodLabel` + `Daily Pulse` pill.
  2. Split Hero: Left column shows `todayTokens` hero numeral and compact inline pills (`activeDays`, `sessions`, `cacheHitPercent`). Right column renders the **3-Segment Provider Ring** with `totalTokens` or primary share centered and a crisp 3-provider dot legend underneath.
  3. 14-Day Sparkline: Horizontal capsule bar chart highlighting peak and latest day, bounded by top/bottom hairline rules and min/peak labels.
  4. Footer Strip: Insight highlight callout + top 2 model micro-chips.

### 2. `weekly_flex` (Weekly Flex)
- **Role:** Editorial milestone cover highlighting aggregate weekly volume and consistency.
- **Hero accent:** Deep plum-violet top wash (`#E879F9` / `#A855F7` subtle glow) and crisp horizontal masthead rule.
- **Structure:**
  1. Masthead: Tracked uppercase `WEEKLY FLEX · {periodLabel}` kicker on left, `displayName` on right.
  2. Monumental Hero: Oversized `totalTokens` numeral with subtle luminance gradient fill and a compact delta subtitle (`{todayTokens} today`).
  3. Hairline KPI Strip: 3 equal columns separated by vertical 1px hairlines (`Active Days`, `Sessions`, `Cache Hit`). No nested card boxes.
  4. Momentum Chart: Tall 14-day bar chart with a floating peak pill marking the highest output day and subtle baseline axis.
  5. Provider Mix Bar + Insight Quote: Proportional 3-color capsule bar with dot legend above an editorial insight line.

### 3. `model_clash` (Model Clash)
- **Role:** Analytical head-to-head comparison of providers and top models.
- **Hero accent:** Split Violet (left) to Cobalt (right) top hairline glow on a disciplined neutral carbon card.
- **Structure:**
  1. Header: `Model Clash` badge + `displayName` + `periodLabel`.
  2. Stacked Provider Balance Bar: Full-width multi-segment horizontal bar showing relative share for Claude, ChatGPT, and AGY, paired with 3 compact legend readouts beneath.
  3. Ranked Model Rows (up to 5): Index (`01`..`05`), provider dot, model name, provider tag, stacked proportional bar (outer fill = token share, subtle inner luminous edge = cache hit efficiency), tabular token count, share `%`, and cache `%`.
  4. Summary Strip: Compact `totalTokens`, `todayTokens`, `sessions` line + insight highlight verdict.

### 4. `efficiency_score` (Efficiency Score)
- **Role:** Precision instrument readout spotlighting prompt-cache efficiency and session discipline.
- **Hero accent:** Quiet obsidian-emerald vignette keeping attention on the calibrated radial dial.
- **Structure:**
  1. Header: `displayName` + `periodLabel` + dynamic tier pill (`Elite` / `High` / `Balanced` / `Warming Up`).
  2. Precision Radial Gauge: Centered `240deg` calibrated arc with subtle perimeter tick marks, faint remainder track, tier-colored progress stroke, giant `{efficiencyScore}` numeral, and `/ 100` caption.
  3. Diagnostic Triad: 3 balanced columns with mono figures: `Cache Hit` (with micro progress bar), `Tokens / Session` (derived safely), and `Active Days`.
  4. Context Row: Compact 3-segment mini provider ring paired alongside the `insightHighlight` takeaway and top model badge.

## 6. Interactive States & Accessibility

- **Loading state:** Card-sized neutral skeleton blocks with gentle opacity shimmer (disabled when `prefers-reduced-motion: reduce`).
- **Error state:** Clear, calm diagnostic card distinguishing missing share IDs (`404`) from network/parse issues, with Retry and Preview Demo actions.
- **Demo mode & Theme Switcher:** Triggered by `?demo=<theme>` or opening `/` without a share ID. Provides a segmented 4-theme pill bar, light/dark preview toggle, and live URL query sync via `history.replaceState`.
- **Keyboard & screen readers:** Semantic landmarks, visible `:focus-visible` violet focus ring, `aria-pressed` on switcher buttons, `aria-live="polite"` toast notifications, and descriptive `role="img"` labels on all inline SVG visualizations.
- **Contrast:** Primary text exceeds 12:1 on dark and 14:1 on light; secondary labels remain above 5.2:1 in both appearances.
