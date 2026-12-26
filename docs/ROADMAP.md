# Roadmap

Open ideas, none of them started. What must happen before 1.4.0 is in
[`STATUS.md`](STATUS.md).

- **Gemini, planned for 1.5** (owner's decision, 2026-12-26):
  - Show "Gemini (AGY)" instead of "AGY": the limits from `agy usage` are the Gemini ones,
    plus a second group for Claude and GPT models. Direct download only.
  - Token history of the Gemini CLI, in both builds. It logs tokens and model per reply in
    `~/.gemini/tmp/*/chats/*.jsonl` (seen in the source of 0.64.0: `tokens` with `input`,
    `output`, `cached`, `thoughts`, `tool`, `total`). The store build must ask for
    `~/.gemini/tmp` only, never `~/.gemini`, which holds `oauth_creds.json`.
    Needs real sample data: no session on the owner's Mac contains a reply. The store
    texts, review notes and privacy page change with it.
  - Not the Gemini CLI's own limits: no way without Google's credentials is known.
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
