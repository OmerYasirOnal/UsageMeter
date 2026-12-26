<p align="center">
  <img src="docs/icon.png" width="128" height="128" alt="UsageMeter app icon">
</p>

<h1 align="center">UsageMeter</h1>

<p align="center"><strong>Know what's left. See where it went.</strong></p>

A free, open-source **macOS menu-bar app** that shows your **Claude Code and Codex token
usage** by day, project and model, and how close you are to your limits. It reads the logs
already on your Mac and never keeps your messages.

[Website](https://omeryasironal.github.io/UsageMeter/) ·
[Türkçe](README.tr.md) ·
[Download](https://github.com/OmerYasirOnal/UsageMeter/releases/latest) ·
[Mac App Store](https://apps.apple.com/app/id6786227263) ·
[Support](https://omeryasironal.github.io/UsageMeter/support.html)

| | Limits | Token history |
|---|---|---|
| **Claude** | 5-hour and weekly, from Claude Code | Claude Code logs |
| **ChatGPT** | 5-hour and weekly, from Codex | Codex logs |
| **AGY** | 5-hour and weekly, from the `agy` command | none available |

The popover also tells you when Claude's public status page reports a problem. Claude is
listed by default, ChatGPT and AGY appear when they are found on your Mac, and you can
switch each one on or off.

> **Privacy is a hard rule.** UsageMeter keeps only **token counts, model names,
> project folder paths, timestamps, message IDs and limit numbers**, never your messages.
> Your usage data stays on your Mac.

---

## Screenshots

<p align="center">
  <img src="docs/screenshots/dashboard.png" width="780" alt="UsageMeter dashboard with sample data: tokens per day by project">
</p>

<p align="center">
  <img src="docs/screenshots/popover.png" width="340" alt="UsageMeter popover with sample data">
</p>

---

## Download

**[Download the latest release](https://github.com/OmerYasirOnal/UsageMeter/releases/latest)**:
grab `UsageMeter-macOS.zip`, unzip, and drag **UsageMeter.app** into your Applications folder.
Look for a small round gauge in the menu bar.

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

- **Menu bar**: a small gauge that fills to your fullest limit. From 75% it turns amber with a
  triangle inside, from 90% red with an exclamation mark. If you prefer text, choose
  the highest limit or every provider by name in Settings (the gauge then joins only from
  75%), or today's tokens beside the gauge.
- **Popover**: what is left of the limit closest to full, 5-hour or weekly, on a large gauge
  with its reset time, the other limits you choose in Settings as cards, a warning when your pace would reach a
  limit before it resets, the tokens this Mac has spent in the current 5-hour and weekly
  windows, and today's tokens.
- **Daily log**: tokens per day, split by project or exact model. Click a day, project or
  model to see what it was spent on.
- **Live**: which projects and models are using tokens right now, and how fast.
- **More, when you want it**: Heatmap, Compare, MCP & Skills and Team are off at first;
  switch them on under *More* in the sidebar or in Settings.
- **Heatmap and compare**: your top 20 projects or models by day (by week over longer
  periods), this period against the one before, and two projects or two models side by side.
- **Insights**: what fills a limit, what changed, long contexts, unusual days, and what to
  try next. They are computed on your Mac, without a model call.
- **Notifications** at 75% and 90%, on a pace that is too fast, and on a daily budget of
  Claude Code tokens you set.
- **Export** to CSV or PNG, and with *Team* on, stats-only `.umteam` files a team lead can
  combine without a server.

## Connecting your accounts

There is nothing to connect if you already use the tools: UsageMeter asks `claude`,
`codex` and `agy` for your limits, whether you work in a terminal, an editor or a
desktop app. If there are no limits to show because you are signed out, the app offers
that tool's own browser sign-in.

Claude limits need a paid plan and Claude Code 2.1.355 or later. With an older
version, **Connect Claude Code** uses its
[status line](https://code.claude.com/docs/en/statusline) instead: it adds a small
command to `~/.claude/settings.json`, keeps the status line you have, and can be removed
in Settings › Accounts.

## Which build?

| | GitHub / Homebrew | Mac App Store |
|---|:---:|:---:|
| Claude Code and Codex token history | ✅ | ✅ after you grant folder access |
| ChatGPT limits | ✅ | ✅ after you grant folder access |
| Claude limits | ✅ | not fetched, shown only if a status line already saves them |
| AGY limits, MCP and skills overview | ✅ | not possible in the sandbox |

The Mac App Store version can be older than the latest GitHub release while a new one is
in review. Changes per version are in [`CHANGELOG.md`](CHANGELOG.md).

## Requirements

- To run: macOS 15 (Sequoia) or later.
- To build: a Swift 6 toolchain (Xcode 26 or the matching command-line tools).

No third-party dependencies.

## Build, run & install

```bash
make test      # headless tests, no network or real data needed
make run       # build UsageMeter.app and launch it
make dev       # "UsageMeter Dev.app", which runs next to your installed release
make app       # just build ./UsageMeter.app
make install   # build and copy to /Applications
make xcodeproj # generate the Xcode app target for App Store archiving (needs XcodeGen)
make screenshots # redraw every picture from the app's views with sample data (needs cwebp)
```

You can also open the package in Xcode: **File ▸ Open… ▸ `Package.swift`**.

When running, look for a **small round gauge** in the menu bar; click it for the popover.

> **Why SwiftPM instead of an `.xcodeproj`?** Zero external tooling, the engine is
> testable headlessly with `swift test`, and the build is reproducible from the
> command line. `Scripts/make_app.sh` assembles a proper `.app` bundle (with
> `Info.plist` / `LSUIElement`) so launch-at-login and menu-bar behavior work like a
> normal app.

## Privacy

UsageMeter connects to the network only for:

- `status.claude.com`: the public status page.
- `api.github.com`: a once-a-day check for a new version (not in the App Store build).

The `claude`, `codex` and `agy` tools make their own connections when UsageMeter asks
them for your limits. UsageMeter never reads their sign-ins.
Full policy: [`PRIVACY.md`](PRIVACY.md).

## FAQ

**How do I see Claude Code token usage per project?**
Open the dashboard: Daily Log splits every day's tokens by project or by exact model.
Claude Code's worktrees count toward their repository, and so do subfolders, except
outside your home folder or inside folders macOS protects, such as Documents and Desktop.

**How do I see Codex token usage per day and model?**
In the same view, or choose ChatGPT at the top to see Codex alone.

**Does UsageMeter use any tokens itself?**
No. It reads files on your Mac and asks the providers' own tools for your limits, which
needs no model call.

**Does UsageMeter read my conversations?**
The log files contain them, so the app opens those files, but it picks out only
token counts, model name, project folder, time, message IDs and limit numbers, never message
text.

**Why is a number marked "as of 3h ago"?**
Providers report limits while you use their tool. The number updates the next time
you do.

**Why does Codex history look incomplete?**
Codex compresses older sessions into a format macOS can't read by itself. The
dashboard says how many are missing.

**Why did my all-time total go down?**
Claude Code deletes session files after 30 days by default (`cleanupPeriodDays`). UsageMeter counts what is on your Mac now.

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
