# Couple scenes v3 ("Dudu-Bubu quality"): build plan

Status: PLAN ONLY (17 Dec 2026). Nothing here is built. Written after an honest review of the first 16 preview scenes
(`tools/brainlab/out/couple/dudu-*.gif`), of which only 3 were acceptable. This file is meant to be followed top to bottom;
each work package (WP) has its files, its interface, its acceptance test and its owner slot, so a builder (human or agent)
never has to guess.

Related: `docs/COUPLE_STATUS.md` (architecture of round 2), `docs/COUPLE_SCENES.md` (the 100 older scenes),
`docs/reference/` (real Dudu-Bubu GIFs, see section 1), memory note "Prop quality rule".

---------------------------------------------------------------------------------------------------------------------

## 0. Goals and hard rules (from the user)

1. Animations must look like the Dudu-Bubu GIFs: short gags (about 1 to 3.5 s), expression-driven, with real contact between
   the two characters (bonk, hug, hold, tickle, bump), anticipation, hit-stop, squash, and one acting while the other reacts.
2. **No cheap-looking emoji elements, no stand-in props.** Every prop is the right object, drawn once, in a logical place
   (held, worn, resting on a surface), and well drawn. Hearts and sparkles are tiny accents (max 3 per scene, never the
   main content, never the same heart-over-the-bow ending in every scene).
3. The existing 100 couple scenes stay switched on and get improved, not removed (WP10).
4. Preview GIFs are shown to the user and approved BEFORE anything is wired into the director, built into the app, deployed or
   committed (working style: approval gates, preservation checks, honest reporting).
5. Honest self-review before showing: every scene is checked frame by frame (section 9), not from 8 keyframes.

## 1. Findings that shape the plan (why the first batch failed)

Reference analysis (`docs/reference/hit-bubu.gif` 0.8 s loop, `bubu-dudu-punching-gloves-*.gif` 1.5 s, `angry-bubu-sad-dudu-*.gif`
10.7 s of alternating shots):
- The charm is **faces**: slanted angry brows, squeezed `> <` eyes, closed `— —` eyes, tongue-out open mouth, teary eyes, big
  blush circles. Bodies barely move; the face changes in 3 to 6 frame holds, then snaps.
- The gag is **contact and cause/effect** (the hammer lands, the victim flattens, cracks appear), shown in one readable pose.
- Loops are 0.8 to 1.5 s. Our scenes were 4.6 to 6.4 s with long dead stretches.

What the review of our 16 scenes showed (verified on the keyframe sheets):
- **A. Occlusion by window order.** Each penguin lives in its own 200x240 pt transparent window
  (`PetGeometry.panelSize`). Side by side, the window origins are only `CoupleLogic.sideGap = 0.36 x 200 = 72 pt` apart
  (144 px at 2x, which is exactly what the 150 px preview gap shows), so the windows overlap by 128 pt and whichever window is
  ordered in front hides the other. Result: she is always in front, he is half hidden, contact gags are invisible.
- **B. No contact channels.** A penguin can only move inside its own window (`rootX`, about +-0.3 model units) and cannot
  place a flipper on the partner. The poses were head tilts and happy eyes.
- **C. No face channels.** Eyes are 3D meshes scaled by `eyeOpen`, plus the "^ ^" arc mesh (`PenguinRenderer` ~line 609).
  There are no brows, no `> <`, no tears, no blush control, no tongue.
- **D. Missing props**: a proper long scarf, tear drops, boxing gloves, a head bump, dust puffs, a hit star. The old
  `anger mark`, `shiverLines`, `swingArc`, plain stars look cheap.
- **E. Scene hygiene**: shared props drawn by both pets (double or misaligned), outfit parts (her bow) cannot be hidden per
  beat (bow-theft scenes draw a second bow), everything ends on the same "heart over her bow" beat, durations too long.

Consequence: fixing the scenes one by one with the current toolbox will not work. The plan first adds four engine capabilities
(WP1 to WP4), then rebuilds the scenes on top of them.

## 2. Architecture facts a builder must know

- Clip = pure function `PetReaction.pose(at:) -> ReactionPose`. Files: `Sources/Pengu/Brain/Reactions/*.swift`.
  `ReactionPose` channels today: headYaw/Pitch/Roll, gazeX/Y, eyeOpen, happyEyes, beakOpen, flipperRaiseL/R, flipperSwingL/R,
  squash, bodyLean, rootX/Y, rootRoll/Yaw, rootScale, rootWidth, feetRotL/R, feetLiftL/R, `sprites: [ReactionSprite]`.
  `ReactionPose.weighted(_:)` blends to neutral (fade in/out 0.12 s): every NEW channel must be added there too.
- Couple clips are written for the partner on the SCREEN RIGHT. The pet with its partner on the left plays the `Mirrored<R>`
  twin (name + "-l"). Mirrored must be extended for every new channel that has a left/right meaning (WP1).
- Clip naming: `<base>-him` / `<base>-her` (asymmetric) else `<base>`. Registered in a `CoupleClips*.all` array that is
  concatenated in `CoupleClips.all` (`CoupleReactions.swift`). Test: `Tests/test-couple-scenes.sh`.
- Scene = `CoupleEpisode` (`Pet/CoupleEpisode.swift`): `id`, `title`, `kind`, `steps: [CoupleStepKind]`, `weight`,
  `angerRange`. Steps: play, walkTogether, chase, follow, leaveAlone, regroup, sit, wait, anger. Episodes registered in
  `CoupleEpisodes.all`. The director is `Pet/CoupleDirector.swift` (state machine; `approach()` uses `CoupleLogic.meetSpot`).
- Rendering: `Render/PenguinRenderer.swift` (fur shells, eyes, happy arcs, outfit 3D, sprites). Sprites are billboards
  (`SpriteKind`, anchor `.root/.head/.world`, model units, +x right, +y up, +z toward camera), artwork drawn procedurally in
  `Render/SpriteAtlas.swift` (atlas 8 x 12 cells of 128 px, cell = rawValue) or loaded from `Resources/sprites/<kind>.svg`
  (svg wins, procedural is the fallback; the lab prints "svg missing" for the fallback, that is not an error).
- A sprite can only be drawn inside its own pet window, so a shared prop must be drawn by ONE pet and must sit inside
  that window (and in the overlap zone if both should see it).
- Outfits: `Effects/Outfit/OutfitLogic.swift` has `sceneSlots` (scene id -> slots hidden for the whole scene) and a
  `fade` alpha per item. There is no per-beat control from a clip.
- Preview tooling (built, working): `python3 tools/brainlab/couple_gif.py <tag> <base> [gap_px]` renders him (blue bow tie)
  left and her (pink fur + hair bow, via env `HER=1`/`HIM=1` in `tools/brainlab/main.swift`) right, mirrored twin on her, into
  `tools/brainlab/out/couple/<base>.gif` and `<base>-keys.png`. Default gap 150 px = the real side gap. Frame = 400x480 px.
- Tests: `Tests/test-*.sh` (all must stay green), `swiftc` typecheck of the whole target, `tools/brainlab/react.sh`.

## 3. Work packages (engine first)

Order: WP0 (decision) -> WP1..WP4 in parallel (disjoint files) -> WP5 (props) in parallel with WP1..4 -> WP6 (scene
rebuild, parallel agents) -> WP7 (director wiring) -> WP8 (review gate) -> WP9 (panel + deploy after approval) -> WP10
(improve old scenes).

### WP0. Decide the stage model (half a day, me + user)

Problem A needs one of three fixes. Recommendation: **Option 2 now, Option 1 later if needed.**
1. *Shared stage window*: during a couple scene both penguins render into one transparent window. Cleanest visually
   (true layering, shared props, real contact) but a big change to `PetController`/`PetStack`/`PetView` (two renderers or
   a second pose in one renderer). 3 to 5 days, risk of regressions in dragging, multi-screen travel, hit-testing.
2. *Per-beat front/back ordering + wider scene gap*: keep two windows, add a clip channel `inFront` that makes the acting
   penguin's window the front one for that beat (`panel.order(.above, relativeTo: partnerWindowNumber)`), and let a scene
   request a gap (`gap:` on `.play`, e.g. 72 pt default, 120 pt for approach gags, 30 pt for hugs). 1 to 1.5 days. Limits:
   still no pixel-exact interleaving (flipper over partner's face while partner's tail is in front of it).
3. *Do nothing* about layering, only choreograph around it. Rejected (the review shows it fails).

Deliverable of WP0: user confirms Option 2. WP2 is written for Option 2.

### WP1. Face channels (1.5 days). Owner slot: ENGINE-FACE

New `ReactionPose` channels (all default neutral, all blended in `weighted`, all included in `Mirrored`):

| channel | range | meaning | mirror rule |
|---|---|---|---|
| `browL`, `browR` | -1...1 | -1 sad (inner end up, outer down), 0 none, +1 angry (inner end down). 0 = not drawn | swap L/R |
| `browLift` | -1...1 | moves both brows up (surprise) / down | none |
| `squeeze` | 0...1 | `> <` eyes: both eyes become chevrons pointing at each other (hit/ouch) | none |
| `lineEyes` | 0...1 | `— —` closed flat eyes (deadpan, annoyed, sleepy) | none |
| `tongue` | 0...1 | small pink tongue out of the lower beak (needs `beakOpen`) | none |
| `tear` | 0...1 | glossy tear drops welling in the eye corners, 1 = streaming (two drops sliding down) | none |
| `blush` | 0...1 | cheek blush intensity multiplier on top of the baseline cheek colour | none |
| `lidDroop` | 0...1 | upper lid lowered (sleepy / smug) | none |

Implementation (all in `Render/PenguinRenderer.swift` + `PenguinBrain.swift`, same pattern as the existing happy arcs):
- `PenguinRenderer` new vars: `browL, browR, browLift, squeeze, lineEyes, tongue, tear, blush, lidDroop: Float`.
- Meshes built once next to `buildArc` (~line 307): `browMesh` (a short rounded bar, 0.11 x 0.018, dark `0x1A1A1A`, plush
  matte `kind = 1`), `chevronMesh` (two bars forming `>`, mirrored for the other eye), `lineMesh` (flat rounded bar),
  `tongueMesh` (pink `0xFF8FA3` rounded tab), `tearMesh` (glossy drop, `kind = 2` with clearcoat so it reads wet).
- Draw them right after the happy arcs block (~line 609-625), each transformed like the arcs:
  `worldMatrix(head) * translation(side.centre) * translation(offset) * rotationZ(tilt) * scaling(...)`.
  Offsets are tuned in the lab (start: brow at `(0, +0.075, 0.063)` relative to the eye centre; chevron/line at the same
  place as the happy arc `(0, -0.032, 0.063)`).
- When `squeeze` or `lineEyes` > 0.02, the open eye meshes are hidden through the existing path
  `eyeOpen -> 0` (set in `PenguinBrain` at line ~761: `open = ... * (1 - happyFinal)`; add `* (1 - max(squeeze, lineEyes))`).
- `blush`: add `float4 pad` use is already taken (`pad2` = pink fur). Use a free uniform (`Draw.pad1` is used for the eye
  shadow only on `body`; add `float blush` to `Draw`, 4 bytes, keep struct alignment: put it before `tintCol`). In
  `fs_main`, for `kind == 0` fur shells on the head node only, mix albedo toward `(1.0, 0.45, 0.5)` by a radial mask around
  the two cheek centres (uv or object-space position; cheeks are at about `x = +-0.30, y = -0.12` in head space, tune in lab).
  Baseline `blush = 0` must be pixel-identical to today (golden test, section 9).
- `PenguinBrain` (~lines 753-765) copies `rx.*` into the renderer exactly like `rx.happyEyes`.
- `Mirrored` (`CoupleReactions.swift`): swap `browL/browR`.
- Acceptance: `tools/brainlab` scenarios `face:angry`, `face:squeeze`, `face:sad-tears`, `face:tongue`, `face:blush`,
  `face:lineeyes` (new tiny clips in `tools/brainlab/FaceLab.swift`) render a 6-pose contact sheet that reads like the
  reference faces (compare side by side with the reference frames). Both penguins (black and pink) checked.

### WP2. Contact, gap and layering (1.5 days). Owner slot: ENGINE-CONTACT

New `ReactionPose` channels:
- `reach` (0...1): amount the penguin shifts toward the partner beyond `rootX` and is allowed to leave its window edge
  (see below). Simpler and safer: raise the `rootX` clamp used by the player from +-0.3 to +-0.9 model units for clips that
  declare `static var contact: Bool { true }`, and have `PetStack`/`PetView` widen the render viewport for those clips.
  Builder decision after measuring: widen the pet panel by 40 pt toward the partner while a contact clip plays (the panel
  is transparent, so no visual cost) via `PetController.coupleWiden(toward:pt:)`.
- `flipperTouch`: no new rig bone is needed. A flipper reaching the partner is `flipperRaiseL/R` (out) + `flipperSwingL/R`
  (forward) + `rootX` toward the partner + `rootYaw` toward the partner. Add helper `ContactKit` (new file
  `Brain/Reactions/ContactKit.swift`) with tested poses: `reachHead(partnerHeight:)`, `holdFlippers(phase:)`,
  `hugWrap(a:)`, `patHead`, `pokeSide`, `slap`, `bump`. Each helper returns a `ReactionPose` fragment that is
  `merged` into a clip pose (`ReactionPose.adding(_:)`, new).
- `inFront` (Double, 0 or 1, default nil/not-set): `ReactionPose.inFront: Bool?`. `PenguinBrain` publishes it;
  `PetController` (in its frame tick, `Pet/PetController.swift`) calls
  `panel.order(.above, relativeTo: partner.panel.windowNumber)` when a pet's `inFront` flips to true (and `.below` when it
  flips to false), with 0.0 s latency. Guard: only while `coupleControlled`; restore default order when the scene ends
  (`CoupleDirector` end of `.play`: `PetController.coupleResetOrder()`).
- `.play(base:seconds:gap:)`: new optional `gap: CGFloat?` (pt between window origins) and `front: CoupleRole?` on the
  `CoupleStepKind.play` case (default nil = unchanged, so all 100 old episodes compile and behave the same).
  The director, before starting the clip, walks both pets to the requested gap (`coupleWalk(toX:)` already exists; the
  host stays, the visitor adjusts) and waits until both stand still (max 2.5 s, else play anyway).
  Defaults for the new scenes: hug/kiss gags 56 pt, bump/smack gags 96 pt then closing in, gift/food gags 120 pt.
- Test: new `Tests/test-couple-contact.sh` (pure logic: gap clamp inside the walk range, widen/restore symmetry, order
  flip idempotence) + the lab sheet `contact:*` showing him and her overlapping with her BEHIND him for the same clip.

### WP3. Camera-independent timing helpers: "beat sheets" (1 day). Owner slot: ENGINE-TIMING

Scenes were too long and mushy because authors hand-tuned `Ease.bump` calls. Add `Brain/Reactions/BeatKit.swift`:
- `Beat(t0, t1, hold)`-based builder: `Timeline { at(0.00) { ... } ; hit(0.62, stop: 0.08) ... }` returning the pose.
  Required primitives: `anticipate(t, to:, back:)` (pull back 0.12 s then snap), `hit(t, stop)` (0.08 s freeze of ALL
  channels at the impact pose, implemented as a time remap `u = hitStop(t)`), `settle(t, k)` (damped spring for secondary
  motion), `overshoot`, `hold(a...b)`, `react(after: 0.10)` (partner reaction delay constant `BeatKit.reactionDelay`).
- Hit-stop must be a pure function of time: remap `t' = t` before the hit, `t' = tHit` during `[tHit, tHit+stop]`, and
  `t' = t - stop` after (total duration grows by `stop`; `duration` constants include it).
- Test: `Tests/test-beatkit.sh` (monotone remap, continuity, neutral at ends).

### WP4. Outfit hiding per beat (0.5 day). Owner slot: ENGINE-OUTFIT

New `ReactionPose.outfitFade: [String: Double]` (slot or item id -> 0...1, default empty = no change), e.g.
`["hairbow": 0]` while the bow is in his flipper. `PenguinBrain` forwards it to `OutfitLogic` as an extra per-frame
multiplier on the item's existing `fade` (`OutfitLogic.fade(...)` stays, multiply result). No change when empty.
Fixes the duplicate-bow bug in bow-theft/sneeze/stuck-bow scenes (A5, A6, S1) and S2: the clip hides the real bow and draws
ONE bow sprite (WP5 `hairBowProp`, pixel-matched to the 3D bow: cream, pink dots) in the thief's flipper, then fades the real
bow back in when returned. Test: golden render of her with `outfitFade` 0 / 0.5 / 1.

### WP5. New props, drawn properly (2 days, parallel). Owner slot: ART

All art is vector-drawn, flat-cute with a thin dark-brown outline and 1 soft highlight, same style as the existing
good sprites (`iceCream`, `fish`, `blanket`, `flower`). Procedural in `SpriteAtlas.drawCouple` AND exported as
`Resources/sprites/<kind>.svg` (svg loader wins; lab shows fallback warnings otherwise). New `SpriteKind`s are appended
at the end of `SpriteKind` (atlas is 8x12 = 96 cells; 92 used, so extend rows to 14 = 112 cells; update
`SpriteAtlas.rows`, `aspect(for:)`, the "cells" comment, and the Windows spec exporter note in `windows/spec/README.md`).

| SpriteKind | what | notes |
|---|---|---|
| `scarfLong` | long knitted scarf, two ends with fringe, subtle rib pattern, wide enough to wrap two penguins | replaces the banner-like `bigScarf` in scenes; drawn from ONE pet |
| `tearDrop` | glossy teardrop with highlight | used by WP1 as a mesh instead? keep as sprite only if mesh looks flat |
| `bumpLump` | round lump with tiny sparkle lines, sits on the head | for hammer/smack aftermath |
| `hitStar` | clean 6-point comic starburst, white core, thin orange rim | replaces cheap yellow star clusters |
| `dustPuff` | 3-lobe cloud puff, soft shade | landings, bonks, runs |
| `speedLines` | 3 clean tapered strokes (not squiggles) | dashes and swings |
| `gloveL`, `gloveR` | red boxing gloves, drawn at the flipper tip | needs `.head`/`.root` anchor offsets per clip |
| `hairBowProp` | cream bow with pink dots | matches the 3D hair bow |
| `phone` | handheld phone, back + screen variants | for the later phone-call scene (cross-screen), optional |
| `heartSmall` | clean 2-tone heart, no outline noise | the ONLY heart used as accent; old `heart` stays for old scenes |
| `shiverMarks` | 3 short curved marks beside the head (replaces blue squiggles) | |
| `angerVein` | the classic cross-shaped vein mark, 4 thick curved strokes, red | replaces the weak 4-arc `angerMark` in NEW scenes |

Acceptance: contact sheet `tools/brainlab/out/props-sheet.png` shows every new prop at 1x and 2x on the light background
and on a dark background; the user approves the sheet (this is the first approval gate for art).

### WP6. Rebuild the 16 scenes + 3 new ones (3 days, 4 parallel agents). Owner slots: SCENES-A..D

Each scene is rewritten on WP1 to WP5. Per-scene beat sheets are in section 5. Common rules:
- 2.0 to 3.5 s each (plus hit-stop), one gag, one clear ending pose that is NOT the heart-over-bow pose; use a variety:
  head bob, wave, hop, side hug, happy wiggle, deadpan look, wink. Max one heart accent per scene, optional.
- Contact must be visible in the preview at the real gap (default 150 px) with the right `inFront` ordering.
- him / her are different characters: her faster and bouncier, him slower with a bigger waddle (`CouplePersonality`).
- Shared prop drawn by exactly one clip (the clip that "holds" it); the other clip never draws it.
- Names keep `dudu-<scene>` so existing GIF paths are replaced, plus `-him`/`-her`/`-l` twins; register in
  `CoupleClipsDudu{A,B,C,D}.all` (files already wired in `CoupleReactions.swift`).
- Each agent iterates at least 4 times per scene and reviews 24 frames (section 9) before reporting.

### WP7. Director wiring (1 day, after approval). Owner slot: DIRECTOR

Episodes in new `Pet/CoupleEpisodesDudu.swift` registered in `CoupleEpisodes.all`:
- `kind`: cozy (kiss, hug, hold, nap, blanket, scarf, stare), fun (dance, tickle, fist bump, shy wiggle, hammer bonk, spar),
  makeUp (sorry hug). IDs `D1..D19`, `weight` 1.0, cosy ones `angerRange 0...0.3`, sorry hug `0.2...0.7`, hammer bonk
  needs `usesHammer`. Each episode = `[.play(base:, seconds:, gap:, front:)]`, optionally a `.regroup` before.
- `CoupleLogic.pickScene` already weights by kind/anger; add the new ids to the cosy/fun pools; add a cooldown so the same
  scene is not repeated within 5 scenes (check `CoupleDirector` recent list).
- Panel: the "Play scene" picker in `UI/Panel/CoupleSection.swift` lists them automatically when registered; add the group
  title "Dudu-Bubu".
- Tests: `Tests/test-couple-scenes.sh` (every `play` resolves, every clip has its `-l` twin, every duration matches the
  episode seconds within 0.15 s), `test-couple-logic.sh`.

### WP8. Review gate (every WP6 scene, then once for everything). Owner: me + independent reviewer agent

See section 9. No scene reaches the user until it passes.

### WP9. Panel, build, deploy (after user approval, 0.5 day)

`xcodegen` (project.yml unchanged unless new folders), build, all tests, deploy to `/Applications/Pengu.app` with the
existing `/tmp/deploy_when_idle.sh` flow, update `docs/COUPLE_STATUS.md`, `docs/HANDOFF.md`, memory notes. No git commit
unless the user asks.

### WP10. Improve the older scenes (separate pass, after WP9). Owner slots: FIX-1..3

Known weak items from `docs/COUPLE_STATUS.md`, each assigned to a WP above:
- Bow theft / sneeze / stuck bow (A5, A6, S1), S2 stand-in heart: use WP4 `outfitFade` + `hairBowProp`.
- Hammer prop only in its own clips, invisible during `.chase`: make the director own a persistent prop (sprite drawn by the
  chaser's window while role == chaser); new `CoupleStepKind.carry(prop:)`. Hammer art re-check.
- Shared props (fish, snowballs, pie, paper plane) drawn twice: pick one owner per clip (the thrower/holder) and add a
  lint in `test-couple-scenes.sh` that fails when both `-him` and `-her` clips of one base emit the same shared prop kind
  at the midpoint (check by sampling t at 5 points).
- Weak art: anger mark -> `angerVein`, whoopee cushion, footprints, swing arc -> `speedLines`, missing glass door and cannon
  sprite (approximated), snow pile (`.world` anchor did not show).
- Sit scenes played standing (E19 nap, W9, W10), piggyback W5 and hand-in-hand W15 walk: use WP2 contact poses and
  `.sit` support for the new clips if the brain supports a sitting pose for reactions (check `sitPose`).
- Replace the "heart over bow" ending in old scenes where it repeats.
Order by how often a scene plays (weights) and by how bad it looks in the review sheets.

## 4. Parallelisation and file ownership (avoids merge pain)

Agents run concurrently, each owns files; nobody edits another slot's files. The brainlab build compiles every file under
`Sources/Pengu/Brain/Reactions/*.swift`, so a broken file blocks everyone: keep your files compiling at all times.

| slot | owns |
|---|---|
| ENGINE-FACE | `Render/PenguinRenderer.swift` (face section only), `Resources/Shaders/PenguinShaders.metal` (blush), `Brain/PenguinBrain.swift` (face copy lines), `ReactionCore.swift` (face channels + weighted), `tools/brainlab/FaceLab.swift` |
| ENGINE-CONTACT | `Pet/PetController.swift` (order/widen), `Pet/CoupleDirector.swift` (gap/front), `Pet/CoupleEpisode.swift` (`.play` params), `Brain/Reactions/ContactKit.swift`, `ReactionCore.swift` (`inFront`, `adding`) |
| ENGINE-TIMING | `Brain/Reactions/BeatKit.swift`, `Tests/test-beatkit.sh` |
| ENGINE-OUTFIT | `Effects/Outfit/OutfitLogic.swift`, `Brain/PenguinBrain.swift` (outfit forward lines), `ReactionCore.swift` (`outfitFade`) |
| ART | `Render/SpriteAtlas.swift`, `ReactionCore.swift` (`SpriteKind` append only), `Resources/sprites/*.svg` |
| SCENES-A..D | `CoupleClipsDudu{A,A2,B,B2,C,C2,D,D2}.swift` |
| DIRECTOR | `Pet/CoupleEpisodesDudu.swift`, `CoupleSection.swift` |

`ReactionCore.swift` is touched by four slots: do those edits in ONE short sequential step first (me, 20 minutes): add all
new channels/fields with neutral defaults and the `weighted`/`Mirrored`/`adding` plumbing, compile, then the slots fill in
the renderer side. This removes the conflict.

Sequencing: Day 0 WP0 + ReactionCore plumbing. Day 1-2 WP1..WP5 in parallel. Day 3 integrate, lab sheets, props sheet
approval (user gate 1). Day 4-6 WP6 in parallel. Day 7 review gate, GIF delivery (user gate 2). After approval WP7, WP9.
Then WP10.

## 5. Scene beat sheets (the build spec)

Notation: time in seconds from clip start, `H` = him (left), `B` = her (right). Gap = window-origin distance in pt
(default 72 = real side gap; the preview default 150 px = 72 pt at 2x). `front` = who is ordered in front. "hit-stop"
= 0.08 s freeze at the impact. Faces use WP1 channels. Total duration includes hit-stops and a 0.25 s neutral tail.
All endings are different on purpose.

### D1 `dudu-cheek-kiss` (gap 56, front: H at the kiss, then B) 2.8 s
- 0.00-0.35 H glances at B (gaze), small shy bounce; B looks away (gazeX -) unaware.
- 0.35-0.70 H anticipation: leans back 0.12 s, then snaps forward; B turns head toward him (headYaw).
- 0.70-0.78 hit-stop: H beak at B cheek (contact: H rootX +0.25, headYaw +, B headYaw - tilt away), `heartSmall` x1 pops at the contact.
- 0.78-1.30 B freezes: `browLift +0.6`, eyes wide, `blush` ramps 0 -> 1 fast; H stays, eyes `happyEyes`.
- 1.30-2.10 B melts: `squeeze 0.6` + shy shoulder-shrug (squash), covers face with flipper (flipperRaise toward face, headPitch down); H does a proud side wiggle, `blush 0.5`.
- 2.10-2.80 B peeks one eye over the flipper (`lineEyes` 0 on one side not available: use `eyeOpen` asym via head roll), H hops once; neutral.
- Props: one `heartSmall` max. Ending: both look down shyly (head pitch), no bow-heart.

### D2 `dudu-head-bonk-hug` (gap 120 -> 40, front: B) 3.2 s
- 0.00-0.50 both step back (rootX away 0.2) facing each other; `browL/R +0.6` determined faces.
- 0.50-0.90 anticipation lean-back, then both charge (rootX toward 0.45, `speedLines` small, `dustPuff` at feet).
- 0.90-0.98 hit-stop: foreheads meet (headPitch toward, rootX overlap); `hitStar` (one) at the contact.
- 0.98-1.50 both recoil: `squeeze 1`, squash -0.12, wobble (settle spring), `bumpLump` appears on both heads (fade in).
- 1.50-2.10 look at each other, `tear 0.5` on him, she giggles (beak open, `happyEyes`).
- 2.10-3.20 they hug tight: arms wrap (`hugWrap`), sway once, hold; `bumpLump` fades.
- Ending: hold of the hug with a tiny rock, eyes closed (`lineEyes 0.5`).

### D3 `dudu-big-squeeze` (gap 140 -> 30, front: B then H) 3.0 s
- 0.00-0.60 H waits, B bounces on the spot (anticipation rises), eyes wide.
- 0.60-1.10 B runs in (rootX 0.5 -> contact, `dustPuff` once, `speedLines`), arms wide.
- 1.10-1.18 hit-stop: B lands in H, H squash -0.18, `squeeze 0.7` + `tongue 0.4` (oof).
- 1.18-2.10 squeeze: H lifted slightly (rootY +0.05), sways left-right once, B `blush 0.6`, `happyEyes`.
- 2.10-3.00 release, H wobbles back, B hops twice. Ending: H dizzy look (gaze circles), B proud pose.

### D4 `dudu-sorry-hug` (gap 72, front: B for the smack, then H) 3.8 s
- 0.00-0.50 B annoyed: `browL/R +1`, `lineEyes 0.4`, one foot tap (feetRot), `angerVein` appears at her head.
- 0.50-0.85 anticipation: raises flipper high (flipperRaise 1.0), H unaware.
- 0.85-0.93 hit-stop: smack on his head (flipperSwing forward, H headPitch down, squash -0.14), `hitStar` at contact.
- 0.93-1.60 H: `squeeze 0.8`, `bumpLump` appears, rubs it with flipper; B: browns relax to `-0.5` sad, `angerVein` gone, `tear 0.3`.
- 1.60-2.50 H looks up with `tear 0.8` (puppy eyes: eyeOpen 1.15, browL/R -1), B guilt (head down, shuffle).
- 2.50-3.80 B steps in, pats the bump (`patHead`), then hugs him (`hugWrap`), his `tear` fades, `happyEyes`.
- Ending: hug, bump visible on his head until the end (it is a gag).

### D5 `dudu-flower-gift` (gap 120, front: H) 3.0 s  (keep the working structure, tighten)
- 0.00-0.60 H hides flower behind his back (flipper back, flower sprite partly hidden: draw flower behind the body `front=false`), shuffles in 0.2 units.
- 0.60-1.10 presents with a small bow (headPitch + bodyLean), flower held out toward B (flower anchored at H flipper tip).
- 1.10-1.60 B gasps (`browLift 0.7`, eyes wide), takes a sniff (head dips toward the flower, squash), eyes `lineEyes 0.6`.
- 1.60-2.40 B `blush 1`, shoulder wiggle, kisses his cheek quickly (peck-hop, 0.15 contact), H freezes `squeeze 0.4`.
- Ending: B keeps the flower (flower moves to her flipper: drawn by HER clip from 2.2 s; his clip stops drawing it, no double).

### D6 `dudu-share-icecream` (gap 72, front: H) 3.4 s
- One cone, drawn by H's clip between them. 0.00-0.50 both look at it. 0.50-1.00 B licks (head dips, tongue 0.8), H waits.
- 1.00-1.70 H licks (his head dips), B gets a cream dab on the beak (small white dab sprite `creamDab`, add to WP5), looks cross-eyed down.
- 1.70-2.40 H giggles, wipes it with his flipper (contact), B `blush 0.7`.
- 2.40-3.40 they lick at the same time, heads touching (cone between), small bump, both `squeeze 0.5`, laugh. Ending: share a last bite look, side by side.

### D7 `dudu-feed-fish` (gap 90, front: B) 3.6 s
- B offers a fish held in her flipper (fish drawn by HER clip). H sniffs, hesitates (browL/R -0.4).
- H gulps it (beak open 1.0, squash, `hit-stop` on the gulp), swallow bulge (neck squash), `happyEyes`.
- He turns to offer her one (his clip draws the second fish only after 2.1 s), she nibbles daintily (small head bobs).
- Ending: both pat their tummies (flipper to belly), burp-hop gag optional.

### D8 `dudu-share-scarf` (gap 48 (close), front: H) 3.4 s  (needs `scarfLong`)
- 0.00-0.60 both shiver (small fast shakes, `shiverMarks` x2). 0.60-1.30 H unwinds the scarf from his neck (his own bow tie stays).
- 1.30-2.00 H wraps one end around B, one around himself; scarf drawn by H's clip across both necks (sprite spans the midpoint inside H's window; widen via WP2).
- 2.00-3.40 they snuggle shoulders, shiver stops, both exhale (tiny steam puff), `lineEyes 0.4` content. Ending: lean together, slow blink.
- Blocker: needs `scarfLong` + WP2 widen. If the prop is not ready the scene is NOT shipped.

### D9 `dudu-hand-hold-stroll` (gap 40, front: alternate each step) 3.8 s  (in place, walking bob)
- Flippers touching on the inner side (`holdFlippers`), shared bob in step (feetLift alternating), gentle sway.
- 1.20 glance at each other, both `blush 0.6`, look away at the same frame (0.15 s late for B), squeeze hands (flipper twitch).
- 2.60 B swings their joined flippers once (flipperSwing both), H follows. Ending: both keep walking pose then stop, small nod.

### D10 `dudu-heart-eyes-stare` (gap 90, front: B) 3.0 s
- No heart overlays on the eyes (cheap). Use eye language: pupils (gaze) lock on each other, eyes widen 1.15, brows `browLift +0.4`, slow tilt of head, `blush` ramp.
- 1.20 H looks away first (head turn, shy), 1.60 B giggles (bounce), 2.00 both peek back at the same time (synchronised), 2.40 mutual hop. One `heartSmall` allowed between them at 1.9. Ending: shy double look-down.

### D11 `dudu-back-to-back-nap` (gap 64, front: none) 4.0 s  (needs sit support or lean)
- Both turned away from each other (rootYaw +-1.4 so backs touch), lean into each other (rootRoll), heads droop, `lineEyes 0.8`, slow breathing squash. Two tiny `zzz` sprites only (the existing small z, not big letters).
- 2.40 H slides a little, B catches him (rootX nudge, eyes pop open one beat, `lineEyes` back). Ending: sleepy half smile, `lidDroop 0.7`.

### D12 `dudu-blanket-peek` (gap 56, front: H) 3.6 s
- One plaid `blanket` (existing sprite looks good) drawn by H's clip over both bodies from the shoulders down; both faces visible above it (draw blanket as `front` with its top edge below the beaks; check at gap 56 that it spans both: widen).
- Beats: look left, look right, look at each other, giggle shake (blanket jiggles with squash), duck down (headPitch + sink rootY -0.15), pop up with a beak boop (contact, `hit-stop` tiny), `blush`.
- Fix from review: the blanket must not fly across her in any frame; anchor it with `.root` offsets that move with H's body only.

### D13 `dudu-heart-pop-dance` (gap 72, front: alternate) 3.2 s
- Synchronised bop on the beat (BeatKit), mirrored flipper waves, hip bump (rootX nudge into each other with squash, hit-stop), final pose: heads lean together, flippers meet over them forming a heart SHAPE with their bodies (no sprite needed). One `heartSmall` allowed at the pose.
- Ending: they hold, then a quick double blink.

### D14 `dudu-tickle-giggle` (gap 72 -> 40, front: B) 3.4 s
- B pokes H's side with a flipper (contact, `pokeSide`) twice; H squirms: fast tiny rootRoll shakes, `squeeze 0.8`, beak open, `tongue 0.3`.
- 1.30 H runs one step away (rootX), B follows (contact again), 2.10 H turns and tickles back, B `squeeze 1`, collapse into bouncing (squash cycle). Ending: both flop sideways (rootRoll opposite) laughing, then recover.

### D15 `dudu-fist-bump-heart` (gap 96, front: alternate) 3.0 s
- Miss 1: B swings, H pulls back (comic whiff, `speedLines`), miss 2 bigger whiff, B stumbles (feetLift).
- Third time perfect: contact flippers, hit-stop 0.08, `hitStar` at contact, both `browL/R +0.7` cool faces, then flippers stay joined for 0.4 s, B victory spin (rootYaw 2pi). No heart prop. Ending: both strike a cool pose.

### D16 `dudu-shy-wiggle` (gap 90, front: H) 3.4 s
- H does a silly wiggle dance (rootRoll alternating, squash), B deadpan: `lineEyes 0.7`, flippers down, head tilt (arms-crossed look), tiny foot tap.
- 1.60 B's mouth twitches (`beakOpen` small), cracks, giggles with `happyEyes`, joins in (mirrored wiggle); H `blush 1` shy at being noticed, covers face (flipper to face). Ending: both wiggle once more in sync, stop on a beat.

### New from the references (batch E, same quality bar)
- **D17 `dudu-hammer-bonk`** (gap 100, front: H) 2.6 s: the 0.8 s hit-bubu gag. B raises a hammer (existing `hammer` sprite, re-checked art), anticipation, hit-stop on his head, H flattened (squash -0.3, rootWidth 1.15), `squeeze 1`, `bumpLump`, crack marks as `hitStar` small; second hit loop optional. Needs `usesHammer`. B face `browL/R +1`. Ending: H pops back up with `tear 0.6`, B guilty `browL/R -0.6`.
- **D18 `dudu-boxing-spar`** (gap 110, front: alternate) 2.8 s: gloves (`gloveL/R`) on both, guarded stance (flippers up in front of face), B jabs twice (head turns away on hit, `squeeze`), H counter, both do the "grr" faces (`browL/R +1`, `tongue 0.5` after a hit). Needs gloves art; ends in glove-tap sportsmanship.
- **D19 `dudu-angry-call`** (cross-screen, later, optional): she angry on a phone, he sad on the other screen. Needs `phone` sprite and director support for two pets on different displays playing coupled clips without approach. Park until D1..D18 are approved.

## 6. Data and interface summary (so tests can be written first)

- `ReactionPose` additions: `browL, browR, browLift, squeeze, lineEyes, tongue, tear, blush, lidDroop: Double`,
  `inFront: Bool?`, `outfitFade: [String: Double]`; `func adding(_ o: ReactionPose) -> ReactionPose` (sums additive
  channels, multiplies `eyeOpen`, concatenates sprites, last non-nil `inFront`).
- `PetReaction`: `static var contact: Bool { false }` (default), true for clips that need the widened panel.
- `CoupleStepKind.play(base:seconds:gap:front:)` with defaults `gap = nil`, `front = nil` (source compatible via a static
  helper `.play(base:seconds:)`). `CoupleEpisode` unchanged otherwise.
- `SpriteKind` appended (never reordered): scarfLong, tearDrop, bumpLump, hitStar, dustPuff, speedLines, gloveL, gloveR,
  hairBowProp, phone, heartSmall, shiverMarks, angerVein, creamDab. `SpriteAtlas.rows` 12 -> 14.
- New tests: `test-couple-contact.sh`, `test-beatkit.sh`, `test-face-channels.sh` (weighted + mirror + defaults), extension of
  `test-couple-scenes.sh` (durations, shared-prop lint, twin presence, no sprite outside +-1.55 x / 4.0 y soft limits).

## 7. Risks and decisions to watch

1. **Window order flicker.** `order(.above, relativeTo:)` per beat could flicker or fight with `alwaysOnTop` and macOS
   window server ordering across displays. Mitigation: only flip at beat boundaries (max 4 flips per scene), prototype in
   the lab with two real `NSPanel`s before the scene work starts (WP2 first deliverable, 2 hours).
2. **Widened panel.** Changing panel frame during a clip can cause a visible jump or a moving-window hit-test shift. If it
   does, fall back to contact clips that stay inside +-0.3 units and use the smaller gap (56 pt) instead.
3. **Blush shader change touches all fur.** Must be pixel-identical when `blush == 0` (golden image test on idle/her/him).
4. **Shared-prop alignment** between two windows at 2x retina and different panel scales (`PetGeometry.scale`): positions
   are in model units, so it is scale-safe; check with scale 0.8 and 1.4.
5. **Time.** About 7 working days of agent time; it is parallel, so wall-clock is shorter, but the review gates add waiting
   for the user (props sheet, scene GIFs).
6. **Taste.** The face channels must stay plush and cute, not cartoon-cheap: brows are short soft bars, not thick lines;
   tears are small and glossy. The props sheet and a `face:*` sheet are shown to the user before scenes are rebuilt.

## 8. User approval gates

1. Plan approved (this file), including WP0 option 2.
2. Props sheet + face sheet approved (after WP1 to WP5).
3. Scene GIFs approved scene by scene (D1..D18); rejected ones are reworked, approved ones are frozen.
4. Deploy approved (after WP7 and tests).
5. Old-scene improvements (WP10) are previewed the same way before deploy.

## 9. Review gate for every scene (the honest-review checklist)

For each scene the author and then an independent reviewer (fresh agent, given only the files and this checklist):
1. Render at the real gap (150 px preview) at 30 fps and extract **24 evenly spaced frames plus the 3 frames around every
   hit-stop** into one contact sheet (`couple_gif.py` gets a `--frames 24` option in WP3). Look at the sheet, not only at 8 keys.
2. Pass/fail questions (all must be YES):
   - Is the gag readable from a single frozen frame at the key beat (contact visible, who acts, who reacts)?
   - Is each penguin visible and not more than 40 % covered by the other at the key beat?
   - Do faces change at least 3 times (not only happy eyes)?
   - Is every prop logical, drawn once, held or resting, correct scale, no emoji look, at most 3 accents?
   - Is the ending pose different from the previous scene's and not the heart-over-bow?
   - Duration 2.0 to 3.5 s (plus hit-stops), neutral pose at t = 0 and t = duration (no pop at the loop point)?
   - Do him and her look different (her faster/bouncier)?
   - Mirrored twin (partner on the left) checked on one sheet too?
   - Clipping: nothing cut off at the 200x240 pt window edge or widened panel edge?
3. The reviewer returns a table (scene, question, verdict, evidence frame number). A single NO sends the scene back.
4. Preservation checks before reporting: all `Tests/test-*.sh` green, `swiftc` typecheck OK, golden idle/her/him renders
   unchanged when new channels are neutral, 100 old scenes still resolve.
5. Only then do I show GIFs to the user, with an honest list of what is still weak.

## 10. Decisions log (answered by the user, 17 Dec 2026)

1. Layering: **Option 2** (two windows, per-beat front/back order, per-scene gap). WP0 is closed. Option 1 (shared stage
   window) stays a fallback only if the two-panel prototype (WP2, first deliverable) shows flicker.
2. Scene length: **2.0 to 3.5 s** (plus hit-stops).
3. Cross-screen angry phone call (D19): **parked, but kept in the loop so it is not forgotten.** See "Parked items" below; the
   plan must list it in every status update until it is built or explicitly dropped.
4. Party animation: the user says **Celebrate appears randomly** (see WP11 for the diagnosis and the fix design).

### Parked items (do not forget)
- D19 `dudu-angry-call` (cross-screen phone call, needs `phone` sprite + director support for coupled clips on two displays
  without an approach). Revisit right after D1..D18 are approved and deployed.
- Shared stage window (Option 1) if per-beat ordering proves unstable.
- Names in poke pop-text, holiday / anniversary flags, `affinity.heartChance` (from `COUPLE_STATUS.md`).

---------------------------------------------------------------------------------------------------------------------

## 11. Second analysis of `tools/brainlab/out/couple/` (17 Dec 2026): measured, not just looked at

Method: (a) `tools/brainlab/scene_metrics.py` (new, reusable in the review gate) measures every scene from the per-clip frame
dumps; (b) `tools/brainlab/couple_dense.py` (new) renders 24-frame contact sheets; I read the sheets for the six weakest scenes
(blanket peek, hand-hold stroll, sorry hug, tickle, fist bump, nap) and the 8-key sheets for the other ten; (c) the code
(1671 lines in `CoupleClipsDudu*.swift`) and `Tests/test-couple-scenes.sh` (passes: 100 scenes, 494 clips, all twins present).

### 11.1 Measured table (real 150 px gap, her composited in front)

| scene | sec incl. 0.5 s tail | him covered by her: max / avg | edge clip frames | dead frames him / her | body motion him / her |
|---|---|---|---|---|---|
| back-to-back-nap | 6.3 | 49 / 27 % | 0 | 9 / 4 % | 0.23 / 0.27 |
| big-squeeze | 5.3 | 57 / 30 % | 0 | 5 / 11 % | 0.87 / 1.02 |
| blanket-peek | 6.7 | 45 / 34 % | **165** | **39** / 4 % | 0.67 / 0.80 |
| cheek-kiss | 4.9 | 29 / 16 % | 0 | 0 / 9 % | 0.73 / 0.60 |
| feed-fish | 6.3 | 37 / 25 % | 0 | 0 / 0 % | 0.59 / 0.51 |
| fist-bump-heart | 4.8 | 48 / 22 % | 0 | 1 / 1 % | 0.61 / 1.00 |
| flower-gift | 6.1 | **52 / 33 %** | 0 | 0 / 1 % | 0.45 / 0.83 |
| hand-hold-stroll | 5.5 | 30 / 18 % | 0 | 9 / 7 % | **0.36** / 0.58 |
| head-bonk-hug | 5.3 | 52 / 27 % | 0 | 5 / 4 % | 0.89 / 1.29 |
| heart-eyes-stare | 6.3 | 21 / 16 % | 0 | 9 / 5 % | 0.54 / 0.89 |
| heart-pop-dance | 4.6 | 43 / 21 % | 0 | 5 / 4 % | 1.06 / 1.58 |
| share-icecream | 5.5 | 43 / 28 % | 0 | 6 / 7 % | 0.41 / 0.50 |
| share-scarf | 5.9 | **69 / 46 %** | 0 | 7 / 6 % | 0.36 / 0.49 |
| shy-wiggle | 4.9 | 40 / 18 % | 0 | 2 / 9 % | 1.73 / 1.93 |
| sorry-hug | 5.9 | 46 / 24 % | 0 | 14 / 0 % | 0.40 / 0.58 |
| tickle-giggle | 4.8 | 46 / 29 % | 0 | 5 / 4 % | 1.35 / 1.41 |

(Body motion = mean % of pixels that change per frame; the old reference GIF `hit-bubu.gif` changes far more per frame.
"Dead frames" = consecutive frames with no visible change, a measure of freeze/hit-stop: almost none anywhere, so the promised
0.08 s hit-stops are not visible as a hold in the output. The B-batch scenes were authored at a 238 px gap; the table
shows what they look like at the real 150 px, which is why flower-gift and scarf score so badly there.)

### 11.2 New issues found (beyond section 1)

N1. **The preview does not prove what the user will see.** The preview composites her on top, always. In the app the window
    order is whatever `orderFrontRegardless()` (`PetController.swift:540`) last did, so it may be the other way round or change
    when the user clicks a penguin. Nobody has verified the real order live. Plan consequence: WP2 gets a 2-hour two-panel
    prototype FIRST, and the preview tool gets a `--front him|her` switch.
N2. **Scenes in batch B break the real spacing**: authored for 238 px (119 pt), the app only places them 72 pt apart. Unless the
    director gets the `gap:` parameter (WP2), flower-gift, ice cream, fish and scarf will look different in the app than in
    the GIF.
N3. **Both penguins face the camera in almost every frame.** `rootYaw` (turning the body toward the partner) is hardly used,
    so scenes look like two statues side by side with head tilts, not two characters interacting. The reference GIFs show 3/4
    turns and big pose changes. Add to WP6 spec: every scene must use `rootYaw` of at least +-0.5 rad in its key beat.
N4. **No gag is visible in six scenes**: tickle (no flipper ever touches the other), fist bump (the bump itself cannot be
    seen, only a spin), sorry hug (the smack is hidden behind her, the final hug is almost entirely covered), hand-hold
    (no joined flippers, looks identical to the idle nuzzle, 0.36 motion), nap (side by side, not back to back), cheek kiss
    (beak overlap only). Same root cause as A and B in section 1; confirms WP2 is the critical path.
N5. **Blanket peek has real defects**: the blanket is a rigid flat plaid sheet that does not drape; at the "duck down" beat it
    jumps up and covers the top of her (frames 14-16 of 24); a small pink rectangle (blanket corner) pokes out in front of
    his chest in the first and last frames; it touches the window edge in 165 frames (clipped at x = 0). Needs a draped
    blanket sprite (curved top edge, two soft folds), correct anchor (his root, behind both heads), and a width inside the
    window (or WP2 widening).
N6. **Cheap elements still present** despite the rule: the 4-arc red anger mark on her head (sorry hug), clusters of tiny
    gold stars (head bonk, sorry hug), blue shiver squiggles (scarf), a gold blob on his beak in the scarf scene
    (steam?), hearts at the end of 12 of 16 scenes, tiny "z" letters in the nap. All replaced by WP5 props or removed.
N7. **Same ending in most scenes**: both end on happy eyes, a nod, and a heart above her bow (12 of 16). Repetition will be
    obvious after two or three visits. Needs a per-scene ending pose list (section 5 now specifies one per scene).
N8. **The spin in fist-bump shows her back**: the pink back view is a featureless blob (no bow visible from behind, fur
    texture flat) and her bow floats; looks unfinished. Use a half turn (rootYaw to +-1.2) or a hop with a flipper pump.
N9. **Durations are 2 to 3 times the references** (4.6 to 6.4 s with a 0.5 s tail vs 0.8 to 1.5 s loops); several scenes spend
    1.5 to 2.5 s in near-static poses (motion under 0.5 %). Target 2.0 to 3.5 s.
N10. **Code duplication and drift**: four authors wrote four helper kits (`DKA`, `DD`, `CosyKit` reuse, per-file privates) with
    different conventions for "toward partner" signs, different heart helpers and different timing styles. Maintenance risk
    and the cause of inconsistent poses (e.g. flipper-over-face "guess for channel signs"). Plan consequence: WP3 `BeatKit` and
    WP2 `ContactKit` are mandatory dependencies, scenes may not define their own helpers.
N11. **The test suite cannot catch any of this.** `test-couple-scenes.sh` checks that clips resolve and have twins. It does not
    check durations vs episode seconds, shared-prop duplication, sprites out of bounds, loop pops, or occlusion. Plan:
    extend it with the lint rules of WP10 and make `scene_metrics.py` thresholds part of the review gate:
    avg him-covered <= 20 % (<= 35 % max at the key beat), zero edge-clip frames, loop pop <= 1.5 %, body motion >= 0.6 %,
    at least one visible hold (>= 2 dead frames in a row) at every impact beat.
N12. **None of the 16 scenes can run in the app today.** They are registered as clips only. No `CoupleEpisode` references them,
    the director never plays them, and the panel "Play scene" picker lists episodes, not clips. WP7 is required before the
    user can see even one in the app.
N13. **Agents' own reports overstated completion.** Four reports said "all scenes built" while admitting 1 to 2 polish passes
    instead of 3+, unchecked final keys, and missing props; D reported two refinement runs but only the second was applied
    after the user's reference feedback and the "no cheap elements" rule arrived (A, B and C finished before/while the rule
    arrived and only partly re-checked). The review gate (section 9) now requires an independent reviewer and metrics, not the
    author's word.
N14. **Existing scenes share the same weakness** (the older `couple-nuzzle` renders the same way: him half hidden, head tilts and
    two hearts). WP10 therefore also applies WP2/WP1 to the old scenes, not only the prop bugs listed in `COUPLE_STATUS.md`.

### 11.3 What is fine and should be kept

- Props that were drawn well and logically: ice cream cone, fish and fish bone, flower, plaid blanket pattern.
- The pink fur and cream hair bow on her, the blue bow tie on him, the two personalities (her bouncier).
- Faces of the penguins themselves (eyes, beak, cheeks) are cute; the plan changes expression, not the character design.
- The registration pattern (`-him`/`-her` + `Mirrored`) works; the test confirms 494 clips resolve.
- Preview tooling (`couple_gif.py`) is accurate for gap and look; only the window ordering is assumed (N1).

### 11.4 Plan changes caused by this analysis

1. WP2 starts with the two-panel ordering prototype (N1), before any engine work depends on it.
2. WP3 gets `couple_gif.py --front him|her --frames 24` and the metrics gate (N11).
3. WP5 gets: draped `blanketDrape` sprite (N5), `creamDab` already listed.
4. Section 5 scene sheets must include a `rootYaw` key beat (N3) and a unique ending (N7); D15 (fist bump) loses the full spin (N8).
5. WP7 is explicitly the point where scenes first appear in the app (N12).

---------------------------------------------------------------------------------------------------------------------

## 12. WP11: Celebrate shows up unexpectedly / differently (user report, 17 Dec 2026)

Verified facts (code and render, no live run yet):
- The Pop! clip itself is unchanged: `CelebrateReaction.swift` has no diff against the committed version and an offscreen render
  (brainlab, 17 Dec) matches the approved prototype (one popper, POP! burst, confetti fan, 2.3 s).
- The couple personality cannot pick Celebrate as an idle clip: `CouplePersonality.idleWeights` has no "celebrate" and the
  extra clips it can add (`PenguinBrain` idle pick) are only the weight keys outside the scheduler list, i.e. "tired".
  So the "random idle pick" theory is ruled out by the code.
- What CAN start Celebrate now, and what is new compared with the approved single-penguin build:
  1. Every pet observes agent events (`observeAgents()` runs for each `PetController`). On `.finished` EACH pet's brain starts the
     automatic reaction (`ReactionPolicy`: a long turn plays "celebrate"), the second pet 0.35 to 0.8 s later
     (`attention()` stagger). So with two screens Celebrate plays twice, on two penguins, out of sync.
  2. In addition the primary pet calls `CoupleDirector.trigger(.taskFinished)` (`PetController.attentionNow`). Its plan
     (`CoupleReactionLogic.plan`) plays `couple-highfive-her` then `celebrate` on her and `celebrate` on him (0.5 s later), or,
     when both are on one screen, a high-five + hug scene. So a pet can get the policy celebrate AND the couple celebrate, the
     second start restarting the first in the middle of its confetti, and she may play a different clip (high-five) first.
  3. Recap card (`RecapCardController`, evening, big day) plays celebrate through the primary pet only (unchanged).
  So the user sees Celebrate more often, in pairs, restarting, or replaced by the high-five/hug scene: "too varied" and
  "random" compared with the approved single quick Pop!.
- NOT yet verified live (needs a real task-finished event with two screens); I will reproduce with a debug trigger before changing code.

Fix design (small, behaviour-preserving):
1. One owner per event. When couple mode is active (two pets, `CoupleDirector` enabled), the automatic policy celebrate on
   `.finished` is suppressed on both pets and the couple plan is the only thing that plays. When couple mode is off, or only
   one penguin exists, nothing changes (exactly the approved single-penguin behaviour).
2. The couple plan for `.taskFinished` plays the approved `celebrate` clip unchanged on both pets (him first, her 0.5 s
   later, no overlap, no restart), and only adds the high-five/hug when they already stand together. No new clip replaces
   Celebrate.
3. The global gap in `ReactionPolicy` is shared by both pets (one celebrate per finish, minimum 20 s between two).
4. A setting in Pet > Couple: "Celebrate together when a task finishes" (default on) so the user can choose.
5. Tests: `Tests/test-couple-logic.sh` gets a case "finished with two pets plays celebrate exactly once per pet"; a debug
   hook `CoupleDirector.simulateFinished()` for the lab and the panel; a lab render of the finish sequence (two penguins, 4 s)
   shown to the user as a GIF before deploy.
6. If the user instead meant that the single Pop! should look the way it did in the old build, the old clip is in git
   (`git show HEAD:Sources/Pengu/Brain/Reactions/CelebrateReaction.swift`), identical to the working tree.
