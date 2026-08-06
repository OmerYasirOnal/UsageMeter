# 1.3.0 — UX professionalism pass: dollar removal, first-run, popover, copy

_Plan date: 2026-08-06. Source: six-surface UX review (first-run, menubar-popover,
dashboard, settings-notifications, dollar-inventory, copy-consistency) synthesized
into six workstreams. Owner directive: remove estimated-dollar displays in favor of
usage data; make the whole experience professional and simple ("sade, kullanışlı")._

Full per-surface findings with exact file:line citations and exact replacement
strings live in the review JSON (session artifact); this file is the committed
summary of scope and decisions.

## Decisions (resolved 2026-08-06, per unanimous review recommendation)

- **D1 — real Source-A spend stays** (full build only): `spend.used` is actual
  claude.ai billing data, not a CostCalculator estimate. After W1 the App Store
  build shows zero dollar figures anywhere. Guard the dashboard spend card behind
  `usedAmount > 0`.
- **D2 — store-build menu-bar ring** fills with the 5-hour-block *elapsed-time*
  fraction (neutral `Theme.data` color, no threshold escalation — it shows time,
  not quota), via a new unit-tested `GaugeGeometry.blockFraction(start:end:now:)`.
- **D3 — daily budget re-denominated in tokens**, default **Off** (no USD→token
  conversion of the old value; the old `dailyBudgetUSD` key is removed, not
  reused). Presets: Off / 10M / 25M / 50M / 100M / Custom.
- **D4 — notification thresholds become [75, 90]** (drop 50%; matches the
  menu-bar tint escalation). No extra toggle.
- **D5 — welcome window is a single minimal screen** (menu-bar pointer + the one
  CTA that matters per build: store = grant `~/.claude` access, full = optional
  sign-in; launch-at-login toggle inline). No multi-step wizard.
- **D6 — by-project range-scoping deferred to 1.4**; the honest "all time" label
  stays. W6's other data-quality fixes ship now.

## Workstreams (implementation order)

1. **W1 — dollar removal (M).** Delete every estimated-$ UI site: menu-bar cost
   text (→ optional "today's tokens" text behind new `showTokensInMenuBar`),
   Settings "Claude Code estimate" section, dashboard tooltip/insight/forecast/
   stat/by-model/by-project/share-card $ figures, TeamCard "API value" column
   (→ "Active days", no `.umteam` schema bump), `DailyBudgetPolicy` converted to
   tokens (this is the store build's only firable alert — convert, never delete).
   Settings-key migration removes `showCostInMenuBar`/`showApiValue`/
   `dailyBudgetUSD`. Keeps: CSV `api_value_usd` column, `.umteam` cost fields,
   all of Kit (CostCalculator/Pricing/pricing.json/SpendInfo — decode-load-bearing).
2. **W2 — first-run/onboarding (L).** One-time welcome window (D5); grant panel
   must target the real home's `~/.claude` (sandbox resolves via
   `getpwuid(getuid())`), validate the pick, offer "Change…" in Settings;
   security-scoped bookmarks for added folders; notification permission moves
   from launch to just-in-time (first due alert / toggle flip); "Scanning session
   logs…" state before first refresh completes; plain-language empty states with
   grant CTA in popover + dashboard.
3. **W3 — menu bar/popover (M).** D2 ring fill; local-only popover promotes the
   5-hour block to the hero position (countdown + time-progress bar), dedupes the
   two "Tokens" stats ("Tokens today" / "This block"), fixes forced-appearance
   status-bar pinning.
4. **W4 — settings/notifications (S).** Denied-state notification row with
   "Open System Settings…", re-check authorization per evaluate, `#if`-gated
   grant row copy, [75, 90] thresholds (D4).
5. **W5 — copy pass (S, runs last).** Strip Source A/B jargon from user-facing
   strings, Sign In/Sign Out + title-case standardization, pluralization,
   "Updated never" → "Waiting for first update…", full list per the
   copy-consistency review's exact replacements.
6. **W6 — dashboard data quality (S).** `weekdayAverages` divisor clamps to
   observed weeks; ProjectModelMixCard rows normalized to 100%; hover caption
   disambiguation; insights row guarded when empty.

Hard couplings: W1's budget conversion + its Settings captions land together;
W1's menu-bar token text and W3's ring fill both touch `MenuBarLabel.swift`
(sequential order handles it); W2's welcome window ships with W2's grant-panel
fix. Every workstream must leave `swift test` green and both build variants
(`swift build`, `swift build -Xswiftc -DAPPSTORE`) compiling.
