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
  versions, over 7, 30 or 90 days or all time.
- **The menu bar names each provider** with its fullest limit (`Claude 42%  GPT 58%`), and a
  colored ring joins from 75%. Choose which providers appear, or show only the highest
  limit, today's tokens or just the ring.
- **A simpler popover:** for each provider the limit that will stop you first and the
  fullest one of the other kind, then today's tokens.
- **Connect Claude Code** (only if Claude Code can't be asked directly): reads limits from
  its status line, keeps the status line you have, and can be removed.
- An overview of your MCP servers and skills (GitHub and Homebrew download only).

### Better

- **Totals are higher than in 1.3, because they are more accurate:** work done by subagents
  is included, and a long reply counts in full.
- **Light on memory:** about 35 to 50 MB when idle, and a first scan of 9 GB of logs took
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
