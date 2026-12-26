# App Store listing: copy to paste into App Store Connect

For the sandboxed App Store build. Describe **only what that build does**: Claude Code and
Codex token history, ChatGPT limits from Codex's logs, and Claude's service status. Do
**not** promise Claude limits, AGY, or the MCP/skills overview; they are in the GitHub
build only.

Subtitle, description and keywords change only with a new version. Promotional text can
change any time. Limits: subtitle 30, promotional text 170, keywords 100 characters.

> **No third-party brand in the app name, subtitle or keywords.** Apple rejected 1.3.0 on
> 2026-08-06 under Guideline 4.1(c) because the subtitle said "Claude", although earlier
> versions had passed with it. Product names belong only in the description and
> promotional text, to say what the app reads, with the disclaimer at the end. The app
> can't be found by those names; that is accepted.

---

**App Name:** UsageMeter
**Subtitle** (24/30): `Private AI usage tracker`
**Primary category:** Developer Tools   ·   **Secondary:** Utilities
**Price:** Free
**Bundle ID:** `com.omeryasir.usagemeter`

**Promotional text:**
> See which project and which model your Claude Code and Codex tokens go to, day by day. Your messages are never kept. No account, no telemetry. Open source (MIT).

**Description:**
> UsageMeter shows where your AI coding tokens go: on which day, for which project, with which model. It reads the log files that Claude Code and Codex already keep on your Mac.
>
> WHAT YOU GET
>
> • Daily Log: tokens per day, split by project or exact model. Click a day to see what it was spent on.
> • Live: which projects and models are using tokens right now.
> • Insights: what changed, unusual days, long contexts and what to try next, computed on your Mac.
> • Limits: your ChatGPT limits as of your last Codex use, and your current 5-hour Claude Code window with a countdown.
> • More when you want it: a Heatmap of your busiest projects over time, Compare for two periods, projects or models, and Team. They are off at first, so the window stays simple.
> • A small gauge in the menu bar, with today's tokens beside it if you like, and an optional daily token budget with a notification.
> • Export to CSV and PNG, and with Team on, small statistics files a team can combine without a server.
> • A note in the menu-bar window when Claude's public status page reports a problem.
>
> PRIVATE BY DESIGN
>
> • No account, no server, no analytics.
> • The app keeps only token counts, model names, project folder paths, timestamps and message IDs, never your messages. The source code is public, so you can check.
> • The only network connection is to Claude's public status page.
>
> HOW IT WORKS
>
> UsageMeter lives in the menu bar and stays out of the Dock unless a window is open. It asks for access to your ~/.claude folder, your ~/.codex folder, or both, through the standard macOS dialog. "Show sample data" in Settings lets you look around first.
>
> Free, with no in-app purchases. Requires macOS 15 or later.
>
> UsageMeter is an independent open-source project, not affiliated with Anthropic or OpenAI. Their product names are used only to say what the app reads.

**Keywords** (92/100 chars):
`token,code,coding,llm,monitor,menu,bar,limit,quota,stats,dashboard,heatmap,project,model,cli`

> Never put another company's trademark here (`anthropic` was dropped for this reason).
> Words from the name and subtitle are indexed already, so they are left out. No cost or
> spending words: the app shows tokens, not money.

**What's New in 1.4.0:**
> • A new dashboard built around your projects: Daily Log, Live, Insights and Limits, with Heatmap and Compare under More.
> • Codex: token history and your ChatGPT limits, after you grant access to ~/.codex.
> • More accurate totals: work done by subagents is included and long replies are counted in full, so numbers are higher than before.
> • Exact model versions, over 7, 30 or 90 days or all time.
> • A simpler menu bar and popover, and low memory use while it waits.
> • Clearer empty screens and better VoiceOver support.

**Support URL:** https://omeryasironal.github.io/UsageMeter/support.html
**Marketing URL:** https://omeryasironal.github.io/UsageMeter/
**Privacy Policy URL:** https://omeryasironal.github.io/UsageMeter/privacy.html

**Copyright:** 2026 Omer Yasir Onal

**App Privacy ("nutrition label"):** **Data Not Collected**: no data types collected,
no tracking. (Backed by `Resources/PrivacyInfo.xcprivacy`.)

**Screenshots (2880×1800, no transparency):** `docs/screenshots/appstore/1` to `5`, in that
order. Taken from the store build with sample data. Upload them by hand or with
`Scripts/release/upload_shot.py`, and remove the 1.3 ones.
