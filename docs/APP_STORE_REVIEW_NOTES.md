# App Store: review notes and demo script

For the next submission (1.4.0). The likeliest rejection is a reviewer opening an empty app
on a Mac without Claude Code, so the notes lead with sample data.

---

## 1. Notes for Reviewer (paste into ASC → App Review Information → Notes)

```
UsageMeter is a menu-bar utility that shows your own Claude Code and Codex
token usage, read from log files on this Mac. No account or sign-in is needed.

HOW TO SEE A POPULATED APP (no real data needed):
1. Launch the app — its icon appears in the macOS menu bar (top-right). It has
   no Dock icon and no main window; click the menu-bar icon to open it.
2. Open Settings from the menu-bar popover (gear icon), and turn ON
   "Show sample data (preview)". The popover and Dashboard immediately fill
   with synthetic example usage so you can review every screen without any
   real Claude Code history on the test device.

ABOUT THE FOLDER-ACCESS PROMPTS:
The app asks for read access to "~/.claude" and, if you use Codex, "~/.codex"
(standard NSOpenPanel). It reads token usage from the logs there. Access is
optional for review: "Show sample data" needs no folder.

PRIVACY:
The app keeps only token counts, model names, project folder names and
timestamps, never message content. Its only network request is to Claude's public
status page. There is no server or analytics ("Data Not Collected").

UsageMeter is independent and not affiliated with Anthropic or OpenAI. Their
product names only describe what the app tracks.

A ~25-second demo screen recording is attached / available at:
<PASTE UNLISTED VIDEO LINK OR NOTE "attached as App Preview">
```

Keep it plain text (ASC strips formatting). Update the video link line before
submitting.

---

## 2. Demo screen-recording scenario (~25 s)

Purpose: a short, PII-free walkthrough that shows the app **populated**, so the
reviewer never has to reproduce data themselves. Record on a clean macOS install
or a fresh user account for a tidy menu bar.

Setup (PII-free data):
- Run the store build with sample data on. Either flip **Settings → "Show sample
  data (preview)"**, or launch with the env var: `USAGEMETER_DEMO=1`.
- Hide personal menu-bar items / use a clean account so nothing identifying is
  in frame.

Shot list:
1. **(0–4 s)** Menu bar at rest → click the UsageMeter icon. The popover opens
   showing the 5-hour countdown and today's tokens.
2. **(4–10 s)** Point out (cursor move) the "Claude Code — Today" and 5-hour
   block rows — the local-log data this build is about.
3. **(10–18 s)** Click **Open Dashboard**. Show the usage-history chart, the
   12-month activity heatmap, and by-model / by-project.
4. **(18–23 s)** Open **Settings**, show **"Show sample data (preview)"** toggle
   and the **appearance** options; briefly show the privacy line ("never reads
   your messages").
5. **(23–25 s)** Back to the menu bar; quit from the popover. End.

Keep it silent or add one calm caption per shot. Export at the display's native
resolution; trim dead frames. Attach as an **App Preview** (per-localization,
specific pixel sizes required) OR host unlisted (e.g. YouTube unlisted) and put
the link in the review notes above — the link is lower-friction and never blocks
submission on video encoding specs.

---

## 3. Pre-resubmit checklist

- [ ] Screenshots are **local-only** (Claude Code / Dashboard, no account %). Never
      show session/weekly-account imagery — that is the 2.3.1 trigger that killed
      the original full build.
- [ ] Keywords contain **no** `anthropic` (or any other company trademark). See
      `APP_STORE_LISTING.md`.
- [ ] Description carries the "not affiliated with Anthropic" disclaimer.
- [ ] App Privacy = "Data Not Collected"; `ITSAppUsesNonExemptEncryption = NO`.
- [ ] Notes for Reviewer (section 1) pasted, video link filled in.
- [ ] Build is the `APPSTORE` variant (`SWIFT_ACTIVE_COMPILATION_CONDITIONS: APPSTORE`)
      — no `#if !APPSTORE` account/login UI compiled in.
