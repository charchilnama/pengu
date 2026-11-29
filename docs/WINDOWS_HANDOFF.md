# Pengu for Windows: handoff and live status

**Read this first, then keep it updated.** This file is the shared notebook between the Mac session and the Windows session. Every time you finish something, hit a blocker or make a decision, add a line to the **Status log** (newest at the bottom) with the real date and time (PowerShell: `Get-Date -Format "yyyy-MM-dd HH:mm zzz"`) and tick or edit the checklist. Never write progress that did not happen.

Repo: https://github.com/charchilnama/pengu (the Windows work lives in `windows/`; the Mac app is the reference implementation in `Sources/`).

## 1. What Pengu is
A 3D plush penguin that lives on the desktop (a transparent, always-on-top, click-through pet window), watches AI coding agents (Claude Code first, then Codex and Antigravity "agy"), and lets the user approve permissions, answer questions and chat from a card above the pet. It also has reactions (12 clips), outfits (9 3D items), fall/throw effects, sounds synthesized from maths, music dance, a recap, shortcuts and an auto-updater. The Mac app is native (Swift 6, Metal, AppKit/SwiftUI, XcodeGen, no third-party dependencies). **The Windows app is a separate native codebase (C# + WinUI 3 + Direct3D 11, decided by the user; do not re-argue Tauri/Electron).**

## 2. Files to read, in this order
1. `docs/WINDOWS_DESIGN.md`: the full design (goals, architecture, renderer plan with a Metal-to-HLSL map, pet window, agent integration, services, update, testing, risks, phases, decisions D0-D14). Tags: `[MAC-CODE]` read from the Swift code, `[VERIFIED-DOC]` from vendor docs, `[UNVERIFIED]` a guess that must be tested on Windows.
2. `windows/spike/README.md`: a one-day spike (Win32 layered window, CPU-drawn placeholder blob, click-through except over the body, drag, fps/CPU line). **Never compiled yet** (the Mac has no .NET): expect to fix compile errors first.
3. `windows/spec-proposal/README.md`: which Swift constants and clip functions to export as JSON + golden vectors so the C# port can be tested against the Mac output.
4. Mac reference code when porting: `Sources/Pengu/Render/` (GLB loader, renderer, `Resources/Shaders/PenguinShaders.metal`), `Sources/Pengu/Pet/` (window, roaming, physics `PetFlight`, hit test `PetGeometry`), `Sources/Pengu/Brain/Reactions/` (pure functions of time over `ReactionPose` channels), `Sources/Pengu/Agents/` (hook transport, router, installers), `Sources/PenguHook/` (helper), `Sources/Pengu/Effects/`, `Sound/`, `Music/`, `Update/`. Mac tests are `Tests/test-*.sh`.
5. Assets to reuse unchanged: `Resources/penguin/` (approved GLB "output-10", fur v6b maps), `Resources/sprites/*.svg`.

## 3. The approved look is fixed
Geometry output-10, fur v6b, palette `#2D2D34` (body) / `#F8F8F8` (belly) / `#FFA726` (beak, feet) / eyes `#1A1A1A`. Do not restyle the penguin. The Windows renderer must match the Mac render (target: silhouette IoU >= 0.99 against Mac reference frames; the Mac N0 renderer matched the web one at 0.995).

## 4. Working rules from the user (they apply to the Windows session too)
- **Propose first, build after "Approved".** Small obvious fixes are fine. Anything outward-facing (push, release, install) is confirmed first.
- **Report honestly.** If a test fails, say so with the output. Never relax a threshold silently. Mark everything not run on real Windows as unverified.
- **Ask before installing anything** (SDKs, workloads, packages). List what you need and why.
- **Never screenshot the user's screen** (it once caught private chats). Verify with offscreen renders.
- **Use parallel subagents freely** (Sonnet), each with its own files, when work splits cleanly.
- **Git/GitHub:** commits are authored as the repo's local identity (`charchilnama` with the GitHub noreply address); check `git config user.name` before committing, set it locally never globally. Push to `https://github.com/charchilnama/pengu` only; never run `gh auth login`; if the wrong GitHub account is active, stop and ask. The repo is **public**: no secrets, no personal data, no private notes in anything you commit. The private signing key for updates lives outside the repo and is never committed.
- Keep this file and `docs/WINDOWS_DESIGN.md` current; do not touch the Mac sources unless a Mac-side change is agreed (record it in the Status log for the Mac session).

## 5. Prerequisites on the Mac side (updated by the Mac session)
- [x] Windows design doc + spike scaffold + spec proposal written (2026-11-28)
- [x] Mac auto-updater built and unit-tested offline, not yet tried live (`Sources/Pengu/Update/`, `scripts/release.sh`, `docs/AUTO_UPDATE.md`); the Windows update design still has to be aligned with it (Ed25519 manifest format: see `Sources/Pengu/Update/UpdateLogic.swift`)
- [x] Mac P0 polish merged (sitting pose, carry sway, idle micro-behaviours, flipper fleck, eye-patch blink); not yet seen live, see `docs/P0_LIVE_CHECKS.md`
- [x] Mac exporter for golden test data: `tools/specexport/` writes `windows/spec/params.json` + `windows/spec/golden/*.json` (11 files, 3.3 MB, deterministic, test script `Tests/test-specexport.sh`). Read `windows/spec/README.md` for tolerances and what is NOT covered. File names differ slightly from the older proposal in `windows/spec-proposal/README.md` (that one says `spec/params/*.json`)
- [x] First public commit pushed to `charchilnama/pengu` (2026-11-28, commit 308ad26)
- [ ] Mac live-tested: Codex and Antigravity installers (hooks never seen live yet), real permission card Allow/Deny/Always

## 6. Windows checklist (phases from the design doc; edit as the plan changes)
- [ ] **D0:** confirm the Windows machine (OS build, GPU, display scale), that Claude Code runs on it, install list approved by the user
- [ ] **Spike:** build and run `windows/spike` (transparency, click-through, drag, DPI at 100/150/200 %, multi-monitor, CPU %); record numbers in the Status log; go/no-go (D14)
- [ ] Phase 1: D3D11 renderer (hand-written glTF loader, fur shells in HLSL), offscreen render + IoU against Mac reference frames
- [ ] Phase 2: pet behaviour (roaming, drag/throw physics from the exported spec), tray, launch at login
- [ ] Phase 3: agent integration (named pipe, `pengu-hook.exe`, Claude hook installer first, then Codex, then Antigravity), cards (WinUI 3 or the fallback in D2), chat
- [ ] Phase 4: reactions, outfits, sprites, sounds, shortcuts
- [ ] Phase 5: auto-update (Velopack + Ed25519 manifest), signing decision (D4), installer
- [ ] Later: beat dance (WASAPI loopback), dictation, recap, fall/throw effects

## 7. Open decisions (the user answers; record the answer and date)
See section 12 of `docs/WINDOWS_DESIGN.md` for D0-D14. Most important first: D0 (the machine), D1 (`windows/` in this repo: recommended yes), D3 (helper language: C# AOT vs Rust), D4 (code signing), D5 (update source and signing key), D6 (day-one scope and agent order).

## 8. Known facts that bite on Windows
- Hook commands on Windows: prefer Claude Code's exec form (`command` + `args` with a real `.exe`) over shell strings, to avoid cmd/PowerShell/Git-Bash quoting problems. `[VERIFIED-DOC]` for Claude Code, `[UNVERIFIED]` for Codex (`commandWindows`) and Antigravity (`%USERPROFILE%\.gemini\config\hooks.json`).
- Codex requires the user to trust new hooks in its `/hooks` screen; Antigravity has no permission-request event (approvals are opt-in gating of PreToolUse). Both installers on the Mac are built but never run live.
- The Mac default global shortcuts are Ctrl+Shift+P (show/hide) and Ctrl+Shift+C (chat). Ctrl+Shift+C is Copy in Windows Terminal: choose different Windows defaults (the design suggests Ctrl+Alt+Shift+P/C).
- The Mac app is ad-hoc signed; updates are verified with our own Ed25519 signature. On Windows an unsigned build triggers SmartScreen: see D4.

## 9. Status log (newest at the bottom; add real timestamps)
| Date and time | By | What happened | Next |
|---|---|---|---|
| 2026-11-28 23:10 +0530 | Mac session | Decision: native Windows app (C#/WinUI 3/D3D11). Design doc, spike scaffold and spec proposal written, nothing compiled (no .NET on the Mac). Mac work (auto-update, P0 polish, installers live-test) still running. | Finish Mac work, push the repo, then start the Windows session at D0 and the spike. |
| 2026-11-29 00:00 +0530 | Mac session | Mac work for this phase is done and pushed: auto-updater (offline-tested), P0 polish, Codex + Antigravity installers, 23 test suites green, Release build green (0.1.0). Still open on the Mac: live test of installers/updater/new sit+carry, the golden-test exporter (`windows/spec-proposal`), a first GitHub release. | Start the Windows session at D0 (confirm the machine), approve the install list, build and run `windows/spike`. |
| 2026-11-29 11:20 +0530 | Mac session | MIT `LICENSE` added; first GitHub release **v0.1.0** published and verified from the public URLs (latest.json + Pengu-0.1.0.zip, sha256 matches the signed manifest). The updater itself still needs a second release (0.1.1) to be tested live. User chose to **start the Windows work now**. The golden-test exporter (`tools/specexport`, output `windows/spec/`) is still being written: `git pull` before relying on it. | Windows session: read this file, answer D0, approve installs, build `windows/spike`. |
| 2026-11-29 12:30 +0530 | Mac session | Golden-test data exported to `windows/spec/` (reaction clips, pet geometry/logic/flight, sit/carry, sound stats, update/version vectors; renderer output is compared by silhouette IoU instead). Regenerate on the Mac with `tools/specexport/build.sh && tools/specexport/specexport windows/spec` (about 3 min build). Values marked `origin: "copied"` in `params.json` are typed into the exporter and can drift. | Windows session: `git pull`, write C# tests against `windows/spec/golden`. |
