# Roadmap

Open ideas, none of them started. What must happen before 1.4.0 is in
[`STATUS.md`](STATUS.md).

- **Keep all-time totals** after Claude Code deletes old session files (30 days by default).
- **Read Codex's compressed sessions.** Older ones are zstd files that macOS can't open by
  itself; today the dashboard only says how many are missing.
- **Limit history:** how often a limit was reached, and usually when.
- **Localization**, Turkish first, once the texts are stable.
- **Accessibility:** VoiceOver on every chart, not only the Daily Log.
- **Layered app icon** (Icon Composer).

## Not planned

- **Dollar amounts.** The app shows tokens only.
- **Counting messages or tool calls.** It would mean reading records the privacy rule excludes.
- **A server or team backend.** It would end "Data Not Collected"; `.umteam` files cover sharing.
- **A database.** The binary cache is small, tested and fast enough.
