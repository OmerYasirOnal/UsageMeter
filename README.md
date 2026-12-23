<p align="center">
  <img src="docs/icon.png" width="128" height="128" alt="UsageMeter app icon">
</p>

<h1 align="center">UsageMeter</h1>

A small **native macOS menu-bar app** that shows how much of your AI coding
limits you have used, before you run into them. Free, open source, private.

| | Limits | Token history |
|---|---|---|
| **Claude** | 5-hour and weekly, from Claude Code's own status line | Claude Code logs |
| **ChatGPT** | 5-hour and weekly, from Codex's logs | Codex logs |
| **AGY** | 5-hour and weekly, from the `agy` command | none available |

Plus a badge from Claude's public status page. A provider appears when its tool is
found on your Mac, and you can switch each one on or off.

> **Privacy is a hard rule.** UsageMeter keeps only **token counts, model names,
> project folder names, and timestamps**, never your messages. Your usage data
> stays on your Mac.

---

## Screenshots

<p align="center">
  <img src="docs/screenshots/dashboard.png" width="780" alt="UsageMeter dashboard with sample data: limits for three providers, suggestions, token composition">
</p>

<p align="center">
  <img src="docs/screenshots/popover.png" width="340" alt="UsageMeter popover with sample data: one card of limits per provider">
</p>

---

## Download

**[Download the latest release](https://github.com/OmerYasirOnal/UsageMeter/releases/latest)**:
grab `UsageMeter-macOS.zip`, unzip, and drag **UsageMeter.app** into your Applications folder.
Look for the gauge icon in the menu bar.

Or with **Homebrew**:

```bash
brew install --cask omeryasironal/tap/usagemeter
```

> The download is **signed with a Developer ID and notarized by Apple**, so it opens
> with a normal double-click. There is also a
> [Mac App Store](https://apps.apple.com/app/id6786227263) build with fewer features,
> see [Which build?](#which-build).

Requires **macOS 15 (Sequoia) or later**. Prefer to build it yourself? See
[Build, run & install](#build-run--install).

---

## Features

- **Menu bar**: a ring with one arc per provider, and optionally a percentage or
  today's tokens next to it.
- **Popover**: every limit with its reset time, a warning when your pace would reach
  a limit before it resets, and today's tokens.
- **Dashboard**: usage history with a day-end forecast, exact model versions, token
  composition, projects, a 12-month heatmap, and your MCP servers and skills.
- **Notifications** at 75% and 90%, on a pace that is too fast, and on a daily token
  budget you set.
- **Export** to CSV or PNG, and stats-only `.umteam` files a team lead can combine
  without a server.

## Connecting Claude

Claude Code passes your current limits to its
[status line](https://code.claude.com/docs/en/statusline). **Connect Claude Code**
adds a small command to `~/.claude/settings.json` that saves those percentages to a
local file. If you already have a status line, it keeps working. **Disconnect**
(Settings › Accounts) puts everything back.

Limits are available on Pro and Max plans, after the first reply in a terminal
session, and are as recent as your last Claude Code use.

## Which build?

| | GitHub / Homebrew | Mac App Store |
|---|:---:|:---:|
| Claude Code and Codex token history | ✅ | ✅ after you grant folder access |
| ChatGPT limits | ✅ | ✅ after you grant folder access |
| Claude limits | ✅ | only if a status line already saves them |
| AGY limits, MCP and skills overview | ✅ | not possible in the sandbox |

## Requirements

- macOS 15 (Sequoia) or later.
- Swift 6 toolchain (Xcode 26 or the matching command-line tools).

No third-party dependencies.

## Build, run & install

```bash
make test      # headless tests, no network or real data needed
make run       # build UsageMeter.app and launch it
make app       # just build ./UsageMeter.app
make install   # build and copy to /Applications
make xcodeproj # generate the Xcode app target for App Store archiving (needs XcodeGen)
```

You can also open the package in Xcode: **File ▸ Open… ▸ `Package.swift`**.

When running, look for the **gauge icon** in the menu bar; click it for the popover.

> **Why SwiftPM instead of an `.xcodeproj`?** Zero external tooling, the engine is
> testable headlessly with `swift test`, and the build is reproducible from the
> command line. `Scripts/make_app.sh` assembles a proper `.app` bundle (with
> `Info.plist` / `LSUIElement`) so launch-at-login and menu-bar behavior work like a
> normal app.

## Privacy

UsageMeter connects to the network only for:

- `status.claude.com`: the public status page.
- `api.github.com`: a once-a-day check for a new version (not in the App Store build).
- `chatgpt.com`: **only if you turn on** "Ask ChatGPT for live limits". See below.

The `agy` command makes its own connection to Google when it is asked for limits.
Full policy: [`PRIVACY.md`](PRIVACY.md).

### Live ChatGPT limits (off by default)

Codex's logs only know your limits as of the last time you used Codex. If you turn
this option on, UsageMeter uses the sign-in Codex saved in `~/.codex/auth.json` to ask
chatgpt.com for the current percentages. That address is unofficial, it may stop
working, and OpenAI's terms may not allow it, so it is your choice.

## FAQ

**Does UsageMeter read my conversations?**
The log files contain them, so the app opens those files, but it picks out only the
token counts, model name, project, and time, and stores nothing else.

**Why is a number marked "as of 3h ago"?**
Providers report limits while you use their tool. The number updates the next time
you do.

**Why does Codex history look incomplete?**
Codex compresses older sessions into a format macOS can't read by itself. The
dashboard says how many are missing.

**Why did my all-time total go down?**
Claude Code deletes old logs by itself. UsageMeter counts what is on your Mac now.

**Why doesn't it match `ccusage` exactly?**
UsageMeter includes subagent work and counts each response once, even when it appears
in several files.

**Is it affiliated with Anthropic, OpenAI, or Google?**
No. It is an independent open-source project.

## Architecture

Independent sources behind protocols, run by a `DataEngine` actor: a failure in one
never affects the others. The engine (`UsageMeterKit`) is tested without the app.
[`CLAUDE.md`](CLAUDE.md) has the details.

## Contributing

Contributions are welcome, see [`CONTRIBUTING.md`](CONTRIBUTING.md). Please keep the
**privacy hard rule** intact: never read or persist message content.

## License

[MIT](LICENSE) © Omer Yasir Onal.

*Not affiliated with or endorsed by Anthropic, OpenAI, or Google. Their product names are
trademarks of their owners.*
