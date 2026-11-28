# spec/ proposal (golden vectors shared by the Swift and C# apps)

Status: PROPOSAL ONLY. Nothing here changes the Swift app. All symbols were read from `Sources/Pengu/` on 28 Nov 2026 (other agents edit Sources/ concurrently, so re-check names before writing the exporter).

## Idea

A new folder `spec/` at the repo root (or in a shared repo later), two kinds of files:

1. `spec/params/*.json`: constants (the numbers a person tunes). Both apps LOAD or are CHECKED against these.
2. `spec/golden/*.json`: input -> output vectors produced by the Swift code. The C# unit tests (`Pengu.Core.Tests`) replay the inputs and compare with a tolerance (default 1e-9 for pure double math, 1e-6 where Swift uses Float/CGFloat).

Export tool (to write later, outside the app target): a small `tools/specexport/export.swift` compiled with `swiftc` like the other tools/*lab scripts (they already compile `Brain/`, `Pet/PetLogic.swift` etc. without AppKit), writing JSON with `.sortedKeys`. Add a Swift test that re-exports and diffs against the committed JSON so the Swift side cannot drift silently. CI on the Windows side only needs the JSON.

Pure-ness: the clips and physics are pure Swift (`Foundation`, `simd`, `CoreGraphics` types only), except where noted.

## A. Constants to export (`spec/params/`)

| File | Swift source (file : symbol) | Values |
|---|---|---|
| `pet_geometry.json` | `Pet/PetGeometry.swift` : `PetGeometry.panelSize`, `referenceHeight`, `cameraTarget`, `cameraDistance`, `cameraElevation`, `fovY` | window 200x240, camera. Also derived: `feetPoint`, `headPoint`, `headTop`, `bodyRect` (call the static lets) |
| `pet_geometry.json` (headgear) | `PetGeometry.headgearBoxes` is `private`: expose via a read-only accessor in the exporter build, or copy | per-item model-space boxes (beanie, partyhat, tophat, headphones) |
| `pet_logic.json` | `Pet/PetLogic.swift` : `walkSpeedRange`, `minWalkDistance`, `hopDuration`, `hopHeight`, `travelDuration`, `travelChance`, `noticeDistance`, `sleepCursorDistance`, `sleepDelayRange`, `lookDuration`, `restDuration`, `pauseBetween`, `dragMargin`, `dragThreshold`, `gravity` (2400), `maxFallSpeed`, `floorLift`, `throwSpeed` (225), `rocketSpeed` (1150), `maxReleaseSpeed` (1650), `velocityWindow` (0.1) | all `static let` in `enum PetLogic` |
| `pet_flight.json` | `Pet/PetFlight.swift` : `PetFlight.Tuning` (`gravity` 1000, `airDrag`, `spinDrag`, `restitution`, `minBounceSpeed`, `eventSpeed`, `floorDecel`, `floorExp`, `stickSpeed`, `wallStickHold`, `wallStickMax`, `wallSlideGravity`, `ceilingStick`, `bodyRadius`, `restVy`, `restVx`, `restSurface`, `hardTimeCap`, `maxStep`) | whole `Tuning` enum |
| `fur_params.json` | `Resources/penguin/params.json` (already JSON) | copy as is; the HLSL port reads the same file |
| `palette.json` | HANDOFF "approved look": `#2D2D34`, `#F8F8F8`, `#FFA726`, eye `#1A1A1A`; plus `PenguinRenderer.frameUniforms` light rig (keyDir/keyCol/fill/rim/back/hemi/envAmbient) and `PenguinRenderer.neckPivot`, `neckRange`, `flipperRest` | the lighting numbers live in code (`Render/PenguinRenderer.swift` `frameUniforms(viewProj:camPos:)` lines ~354-366), not in a file: export them |
| `sounds.json` | `Sound/SoundLogic.swift` : `SoundID` (chirp, chime, attention, blip, whoosh, thud, pop, step) with `cooldown`, `category`; `Sound/SoundSynth.swift` : `sampleRate` 44100, `peakLevel` 0.85 | |
| `agent_hooks.json` | `Agents/HookInstaller.swift` : `HookInstaller.events` (12 events + timeouts), AskUserQuestion matcher row (timeout 130); `Agents/Codex/CodexHooksFile.swift` : `events`; `Agents/Antigravity/AntigravityHooksFile.swift` : `shapes`; `HookServer.permissionTimeout` 114, `questionTimeout` 120, `maxMessageBytes`, `maxConnections` 32, `readTimeout`; `PenguHook/main.swift` : `permissionWait` 115, `questionWait` 125, `eventWait` 0.3, `maxInput`, `agyGatedTools` | wire protocol and timeouts so the Windows helper/pipe server match |

## B. Golden vectors (`spec/golden/`)

Each vector file: `{ "tolerance": 1e-9, "cases": [ {"in": ..., "out": ...}, ... ] }`.

### B1. Reaction clips (the main value)

All 12 clips conform to `protocol PetReaction` (`Brain/Reactions/ReactionCore.swift`) with `static name`, `title`, `duration`, `staysStill`, `pose(at:) -> ReactionPose`. Catalog order: `Brain/Reactions/ReactionCatalog.swift` : `ReactionCatalog.all`.

| Clip (name) | Symbol | File |
|---|---|---|
| love | `LoveReaction.pose(at:)`, `.duration` 3.4 | `Brain/Reactions/LoveReaction.swift` |
| wink | `WinkReaction` | `WinkReaction.swift` |
| stretch | `StretchReaction` | `StretchReaction.swift` |
| dance | `DanceReaction` | `DanceReaction.swift` |
| shiver | `ShiverReaction` | `ShiverReaction.swift` |
| head-scratch | `HeadScratchReaction` | `HeadScratchReaction.swift` |
| thinking | `ThinkingReaction` | `ThinkingReaction.swift` |
| typing | `TypingReaction` | `TypingReaction.swift` |
| waiting | `WaitingReaction` | `WaitingReaction.swift` |
| tired | `TiredReaction` | `TiredReaction.swift` |
| celebrate | `CelebrateReaction` | `CelebrateReaction.swift` |
| surprised | `SurprisedReaction` | `SurprisedReaction.swift` |

Vector: for each clip sample `t = 0, 1/60, 2/60, ... duration` (60 Hz; ~100-300 samples per clip) and export the full `ReactionPose`: headYaw, headPitch, headRoll, gazeX, gazeY, eyeOpen, happyEyes, beakOpen, flipperRaiseL/R, flipperSwingL/R, squash, bodyLean, rootX, rootY, rootRoll, rootYaw, rootScale, rootWidth, feetRotL/R, feetLiftL/R, and `sprites[]` (kind name, anchor, x, y, z, size, rotation, alpha, tint, flipX, front). Fields: `ReactionPose` and `ReactionSprite` in `ReactionCore.swift`. `SpriteKind` raw order must be exported too (enum `SpriteKind`, 38 cases) because the C# atlas indexes by name.

Reaction player envelope: `ReactionPlayer.update(dt:)` (fade 0.12 s, `ReactionPose.weighted(_:)`) : vector of (clip, dt sequence) -> pose.

Helpers every clip depends on (own vectors, cheap, find bugs fast): `Ease.smooth`, `Ease.bump`, `Ease.wave`, `Ease.clamp01`, and `Hash.unit(seed)` / `Hash.signed(seed)` (SplitMix64-style, `UInt64` wrap arithmetic: the most likely place for a C# port bug). All in `ReactionCore.swift`. Also `BrainMath` (`Brain/BrainMath.swift`): `clamp, lerp, smoothstep, approach, gaze, envelope, hopSquash, shake, alertSquash, landingSquash, landingAmp`.

### B2. Base poses and blink

`Render/PenguinPoses.swift` : `PenguinPoses.idle(_:)`, `.walk(_:)`, `.happy(_:)`, `PenguinPose.lerp`, `PenguinAnimator.makeTransforms` (private static: export via the exporter build, or test through `PenguinAnimator.update` + `.transforms`), `makePenguinSeededRNG(seed: 20261012)` (LCG; first 100 values), `PenguinAnimator` blink sequence (`updateBlink`: sample `eyeOpen` over 20 s at dt = 1/60 with the seeded RNG). `BlinkScheduler` in `BrainMath.swift` (`duration` 0.14).

### B3. Pet physics

| Vector | Symbol | Cases |
|---|---|---|
| Release classification | `PetLogic.classifyRelease(speed:)` | speeds 0, 224, 225, 1149, 1150, 2000 |
| Release velocity | `PetLogic.releaseVelocity(samples:now:window:)` | pointer sample series |
| Fall step | `PetLogic.fallStep(y:v:floorY:dt:scale:)` | multi-step trajectories at dt 1/60, 1/30 |
| Hop | `PetLogic.hopOffset(progress:scale:)`, `easeInOut` | 0...1 sweep |
| Plan / walk | `PetLogic.stepToward`, `walkRange`, `clampDragOrigin`, `walkTarget`, `nextActivity(roll:roaming:level:)`, `sleepDelay`, `shouldSleep`, `noticesCursor`, `isCursorActive` | randomised with a fixed seed list of rolls |
| Throw flight | `PetFlight.step(_:bounds:dt:)` with `FlightState(x:y:velocity:bounds:scale:)` and `FlightBounds.make(visibleFrame:body:floorY:)` | 200 flights with fixed (x, y, v), export every 1/60 s `x, y, vx, vy, spin, phase` plus the event list (bounce(speed, normal), wallSplat, ceilingBonk, settled). Also `PetFlight.launchSpin`, `kinetic` |
| Window scaling | `PetGeometry.scale` is a global var: export cases at scale 0.6, 1.0, 1.6 | |

Note: `PetController` (AppKit) is NOT pure and is not exported; only `PetLogic`, `PetFlight`, `PetGeometry`, `PetTypes` (`PetPrefs`, `ActivityLevel`, `IdleReactionScheduler`).

### B4. Effects and fall/drag scenes (phase 3, lower priority)

`Effects/FXMath.swift` : `FX.ease/easeOut/backOut/seg`, `Spring.step`, `FXRandom.next`. `Effects/Verlet.swift` : `Rope.step`, `Cloth.step` (deterministic given inputs). `Effects/Falls/FallScene.swift` + `Effects/Throw/DragLogic.swift` (`ShakeDetector`, `HeldMood`, dizzy rule, comic-text rules) : state trajectories under scripted input.

### B5. Beat and music

`Music/BeatLogic.swift` : `BeatAnalyzer.process(_:endTime:)` fed with a deterministic synthetic kick/snare/hat track (generator already exists in `Tests/BeatTests.swift`): export the resulting `BeatState` (bpm, confidence, lastBeatTime, ...) at 1 s steps. `Brain/Reactions/BeatDance.swift` : `BeatDancer.update(dt:now:beat:active:)` pose trajectory for a scripted `BeatState`. `Brain/Reactions/BeatDanceGroove.swift` : `GrooveGate`, `GrooveLayer`, `WalkCadence`. `Music/MusicLogic.swift` : `MusicLogic`, `MusicDanceCycle`. Tolerance 1e-4 (Accelerate vDSP FFT vs a C# FFT differ in float rounding; compare BPM within 0.5 % and phase within 10 ms instead of exact samples).

### B6. Agents (text-in, text-out; easiest golden tests)

| Vector | Symbol | Notes |
|---|---|---|
| Hook payload -> session model | `Agents/AgentEventRouter.swift` : `AgentEventRouter.handle(_:)` effects on `SessionStore`; `Agents/Codex/CodexPayloadAdapter.swift` : `normalise`; `Agents/Antigravity/AntigravityAdapter.swift` : `normalize` | fixtures from `Tests/AgentRouterTests.swift`, `CodexTests.swift`, `AntigravityTests.swift` (hand-written, not recorded from real agents) |
| Settings merge | `Agents/HookInstaller.swift` (merge/strip/status), `Agents/ClaudeSettingsFile.swift`, `CodexHooksFile.merged/removed/status`, `AntigravityHooksFile` | JSON in -> JSON out; the PATH in `command` differs on Windows, so test with a path parameter |
| Diff | `Agents/DiffEngine.swift` | old/new text -> hunks |
| Helper reply mapping | `PenguHook/main.swift` (top-level script, not a function: refactor to a function before exporting, or write the cases by hand from the file header) | decision -> stdout JSON for claude, codex, agy |
| Chat logic | `Chat/ChatLogic.swift` (prompt, CLI args, stream-json parser, path quoting, history trim) | stream-json lines -> events |
| Recap | `Recap/RecapLogic.swift` : `RecapIngest`, `RecapBuilder.build`, `RecapText` | |
| Shortcuts / sounds logic | `Shortcuts/ShortcutLogic.swift` (Carbon modifier bits are mac-specific: map to Win32 MOD_* in C#, so export only conflict rules and reserved list as names), `Sound/SoundLogic.swift` (`SoundGate`, cooldowns, `SoundWarmPolicy`) | |

### B7. Rendering reference images (not JSON)

For the IoU test: PNGs rendered by the existing offscreen tools (`tools/bench` shots) at fixed poses and sizes (e.g. 400x480, idle t=0, walk t=0.3, happy t=0.5, love t=1.2), transparent background, saved as `spec/render/<pose>.png` with a `meta.json` (pose channels, camera, fur shell scale). Metal-only details (4x MSAA, fur dither) mean exact pixel match is NOT a goal; see WINDOWS_DESIGN section 8.

## C. What must NOT be shared as code

AppKit/SwiftUI/Metal/Core Audio/Carbon pieces (`PetController`, `PetView`, panel UI, `BeatTap`, `SoundCenter`, `Dictation`, `ShortcutManager`, `FileDropController`, `TerminalJump`) are re-implemented per platform; only the pure logic above is specified.

## D. Work estimate for the exporter

About 1.5 days: (a) `specexport` tool for A and B1-B3 (1 day), (b) Swift test that diffs the committed JSON (0.25 day), (c) B5/B6 fixtures (0.25+ day).
