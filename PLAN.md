# Pengu: plan (needs approval, 25 Nov 2026)

Pengu is our own macOS app. It is a 3D plush penguin that lives on the desktop, watches your AI coding agents, and lets you approve, answer and chat from a card above it.
- Name: Pengu. Bundle id `com.charchil.pengu`. Project folder: `~/Desktop/pengu-app`.
- It is a menu-bar (agent) app: no Dock icon, and the menu bar item has Settings and Quit.

Coucou (`~/Downloads/coucou-0.2.3`) is a reference only. We never modify it.
- Its **code** is MIT, so we may reuse it. Copied files keep the MIT notice and are listed in `THIRD_PARTY_NOTICES.md`.
- Its **name, Mochi (look, expressions and animations), icon and sounds** are not ours and are never copied. That rules out `BotEngine`, `MochiOutfitDrawing` and `Resources/sounds`.
- Pengu gets its own "brain" (moods, emotes, blink) written for the penguin, its own icon rendered from our model, and its own sounds or none.

## What we keep from our work
- The native Metal penguin: renderer, fur v6b, eyes (blink, gaze, happy arcs), contact shadow, fur detail level, animator (idle, walk, happy).
- `PenguinBridge` becomes Pengu's own `PenguinBrain`. It works on its own and no longer reads a Mochi engine.

## Why it didn't walk in the Coucou test, and the fixes
1. **Walking.** In Coucou the pet only roams while an agent is working; with nothing running it yawns and sleeps. The walk also moves the *window*, so a renderer that only read Mochi's values never saw it.
   - Pengu owns its roaming loop.
   - It walks and explores when idle too (with rests and naps).
   - It plays the real waddle animation, facing the direction it travels.
2. **Height.**
   - The window becomes taller than it is wide (about 140 x 180 pt, tunable).
   - The camera is framed to the penguin.
   - The click area is a body-shaped capsule instead of Mochi's circle.
   - The feet are placed on the Dock line.

## Stages (each ends with a report and your approval; parallel agents where the work splits cleanly)

**P0. Pengu app and the desktop pet**
- New XcodeGen project: Swift 6, no third-party dependencies, menu-bar app.
- The penguin is drawn in a transparent always-on-top panel.
- Behaviour:
  - Roams along the bottom of the screen and walks with the waddle.
  - Hops, looks around, follows the cursor with eyes and head.
  - Can be dragged and falls back to the floor if dropped in mid-air.
  - Poke: a click annoys it, repeated clicks make it dizzy.
  - Sleeps when left alone and wakes on activity.
  - Moves across multiple screens.
  - Remembers its position.
  - Pauses rendering when the screen sleeps or locks (0 % CPU).
- App icon rendered from our model.
- Parallel work: roaming controller / brain and gestures / app shell and menu.

**P1. AI agent watcher (Claude Code first)**
- A local Unix-socket hook server plus a small hook helper bundled with the app. The helper is our own compiled Swift tool, so it doesn't rely on Python.
- A session store, plus a card above Pengu that shows:
  - live sessions with steps (what each agent reads, edits and runs);
  - diffs;
  - **Allow / Deny / Always** for permissions;
  - answers for AskUserQuestion;
  - "finished", with a jump to the right terminal.
- Hook installer that writes to `~/.claude/settings.json`. It previews the change, makes a dated backup, merges, and writes only after you confirm. That is Coucou's safe flow, re-implemented.
- Tests: a socket round trip, plus Coucou's settings/ask/diff test cases.
- Other agents (Codex, Gemini, …) come after Claude Code works.
- Note: if Coucou's hooks are also installed, both apps receive events. Use one at a time for approvals.

**P2. Penguin moods and reactions, designed with you**
- Covers working, thinking, approval, question, error, finished, rate limit, sleeping, dizzy, and the emotes (love, wink, yawn, …).
- Done in batches: I show each batch as renders or a short clip, you approve it.

**P3. Chat and fun**
- Chat with Claude, Gemini, OpenAI and local models, with keys in Keychain under Pengu's own service. Includes dictation.
- Drop a file on Pengu: it swallows it, then you ask about it.
- Dancing to Apple Music / Spotify.

**P4. Extras**
- Integrations (GitHub, Vercel, Stripe, n8n, Notion, Cal.com, Resend).
- Weekly recap, keyboard shortcuts, a Settings window, a few outfits.
- Own sounds, optional.

## Rules
- The approved look stays fixed: geometry output-10, fur v6b, palette exact.
- Nothing installed without asking.
- No changes to Coucou, the web app or the Blender work.
- `~/.claude/settings.json` is only written after you confirm a preview, always with a dated backup.
- Every stage is verified with offscreen renders, tests and measured CPU/GPU. I never take screenshots of your screen.
- A GitHub repo (`charchilnama`) only if you ask.
