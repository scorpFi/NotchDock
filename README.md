# NotchDock

A macOS menu-bar app that turns the MacBook notch into a drawer. Hover over the notch and it opens with quick tools: calendar, reminders, notes, a drop shelf for files, a focus timer, music controls and a word pronunciation trainer.

![Word pronunciation](docs/screenshots/pronunciation.png)

## Screenshots

| Focus timer | Calendar |
| --- | --- |
| ![Focus timer](docs/screenshots/timer.png) | ![Calendar](docs/screenshots/calendar.png) |

| Music | Drop shelf |
| --- | --- |
| ![Music](docs/screenshots/music.png) | ![Drop shelf](docs/screenshots/shelf.png) |

## Modules

- **Calendar**: month view and today's events from Apple Calendar (iCloud, Google, Exchange).
- **Reminders**: view, check off and quick-add Apple Reminders.
- **Notes**: quick notes saved locally.
- **Shelf**: drop files on the notch to keep them handy, then drag them out later.
- **Timer**: focus and break presets; a small pill stays on the notch while it runs.
- **Music**: controls for YouTube and YouTube Music playing in the browser.
- **Word**: practise a word's pronunciation with on-device neural British voices.

## Build

Requires macOS 14 or later and the speech assets from the Clear English project (see `build.sh`).

```bash
./build.sh
```

The app is assembled at `build/NotchDock.app`. To build and launch in one step:

```bash
./script/build_and_run.sh
```

Launch flags: `--pin-drawer` keeps the drawer open, and `--module <name>` opens a given tab (`calendar`, `reminders`, `notes`, `shelf`, `timer`, `music`, `pronunciation`).
