# P0 live checks (cannot be tested offscreen)

Multi-screen travel
- With two displays, let Pengu roam to the screen edge: it should stay inside one screen's visible frame (no half on each).
- Drag it to the other screen and drop it: it falls and lands on that screen's floor; fall scene and shadow appear on the right screen.
- Throw it toward the gap between screens: it bounces off the edge or lands, never gets stuck off-screen.
- Unplug / change the arrangement while it runs: it returns to a visible screen.
- Different Retina scale on each screen: size and fur look the same.

Screen lock / sleep
- Lock the screen (and let the display sleep) for a minute, unlock: Pengu still animates, no CPU spike, no stuck pose.
- Lock while it sits, sleeps or is mid-reaction: after unlock the state is sensible (sleeping stays asleep, sit finishes).
- Music or agent events arriving while locked do not queue a burst of reactions on unlock.

New this pass (also live-only feel)
- Sit: let it rest; check the sit-down (small rise, belly squash, settle) and stand-up read well; poke while sitting.
- Carry: drag it left and right quickly and slowly; the body should trail the hand and swing back. Check with effects off and with Reduce motion on (small sway only).
