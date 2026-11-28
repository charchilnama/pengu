# Full-screen effects and a new Celebrate design (proposal, 27 Nov 2026)

User decision: big effects (Celebrate, the fall scenes) must NOT be squeezed into the 200x240 pet window; use a full-screen layer and a different design. Waiting for the user's OK on this design before building (prototype first).

## Architecture
- `ScreenEffectsOverlay`: one transparent, borderless, click-through window (ignoresMouseEvents = true) covering the screen where Pengu is, above normal windows (level floating+1, joins all spaces, not in Mission Control). Created only while an effect plays; destroyed afterwards (0 % CPU otherwise).
- Engine: SpriteKit (`SKView`, transparent) on that window: particles (confetti, streamers, sparks), physics (gravity, flutter), actions (balloon float, banner drop, plane flight). Textures come from the existing SVG sprites (`Resources/sprites`).
- Anchoring: effects know Pengu's position on screen (popper bang starts at Pengu; a plane flies across the whole screen to Pengu). Pengu itself stays in its own small window and only does body animation (hat, spin, cheer).
- Safety/polish: respects Reduce Motion (simple effect), an "Effects" on/off switch in the panel (Pet page), multi-screen aware, measured CPU/GPU while playing, never blocks clicks.

## New Celebrate (about 4.5 s, three beats; clean, one hero per beat)
1. BANG (0–1.2 s): Pengu hops, a party popper goes off at Pengu: a shockwave ring, then a big fan of confetti bursts upward and outward across the screen (hundreds of pieces, physics, gentle fall over the whole desktop).
2. SKY SHOW (1.2–3.2 s): fireworks bloom in the upper screen one after another (trails, sparks, a soft glow), streamers unfurl from the top corners, balloons float up from the bottom edge, a YAY! banner drops from the top centre and swings. Pengu spins and cheers (small window) with only the party hat on.
3. SETTLE (3.2–4.5 s): the confetti slows and fades (a few pieces land on the Dock line), balloons drift off the top, the banner lifts away, Pengu strikes a proud pose and the hat pops off with a sparkle.

## Fall scenes on the same overlay
- Cool drop: parachute above Pengu follows the pet window, sunglasses on the face, soft landing, parachute folds.
- Rescue plane: a propeller plane with a female penguin pilot flies across the whole screen, lowers a rope, hooks Pengu, carries it to the floor, hearts and a wave, flies off the other side.
- Bonus: balloon bunch, propeller hat, cape flight, umbrella glide.

## Build order
O1 overlay window + SpriteKit engine + confetti burst (prototype GIF/video via an offscreen SKView render so the user can watch it first), O2 new Celebrate on it, O3 fall scenes, O4 panel switch + Reduce Motion + measurements.
Tools to reuse: `tools/brainlab/measure.py` (add full-screen metrics: coverage, CPU), `gif.py` (preview), the SVG sprites.

## USER REFERENCE for the new Celebrate (27 Nov): docs/reference/celebrate-reference.png
A party emoji: STAR EYES (big glossy yellow stars replace the eyes), a HUGE open grin, TWO party poppers (gold cones with purple stripes) placed symmetrically left and right, angled inward/up, both firing at once; thin CURLY STREAMERS in many colours (pink, magenta, orange, yellow, blue) arcing over the head, plus fine tiny confetti squares/dots everywhere around the face. One iconic, symmetrical, centred composition on a clean background: no pile of props.
Take-aways for Pengu's Celebrate v6 ("star-eyes party"):
1. Face change, not just props: eyes become big glowing STAR sprites (starEye, pop-in + twinkle, eyeOpen = 0 meanwhile), beak wide open in a big laugh.
2. TWO poppers (mirrored with flipX), left and right at the lower sides, angled inward/up, bang together (new gold/purple striped `popperCone` art).
3. Many THIN curly streamers (3 squiggle variants, tinted pink/magenta/orange/yellow/blue, 12–16 per side) arcing up and over the head, then drifting down; FINE confetti dust (60–100 tiny squares/dots, 0.05–0.08 units, same palette), small and dense, not big pieces.
4. Symmetry and one hero: drop cake, gift, trophy, banner, disco ball; at most a few balloons. Pengu bounces and cheers; the burst continues as a gentle confetti rain over the whole screen (overlay phase).
5. New art needed (SVG, same style): starEye, popperCone (gold with purple stripes), curlyStreamer A/B/C (white, tintable), confettiDot/square tiny.
