# Changelog

Releases before 1.4.0 are described on the
[releases page](https://github.com/OmerYasirOnal/UsageMeter/releases).

## 1.4.0

UsageMeter now covers ChatGPT and AGY next to Claude, and the dashboard is built around
your projects.

### New

- **Limits for three providers:** Claude, ChatGPT and AGY, asked from their own tools
  (`claude`, `codex`, `agy`) in the GitHub and Homebrew download. Each provider can be switched
  on or off.
- **Codex token history**, by day, project and model, next to Claude Code.
- **Tokens per limit window:** the popover and the Limits section show how many tokens this
  Mac's logs hold since the current 5-hour and weekly windows began (Claude and ChatGPT).
- **A new dashboard:** Daily Log, Heatmap and Compare over 7, 30 or 90 days or all time, plus
  Live and Insights, with exact model versions.
- **A quieter menu bar:** one small gauge that fills to your fullest limit. From 75% it turns
  amber with a triangle inside, from 90% red with an exclamation mark. If you prefer
  text, choose the highest limit or every provider by name in Settings (the gauge then joins
  only from 75%), or today's tokens beside the gauge.
- **A new app icon,** drawn like the popover's dial.
- **A new popover:** what is left of the limit closest to full, 5-hour or weekly, on a large
  gauge with its reset time, the other limits you choose in Settings as cards, a warning when your pace would reach a
  limit before it resets, and today's tokens.
- **Connect Claude Code** (only if Claude Code can't be asked directly): reads limits from
  its status line, keeps the status line you have, and can be removed (GitHub and Homebrew
  download only).
- An overview of your MCP servers and skills (GitHub and Homebrew download only).

### Better

- **No Dock icon,** also while the dashboard or the settings window is open.
- **Totals are higher than in 1.3, because they are more accurate:** work done by subagents
  is included, and a long reply counts in full.
- **Light on memory:** about 35 to 60 MB when idle, and a first scan of 9 GB of logs took
  about 8 seconds.
- Clearer empty screens and better VoiceOver support.

### Changed

- **Heatmap, Compare, MCP & Skills and Team start switched off**, so the sidebar begins with
  the essentials. Switch them on under *More* in the sidebar or in Settings.

### Removed

- **The claude.ai sign-in.** UsageMeter no longer signs in to anything or reads your
  credentials. The session that earlier versions saved is erased on first launch.
- **Dollar amounts and the price table.** The app shows tokens only.

### Install

Download `UsageMeter-macOS.zip` (signed with a Developer ID and notarized by Apple), or
`brew install --cask omeryasironal/tap/usagemeter`. Requires macOS 15 or later.
