# Changelog

Releases before 1.4.0 are described on the
[releases page](https://github.com/OmerYasirOnal/UsageMeter/releases).

## 1.4.0

UsageMeter now covers ChatGPT and AGY next to Claude, and the dashboard is built around
your projects.

### New

- **Limits for three providers:** Claude, ChatGPT and AGY, asked from their own tools
  (`claude`, `codex`, `agy`). Each provider can be switched on or off.
- **Codex token history**, by day, project and model, next to Claude Code.
- **A new dashboard:** Daily Log, Live, Heatmap, Compare and Insights, with exact model
  versions and any date range.
- **Connect Claude Code** (only if Claude Code can't be asked directly): reads limits from
  its status line, keeps the status line you have, and can be removed.
- An overview of your MCP servers and skills (GitHub and Homebrew download only).

### Better

- **Totals are higher than in 1.3, because they are more accurate:** work done by subagents
  is included, and a long reply counts in full.
- **Much less memory:** about 35 to 50 MB when idle instead of about 210, and a first scan
  of 9 GB of logs in about 8 seconds instead of 23.
- Clearer empty screens and better VoiceOver support.

### Removed

- **The claude.ai sign-in.** UsageMeter no longer signs in to anything or reads your
  credentials. The session that earlier versions saved is erased on first launch.
- **Dollar amounts and the price table.** The app shows tokens only.

### Install

Download `UsageMeter-macOS.zip` (signed with a Developer ID and notarized by Apple), or
`brew install --cask omeryasironal/tap/usagemeter`. Requires macOS 15 or later.
