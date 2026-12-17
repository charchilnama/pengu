# Couple mode: build status (updated 17 Dec 2026)

Scene ideas live in `COUPLE_SCENES.md`. This file records what is built, how it fits together, and what is still weak.
Everything below is deployed to /Applications/Pengu.app but NOT committed to git.

## Architecture
- One penguin per screen: `PetController.shared` + `companions`, pinned by `lockedDisplay` / `homeDisplay`. Roles: `CoupleRole` .him / .her (`Pet/CoupleLogic.swift`).
- Look: him = black fur + forced `bowtie`; her = pink fur (shader `pad2`, `PenguinRenderer.furPink`) + forced cream `hairbow`. Roles replace the user's neck/head wardrobe items on purpose.
- `Pet/CoupleDirector.swift`: visit state machine. A visit = greeting (`couple-meet`) -> 1-3 scenes -> wave goodbye. Runs every `CoupleStepKind` (play, walkTogether, chase, follow, leaveAlone, regroup, sit, wait, anger).
- `Pet/CoupleEpisode.swift`: scene data model (`CoupleEpisode`, steps, kind, angerRange, usesHammer). `Pet/CoupleEpisodes{Story,Mishaps,Games,Boss,Cosy}.swift` hold the episodes (100 scenes).
- Clips (pure functions of time, `PetReaction`): `Brain/Reactions/CoupleClips*.swift`. Clip naming: `<base>-him` / `<base>-her` if present, else `<base>`; every clip has a `Mirrored` "-l" twin (used when the partner stands on the left). `CoupleClips.all` collects them (430 registered).
- `Brain/CouplePersonality.swift` (+ `PenguinBrain.personality`): her quick, hoppy, wink-prone; him slow, big waddle, head tilt, lower voice pitch (`SoundSynth` pitch). `Brain/CoupleNames.swift`: names (keys `pengu.couple.nameHim/nameHer`).
- Mood: her anger 0...1 (cools to 0 in ~200 s, persisted, every abort path caps it at 0.35); affinity 0...1 (shortens visit delay up to 40%, decays 8%/day). Keys `pengu.couple.*`.
- Reactions to the user: task done -> both celebrate (+ high-five/hug if together); error -> she blames him, he worried, comfort visit after 6-8 s; back after 15 min -> both wave; one sleeps -> other yawns and follows; poke her -> calms; poke him -> maybe runs to her; 5+ pokes in 20 s -> jealousy scene B8.
- Sprites: 53 new `SpriteKind`s appended in `Brain/Reactions/ReactionCore.swift`, drawn in `Render/SpriteAtlas.swift` (atlas now 8x12 cells).
- UI: Pet page > `UI/Panel/CoupleSection.swift` (frequency, story scenes, visit length, hammer toggle, names, Call partner, Swap, "Play scene" picker).

## Tests
`Tests/test-couple-logic.sh`, `test-couple-scenes.sh` (every play() resolves, every clip has its -l twin), `test-personality.sh`; the older suites all pass. Preview a clip: `sh tools/brainlab/react.sh <tag> <clip-name>` (sheets in tools/brainlab/out).

## Known weak spots (not seen live yet)
- Hammer prop only shows inside its own clips: invisible during the `.chase` step. Better: a persistent prop owned by the director.
- Bow-theft/sneeze/stuck-bow scenes (A5, A6, S1) draw a duplicate bow while her real bow stays on. Needs a "hide bow" pose channel.
- Shared props (fish, snowballs, pie, paper plane) are drawn separately by each pet, so may not line up. Snow pile uses the `.world` anchor and did not show in one render.
- No glass-door or cannon sprite (X9, X4 are approximations); S2 uses a heart as a stand-in bow; `popText` has no text.
- Weak art: anger mark (4 thin arcs), whoopee cushion, footprints, swing arc.
- Sit scenes (E19 nap, W9, W10) are played standing; piggyback (W5) and hand-in-hand (W15) cannot keep joined flippers during the walk step.
- Most contact sheets (esp. the "-l" mirrored ones) were never opened by anyone. Cross-screen travel on unusual display layouts also unchecked.
- Not built: names in poke pop-text, holiday/anniversary flags, glance-back in `follow`, `affinity.heartChance` is unused.

## Next
Panel update (planned, not started): own Couple page with scene gallery (per-scene on/off), live two-penguin preview stage, Pet page tabs, Home dashboard cards.
