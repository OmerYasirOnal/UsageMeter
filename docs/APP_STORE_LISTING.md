# App Store listing: copy to paste into App Store Connect

For the sandboxed App Store build. Describe **only what that build does**: Claude Code and
Codex token history, ChatGPT limits from Codex's logs, and Claude's service status. Do
**not** promise Claude limits, AGY, or the MCP/skills overview; they are in the GitHub
build only.

Subtitle, description and keywords change only with a new version. Promotional text can
change any time. Limits: subtitle 30, promotional text 170, keywords 100 characters.

---

**App Name:** UsageMeter
**Subtitle**: `Private Claude usage tracker`
**Primary category:** Developer Tools   ·   **Secondary:** Utilities
**Price:** Free
**Bundle ID:** `com.omeryasir.usagemeter`

**Promotional text:**
> Token history from Claude Code and Codex in your menu bar. Your messages are never kept, and nothing about you is sent. No account, no telemetry. Open source (MIT).

**Description:**
> UsageMeter is a menu-bar app that shows how many tokens you use in Claude Code and Codex, from the log files those tools already keep on your Mac.
>
> WHAT YOU GET
>
> • Today's tokens one click away, or right in the menu bar.
> • Your current 5-hour Claude Code window with a countdown to its reset.
> • ChatGPT limits as of your last Codex use.
> • A dashboard with usage history, a day-end forecast, exact model versions, projects, a weekly rhythm and a 12-month heatmap.
> • An optional daily token budget with a notification.
> • CSV and PNG export.
> • A badge from Claude's public status page.
>
> PRIVATE BY DESIGN
>
> • No account, no server, no analytics.
> • The app keeps only token counts, model names, project folder names and timestamps, never your messages. The source code is public, so you can check.
> • The only network connection is to Claude's public status page.
>
> HOW IT WORKS
>
> UsageMeter lives in the menu bar and has no Dock icon. It asks for read access to your ~/.claude folder, and to ~/.codex if you use Codex, through the standard macOS dialog. "Show sample data" in Settings lets you look around first.
>
> Free, with no in-app purchases. Requires macOS 15 or later.
>
> UsageMeter is an independent open-source project, not affiliated with Anthropic or OpenAI. Their product names are used only to say what the app tracks.

**Keywords** (99/100 chars):
`token,cost,code,ai,api,monitor,menu,bar,limit,rate,quota,llm,counter,stats,dashboard,burn,spend,cli`

> Never put **`anthropic`** (or any other company's trademark) in the keywords:
> using another company's trademark as a keyword is a standard App Review rejection
> (and was dropped from the live listing for exactly this reason). "Claude" is
> auto-indexed from the subtitle, so it doesn't spend keyword budget. `cost`/`spend`
> stay as search terms people actually type; the app answers them with token data.

**What's New in 1.4.0:**
> • Codex: token history and your ChatGPT limits, after you grant access to ~/.codex.
> • Token totals now include work done by subagents, so they are higher than before.
> • Exact model versions in the dashboard, for any date range.
> • Choose which accounts to show.
> • Faster start, clearer empty screens, better VoiceOver support.

**Support URL:** https://github.com/OmerYasirOnal/UsageMeter/issues
**Marketing URL:** https://github.com/OmerYasirOnal/UsageMeter
**Privacy Policy URL:** https://omeryasironal.github.io/UsageMeter/privacy.html

**App Privacy ("nutrition label"):** **Data Not Collected** — no data types collected,
no tracking. (Backed by `Resources/PrivacyInfo.xcprivacy`.)

**Screenshots (2880×1800, at least one):** take new ones from the App Store build with
sample data; the current ones show 1.3. Compose with `Scripts/release/caption.swift`.
