# windows/spec: golden test data exported from the Mac app

These files are produced by the Swift exporter `tools/specexport` from the Mac sources (`Sources/Pengu`). The Mac app is the source of truth. The Windows (C#) port replays the inputs in these files and compares its output with the recorded outputs, so the port can be tested numerically without a Mac.

Do not edit these files by hand. Regenerate them (below) after any change to a clip, a constant or a pure function on the Mac side, and commit the result.

## Regenerate

```
tools/specexport/build.sh && tools/specexport/specexport windows/spec
```

Run both commands from the repo root. The build takes a few minutes (a whole-module `swiftc -O` over the pure Swift files; no Xcode, no app launch, no third-party packages). With no argument the exporter writes to `windows/spec` relative to the current directory. `Tests/test-specexport.sh [dir]` builds the exporter, writes to a temp dir (never to `windows/spec`), runs it twice and checks that the output is byte-identical, valid JSON, finite, free of absolute paths and complete (every clip of `ReactionCatalog`).

The compiled binary `tools/specexport/specexport` is a build product and must not be committed.

## Conventions

- Every file has `schemaVersion` (currently 1) and, except `params.json` entries, a `generatedFrom` text. Nothing depends on git, dates or absolute paths.
- Numbers are printed with 9 significant digits (`%.9g`), objects keep a fixed key order, arrays of scalars are on one line. Enum values are strings. Integers are JSON integers.
- Lengths are in DESIGN points (the 200x240 window, origin bottom-left, y up). Time is in seconds, angles in radians.
- Most arrays use a `columns` / `channels` list and rows of numbers. Read the header of each file.
- Swift `Double` and `CGFloat` are 64-bit here. `simd` types in `PetGeometry` are `Float` (32-bit): see tolerances.

## Files

| File | Content | Source symbols (under `Sources/Pengu/`) |
|---|---|---|
| `params.json` | Constants. Each entry is `{value, source, origin}`; `origin` is `exported` (read from the real symbol) or `copied` (typed into the exporter because the symbol is private or in a non-linkable target). Sections: `petGeometry`, `petLogic`, `petFlightTuning`, `sitCarryAndAnimator`, `sounds`, `update`, `agentHooks` | `Pet/PetGeometry.swift`, `Pet/PetLogic.swift`, `Pet/PetFlight.swift`, `Pet/PetTypes.swift`, `Brain/SitCarry.swift`, `Sound/SoundLogic.swift`, `Sound/SoundSynth.swift`, `Update/UpdateLogic.swift`, `Agents/HookTimeouts.swift`, `Agents/HookInstaller.swift`, `Agents/Codex/CodexHooksFile.swift`, `Agents/Antigravity/AntigravityHooksFile.swift` |
| `golden/reaction_clips.json` | All 12 clips of `ReactionCatalog.all` (menu order), `pose(at:)` sampled at t = i/60 plus a final sample at exactly `duration`. `rows[i]` = `channels` (25 numbers, `t` first); `sprites[i]` = sprite rows for that sample in draw order | `Brain/Reactions/*.swift`, `ReactionCore.swift` (`ReactionPose`, `ReactionSprite`, `SpriteKind`) |
| `golden/reaction_player.json` | `ReactionPlayer` fade envelope (0.12 s) per clip at dt 1/60 and 1/30: first and last 24 frames and every 10th frame between, with summed sprite alpha and sprite count | `ReactionPlayer`, `ReactionPose.weighted` |
| `golden/helpers.json` | `Hash.unit/signed` (incl. 53-bit mantissa integers), `Ease.*`, `BrainMath.*`, the two seeded LCGs (first 100 values), `BlinkScheduler` eye openness at 60 Hz for 20 s | `ReactionCore.swift`, `Brain/BrainMath.swift` |
| `golden/base_poses.json` | `PenguinPoses.idle/walk/happy` at 60 Hz for 4 s; `PenguinAnimator` scripted run (crossfade, walk rate, seeded blinks) for 30 s; final rig node transforms | `Render/PenguinPoses.swift` |
| `golden/pet_geometry.json` | `PetGeometry.project` on a model grid; `isOverBody` on a window grid for no item and each head item (points within a margin of an edge are removed and counted); window scale cases 0.6 / 1.0 / 1.6 | `Pet/PetGeometry.swift` |
| `golden/pet_logic.json` | `classifyRelease`, `releaseVelocity` series, `fallStep` trajectories, hop/ease sweep, `stepToward`, `walkRange`, `clampDragOrigin`, `floorY`, `nextActivity`, `walkTarget`, sleep rules, cursor rules, `pauseDuration`, `resizedOrigin`, `plan` with scripted rolls (the order of random draws is part of the contract) | `Pet/PetLogic.swift` |
| `golden/pet_flight.json` | 200 throws (scales 0.6 / 1 / 1.6, 160 at dt 1/60, 40 at dt 1/30): setup, state every 4th frame, events with frame numbers, final stats. Also `launchSpin` | `Pet/PetFlight.swift` |
| `golden/sit_carry.json` | `SitMotion` and `CarryPendulum` on scripted inputs (hold, reversal mid-transition, busy cap, reduce motion, 30 Hz, a 0.25 s spike, non-finite input) | `Brain/SitCarry.swift` |
| `golden/sounds.json` | Synthesis statistics per `SoundID` (count, peak, mean abs, rms, decimated samples), `SoundMap` cue mapping, a scripted `SoundGate` run (cooldowns, suppression, switches, quiet hours), `QuietHours`, `StepDetector`, `SoundWarmPolicy` | `Sound/SoundLogic.swift`, `Sound/SoundSynth.swift` |
| `golden/update.json` | Version parsing and compare (all pairs), compare with build, 31 manifest texts with parse result and signature verification (right key, other key, bad key), file size/hash verification, `UpdateDecision`, `UpdatePolicy.shouldCheck/nextWake`, last-checked text | `Update/UpdateLogic.swift` |

### Schema notes per file

- `reaction_clips.json`: `{schemaVersion, generatedFrom, description, tolerance, channels[25], spriteChannels[13], spriteLayout, anchors[3], spriteKinds[SpriteKind raw order, 38 names], clips[{name, title, duration, staysStill, sampleCount, rows[[...]], sprites[[[...]]]}]}`. Sprite row = `[kind, anchor, x, y, z, size, rotation, alpha, tintR, tintG, tintB, flipX 0/1, front 0/1]`. `kind` indexes `spriteKinds` (the C# sprite atlas must index by name). Sprite order within a sample matters.
- `reaction_player.json`: `cases[{clip, dt, frames, frameIndex[], rows[], spriteAlphaSum[], spriteCount[]}]`; a row's `t` is `frameIndex * dt`. The last frame (neutral pose) ends the clip.
- `helpers.json`: lists of `{input..., output...}` objects, plus `*_first100` arrays and `blinkScheduler.eyeOpen`.
- `base_poses.json`: `poseChannels`, `basePoses[{state, rows[[t, ...channels]]}]`, `animatorScript` (text; state changes happen before `update` of that frame), `animatorColumns/FrameIndex/Rows`, `rigTransforms` (nodes as `[px,py,pz,rotX,rotY,rotZ,sx,sy,sz]`, Euler XYZ).
- `pet_geometry.json`: `project` rows `[x, y, z, windowX, windowY]`; `isOverBody[{headgear, droppedNearEdge, points[[x, y, hit]]}]`; `windowScale[{scale, windowSize, windowFeet, windowHead, windowHeadTop, windowBodyRect, isOverWindowBody_x_y_hit}]`.
- `pet_logic.json`: one list per function, each case holds its inputs and outputs by name. Enum results are the Swift case names (`walk`, `lookAround`, `hop`, `rest`, `travel`; release kinds `drop`, `throw`, `rocket`). A `null` target means "no room".
- `pet_flight.json`: `flights[{id, scale, dt, bounds[xMin,xMax,floorY,yMax], start[x,y,vx,vy], startAfterClamp, frames, events[{frame,type,...}], bouncesCounted, maxImpact, finalTime, rows[[frame,x,y,vx,vy,spin,phase]]}]`; phases `flying`, `stuckWall:-1` / `stuckWall:1`, `stuckCeiling`, `settled`; event types `bounce` (speed, normal), `wallSplat` (side), `ceilingBonk`, `settled`. The `description` field gives the exact setup per flight.
- `sit_carry.json`: `sit[{name, segments[], rows[]}]` with `sitColumns`; `carry[{name, segments[], rows[[t, roll, angle]]}]`.
- `sounds.json`: `synth[{id, count, durationSeconds, peak, meanAbs, rms, firstAudibleIndex, lastAudibleIndex, decimationStep, decimatedSamples}]`, `soundMap[{cue, sound|null, gain|null}]`, `gateSteps[{t, sound, gain, note, prefs, env, decision}]` (one `SoundGate` across all steps in order).
- `update.json`: `testOnlyKey` (see below), `versionParse`, `versionCompare` rows `[a, b, sign]`, `manifests[{name, text, parse, canonicalMessage?, verifySignatureTestKey?, verifySignatureOtherKey?, verifySignatureBadKey?}]` where `parse` is `"ok"` or the Swift error text, `decisions[]` (decision strings are Swift descriptions, e.g. `needsNewerOS("13.0")`), `policyShouldCheck`, `policyNextWake`, `lastCheckedText`.

### The update test key (TEST ONLY)

`update.json` contains an Ed25519 key pair derived from a public constant seed (`testOnlyKey`). It exists only so the C# verifier can be tested; it is not the Pengu release key, it signs nothing that ships, and a build must never trust it. The exporter never reads or uses the real signing key. CryptoKit signs with randomness, so the exporter pins one signature made with the test key and verifies it at export time, which keeps the output reproducible. A C# signer will not reproduce those exact signature bytes: test verification (accept / reject), not signing.

## Tolerances for the C# tests

Compare with `|actual - expected| <= abs + rel * |expected|`. Enums, strings, booleans and integers must match exactly. The numbers below are minimums that the exporter's 9-digit rounding and Float/Double differences require; do not relax them silently, report a failure instead.

| Category | abs | rel | Notes |
|---|---|---|---|
| Reaction clips, `ReactionPlayer`, helpers, base poses, sit, carry | 1e-8 | 0 | double math, `Math.Sin` vs Swift `sin` agree to about 1e-15; values are under 10 |
| `Hash`, RNG sequences | 1e-15 (RNG), exact (`mantissa53`) | | integer arithmetic then one division |
| Rig transforms (`base_poses.json`) | 1e-5 | | Swift stores them as `Float` |
| `PetLogic`, `fallStep` | 1e-6 | 1e-7 | positions reach 1500 pt, so 9 digits need a relative term |
| `PetFlight` | 1e-5 | 1e-6 | events and phases exact; flights branch on thresholds, so use the same operation order as `PetFlight.swift` and diff the first failing flight frame by frame |
| `PetGeometry.project` | 1e-3 window points | | Swift projects in `Float`; `isOverBody` flags must match exactly (edge points were removed) |
| `viewProj`, `cameraEye` (params) | 1e-4 | 1e-5 | `Float` matrices |
| Sound synthesis | count exact; peak 1e-3; meanAbs, rms rel 1e-3; decimated samples 2e-3 | | not bit-exact: the filters accumulate `Float` rounding. Also check no NaN and `peak <= peakLevel` |
| Sound map and gate | gain 1e-9 | | decisions exact |
| Update (versions, manifests, decisions, policy) | exact | | |
| Constants (`params.json`) | 1e-9 | 1e-9 | use `Float` tolerance (1e-6) for entries documented as `Float` |

## What is NOT covered

- Renderer output (fur shells, shading, MSAA, atlas art): compare images by silhouette IoU on offscreen renders instead (see `docs/WINDOWS_DESIGN.md` section 9). The camera, `viewProj`, node transforms and clip poses here pin down the inputs of a render, not its pixels.
- `PenguinBrain` (the integration of moods, events and clips), `PetController`, `PetView`, panels, AppKit/SwiftUI/Metal/Core Audio/Carbon code, `SoundCenter`, dictation, shortcuts, file drop, terminal jump.
- The beat analyzer and music dance (`Music/*`, `BeatDance*`): they depend on vDSP FFT; planned as a later file with looser tolerances.
- Effects and fall scenes (`Effects/*`, Verlet rope and cloth): not exported yet.
- Agent text transforms (router, installers' JSON merge, Codex/Antigravity adapters, helper reply mapping, `DiffEngine`, chat parser, recap): not exported yet; only the timeouts and event tables are in `params.json`. `PenguHook/main.swift` is a top-level script, so its constants are `copied`.
- The actual sound samples and the real Ed25519 release key (by design).
- Values marked `origin: copied` in `params.json` can drift if the Swift source changes without a re-export check; the head item boxes are verified against `PetGeometry.setHeadgear` at export time, the others are not.

## Metal reference renders

`windows/spec/render/` holds the Metal (macOS) reference renders that the Windows renderer is compared against, plus `manifest.json` (one entry per image: file, state, view, t, width, height, shellScale, camera {fov, eye, target, near, far}, msaa, background).

The set is states {rest, idle, walk, happy} x views {pet, front, threeQuarter (-30 deg), side (90), back (180)}, 20 PNGs, named `<state>_<view>_t<0.00>.png` (the same rule as `Pengu.RenderCli --all`). Each is 600x720, 4x MSAA, transparent premultiplied PNG, no outfits, sprites or mask, contact shadow on (the Windows tool draws it too). `t` is 0.1 for walk, 0.22 for happy, 0 for idle and rest. `rest` uses no pose override (rest transforms); the others use `PenguinPoses.pose(for:at:)` applied with the animator's rig mapping, without blink or cross-fade, eyeOpen 1 and the pose's own happy eyes (happy only). Shell scale is `recommendedShellScale(pixelHeight)` with pixelHeight = 540 for `pet` and 720 otherwise. Cameras: `pet` is `PetGeometry.camera(aspect: 600/720)` (fov 30, target (0, 2.09, 0), distance 9.867, elevation 0.45); stage views are `PenguinView.camera(aspect: 600/720)` (fov 30 because the aspect is >= 0.8, target (0, 1.22, 0), distance 8.8, elevation 0.55); near 0.1, far 100. These are numerically identical to `PenguinCamera.Pet/Stage` in `Pengu.Core/PenguinScene.cs`, so there is no camera difference.

Regenerate (macOS, from the repository root; builds the offscreen bench with swiftc, never the app):

```
sh tools/bench/build.sh && tools/bench/penguin-bench specrender windows/spec/render
```

The output is deterministic on the same machine (two runs are byte-identical). Compare silhouettes by IoU on the mask `alpha > 127`, required IoU >= 0.99. Pixel colours are not compared.
