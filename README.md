# Pengu

Pengu is a macOS menu-bar app (no Dock icon) with a 3D plush penguin, drawn in Metal, that lives on your desktop. It roams along the bottom of the screen, follows your cursor with its eyes, naps when left alone, and (in later stages) watches your AI coding agents and lets you approve, answer and chat from a card above it.

Swift 6 (strict concurrency), no third-party dependencies, macOS 15+. Bundle id `com.charchil.pengu`.

## Build and run

```sh
xcodegen && xcodebuild -scheme Pengu build
```

or run `xcodegen` and open `Pengu.xcodeproj` in Xcode and press Run. The app lives in the menu bar only.

## Menu

- Show Pengu / Hide Pengu
- Roaming (checkmark): lets Pengu wander
- Put Pengu to Sleep / Wake Pengu
- About Pengu
- Launch at Login (checkmark)
- Quit Pengu (Command-Q)

## Logs

`~/Library/Logs/Pengu`

## Stages

- P0: app and desktop pet (roaming, waddle, gestures, sleep, multi-screen, remembered position, app icon)
- P1: AI agent watcher (Claude Code first): hook server, session store, approval card, safe hook installer
- P2: moods and reactions (working, thinking, approval, error, finished, emotes), designed with review
- P3: chat (Claude, Gemini, OpenAI, local), file drop, dancing to music
- P4: integrations, weekly recap, shortcuts, Settings window, outfits, optional sounds

See `PLAN.md` for details.

## Tools

- `tools/bench`: offscreen renderer used for verification renders.
- `tools/icon/make_icons.py`: composes the app icon and menu-bar icon from bench renders.

## Credits

Contains code adapted from Coucou by Louis Raillé (MIT); see `THIRD_PARTY_NOTICES.md`. Coucou's name, Mochi character, icon and sounds are not used.

## License

Pengu is released under the MIT License (see `LICENSE`). The penguin model, fur maps and sprites in `Resources/` are part of this project and covered by the same license. Third-party notices are in `THIRD_PARTY_NOTICES.md`.
