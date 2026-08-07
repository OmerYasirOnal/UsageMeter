# App Store listing — copy to paste into App Store Connect

This is for the **local-only** App Store build (no claude.ai login). The listing
must describe **only what that build does**: Claude Code stats + service status.
Do **not** mention the account session/weekly % feature or real spend — both are
compiled out of the App Store build (they live only in the GitHub download).

Metadata rules of thumb: **subtitle, description, and keywords can only change
with a new version submission**; promotional text is editable any time. Counts
below were measured exactly — re-count after any edit.

⚠️ **No third-party brand in the app NAME or SUBTITLE — ever.** "Claude" in the
subtitle got 1.3.0's first submission rejected under **Guideline 4.1(c) —
Design — Copycats** (2026-08-06, submission `617efaf7…`), even though earlier
versions had shipped with the same subtitle. Brand names ("Claude",
"Anthropic") may appear only in the **description / promotional text**, used
nominatively (to say what the app is compatible with) and backed by the
not-affiliated disclaimer at the end of the description.

---

**App Name:** UsageMeter
**Subtitle** (24/30 chars): `Private AI usage tracker`
**Primary category:** Developer Tools   ·   **Secondary:** Utilities
**Price:** Free
**Bundle ID:** `com.omeryasir.usagemeter`

**Promotional text** (161/170 chars):
> Reads token counts, model names, and timestamps from your local Claude Code logs — never message content. No account, no server, no telemetry. Open source (MIT).

**Description:**
> UsageMeter is a native macOS menu-bar app that shows your Claude Code usage — token counts with per-model and per-project breakdowns — read from the log files Claude Code already keeps on your Mac. Everything is computed and stored locally.
>
> WHAT IT READS, AND WHAT IT NEVER READS
>
> The parser reads only token counts, model names, timestamps, request IDs, and project folder names from each log entry. It never reads message or conversation content — the app's data types have no field that could store a message, so the rule is enforced by the code, not by a policy page. The source code is public under the MIT license, so you can verify this yourself.
>
> NO ACCOUNT, NO SERVER, NO TELEMETRY
>
> • No sign-in. The app never asks for credentials of any kind.
> • No server. Your usage history stays in a local cache on your Mac.
> • No analytics or tracking. The App Privacy label is "Data Not Collected" because nothing is collected.
> • Network access is limited to Anthropic's public status page, fetched read-only for the service badge. Your usage data is never transmitted.
>
> WHAT YOU GET
>
> • Today's token count one click away in the menu bar — and optionally in the menu-bar label itself, next to a gauge that fills as your current 5-hour usage window progresses.
> • A 5-hour session view with its token count and a live countdown to the next reset.
> • A dashboard with a usage-history chart (7-day / 30-day / 90-day / all time), a 7-day trend line, and a day-end forecast that learns your daily rhythm ("on pace today").
> • Insight cards, including week-over-week change and a weekly-rhythm view that compares today against your usual weekday.
> • By-model and by-project breakdowns with percentage shares, plus a "Model mix by project" card showing which models you use in each project.
> • A 12-month activity heatmap.
> • CSV and PNG export.
> • An optional daily token budget that notifies you once a day when today's usage crosses the amount you set.
> • A live "Claude is up / degraded / down" badge from Anthropic's public status page.
>
> HOW IT WORKS
>
> UsageMeter lives in the menu bar only — no Dock icon. A short welcome screen on first launch points you to the menu bar and asks once, through the standard macOS file-access dialog, for read access to your ~/.claude folder; after that the app scans the logs incrementally, so refreshes stay cheap. A "Show sample data" toggle in Settings previews every screen with synthetic data before you grant anything.
>
> Built in Swift and SwiftUI with no third-party dependencies. Free, with no subscription and no in-app purchases. Requires macOS 15 or later.
>
> UsageMeter is an independent open-source project, not affiliated with or endorsed by Anthropic. "Claude" is used only to describe what the app tracks and is a trademark of Anthropic PBC.

**Keywords** (99/100 chars):
`token,cost,code,ai,api,monitor,menu,bar,limit,rate,quota,llm,counter,stats,dashboard,burn,spend,cli`

> ⚠️ Never put **`anthropic`** or **`claude`** (or any other company's trademark)
> in the keywords — using another company's trademark as a keyword is a standard
> App Review rejection (`anthropic` was dropped from the live listing for exactly
> this reason, and the 4.1(c) rejection above confirms Apple polices the brand
> everywhere it's indexed). Since the subtitle no longer contains "Claude", the
> app is **not searchable by the brand name at all** — a consciously accepted
> trade-off; discoverability rests on `token`/`usage`/`ai`/`monitor`-type terms.
> `cost`/`spend` stay as search terms people actually type; the app answers them
> with token data.

**What's New — 1.3.0:**
> Version 1.3.0 is a big usability release.
>
> • Cleaner, usage-first interface: token counts and percentages everywhere — the estimated dollar figures are gone, and the optional daily budget is now set in tokens.
> • The menu-bar gauge now fills as your current 5-hour usage window progresses, so the icon tells you something at a glance.
> • A short welcome screen on first launch, clearer first-run guidance, and notifications that ask for permission only when they have something to say.
> • New "Model mix by project" card, percentage shares on the By model and By project cards, and a weekly-rhythm comparison measured over your active days only.
> • Dozens of wording and polish fixes throughout.
>
> Nothing changes about privacy: no account, no telemetry, and no data leaves your Mac.

**Support URL:** https://github.com/OmerYasirOnal/UsageMeter/issues
**Marketing URL:** https://github.com/OmerYasirOnal/UsageMeter
**Privacy Policy URL:** https://omeryasironal.github.io/UsageMeter/privacy.html

**App Privacy ("nutrition label"):** **Data Not Collected** — no data types collected,
no tracking. (Backed by `Resources/PrivacyInfo.xcprivacy`.)

**Screenshots (2880×1800 per the `Scripts/release/` pipeline, ≥1):**
Show the **local-only** experience — the popover (Claude Code — Today + the
5-hour session hero with its countdown) and the **Dashboard** (usage history,
insights, weekly rhythm, activity heatmap, model mix). **Do NOT** show the
account session/weekly % section or any spend figure — neither exists in the
App Store build. Capture with sample data for PII-free shots; demo/sample-data
mode also skips the one-time welcome window, so captures aren't interrupted.
Compose frames with `Scripts/release/caption.swift` (violet/plum identity).
