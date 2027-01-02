# Changelog

Newest first. `scripts/release.sh` publishes the section matching `MARKETING_VERSION` in `project.yml`
as the release notes, so every release needs a `## [x.y.z]` heading here.

## [0.3.0] - 2027-01-02

- She throws things at him: snowball, pie, fish, frying pan, ball, bouquet or anvil, thrown overhand, as a lob or with a spin. He gets hit, splattered, ducks or catches it. Now and then she throws him instead.
- Thrown things follow real gravity: they bounce off him, bounce and roll on the floor, and a snowball bursts. Heavier things knock him back harder.
- "Throw Something!" in the menu, and a switch and "Throw now" button on the Couple page.
- Hopping over each other now has a landing wobble, dust and a random extra.

## [0.2.3] - 2027-01-02

- Turn Screen is much quicker: the penguin runs, shoves the nearest edge, done.
- With both penguins on one screen, a walking penguin now hops over the other instead of passing through it.

## [0.2.2] - 2027-01-02

- Runs on Intel Macs as well as Apple Silicon (macOS 15 or later).
- Couple mode can be switched on with a single screen: Couple page > "Show both penguins when there is only one screen".
- With both penguins on one screen, Turn Screen has one of them walk over and shove it.

## [0.2.1] - 2027-01-02

- Pengu now tells you when a new version is out: a bubble above the penguin (once per version) and "Update to x.y.z" in the menu. Installing is still your click.

## [0.2.0] - 2027-01-01

- Two screens, two penguins: couple mode with visits, scenes, moods and a Couple page in the panel.
- New expression-driven couple scenes with faces (brows, squeezed eyes, tears, blush).
- Turn Screen (menu bar): rotate a display to 90, 180 or 270 degrees; the penguin from the other screen walks over and shoves it.
- Penguins react to the agent sessions on their own screen.
- Fixed: the Agents card could flicker by jumping between the two penguins.

## [0.1.0] - 2026-11-28

First release with the built-in updater.

- Pengu checks GitHub for a new version at launch and about once a day (switch it off in About > Updates).
- Updates are never installed silently: About > Updates shows the notes and an "Install and relaunch" button.
- Every update is verified (SHA-256 and an Ed25519 signature) before anything in it is opened.
- "Go back to previous version" restores the last version if an update misbehaves.
