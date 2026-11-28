# Outfits: proposal (prototype stage, 27 Nov 2026)

Status: PROTOTYPE ONLY. Nothing is wired into the app and no Swift was changed. Awaiting user approval before native work.

Prototype: `tools/brainlab/out/proto/outfits.html` (interactive: toggle items, pick a motion; `?item=beanie,scarf&scn=shake&t=0.5` renders one frame; `?sheet=items|combos|motion&set=a|b|layers|panel` render the sheets).
Images (all in `tools/brainlab/out/proto/outfits/`): `items.png` (9 items at rest), `combos.png` (6 outfits), `motion-head.png` and `motion-face-neck.png` (each item at rest / nod / shake / landing squash / beat bob), `layers.png` (behind layer / penguin + contact shadows / front layer / composite), `panel.png` (wardrobe grid mock).

## How the penguin is rendered (what I found)
- The penguin is a skinned GLB drawn by `PenguinRenderer` (Metal, fur shader). Nodes include head, body, flipper_L/R, root, eyes. There is no accessory node, and the fur shader would not shade a foreign mesh like the plush.
- `Effects/OverlayEffect.swift` already runs a transparent CoreGraphics overlay in two layers: `.behind` (a view UNDER the Metal view) and `.front` (above). `PenguinAnchors.measure` reads eyes, crown, shoulders, hands, chest, feet, tilt and scale from the renderer every frame (`worldPoint(node:local:)`), in a 400x480 prototype canvas. `Effects/Falls/Props.swift` already draws sunglasses in a head frame (`inHeadFrame`: origin between the eyes, 81 px eye spacing).
- Head pose channels (`PenguinPose`): `headRotX` nod, `headRotY` turn, `headRotZ` tilt; body squash via `bodyScaleY/XZ`, `rootY`, `rootRotZ`.

## Technique chosen: (a) vector accessories in the overlay layers
Why not (b) Metal meshes: needs modelled and skinned assets and a fabric/fur-compatible shader, a second asset pipeline, fur depth/occlusion work; gain is only real depth under large head turns, which Pengu rarely does. Why (a): reuses the existing overlay, anchors, layering and Verlet code, art is resolution independent and cheap (zero cost when nothing is worn beyond one extra draw pass), easy to add items as code or SVG.
Upgrade path (c): if head yaw ever gets large, add a Metal decal pass only for items that need true occlusion. Not needed now.
Layering per item: `behind` (backpack body, scarf back loop), `front` (everything else). Hats sit in front, scarf wraps with a back loop behind and the band in front, backpack body is behind the penguin with straps in front.
Contact shadows on the fur: the prototype masks them to the penguin silhouette (offscreen, `source-atop`). In the native overlay there is no silhouette mask, so use a soft ellipse clip from the head/body geometry (`PetGeometry.bodyRect` is already an ellipse) or keep the shadows mostly inside the head; the sides could show a faint halo. This is the main technical risk.

## Motion model (as prototyped)
- All art is authored in head-frame units (eye spacing = 81 units, same as `Props.inHeadFrame`); the prototype used image pixels (1.61 px per unit) and ports 1:1 by dividing by 1.61.
- Head items follow the head transform (nod shifts down, tilt rotates about the neck), the body transform squashes/rolls everything. Secondary motion is a damped spring per item driven by the anchor's acceleration: hat lag angle + vertical settle, pom-pom and tassel swing, glasses slip a few px on landing, bow tie wobble, backpack swing about the shoulders and settle, headphone cup glow pulsing with the beat. Scarf tails are Verlet ropes (reuse `Rope` in `Effects/Verlet.swift`) anchored at the knot.
- Native: springs run in `update(dt:anchors:)` of an `OutfitOverlayEffect`; world accel comes from successive `PenguinAnchors.crown/chest`.

## Items (v1, 9)
| id | slot | look |
|---|---|---|
| beanie | head | red knit dome with ribs, cream striped cuff, fur pom-pom |
| partyhat | head | tilted cone, pink/cream/purple stripes, confetti dots, gold trim, tassel |
| tophat | head | black silk hat, red band with gold buckle, wide brim |
| headphones | head | over-ear, grey band, orange cups; cup ring glows on the beat |
| sunglasses | face | glossy black wayfarers, sky reflection, glint |
| roundglasses | face | gold wire, clear lenses with reflections |
| scarf | neck | teal/cream knit stripes, knot, two swinging tails |
| bowtie | neck | navy satin with white dots |
| backpack | back | mustard canvas, side pockets, brown straps and chest buckle |
Headphones share the head slot with hats (they do not fit together); a future `ears` slot could allow both.

## Data model (sketch)
```swift
enum OutfitSlot: String, CaseIterable { case head, face, neck, back }
struct OutfitItem: Identifiable, Hashable { let id: String; let name: String; let slot: OutfitSlot; let layers: Set<OverlayLayer> }
struct OutfitState: Codable, Equatable { var worn: [OutfitSlot: String] = [:]; var hideDuringScenes = true }
```
Persistence: `pengu.pref.outfit.head|face|neck|back` (item id or empty), `pengu.pref.outfit.hideInScenes` (Bool, default true), applied live, with a Reset (clears all). One item per slot, equipping into an occupied slot replaces it. A pure `OutfitLogic` (slot rules, persistence round trip, scene suppression) gets `Tests/test-outfit.sh`.
New files: `Effects/Outfit/OutfitItems.swift` (art), `OutfitOverlayEffect.swift` (a persistent overlay effect running beside the scene effect, not through `EffectsHost.play`, which holds one effect), `Outfit/OutfitLogic.swift`, `UI/Panel/OutfitSection.swift`. Shared files touched tiny: `PetPage` (section), `EffectsOverlayView`/`EffectsHost` (draw the outfit layer, keep the overlay visible while an outfit is worn), `PenguSettings` (prefs).

## Panel UI sketch (Pet page, "Wardrobe")
Four rows (Head, Face, Neck, Back) of selectable tiles (thumbnail + name, orange ring = worn, first tile "None"), a live preview penguin on the right (`PenguinStage`), buttons Reset outfit and Random outfit, toggle "Hide outfit during reactions". See `outfits/panel.png`.

## Interaction with reactions and scenes
- Propeller-hat scene: hide the head item (fade 0.2 s), restore after landing. Party-hat vs celebrate: keep worn; the popper confetti stays on top. Cool drop (sunglasses prop): face item hidden while the scene's own glasses show. Rescue plane / hero cape: scarf tails get extra wind; cape overrides the neck item (hidden). Sleeping: hats stay; glasses stay.
- Dance/beat: beat pose drives head nod and bob, so items follow automatically; headphones glow on the beat; groove layer works the same way.
- Default rule: a scene prop that uses a slot suppresses that slot (a per-scene `suppressedSlots` set). Anything else stays on.
- Because the overlay is currently shown only while an effect plays, it must also be visible whenever any item is worn; this is a CPU risk (one extra 30 Hz draw of a small canvas), to measure.

## Measured vs eyeballed
Measured: image size 385x444, eye centres (126.7,150.7) and (257.1,151.1) (130.4 px spacing, 1.61 px per unit), head top y=0 at x=193, silhouette per row (read from alpha at load and used by nothing critical), head widest 40..345 at y 135..150, waist 86..300 at y=240.
Eyeballed: every colour, proportion and size of items, spring constants and gains, shadow strengths, fur/knit texture, the head warp (a still image bent per row, not the real 3D head), and the nod/shake amounts.

## Risks
- The prototype uses a still picture of the penguin, so head turn (yaw) is not shown; the native overlay would follow the measured eye anchors, but glasses need foreshortening on yaw (scale x by cos) - untested.
- Overlay cannot be occluded by fur (chin over scarf, ear fur over headphone cup); the art fakes it with shadow and soft edges. Large head turns would reveal it.
- Silhouette shadow mask (above); anchors `crown` measure about 15 units above the visible head top (crown at local y 1.45), so hat placement needs a measured offset in native.
- Per-frame cost and overlay always-on; window is only 200x240 pt, tall hats (top hat, party hat) reach about 80 pt above the head and must stay inside it (window headroom is limited and fall scenes already use it).
- Fixed art does not scale with the pet-size setting unless drawn through the overlay scale (it is: the overlay scales with the view).
- Two other agents edit the same overlay and brain; keep the outfit effect separate.
