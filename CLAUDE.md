# CLAUDE.md: UsageMeter project memory

A native macOS **menu-bar app** that shows Claude, ChatGPT and AGY usage limits and
local token history. Swift 6 + SwiftUI, menu-bar-only (`LSUIElement`), SwiftPM plus an
XcodeGen target for the App Store.

> **Resuming?** Read [`docs/STATUS.md`](docs/STATUS.md) first.

## Sources

Every source is independent and optional; `DataEngine` (an `actor`) runs them so that a
failure in one never affects the others.

| Source | Where it comes from | Code |
|---|---|---|
| Claude limits | `~/.claude/usagemeter-limits.json`, written by our status line command, or a user script's `.statusline-limits.json` | `StatusLineBridge`, `LocalClaudeLimitsClient` |
| Claude Code tokens | `~/.claude/projects/**/*.jsonl` | `ClaudeCodeSource` and its pipeline |
| ChatGPT limits | newest `rate_limits` in Codex's session logs; optional live query | `CodexUsageClient`, app-side `LiveChatGPTLimits` |
| Codex tokens | `~/.codex/sessions` | `CodexUsageTracker` |
| AGY limits | `agy usage --json` | `LiveAntigravityUsageClient`, app-side `AntigravityCLIRunner` |
| Claude status | `status.claude.com` | `StatusClient` |

Rules that came out of the 1.4 review:

- **Never use Claude's own credentials** (Keychain, cookies, OAuth tokens). Limits come
  from the documented status line input, `rate_limits.*` (percentages are 0-100).
- **`StatusLineBridge` edits the user's `settings.json`**: only on a click, only the
  `statusLine` key, keeping their previous command and a backup, and undoable.
- **The live ChatGPT query is opt-in and off by default.** It uses Codex's token against
  an unofficial chatgpt.com address; it must stay in the app target under
  `#if !APPSTORE`, go to that one host, and never store or log the token.
- Never run a provider's *logout*: it would sign the user out of their own tools.
- A limit whose window has reset is dropped, not shown; older readings show "as of".

`APPSTORE` is defined for the Xcode app target only, **not for `UsageMeterKit`**. It
leaves out command-line tools, the live query, the status line setup and the config audit.

## Privacy hard rule (state it in UI + README)

**Never keep or show conversation text.** The Claude parser decodes only `type`,
`isSidechain`, `requestId`/`uuid`, `timestamp`, `message.model`, `message.usage.*`; the
Codex reader only token counts, model, and rate limits. `UsageRecord` has no field that
could hold content. Caches (`~/Library/Application Support/UsageMeter/`) contain
project paths, including the user name, and never leave the machine.

## Layout

- `Sources/UsageMeterKit/`: headless, tested engine.
  - `Account/` Claude limits; `ClaudeCode/` log pipeline, pricing, forecasts;
    `Providers/` Codex and AGY; `Status/`; `Store/` Codable caches; `Models/`;
    `Engine/` `DataEngine`, dashboard metrics, notifications, update check, advisor.
  - `Models/ProviderLimits.swift` gives every provider one shape: `snapshot.limits(for:)`.
- `Sources/UsageMeter/`: SwiftUI shell. `AppModel` bridges to the engine;
  `AppModel+Providers.swift` decides visibility and state per provider; `ProviderViews.swift`
  has the shared setup view; `Providers/` holds everything `#if !APPSTORE`.
- `Tests/UsageMeterKitTests/`: fixtures and mocks, no network or real user data.

## Build / run

- `make test` → `swift test` (headless, no network or real data needed).
- `make app`  → checks that `VERSION` and `project.yml` agree, then assembles `UsageMeter.app` (release) with a proper `Info.plist` + icon.
- `make icon` → regenerates the app icon **from code** (pure CoreGraphics, headless)
  → `Resources/AppIcon.icns` + `Resources/Assets.xcassets/AppIcon.appiconset/`. Edit
  the design in `Scripts/icon/render.swift` (shipping concept = the `gaugefill` case).
- `make run`  → assembles and launches the menu-bar app.
- Opens in Xcode 26 via `File ▸ Open` on `Package.swift`.

## Key implementation notes

- **Dedup is global** (across files), done in `DailyAggregator`, keyed by
  `requestId ?? uuid`. The parser may emit intra-file dupes; the aggregator removes them.
- **Subagent work counts** toward tokens and responses but not sessions. Skipping it
  lost about 12% of tokens and 21% of output on a real machine.
- **Incremental scan**: `UsageStore` caches parsed records per file keyed by
  path + (mtime with sub-second tolerance, size); unchanged files are never
  re-read, and files that only GREW are parsed from the stored byte offset
  (append-only fast path — the active session file no longer costs a full
  re-parse every tick). Records are stored globally deduped (deterministic
  sorted-path ownership); any file removal triggers a full rebuild so records
  owned by the removed file are recovered from surviving files. Cache v5.
- **Cost model** (per 1M tokens): input×rate, cache-write×rate×1.25 (5-min TTL)
  or ×2.0 (1-hour TTL, from the `usage.cache_creation` split),
  cache-read×rate×0.10, output×outputRate. Unknown families (incl. `<synthetic>`)
  → cost `n/a`. Rates verified 2026-07-02 (opus 5/25, sonnet 3/15, haiku 1/5,
  fable/mythos 10/50).
- **Pricing loading**: the app uses `Pricing.loadFromMainBundle()` (reads
  `Contents/Resources/pricing.json`, falls back to built-in defaults — never
  crashes). `Pricing.loadBundled()` (uses `Bundle.module`) is for tests/`swift run`.
- **Day grouping** uses the local calendar (what a user means by "today"); the
  5-hour block math uses UTC hour boundaries (matches Claude Code billing windows).

- **Menu-bar label**: AppKit snapshots it, so no `TimelineView` or `Canvas` in it.
- **Burn rate** is smoothed from the start of the cycle, with at least 30 minutes of
  observation and 25% used; alerts are de-duplicated per reset time.
- **First scan** of a large history takes a while (about 21 s for 9 GB), so limits and
  status are shown first through `refreshAll(onPartial:)`.

Open work is in [`docs/ROADMAP.md`](docs/ROADMAP.md).
