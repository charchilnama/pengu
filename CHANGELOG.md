# Changelog

Newest first. `scripts/release.sh` publishes the section matching `MARKETING_VERSION` in `project.yml`
as the release notes, so every release needs a `## [x.y.z]` heading here.

## [0.1.0] - 2026-11-28

First release with the built-in updater.

- Pengu checks GitHub for a new version at launch and about once a day (switch it off in About > Updates).
- Updates are never installed silently: About > Updates shows the notes and an "Install and relaunch" button.
- Every update is verified (SHA-256 and an Ed25519 signature) before anything in it is opened.
- "Go back to previous version" restores the last version if an update misbehaves.
