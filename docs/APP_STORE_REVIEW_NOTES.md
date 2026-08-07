# App Store — Review Notes & Demo Script

Resubmit-ready assets to reduce App Review friction for the **local-only
`APPSTORE` build**. Use this when preparing a resubmit (after a rejection) or
the next version. Current state: **1.3.0 (build 11) REJECTED 2026-08-06 under
4.1(c)** — the fix + resubmit flow is **§4** below (editing the rejected
version's Subtitle field is expected and safe). Historical rule that still
holds: never *pull* a submission that is merely `WAITING_FOR_REVIEW` — pulling
resets the queue and reopens the 2.3.1 metadata-mismatch risk.

The single most likely rejection for this app is **2.1 (a reviewer opens it on a
Mac with no Claude Code history and sees an empty app)** and **confusion about what
it does / whether an account is needed**. The notes below pre-empt both; the demo
recording removes the empty-state problem entirely.

---

## 1. Notes for Reviewer (paste into ASC → App Review Information → Notes)

```
UsageMeter is a menu-bar utility that shows your own Claude Code usage
(token counts, with per-model and per-project breakdowns) read from local
log files on this Mac. No account, no login, and no network sign-in are
required for this build.

HOW TO SEE A POPULATED APP (no real data needed):
1. Launch the app — its icon appears in the macOS menu bar (top-right). It has
   no Dock icon and no main window; click the menu-bar icon to open it.
2. Open Settings from the menu-bar popover (gear icon), and turn ON
   "Show sample data (preview)". The popover and Dashboard immediately fill
   with synthetic example usage so you can review every screen without any
   real Claude Code history on the test device.

ABOUT THE FOLDER-ACCESS PROMPT:
On first real use the app asks you to grant read access to your "~/.claude"
folder (a standard sandbox NSOpenPanel, "Grant Access"). This is only so it can
read Claude Code's local usage logs. It is optional for review — the
"Show sample data" toggle needs no folder access.

PRIVACY:
The app reads only token counts, model names, and timestamps — never message
or conversation content. Nothing is sent anywhere; there is no server, no
telemetry, no analytics. App Privacy is correctly declared "Data Not Collected."

UsageMeter is an independent project, not affiliated with or endorsed by
Anthropic. "Claude" is used only descriptively to name what the app tracks.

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
- Use the default appearance the listing screenshots use (violet/plum identity).
- Hide personal menu-bar items / use a clean account so nothing identifying is
  in frame.

Shot list:
1. **(0–4 s)** Menu bar at rest → click the UsageMeter icon. The popover opens
   showing the "Current 5-hour session" hero with its reset countdown and
   today's Claude Code token count. (No account rows and no dollar figures —
   the store build compiles out the former; 1.3.0 removed the latter.)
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

- [ ] App **name and subtitle contain no third-party brand** (`Claude`,
      `Anthropic`, …) — Guideline **4.1(c) Copycats** killed 1.3.0's first
      submission (2026-08-06) over "Claude" in the subtitle. Brand names live
      only in the description/promo text, with the disclaimer. See
      `APP_STORE_LISTING.md`.
- [ ] Screenshots are **local-only** (Claude Code / Dashboard, no account %). Never
      show session/weekly-account imagery — that is the 2.3.1 trigger that killed
      the original full build.
- [ ] Keywords contain **no** `anthropic`/`claude` (or any other company trademark).
      See `APP_STORE_LISTING.md`.
- [ ] Description carries the "not affiliated with Anthropic" disclaimer.
- [ ] App Privacy = "Data Not Collected"; `ITSAppUsesNonExemptEncryption = NO`.
- [ ] Notes for Reviewer (section 1) pasted, video link filled in.
- [ ] Build is the `APPSTORE` variant (`SWIFT_ACTIVE_COMPILATION_CONDITIONS: APPSTORE`)
      — no `#if !APPSTORE` account/login UI compiled in.

---

## 4. Reply to the 4.1(c) rejection (2026-08-06, submission `617efaf7…`)

Paste-ready reply for the App Store Connect rejection message. Flow: in the
rejected 1.3.0 version record, change the **Subtitle** to
`Private AI usage tracker` (the field is editable while the version is in the
Rejected state), keep **build 11 attached** (metadata-only fix — no new binary
or version needed), send the reply below, and resubmit.

```
Thank you for the review.

We have revised the app's subtitle to remove the third-party product name.
The subtitle is now "Private AI usage tracker" and no longer contains
"Claude" or any other developer's brand, icon, or product name.

No binary changes were required; the same build (1.3.0, build 11) remains
attached. The app's description continues to mention Claude only
descriptively — to explain what the app is compatible with (it reads usage
statistics from the user's own local log files) — and includes an explicit
disclaimer that UsageMeter is an independent open-source project, not
affiliated with or endorsed by Anthropic.

We believe this resolves the Guideline 4.1(c) concern. Thank you.
```
