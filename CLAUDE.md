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
| Claude limits | Claude Code itself, a `get_usage` control request (`claude -p`, app target); fallback: the file its status line saves | app-side `ClaudeCLILimits`, `ClaudeUsageReport`, `LocalClaudeLimitsClient`, `StatusLineBridge` |
| Claude Code tokens | `~/.claude/projects/**/*.jsonl` | `ClaudeCodeSource` and its pipeline |
| ChatGPT limits | `codex app-server` (`account/rateLimits/read`); fallback: newest `rate_limits` in its logs | app-side `CodexAppServer`, `CodexUsageClient` |
| Codex tokens | `~/.codex/sessions` | `CodexUsageTracker` |
| AGY limits | `agy usage --json` | `LiveAntigravityUsageClient`, app-side `AntigravityCLIRunner` |
| Claude status | `status.claude.com` | `StatusClient` |

Rules that came out of the 1.4 review:

- **Never use Claude's own credentials** (Keychain, cookies, OAuth tokens). Limits come
  from the providers' own tools. The `get_usage` request is undocumented for this: it
  runs only on versions checked, and never sends a message, so no model is called.
  Keep `skip_behaviors`: without it the tool reads every session log first (8 s of CPU).
  Never set `CLAUDE_CODE_DISABLE_NONESSENTIAL_TRAFFIC` for it: the answer is then an old copy.
- The status line does not run in the Claude desktop app, so it is only a fallback.
- **`StatusLineBridge` edits the user's `settings.json`**: only on a click, only the
  `statusLine` key, keeping their previous command and a backup, and undoable.
- Never run a provider's *logout*: it would sign the user out of their own tools.
- A limit whose window has reset is dropped, not shown; older readings show "as of".

`APPSTORE` is defined for the Xcode app target only, **not for `UsageMeterKit`**. It
leaves out command-line tools, the status line setup and the config audit. Code the store
binary must not contain goes in `UsageMeterDirect`, which only the direct build links;
`Scripts/release/build_appstore.sh` checks the archive for it.

## Privacy hard rule (state it in UI + README)

**Never keep or show conversation text.** The Claude parser decodes only `type`,
`isSidechain`, `requestId`/`uuid`, `timestamp`, `message.id`, `message.model`, `message.usage.*`; the
Codex reader only token counts, model, working folder, and rate limits. `UsageRecord` has no field that
could hold content. Caches (`~/Library/Application Support/UsageMeter/`) contain
project paths, including the user name, and never leave the machine.

## Purpose

Answer "on which day, for which project, with which model, how much?" and warn before
a limit. `snapshot.ledger` (`UsageLedger`) is the one source for such views;
`ProjectResolver` folds worktrees and subfolders into their repository. The UI shows tokens only,
never dollar amounts, and there is no price table. `LiveUsageTracker` answers the same for the last 5 hours, in memory.
Replies are not comparable between Claude Code and Codex, which logs smaller steps.

## Layout

- `Sources/UsageMeterKit/`: headless, tested engine.
  - `Account/` Claude limits; `ClaudeCode/` log pipeline, forecasts;
    `Providers/` Codex and AGY; `Status/`; `Store/` caches; `Models/`;
    `Engine/` `DataEngine`, dashboard metrics, notifications, update check, advisor.
  - `Models/ProviderLimits.swift` gives every provider one shape: `snapshot.limits(for:)`.
- `Sources/UsageMeterDirect/`: status line setup and update check, direct download only.
- `Sources/UsageMeter/`: SwiftUI shell. `AppModel` bridges to the engine;
  `Dashboard/DashboardState.swift` holds the sections, filters and shared pieces, `ChartKit.swift` the chart parts;
  `AppModel+Providers.swift` decides visibility and state per provider; `ProviderViews.swift`
  has the shared setup view; `Providers/` holds everything `#if !APPSTORE`.
- `Tests/UsageMeterKitTests/`: fixtures and mocks, no network or real user data.

## Build / run

- `make test` → `swift test` (headless, no network or real data needed).
- `make app`  → checks that `VERSION` and `project.yml` agree, then assembles `UsageMeter.app` (release) with a proper `Info.plist` + icon.
- `make icon` → regenerates the app icon **from code** (pure CoreGraphics, headless)
  → `Resources/AppIcon.icns` + `Resources/Assets.xcassets/AppIcon.appiconset/`. Edit
  the design in `Scripts/icon/render.swift` (shipping concept = the `odak` case).
- `make run`  → assembles and launches the menu-bar app.
- `make screenshots` → redraws the README, website, link preview and store pictures from the
  real views with sample data (`Scripts/screenshots/`). Run it after a visible change.
- Opens in Xcode 26 via `File ▸ Open` on `Package.swift`.

## Key implementation notes

- **Dedup is global** (across files), keyed by `requestId ?? message.id ?? uuid`. Claude Code
  writes a line per content block and early lines hold a partial output count, so the line
  with the largest output counts (`uniqued()`). Keeping the first lost 8% of output.
- **Subagent work counts** toward tokens and responses but not sessions. Skipping it
  lost about 12% of tokens and 21% of output on a real machine.
- **Incremental scan**: `UsageStore` caches parsed records per file keyed by
  path + (mtime with sub-second tolerance, size); unchanged files are never
  re-read, and files that only GREW are parsed from the stored byte offset
  (append-only fast path — the active session file no longer costs a full
  re-parse every tick). Records are stored globally deduped (deterministic
  sorted-path ownership); when a file goes away only files marked `hasCopies` are read
  again, to recover responses it owned. Files are parsed four at a time. During active
  work the cache is written every 10 minutes, and on the next idle tick. Raise
  `CacheData.currentVersion` when the format or the counting changes.
- **Memory**: records stay in RAM once, about 100 bytes each (`ResponseID` is a 16-byte
  hash, model and project texts are shared), and the cache file is binary (`CacheCoding`).
  Decoding the old JSON cache peaked at hundreds of MB. Avoid whole-history copies.
- **Day grouping** uses the local calendar (what a user means by "today"); the
  5-hour block math uses UTC hour boundaries (matches Claude Code billing windows).

- **Menu-bar label**: AppKit snapshots it, so no `TimelineView` or `Canvas` in it. It takes one
  image and one text, and ignores the text's color and weight: only the image can warn.
- **Popover**: no `ScrollView` without a fixed height; on macOS 27 it collapses to nothing.
- **No repeating animation** anywhere in the menu bar or popover (no `repeatForever`, no
  fast `TimelineView`): an earlier version burned 95% CPU. Motion happens once, on opening or
  a click, and respects Reduce Motion. `LimitFocus` (Kit, tested) decides what the popover shows: the fullest limit large, the
  ones chosen in Settings as cards, all as "left". The dashboard and menu bar show "used".
  The dial is Core Animation layers (`FocusDial`): the same sweep in SwiftUI cost 0.4 s of CPU per
  opening. Hidden windows are detected with `onWindowVisibility`, not `onDisappear`.
- **Dashboard sections**: `DashboardSection.isExtra` ones are off until switched on.
- **Burn rate** is smoothed from the start of the cycle, with at least 30 minutes of
  observation and 25% used; alerts are de-duplicated per reset time.
- **First scan** of a large history takes a while (about 8 s for 9 GB), so limits and
  status are shown first through `refreshAll(onPartial:)`.
- **Failing limit sources** are asked again after 1, 5, 15, then 30 minutes, at once on a
  manual refresh or when the network returns.
- **Log values are untrusted input**: counts, names and dates go through `Untrusted`.

Open work is in [`docs/ROADMAP.md`](docs/ROADMAP.md).
