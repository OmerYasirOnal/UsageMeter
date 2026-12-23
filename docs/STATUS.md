# Project Status & Handoff — UsageMeter

_Last updated: 2026-12-23. Read this first when resuming in a new session._

## ⭐ Resume point (where we left off)

### v1.4.0: made ready for general use (2026-12-23, NOT released)
On branch `feat/multi-provider-chatgpt-agy`. VERSION and project.yml say 1.4.0 / 12;
nothing has been published.

- Limits come from the providers' own tools (`claude -p "/usage"`, `codex app-server`,
  `agy usage`); the status line and Codex logs are fallbacks. The status line alone was
  not enough: it does not run in the Claude desktop app. The embedded
  claude.ai login, cookie replay, Keychain and OAuth code are gone; the old session is
  erased on first launch.
- ChatGPT (Codex) and AGY are first-class: per-provider state, on/off switches, setup help.
- Subagent tokens are counted, so totals are higher than in 1.3.
- The dashboard is built on `snapshot.ledger` (day × project × model for Claude and Codex):
  Daily Log (main), Live, Heatmap, Compare, Insights, Limits. Tokens only, no dollar
  amounts, by Yasir's choice.
- `LiveUsageTracker` reads the log tails every 5 s while a view is open and keeps the
  last 5 hours in memory only.
- Release builds are universal (Apple silicon and Intel).

Before releasing:
- [ ] Click through the real app once: sign-in buttons,
      notifications, exports (checked so far: tests, both builds, rendered screens).
- [ ] Retake `docs/screenshots/*`: they show the old dashboard.
- [ ] App Store: retake the 2880×1800 screenshots, paste the new listing text, and test
      the sandboxed build with both folder grants.
- [ ] Decide whether the old Firebase project is still running and should be deleted.
- [ ] Update the Homebrew cask after the GitHub release.

Everything below is history and describes older versions.

### v1.3.0 — UX professionalism release (2026-08-06, in flight)
The six-workstream UX pass (plan:
`docs/superpowers/plans/2026-08-06-130-ux-professionalism.md`) shipped to main:
estimated-dollar UI removed (token daily budget; real Source-A spend stays,
full build only), one-time welcome window + validated real-home `~/.claude`
grant + just-in-time notification permission, menu-bar ring fills with the
5-hour block's elapsed time (a launch-blocking infinite label-update loop in
the first cut was caught by the smoke run and fixed — TimelineView cannot live
inside the snapshotted MenuBarExtra label), 75/90 thresholds, full copy pass,
dashboard data-quality fixes, and a per-model "today" line in the popover
(Fable/Opus/Sonnet split). 227 tests green, both variants build.
Release state: VERSION/project.yml at 1.3.0/11. **Shipped to all three channels
2026-08-06:** GitHub Release v1.3.0 (notarized + stapled, submission
`7a0028da…`, `spctl` reports "Notarized Developer ID"; sha256 `0d4050b6…`),
Homebrew cask bumped to 1.3.0 (verified with `brew fetch --cask`), and the Mac
App Store — version 1.3.0 (`cd6e7767…`) with new listing metadata + two
recaptured 2880×1800 screenshots, build 11 attached, review submission
`617efaf7…` → **`WAITING_FOR_REVIEW`**, auto-release on approval.

**Developer ID certificate was re-issued 2026-08-06** (the old identity was
missing from the login keychain; the ASC API refuses cert creation with
"Account Holder only", so it was done in the portal UI). The new cert
(`Developer ID Application: Ömer Yasir Önal`, G2 Sub-CA, expires 2031-08-07)
was issued against the *existing* `~/.appstoreconnect/developer_id/devid_application.csr`,
so the signing key never left the machine; it is imported into the login
keychain and `make release-app` works headlessly again.

### Public-repo cleanup (2026-08-06)
Full public-exposure audit of the repo: **no live secrets anywhere in the working
tree or the entire git history** (all branches/tags scanned — no keys, cookies,
passwords ever committed; no credential rotation needed). Cleanup shipped:
removed the 47 accidentally committed `.playwright-mcp/` App Store Connect
automation artifacts (+ gitignored the dir), moved the ASC API key/issuer IDs out
of `Scripts/release/` into env vars, disclosed the GitHub update-check endpoint
in PRIVACY.md/privacy.html, deleted 11 dead remote branches, refreshed stale
docs (this file, CLAUDE.md, README test count). **Unreleased work:** the
project×model dashboard-analytics series (13 feature commits of 2026-07-11,
ending at `865ba57`) is on main but in no release yet — ship it with the next
version. Open decision:
`docs/TOS_REVIEW.md` remains publicly served via GitHub Pages.

### v1.2.1 — menu-bar gauge purple fill (2026-07-10, all shipped)
Follow-up to the 2026-07-09 purple-identity work: the gauge ring was rendered as
a flat monochrome template image, so the fill level wasn't legible. Fixed with
`Theme.gaugeFillColor(_:)` (plum/fuchsia below 75%, amber 75–90%, red ≥90%) +
`MenuBarGaugeRenderer` rendering a non-template colored image. 213 tests pass.
Released same day across all three channels: GitHub (notarized,
https://github.com/OmerYasirOnal/UsageMeter/releases/tag/v1.2.1), Homebrew cask
(`OmerYasirOnal/homebrew-tap`, sha256 `69499025…`), and Mac App Store (build 10,
appStoreVersion 1.2.1 created, build attached, What's New written, review
submission `c28ba681…` submitted → approved; **1.2.1 is live on the App Store**,
released 2026-07-10). VERSION/project.yml at 1.2.1/10.

### Purple identity + dynamic menu-bar gauge + Weekly Fable (2026-07-09, all shipped)
Branch `worktree-purple-identity-menubar-gauge`, plan
`docs/superpowers/plans/2026-07-09-purple-identity-menubar-gauge.md`, spec
`docs/superpowers/specs/2026-07-09-purple-identity-menubar-gauge-design.md`.
Four independent slices, all merged task-by-task with individual code review:
- **Identity recolored teal/terracotta ("Kiln") → violet/plum.** `Theme.swift`
  chrome (`accent`/`accentSoft`) is now violet (`#6D28D9`/`#A78BFA`), data ink
  (`data`/`dataMuted`, chart gradient, heatmap ramp) is plum/fuchsia
  (`#86198F`/`#E879F9` family). The app icon (`Scripts/icon/render.swift`,
  `make icon`) was recolored to match and regenerated (`Resources/AppIcon.icns`
  + the asset catalog). `Theme.ok`/`warning`/`danger` (escalation colors) were
  deliberately left untouched.
- **Menu-bar glyph is now a rendered dynamic gauge, not the SF Symbol.** New
  `GaugeGeometry` (Kit, pure percent→fill-fraction math, tested) +
  `MenuBarGaugeRenderer` (app target, CoreGraphics, pre-renders a filling-ring
  template `NSImage` — a live `Canvas` still can't render inside a
  `MenuBarExtra` label, same constraint as before) replace the old static
  `gauge.with.dots.needle.50percent` SF Symbol in `MenuBarLabel.swift`. The ring
  fills clockwise from 12 o'clock to the session `%`; with no account data
  (logged out / local-only) it draws just the empty track.
- **"API value" removed from the popover glance** (`MenuBarContentView.swift`
  `claudeCodeSection`) — the Claude Code — Today section now shows only Tokens;
  the all-time caption reads in tokens, not a dollar estimate. The Dashboard is
  unchanged and still shows API value (`AppSettings.showApiValue` kept, 6
  read-sites there untouched).
- **"Weekly Fable" popover row** — `AccountUsage.weeklyFable: UsageMetric?`
  (mirrors `weeklyOpus`) decodes from a real model-scoped entry in claude.ai's
  `limits[]` array (`scope.model.display_name`/`id` containing "fable"),
  verified against a real captured `/usage` response
  (`account_capture.json`, 2026-07-06). Classified before the generic kind/group
  heuristics so it can't be silently absorbed into the plain weekly bucket.
  Surfaced under "Weekly Opus" in the popover and included in the near-limit
  banner + `peakPercent`/`hasAnyMetric`. Demo data updated (6%). Post-review fix:
  `UsageNotifier` now also fires 50/75/90% push notifications for Weekly Fable
  (parity with Session/Weekly/Weekly Opus) — it's still intentionally left off
  the Dashboard account card and burn-rate projections (popover-only there),
  a conscious scope decision, not an oversight.
- **Verification (Task 9):** 207 tests pass (`swift test`); both `swift build`
  (default, full A+B+C) and `swift build -Xswiftc -DAPPSTORE` (local-only)
  succeed.
- **Visual verification — done 2026-07-09.** `make install` + window-targeted
  `screencapture -l <windowID>` against the real running app (real account
  data) confirmed the popover, Dashboard, and all 5 Settings tabs render
  correctly: violet chrome, plum/fuchsia data ink, the dynamic filling gauge in
  the menu bar, and a real "Weekly Fable" row (30% on the real account — proof
  the decoder works against a live claude.ai response, not just the captured
  fixture). README screenshots (`docs/screenshots/{dashboard,popover}.png`)
  recaptured in the new identity.
- **Shipped as v1.2.0 (2026-07-09).** Notarized GitHub release live
  (https://github.com/OmerYasirOnal/UsageMeter/releases/tag/v1.2.0), tag
  pushed, Homebrew cask (`OmerYasirOnal/homebrew-tap`) bumped to 1.2.0
  (sha256 `09fea3b4…`), VERSION/project.yml at 1.2.0/9.
- **Mac App Store 1.2.0 submitted (2026-07-09) — since approved, `READY_FOR_SALE`.** Headless
  flow via `Scripts/release/` (asc.py/build script/upload_shot.py, local ASC API
  key): local-only archive built + verified (no WebKit, no ToS
  strings) → uploaded (build 9, `VALID`) → new `appStoreVersion` 1.2.0 created
  → build attached → "What's New" written → **both App Store screenshots
  recaptured against the real sandboxed local-only build with real Claude Code
  data** (not sample/demo — granted `~/.claude` folder access via the
  in-app flow, then window-targeted `screencapture`), composited through
  `Scripts/release/caption.swift` (now recolored violet/plum to match) →
  uploaded, replacing the old teal Kiln shots → review submission created and
  submitted (`reviewSubmissions` id `1a256d1e…`). Auto-release on approval.
  Note v1.0.0 was actually already `READY_FOR_SALE` going into this session
  (a stale memory had it as still-pending) — no conflicting in-flight
  submission blocked this one.

### Source A consent gate (2026-07-09)

- **Source A consent gate shipped (2026-07-09).** One-time explicit disclosure
  screen before claude.ai login (`LoginFlowModel.consent` phase,
  `AccountLoginScreen.consentStep`), resolving the ToS-tension open item
  (`docs/TOS_REVIEW.md`). Known limitation: doesn't cover users already logged
  in before this version — see the note in `TOS_REVIEW.md`'s Decision section.

### ✅ Resolved: Source A ToS decision (2026-07-09)
The 2026-07-03 ToS review (`docs/TOS_REVIEW.md`) found that Anthropic's **Consumer
Terms §3 (eff. 2025-10-08)** prohibit automated/script access to claude.ai except
via an API key — which **directly describes what Source A does** (headless
usage-endpoint replay with the user's cookies). Of the four documented options,
**Option 1 was chosen: keep Source A, add an explicit informed-consent gate
before login** — implemented 2026-07-09 (see the "Source A consent gate" bullet
above and `docs/TOS_REVIEW.md`'s Decision section, including its noted scope
limitation). Option 3 (pivot to the official OAuth usage endpoint, ROADMAP #12)
remains the tracked durable fix — this consent gate is an interim mitigation, not
a replacement for it. Note: the **App Store variant excludes Source A**
(`#if !APPSTORE`), so none of this touches the MAS submission.

### Post-v1.1.0 hardening (2026-07-03, all shipped)
- **CI** — `.github/workflows/ci.yml` runs `swift test` + full build + APPSTORE-variant
  build on every push/PR (macos-15, green in ~40s). Closes ROADMAP #2.
- **Trademark/brand sweep** (ROADMAP #3) — "not affiliated with Anthropic / Claude is
  a trademark" disclaimer added to `PRIVACY.md` + the **live** GitHub Pages privacy
  page; `anthropic` removed from the App Store keyword doc.
- **Resubmit-ready App Review assets** — `docs/APP_STORE_REVIEW_NOTES.md`: paste-ready
  Notes-for-Reviewer (no-account explanation, Show-sample-data steps that pre-empt the
  2.1 empty-state rejection), a ~25s PII-free demo recording script, and a pre-resubmit
  checklist. **Demo video still needs to be recorded by Yasir** (no display in-agent).
- **Launch prep** (ROADMAP #5) — README "How it compares" table (vs ccusage vs `/usage`)
  + FAQ; login section updated to the email-first flow.
- ROADMAP #1 (rescue ASC scripts) was already done: `Scripts/release/` is git-tracked.

**GitHub + Homebrew are at v1.1.0 (email-first login); the App Store is still v1.0.0 (2026-07-03).**
- **v1.1.0 — email-first login (2026-07-03).** New native "Sign in with Email"
  step drives claude.ai's magic-code login: prefills + submits the email form,
  reveals the WebView only at the code screen, degrades to the raw page if the
  form can't be prefilled (8s Swift-side timeout), logout wipes the remembered
  email, mock mode skips the step. All `#if !APPSTORE` (Source A), so this does
  **not** ship to the App Store variant. Built via brainstorm→spec→plan→
  subagent-driven-development (specs/plans under `docs/superpowers/`). 200 tests.
  Notarized GitHub release live
  (https://github.com/OmerYasirOnal/UsageMeter/releases/tag/v1.1.0), tag pushed,
  Homebrew cask (`OmerYasirOnal/homebrew-tap`) bumped to 1.1.0 (sha256
  `f54fde24…`), /Applications updated. VERSION file + project.yml at 1.1.0/8.
  ⚠️ The tap's 1.0.0 bump had never been pushed (local was 0.2.3, remote 1.0.0) —
  reconciled during this release; the cask now points at 1.1.0.

**Prior milestone — UsageMeter v1.0.0 (2026-07-03):**
- **Mac App Store:** 1.0.0 (build 7, local-only `APPSTORE` variant) is
  `WAITING_FOR_REVIEW`, submitted 2026-07-03. The old 0.2.0 submission was pulled
  (queue reset accepted, per Yasir), the same version record was renamed to 1.0.0,
  build 7 attached, and the two listing screenshots were replaced with fresh
  **local-only Kiln** shots (dashboard + popover, captured from the archived store
  build with `USAGEMETER_DEMO=1`, composed to 2880×1800 via `caption.swift`).
  Auto-release after approval. Build/submit flow was fully headless
  (`build_v1.sh` + `asc.py`/`submit.py`/`upload_shot.py` in the session scratchpad;
  local ASC key at `~/.appstoreconnect/`).
- **GitHub:** notarized full-variant release **v1.0.0** is live
  (https://github.com/OmerYasirOnal/UsageMeter/releases/tag/v1.0.0), tag pushed,
  **Homebrew cask** bumped to 1.0.0 (sha256 updated). /Applications updated too.

> **Next:** wait for Apple's verdict (~24–48 h; email to the account holder). If
> rejected, fix per the notes and resubmit the same 1.0.0 record. Screenshot note:
> store shots must stay **local-only** (account-feature imagery would re-trigger the
> 2.3.1 metadata-mismatch risk that killed the original full build).

### What was done for this submission (2026-07-01)
- **Local-only build 3** — `SWIFT_ACTIVE_COMPILATION_CONDITIONS: APPSTORE`,
  `ITSAppUsesNonExemptEncryption=NO`; app target renamed **`UsageMeterApp`** to fix a
  scheme-name collision with the SwiftPM `.executable(name: "UsageMeter")` that had
  produced an EMPTY archive (surfaced as export "Unknown Distribution Error").
- **Runtime "Show sample data (preview)" toggle + banner** (Settings) so App Review
  sees a populated dashboard on a data-less Mac — fixes the 2.1 empty-state rejection.
  The demo gate now fires on the `USAGEMETER_DEMO` env var OR the persisted setting.
- **App Store Connect** (app `6786227263`, version `23ab8b3b`, review submission
  `f6f67f7d`): 2 local-only screenshots (dashboard + insights), description with the
  "not affiliated with Anthropic" disclaimer, keywords (dropped `anthropic`), App
  Review Notes, App Privacy = **Data Not Collected**, Age **4+**, Price **Free**,
  Content Rights = No, Copyright, PrivacyInfo reason `0A2A.1`→`3B52.1`. Automated via
  the ASC REST API (`scratchpad/asc.py`, local ASC key) + Playwright for the
  web-only forms (age rating, price, privacy).

## Links

- **Repo:** https://github.com/OmerYasirOnal/UsageMeter (public, MIT)
- **Release v1.2.1 (Latest):** Developer-ID-signed, notarized + stapled
  `UsageMeter-macOS.zip` — opens with a normal double-click, no quarantine
  workaround. Also `brew install --cask omeryasironal/tap/usagemeter`, and the Mac
  App Store (local-only build, app id 6786227263).
- **Privacy policy:** `PRIVACY.md` + GitHub Pages
  https://omeryasironal.github.io/UsageMeter/privacy.html (live).

## What's done

- **M1** — menu-bar shell + Source B engine (scanner/parser/pricing/aggregator/store,
  incremental, dedup, skips `subagents/` + `isSidechain`) + Source C status. Verified
  against the real `~/.claude/projects` (116 session files).
- **M2** — claude.ai account login (`WKWebView`, isolated `WKWebsiteDataStore`,
  logout wipes it). Endpoint discovered empirically:
  `GET https://claude.ai/api/organizations/{org}/usage`. **Email login reliable;
  Google works via a real popup window** (`createWebViewWith`). After login it
  auto-navigates to the Usage page and the window auto-closes on capture. Headless
  refresh via `LiveAccountUsageClient`, adaptive cadence, local-only fallback.
- **M3** — Dashboard (Swift Charts usage history w/ range filter, Insights cards,
  12-month activity heatmap, by-model/by-project, Claude Code summary, **CSV + PNG
  export**), **notifications** (50/75/90% + smoothed burn-rate), **appearance**
  (System/Light/Dark), launch-at-login, coral accent tint everywhere.
- **Account data is correct** — `utilization` is a **0..100 percent** (not a
  fraction); windows are primary, `limits[]` is the fallback. Real **spend** comes
  from `spend.used`; the Claude Code dollar figure is relabeled **"API value"**
  (subscription value, not real spend; toggle in Settings).
- **Open source** — README, CONTRIBUTING, MIT LICENSE, topics, v0.1.0 release.
- **Demo mode** — `USAGEMETER_DEMO=1` / `make demo` injects synthetic data for shots.
- **Confirmed-bug batch (2026-07-02)** — the 7 CONFIRMED bugs from the multi-agent
  deep review fixed in one batch (branch `fix/deep-review-bug-batch`, plan in
  `docs/superpowers/plans/2026-07-02-confirmed-bug-batch-fixes.md`): incremental
  cache survives relaunches (mtime tolerance); no-op refreshes no longer rewrite
  cache.json every tick (~13 MB/min saved); an empty scan (sandbox bookmark
  failure) can no longer wipe cached stats; pricing updated to official rates
  (opus 5/25, fable/mythos 10/50); `usage.cache_creation` TTL split parsed and 1h
  writes priced ×2 (cache v2→v3, one-time full re-parse); transient account
  failures serve the last good value for ≤30 min; auto-refresh survives the
  sample-data toggle. Remaining review findings (UX/perf/distribution) are in the
  review report, unfixed.
- **App Store 0.2.1 UX package (2026-07-02, ready to ship after Apple's 0.2.0
  verdict)** — fixes the review's three APPSTORE-build UX gaps (branch
  `feat/appstore-021-ux`, plan `docs/superpowers/plans/2026-07-02-appstore-021-ux-package.md`):
  popover empty state now offers the sandbox "Grant access to ~/.claude…" CTA
  (plus a "Scanning…" first-load state); account-dependent Settings/privacy copy
  is compiled out of the APPSTORE build; **notifications work locally** — new
  `DailyBudgetPolicy` (Kit, tested) alerts once/day when today's API value
  crosses a user-set budget (Settings ▸ Notifications, $0 = off), no account
  needed; APPSTORE menu bar defaults to showing today's API value. Both build
  variants verified (`swift build` and `swift build -Xswiftc -DAPPSTORE`).
  Version/build numbers NOT bumped yet — do that when submitting 0.2.1.
- **Phantom-logout ROOT CAUSE + v0.2.3 (2026-07-02)** — the "logged out after
  a relaunch" incident class was never a real logout: `WKWebsiteDataStore
  (forIdentifier:)` doesn't load on-disk cookies until a WebView spins up its
  network process, so post-relaunch reads saw an empty store and flipped auth
  false while 18 claude cookies sat intact on disk. Fix: zero-frame warmup
  WebView at AccountAuth init + reconcile retries (3s) that RE-assert auth when
  cookies appear. Verified live twice ("cookies present (attempt 1) → keeping
  session"; no re-login needed). Shipped as notarized v0.2.3 (GitHub +
  Homebrew cask bumped). Earlier same-day hardening kept: replay uses the
  WebView's Safari UA; cookie write-back stays unwired.
- **App Store 0.2.2 prepped (2026-07-02)** — decision: keep 0.2.0 in review
  (pulling it resets the queue + invites metadata mismatch); build 0.2.2 (5)
  (`APPSTORE` local-only variant) archived headlessly (xcodebuild + ASC API
  key) and UPLOADED to App Store Connect. Verdict-day checklist + What's-New
  copy: `docs/appstore-0.2.2-submission.md`. MVP policy unchanged (local-only
  store build; all new features are local so they ship in both variants).
- **v0.2.2 released + Homebrew tap (2026-07-02)** — notarized GitHub release
  `v0.2.2` (Kiln, curtain, forecasts, tabbed Settings, app-wide theme, update
  check, quartile heatmap, Team Stage 0). New public repo
  `OmerYasirOnal/homebrew-tap` → `brew install --cask omeryasironal/tap/usagemeter`
  (update the cask's version+sha256 on each release). ⚠️ Repeated same-day
  logouts: root-cause candidate = replay UA ≠ WebView UA (Cloudflare clearance
  is UA-bound) → replay now sends the Safari UA; cookie write-back UNWIRED
  (kit code+tests remain); os.Logger (subsystem com.omeryasir.usagemeter,
  category account) records auth transitions for the next incident.
- **Team snapshot Stage 0 (2026-07-02)** — branch `feat/team-snapshot`, spec
  `docs/superpowers/specs/2026-07-02-team-snapshot-design.md`: serverless
  team/admin first step. `TeamSummary` (`.umteam`, schemaVersion 1, stats-only —
  a test locks "no project/path leakage") + `TeamMemberRow` in Kit;
  Dashboard ▸ Export ▸ "Team summary (.umteam)"; Team card imports files
  (panel + drag-drop), persists copies under App Support/UsageMeter/team/
  (newer file per member wins), table (tokens/API value/7-day Δ/last active) +
  per-member bar chart. Stage 1 (Supabase backend, invites, consent flow)
  stays a separate spec cycle. Also this session: popover Settings button fixed
  (`openSettings` action), GitHub update check (daily silent + About button +
  popover row), heatmap quartile levels, VERSION bumped to 0.2.2 (5).
- **Settings rebuild + app-wide appearance + chart analysis (2026-07-02)** —
  branch `feat/settings-appearance`, spec
  `docs/superpowers/specs/2026-07-02-settings-appearance-analysis-design.md`:
  (1) theme override now applied as `NSApp.appearance` from AppModel (per-view
  `preferredColorScheme` removed) — **fixes the popover-window appearance
  quirk** at the root; window chrome/materials/menus all follow the setting;
  (2) Settings rebuilt as a tabbed panel (General / Data / Notifications /
  Account / About, width 560, version row in About; folders editor keeps its
  commit-on-focus-loss lifecycle, plus commit-on-tab-leave); (3) charts:
  hover tooltip on Usage History (nearest-day rule + material card),
  "+34% vs previous 7 days" week-over-week insight card
  (`DashboardMetrics.weekOverWeekChange`, complete-days windows, nil without a
  baseline), GitHub-style month labels on the Activity heatmap. 171 tests.
- **Forecast analytics + durable login (2026-07-02)** — branch
  `feat/forecast-analytics`, spec
  `docs/superpowers/specs/2026-07-02-forecast-analytics-design.md`: (1)
  `IntradayProfile` + `DayEndForecast` in Kit — day-end projection from the
  user's own 14-day intraday rhythm (honesty gates: ≥3 qualifying days,
  fraction floor 0.05, early-morning silence) surfaced as an "On pace today"
  insight card and a translucent projected-remainder segment + dashed rule on
  today's history bar (7D/30D); (2) 7-day trailing moving-average line
  (calendar-window, gaps count as zero; `Theme.dataMuted`) on 30D/90D/All;
  (3) "Weekly rhythm" card — average tokens by weekday over 12 weeks, today's
  weekday emphasized; (4) **durable login** — `LiveAccountUsageClient` hands
  Set-Cookie headers back (`onSetCookies`) and `AccountAuth.storeCookies`
  persists rotated/extended claude.ai session cookies into the WebKit store,
  so the login self-renews with every refresh instead of dying at the original
  cookie expiry. 169 tests. Visual pass on the new dashboard cards still owed
  (user was active; no synthetic screenshots taken).
- **Login-flow curtain (2026-07-02)** — branch `feat/login-curtain`, spec
  `docs/superpowers/specs/2026-07-02-login-flow-polish-design.md`: after sign-in
  the claude.ai usage page is never shown — a native "Signed in ✓ / Fetching your
  usage…" curtain covers the WebView while the hidden hop fires the capture, then
  the window closes in 0.8 s (was a visible 2.5 s dwell on the usage page). New
  `LoginFlowModel` phase reducer in Kit (10 tests; 154 total). 15 s timeout lifts
  the curtain with a Retry banner. Google hardening: live WKWebView harness proved
  the OAuth popup reaches Google's real sign-in page (no UA block at that stage);
  UA bumped to Safari 26.0 for the credential step, popup centered over the login
  window with live title, dev-era "Usage Page" toolbar button removed, window
  slimmed to 640×760. Live credentialed login still to be user-verified.
- **Kiln redesign + usability foundation (2026-07-02)** — branch `feat/kiln-design`,
  plan `docs/superpowers/plans/2026-07-02-kiln-design-foundation.md`, from the
  5-lens design review: duotone identity (teal chrome #0F766E/#2DD4BF +
  terracotta data ink #C2410C/#FB923C) replacing the borrowed Claude coral;
  adaptive light/dark tokens via `Color(light:dark:)` (old values failed WCAG
  contrast); color-as-state (numerals/menu-bar neutral until ≥75%); popover
  re-hierarchy (single session hero + big reset countdown, compact weekly rows,
  de-duped block/status/copy); keyboard shortcuts (⌘R/⌘,/⌘D/⌘Q/Esc); native
  card fills + heatmap opaque ramp; Reduce Motion + VoiceOver labels; en_US USD
  estimates; icon regenerated in fired terracotta. Known minor: the appearance
  override doesn't recolor the popover WINDOW (follows system; pre-existing).
  ⚠️ Bundle-ID unification (0.2.1) reset local settings + claude.ai login once.
- **Source-B performance trio (2026-07-02)** — branch `perf/source-b-trio`, plan
  `docs/superpowers/plans/2026-07-02-source-b-performance-trio.md`: (1)
  **append-offset parsing** — `CachedFile` carries `parsedBytes`/`parsedLines`;
  the active session file (60 MB ≈ 0.62 s/tick before) now parses only the
  appended tail; (2) **store-time dedup** — records stored once globally with
  deterministic sorted-path ownership (was 51,819 stored vs 21,591 unique ⇒
  ~2.4× smaller cache.json/memory/encode); file removals trigger a full rebuild
  so suppressed duplicates are recovered; (3) **lazy cache load** — the JSON
  decode moved out of `AppModel.init` (main thread) into first access inside the
  `DataEngine` actor. Cache v3→v4 (one-time rebuild).
- **Sandbox-ready** — `ClaudeFolderAccess` (security-scoped bookmark for `~/.claude`),
  additive (non-sandbox build unaffected); `UsageMeter.entitlements` provided.
- **Xcode target** — `project.yml` (XcodeGen) → `make xcodeproj`; `xcodebuild`
  BUILD SUCCEEDED. Only manual step: set Development Team, then Archive.
- **App icon** — `make icon` (`Scripts/make_icons.sh` + `Scripts/icon/render.swift`)
  generates the icon **from code** with pure CoreGraphics (headless, no display):
  a Claude-coral squircle + a bright filled gauge arc showing the consumption level
  (concept `gaugefill`, chosen unanimously by a 4-lens design panel). Each size is
  rendered **natively** so small sizes drop the track/needle and thicken the arc for
  16px legibility. Outputs `Resources/AppIcon.icns` (used by `make app`) and
  `Resources/Assets.xcassets/AppIcon.appiconset/` (used by the Xcode/App Store target,
  `ASSETCATALOG_COMPILER_APPICON_NAME: AppIcon`). Both build paths verified to embed
  the icon (`make app` → `CFBundleIconFile`; `xcodebuild` → `Assets.car` +
  `CFBundleIconName`).
- **217 tests pass** (`make test`). App installed at `/Applications/UsageMeter.app`.

## Build / run cheatsheet

```bash
make test       # 217 headless tests
make run        # build + launch UsageMeter.app
make install    # build + copy to /Applications
make demo       # launch with synthetic data (for screenshots)
make xcodeproj  # generate the Xcode app target (needs XcodeGen)
```

## Gotchas / key implementation notes

- **`utilization` is 0..100, NOT 0..1** — do not multiply by 100 (this caused a
  100%-everywhere bug). See `AccountUsageDecoder.decodeExact`.
- **Screenshots can't be auto-captured** in the agent env (no display; ImageRenderer
  headless breaks SF Symbols + ScrollViews). Use a real window via `make demo`.
- **`make app` = ad-hoc, unsandboxed** (for GitHub download). The **Xcode/`project.yml`
  path is the sandboxed App Store target.** Two build paths on purpose.
- **App icon is code-generated** — regenerate/tweak via `make icon` (edit
  `Scripts/icon/render.swift`; the `gaugefill` case is the shipping concept).
- **Menu-bar glyph is a rendered dynamic gauge (`MenuBarGaugeRenderer`, since
  2026-07-09), not the SF Symbol.** ⚠️ A live `Canvas` mark (`GaugeGlyph`) still
  does **not** render in a MenuBarExtra label (AppKit snapshots the label to a
  *template image*; Canvas draws blank and breaks the layout). The fix that
  shipped: pre-render the gauge to a template `NSImage` with CoreGraphics
  (`MenuBarGaugeRenderer.render(percent:)`, driven by `GaugeGeometry`'s pure
  fill-fraction math) instead of drawing it live — same precedent as the app
  icon script. If a custom menu-bar mark is ever changed again, keep pre-
  rendering to a template image; don't reach for a live `Canvas`.
- Login auto-close triggers on `auth.lastCaptured` (real usage capture), never while
  typing credentials.

## TODO (next session, roughly in order)

1. ~~**README screenshots**~~ — ✅ **done 2026-07-02**: captured from the REAL app
   with real data (per Yasir — no demo mode) via `screencapture -l <windowID>`
   (window IDs from `CGWindowListCopyWindowInfo`; popover opened by AppleScript-
   clicking the menu-bar item). `docs/screenshots/{dashboard,popover}.png`,
   embedded in README. Note: shots show real project names — re-capture if that
   ever becomes a concern.
2. ~~**Verify the Pages privacy URL is live.**~~ — ✅ **done 2026-07-09**: `https://omeryasironal.github.io/UsageMeter/privacy.html` returns 200.
3. ~~**App icon**~~ — ✅ **done** (code-generated `gaugefill`; `make icon`).
   Menu-bar glyph is a code-rendered gauge ring (`MenuBarGaugeRenderer`) whose arc
   fills to the live session % in the gauge-brand purple (amber ≥75%, red ≥90%) —
   a colored, non-template `NSImage` shown `.renderingMode(.original)`. A live
   `Canvas` still can't render in a menu-bar label (AppKit snapshots it), which is
   why it's pre-rendered rather than drawn live.
4. ~~**Notarize the GitHub download**~~ — ✅ **done 2026-07-02, shipped as v0.2.1.**
   Developer ID Application cert created (via the web portal with the CSR at
   `~/.appstoreconnect/developer_id/`; identity #4 in the login keychain, team
   9X8FDSW5D8), `make release-app` runs the full sign→notarize→staple→zip flow
   (notarytool profile `usagemeter-notary` / ASC key). v0.2.1 GitHub release is
   Developer-ID-signed + Apple-notarized + stapled — opens clean (verified with a
   quarantined-download simulation: `spctl` → "Notarized Developer ID"). App Store
   submission still pending (0.2.0 in review).
5. ~~**App Store scope decision**~~ — ✅ **done: Option A (local-only).** `#if APPSTORE`
   compiles out Source A (verified: WebKit not linked); `PrivacyInfo.xcprivacy`
   bundled; listing copy in `docs/APP_STORE_LISTING.md`. GitHub build stays full A+B+C.
6. ~~**App Store Connect** — app record, category, price, privacy label, screenshots,
   Archive → upload → Submit~~ — ✅ **done: approved; 1.0.0 → 1.2.1 have all shipped
   through review, 1.2.1 live since 2026-07-10.**
7. **Optional polish** — GRDB/SQLite migration (large history), accessibility pass,
   Turkish localization, broader real-world testing, in-app "what's new".

## Recommendations (agent's opinion)

1. **Get the Apple Developer account first** — even before the App Store, it lets you
   **notarize the v0.1.x GitHub download** so users don't see the "unidentified
   developer" warning. That single step makes the free download feel trustworthy and
   is worth more short-term than the App Store.
2. **Ship the App Store build local-only** (Claude Code stats + status; no claude.ai
   login). It approves cleanly, markets honestly as "100% private, no account needed,"
   and the full A+B+C build stays on GitHub for power users. Attempt the full build on
   the App Store only later, with review history behind you.
3. **Keep "Data Not Collected" front and center** — it's true and a real
   differentiator vs paid alternatives.
4. **Treat Source A as inherently fragile** — it's an unofficial endpoint. The
   `account_capture.json` / `account_discovery.json` mechanism is the debugging tool
   when the shape changes; keep the heuristic fallback. Don't over-invest in Source A
   for the App Store version.
5. **Screenshots + an app icon are the highest-leverage polish** for perceived
   quality right now — small effort, big "real product" payoff.
6. **Don't rush submission.** Order: notarize download → icon → screenshots → decide
   App Store scope → submit. Everything technical is already in place.
