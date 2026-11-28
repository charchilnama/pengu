# N0 report: native Metal penguin spike (25 Nov 2026)

Isolated in `~/Desktop/coucou-penguin/spike/`. The Coucou source copy (`~/Desktop/coucou-penguin/NotchBuddy`) is unchanged. So are the original download (`~/Downloads/coucou-0.2.3`) and the approved assets: `output-10`, fur v6b and `rig-poc` have the same SHA-256 hashes as before (`~/Desktop/pengu-backups/r4-start-poc.sha256`). Nothing was installed.

## Baseline
The unmodified Coucou copy builds with `xcodegen` and `xcodebuild -scheme NotchBuddy -configuration Debug` (Xcode 27.2): **BUILD SUCCEEDED**, 0 errors.

## What was built (no dependencies)
| File | What |
|---|---|
| `GLB.swift` | Minimal glTF binary reader: meshes, node TRS hierarchy, materials, embedded PNG. |
| `PenguinShaders.metal` | Port of the v6b shell-fur shader (inset, seat gravity/floor, comb, flow-aligned triplanar strands, clumps, part line, ivory scale, dithered alpha test) and the neck head bend. Adds studio lighting matching the app's Stage: hemisphere plus key, fill, rim and back lights, Neutral tone mapping and sRGB output. |
| `PenguinRenderer.swift` | Metal renderer: 4x MSAA, transparent output (premultiplied alpha), per-node pose overrides, flipper wrapper composition and head-bend matrix as in R1. |
| `PenguinPoses.swift` | Swift port of `poses.ts` + `PenguinAnimator`. A subagent wrote it. Against the TS: pure poses identical (max diff 0 over 126 values); animator over 900 frames with state switches max diff 5.95e-8. |
| `main.swift` | CLI: `shot` (PNG), `bench`, `window` (transparent always-on-top pet window: idle animation, head follows the cursor, keys 1/2/3, q quits). |
| `Assets/` | Copies of `blockout.glb` and v6b `length.png`, `flow.png`, `params.json`, plus the strand and clump textures exported from the app's generators with the R1 seed. |

Build: `swiftc -O -swift-version 5 main.swift GLB.swift PenguinRenderer.swift PenguinPoses.swift -o penguin-spike`

## Evidence
- **Silhouette vs the web R1 rest render** (1000 px, alpha >= 0.5 vs web mask), IoU: front 0.9956, three-quarter 0.9957, side 0.9952, back 0.9957. Criterion >= 0.98: **pass**.
- **Mean colour inside the silhouette** (sRGB 0-255, web vs native): front 174/166/162 vs 170/162/156; three-quarter 158/151/147 vs 155/147/143; side 73/69/72 vs 72/68/71; back 36/35/45 vs 38/38/49.
  - The diffuse environment term was calibrated by hand to land here (one constant, `envAmbient` 1.5). It approximates three.js' RoomEnvironment and is not exact.
  - The palette inputs (GLB colours, markings texture) are unchanged.
- **Side-by-side images:** `out/side-{front,threeQuarter,side,back}.png` (web left, native right) and `out/anim-compare.png` (walk and happy at t = 2.5; web then native for each).
- **Head bend:** `out/yaw.png` (bend on) vs `out/yaw-nobend.png`. With the bend, eyes and beak stay on the face; without it they slide off, as in R1.
- **GPU time per frame** (M1, idle animating, three-quarter, 4x MSAA): 240 px (the 120 pt pet on Retina) median 3.04 ms (p95 3.52); 480 px 4.34 ms; 1000 px 9.36 ms.
- **Pet window at 240 pt, 30 fps:** process CPU 2.7-4.2 %, memory 73 MB. Measured with `ps` over 9 s.
- **Geometry per frame:** 323,368 triangles in 18 draw calls.

## Gaps and differences (not hidden)
1. **No shadows.** The web has a ground shadow and key-light self-shadowing. A desktop pet sits on a transparent window, so a soft contact shadow is the likely choice; that is to be decided in N1.
2. **Eyes are not yet animated.** There is no blink and no happy "^ ^" arcs, because the eye socket groups from R1 are not ported yet. The animator already outputs those values.
3. **Lighting is an approximation of three.js PBR.** It has no multi-scatter and no real environment map. Glossy eye reflections use a procedural room. The feet look slightly glossier than on the web.
4. **Known R1/tune-02 flecks are still visible**, for example the light lining fleck at the flipper tip when it swings.
5. **0 % draw when hidden** is not wired in the spike. It belongs to the Coucou integration (pause the MTKView with the panel).
6. **Shell count is the same at every size.** At 120 pt, fewer shells would probably look the same for less GPU time; this is untested.

## Next (needs approval): N1
Put `PenguinRenderer` into Coucou's desktop pet panel behind a `usePenguin` switch (default off; Mochi unchanged). Port the eye sockets (blink, happy arcs) and cursor gaze, and add a contact shadow. Wire roam/walk, drag, poke/dizzy, sleep and fly-home to the animator. Pause rendering when hidden or asleep.
