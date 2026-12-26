# App Store: review notes and demo script

For the next submission (1.4.0). The likeliest rejection is a reviewer opening an empty app
on a Mac without Claude Code, so the notes lead with sample data.

---

## 1. Notes for Reviewer (paste into ASC → App Review Information → Notes)

```
UsageMeter is a menu-bar utility that shows your own Claude Code and Codex
token usage, read from log files on this Mac. No account or sign-in is needed.

HOW TO SEE A POPULATED APP (no real data needed):
1. Launch the app. A Welcome window opens the first time, and a small round gauge
   appears in the macOS menu bar (top-right). Click it for the popover, or open the app
   again from Finder for the Dashboard. A Dock icon shows only while a window is
   open.
2. In the menu-bar popover, choose Settings from the gear menu, and turn ON
   "Show sample data (preview)". The popover and Dashboard immediately fill
   with synthetic example usage so you can review every screen without any
   real Claude Code history on the test device.

NEW IN 1.4.0 (in the Dashboard's sidebar; all but Team are filled by sample data):
- Daily Log: tokens per day by project or model; click a day for its details.
- Live: tokens used right now. Insights: tips computed on the Mac.
- Limits: ChatGPT limits from Codex's logs and the 5-hour Claude Code window.
- Heatmap, Compare and Team are off at first. Switch them on under "More" in
  the sidebar, or in Settings > General. Heatmap: projects by day. Compare:
  two periods, projects or models. Team: combines ".umteam" statistics files.
- Codex support: a second, optional folder, ~/.codex.
- Export button: CSV and PNG files, and a ".umteam" file while Team is on.
  Nothing is uploaded.
- Settings > Data: "Remove" gives a folder's access back.

ABOUT THE FOLDER-ACCESS PROMPTS:
The app asks for access to "~/.claude" and "~/.codex" (standard NSOpenPanel),
where Claude Code and Codex keep their logs. It only reads token usage, model
names, project folders, timestamps and limit readings from them. Access is optional for review: "Show sample data" needs no folder.

LIMITS:
Real ChatGPT limits come from Codex's own log files. For Claude the app shows
token counts and the current 5-hour window. Percentages appear only if the
user's own Claude Code status line already saves them in ~/.claude.

PRIVACY:
The app keeps only token counts, model names, project folder paths,
timestamps and message IDs, never message content. Its only network request is to Claude's public
status page. There is no server or analytics ("Data Not Collected").

UsageMeter is independent and not affiliated with Anthropic or OpenAI. Their
product names only describe what the app reads.
```

Keep it plain text (ASC strips formatting).

---

## 2. Optional: a short screen recording (about 25 s)

Not required, because the notes lead to sample data. If a reviewer asks for one, record the
store build with **Show sample data** on, on a tidy menu bar:

1. Click the menu bar icon: today's tokens, ChatGPT limits, the 5-hour window.
2. **Dashboard** › Daily Log: click a day, then switch from Projects to Models.
3. Live, Insights, Limits, then **More** to switch on Heatmap and Compare, a few seconds each.
4. Settings: the sample data switch and the folder list under Data.

---

## 3. Checklist before submitting

- [ ] Name, subtitle and keywords contain **no third-party brand** (Guideline 4.1(c), the
      1.3.0 rejection).
- [ ] Screenshots are the five in `docs/screenshots/appstore/`. Never show Claude limit
      percentages (this build does not fetch them), AGY or MCP & Skills (it doesn't have them)
      (Guideline 2.3.1).
- [ ] The description ends with the "not affiliated" sentence.
- [ ] The privacy page on GitHub Pages shows version 1.4. It is published from `main`, so
      merge first.
- [ ] The support page shows a way to contact you (Apple asks for real contact details).
- [ ] App Privacy = "Data Not Collected".
- [ ] Age rating questionnaire answered again: the location and dating questions became
      mandatory for updates on 2026-11-19. All answers are No or None (4+).
- [ ] Secondary category **Utilities** is set (the live version has only Developer Tools).
- [ ] App Review contact: the phone number in international format (`+90…`), required since
      2026-08-19.
- [ ] China mainland: check the App Compliance page for an ICP number, or take it out of the
      app's availability.
- [ ] Copyright field: `2026 Omer Yasir Onal`. Content Rights answered. EU trader status set.
- [ ] The notes in section 1 are pasted.
- [ ] The build came from `Scripts/release/build_appstore.sh`, which checks the sandbox and
      that nothing from the direct download is inside.

---

## 4. The 1.3.0 rejection (2026-08-06, Guideline 4.1(c))

If 1.3.0 is still open in App Store Connect, 1.4.0 replaces it. If the message needs a reply:

```
Thank you for the review.

We have revised the app's subtitle to remove the third-party product name. It is
now "Private AI usage tracker".

The description mentions Claude, ChatGPT and Codex only to say what the app reads and
shows, and states that UsageMeter is an independent open-source project,
not affiliated with Anthropic or OpenAI.
```
