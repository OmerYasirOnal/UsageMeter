# UsageMeter Privacy Policy

_Last updated: 2026-12-26 (version 1.4)_

**UsageMeter has no server, no analytics, no tracking, and no third-party SDKs. The
developer receives nothing about you. Your usage data stays on your Mac.**

## What UsageMeter reads on your Mac

- **Claude Code logs** (`~/.claude/projects`, and Xcode's Claude folder) and **Codex
  logs** (`~/.codex/sessions` and `~/.codex/archived_sessions`): token counts, model names, timestamps, request and
  message IDs, and the project folder. These files also contain your conversations; UsageMeter
  **never keeps or shows message content**.
- **Limits**: the percentages and reset times that Claude Code, Codex and AGY report
  when UsageMeter asks their own command-line tools (or that they saved in local files).
  UsageMeter never reads your sign-in to any of them.
- **MCP servers and skills** (not in the App Store build): server names and the number
  of skills, read from your Claude, Codex, and AGY settings when you open the dashboard.

## What UsageMeter changes

Only if you click **Connect Claude Code** (offered when Claude Code can't be asked
directly): it adds a command to the status line in
`~/.claude/settings.json` that saves your limit percentages to a file in `~/.claude`.
**Remove from Claude Code's Status Line** removes it and restores what you had.

## Where data is stored

Caches with the items above are in `~/Library/Application Support/UsageMeter/`, or in
the app's own container for the App Store build. They include project folder paths,
which may contain your user name. Team files you import are copied there too, with your teammates'
names and token statistics. Delete that folder to remove them. Older versions
stored a claude.ai sign-in; version 1.4 erases it the first time it runs.

## Taking back access

In the Mac App Store build, **Settings › Data › Remove** closes a folder and deletes what was
read from it. Deleting the caches above removes what UsageMeter read from your logs. In the
download from GitHub, your settings are in `~/Library/Preferences/com.omeryasir.usagemeter.plist`,
and if you connected Claude Code, **Remove from Claude Code's Status Line** deletes the files it added to `~/.claude`.

## Version 1.3 and earlier

These versions could sign in to claude.ai in a window of their own and kept that session on your
Mac to read your limits from Anthropic. Version 1.4 has no such sign-in.

## Network access

- `status.claude.com`: the public status page.
- `api.github.com`: a daily check for a new version. Not in the App Store build.

The `claude`, `codex` and `agy` tools make their own connections to Anthropic, OpenAI
and Google when UsageMeter asks them for your limits. Not in the App Store build.

As with any connection, these sites see your IP address. The `agy`, `codex`, and
browser sign-ins you start yourself are handled by those companies' own tools.

## Files you export

CSV, PNG, and `.umteam` files are saved where you choose. A `.umteam` file contains
your Mac user's full name and token statistics, so your team can tell files apart. UsageMeter sends
them to no one.

## Contact

Changes are posted on this page. Questions:
[GitHub issues](https://github.com/OmerYasirOnal/UsageMeter/issues).

*UsageMeter is an independent project, not affiliated with Anthropic, OpenAI, or
Google.*
