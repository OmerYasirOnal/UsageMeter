# Project status: UsageMeter

_Last updated: 2026-12-27. Read this first when resuming. Older history is in git
(`git log -- docs`)._

## Where things stand

| Channel | Live version | Notes |
|---|---|---|
| GitHub Releases | 1.3.0 | signed, notarized |
| Homebrew (`OmerYasirOnal/homebrew-tap`) | 1.3.0 | the cask needs a new version and sha256 per release |
| Mac App Store (app id 6786227263) | 1.2.1 | 1.3.0 was rejected on 2026-08-06 under 4.1(c), for "Claude" in the subtitle |

**1.4.0 (build 13) is on `main` since 2026-12-27 (merge c419c16) and the website is live. The app itself
is not released: the site describes 1.4.0 while its download is still 1.3.0.** GitHub's CI had not run
yet at the merge (no free Mac runner); all its steps passed on the owner's Mac.
On 2026-12-26 build 12 was uploaded to App Store Connect and the 1.4.0 version page was filled
in (texts, five screenshots, review notes, build, subtitle without "Claude"). It is
"Prepare for Submission": not submitted.
**Build 12 is out of date:** build 13 and the redrawn screenshots have to be uploaded first.

Changed on 2026-12-27, in build 13:
- Claude limits were wrong: `CLAUDE_CODE_DISABLE_NONESSENTIAL_TRAFFIC` made Claude Code answer
  with an old copy or nothing, and the app then showed a three-day-old status line file.
  The setting is gone, and a file older than the last live answer or 12 hours is ignored.
- The popover shows what is left; the limits beside the closest one are chosen in Settings.
- No Dock icon, also while a window is open (so the windows are not in Cmd+Tab either).

Added on 2026-12-26: tokens per limit window (popover and Limits),
the light `get_usage` request for Claude limits (0.3 s of CPU against 8 s), no log walking
for a closed dashboard, `make screenshots`, redrawn pictures, `dev.yml` for a `develop`
branch, `README.tr.md` and `docs/tr/`. The app icon is now "Odak" (chosen by the
owner). The website (`docs/`, both
languages, `llms.txt`) and the portfolio page describe 1.4.0: publish them with the release.
Waiting on the owner: "hazır" before any push or GitHub setting (commands in `RELEASING.md`).

- Limits come from the providers' own tools (`claude -p` with a `get_usage` request, `codex app-server`,
  `agy usage`). The status line and the Codex logs are fallbacks; the status line alone was
  not enough because it does not run in the Claude desktop app. The terms of these tools
  have not been reviewed for this use.
- The embedded claude.ai login, cookie replay, Keychain and OAuth code are gone. The old
  session is erased on first launch.
- The dashboard is built on `snapshot.ledger` (day × project × model). It shows tokens only.
  The price table and all cost code were removed, by Yasir's choice.
- The menu bar shows only a gauge, filled to the fullest limit: the system color with a dot,
  amber with a triangle from 75%, red with an exclamation mark from 90%. It is never animated.
  Names, percentages and tokens are choices in Settings. The popover ("Odak", chosen by
  Yasir from three designs) shows the limit closest to full large, the limits chosen in
  Settings as cards, and today's total. Nothing in it repeats: the dial moves on opening and on a click
  only. Heatmap, Compare, MCP & Skills and Team are off until switched on: the most-upvoted
  complaint about similar apps is that they are bloated.
- Subagent tokens are counted, and the last line of a streamed reply counts instead of the
  first, so totals are higher than in 1.3.
- Memory: idle about 35 to 50 MB instead of about 210, first scan peaks near 110 MB instead
  of about 490. First scan of about 9 GB: 8 s instead of 23 s. (Compared with the earlier
  1.4 work, not measured against 1.3.) With the Odak popover the installed app showed 55 MB,
  62 MB at peak, after 80 minutes (2026-12-26).
- `docs/` is the public site (`index.html`, `support.html`, `privacy.html`, `404.html`).
  No `robots.txt` on purpose: crawlers ignore it below the host root.
- The store build has no code that starts a program (`UsageMeterDirect` is not linked).
- The menu-bar redesign and the release preparation (`CHANGELOG.md`, `make dev`, the CI
  update, a tag workflow that makes a draft release, the cask script) are both merged into
  `feat/multi-provider-chatgpt-agy`, not pushed. How releasing works:
  [`RELEASING.md`](RELEASING.md). The tag workflow has never run.

## Before releasing

- [ ] Click through the real app once: notifications, exports, sign-in help.
- [x] Sandboxed build, by hand on 2026-12-26: granting, removing and granting again works and
      survives a relaunch. Only the two folders can be read, and nothing can be written after a
      relaunch.
- [ ] VoiceOver by ear. Only the labels were checked: Daily Log and Settings in the running
      app, the popover in the code.
- [ ] App Store, in this order:
      1. Done on 2026-12-27: the site, support page and 1.4 privacy page are live.
      2. Upload build 13 and the five new screenshots, and select the build on the page.
      3. Press "Update Review" on the 1.4.0 page. Release after approval is automatic.
      China mainland is already "Not Available", so its declarations are not needed; App Store
      Connect shows the notices anyway.
- [ ] Next version: `resetCache()` does not reset `LiveUsageTracker`. With an extra Claude folder
      added, removing `~/.claude` keeps its last 5 hours in memory until the app quits.
- [ ] GitHub release and Homebrew cask, steps in [`RELEASING.md`](RELEASING.md). For
      releases built in GitHub Actions, add its secrets and reviewer first.
- [ ] GitHub repository settings (proposed, none applied): new description (the old one
      still says Claude only and "cost"), homepage set to the website, topics `codex`,
      `chatgpt`, `openai`, `menu-bar`, `token-usage`, unused wiki and projects off, delete
      merged branches, require CI on `main`, private vulnerability reporting.
- [ ] Click the menu-bar item of the installed app twice: the window must show its content and
      the dial must fill from zero both times. (An earlier 1.4.0 build opened it empty on
      macOS 27, and the refresh on opening relies on the same visibility check as the dial.)
- [ ] CI has never built the 1.4.0 code (last run: 1.3.0). The first pull request to
      `main` will tell; it builds with the Xcode of `macos-26`, older than this Mac's.
- [ ] After merging, check that `/STATUS.md` on the website gives 404. Today the working
      notes are served there; they stay readable in the public repository either way.
- [ ] The personal site's UsageMeter page (repo `portfolio`) describes 1.4.0: merge it only
      after the release.
- [ ] Decide whether the old Firebase project is still running and should be deleted.

## Release credentials (on this Mac, never in the repo)

- Developer ID Application certificate in the login keychain, valid until 2031-08-07. A new
  one can only be issued by the account holder in the developer portal.
- Notary profile `usagemeter-notary`; App Store Connect API key in `~/.appstoreconnect/`.

## Gotchas

- **Two build paths on purpose.** `make app` is the unsandboxed download; `project.yml` is the
  sandboxed store target.
- **Menu-bar label.** AppKit snapshots it, so a `Canvas` draws blank and a `TimelineView`
  loops forever. The gauge is drawn ahead into an `NSImage` (`MenuBarGaugeRenderer`).
- **Store screenshots** may show only what the store build can do. Showing Claude limit
  percentages risks a 2.3.1 rejection.
- **`percent` is 0 to 100**, not a fraction.
