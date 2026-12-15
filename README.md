# NotchDock

A macOS menu-bar app that turns the MacBook notch into a drawer. Hover over the notch and it opens with quick tools: calendar, reminders, notes, a drop shelf for files, a focus timer, music controls and a word pronunciation trainer.

![Word pronunciation](docs/screenshots/word.png)

## Screenshots

| Focus timer | Calendar |
| --- | --- |
| ![Focus timer](docs/screenshots/timer.png) | ![Calendar](docs/screenshots/calendar.png) |

| Music | Drop shelf |
| --- | --- |
| ![Music](docs/screenshots/music.png) | ![Drop shelf](docs/screenshots/shelf.png) |

## Using the drawer

Today opens first. Click its clock-side timer to pick a length, or press play to start. Use the plus buttons to plan an event or a task. Return saves a local note from the entry field. Remind today adds a task to the default Apple Reminders list.

In Today, Calendar or Reminders, swipe left with two fingers on an editable row to reveal Edit. A full swipe opens the editor directly. Press Save to apply changes or Cancel to leave the item untouched. The pencil buttons are still available in Calendar and Reminders.

Use the magnifying glass or Search NotchDock in the menu bar to find actions, notes, incomplete reminders, shelf files and events around the displayed calendar month. With the drawer focused, Shift+Command+F toggles search, Command+1 through Command+8 switch tabs, and Escape closes search first. Use the options menu to choose a launch tab or adjust the hover delay.

## Modules

- **Today** combines your remaining events, due and overdue tasks, music controls, quick capture and a focus timer.

- **Calendar**: choose a day, add timed or all-day events and edit times, location and notes with the pencil. Use Apple Calendar for invitations and recurring events.
- **Reminders**: quick-add and complete tasks, or choose New reminder to set the list, notes, priority and due time. Quick additions in Today and Scheduled are due today. Swipe or use the pencil to edit tasks. For repeating reminders, Save series updates the reminder and future repeats while keeping its list and repeat rule.
- **Notes**: quick notes saved locally.
- **Shelf**: drop files on the notch to keep them handy, then drag them out later.
- **Timer**: focus and break presets; a small pill stays on the notch while it runs. Timers survive restarts and completed focus sessions reset each day.
- **Music**: controls for YouTube and YouTube Music playing in the browser.
- **Word**: hear words, example sentences and past words in Emma’s British voice at natural speed. Speech runs on your Mac.

## Build

The app targets macOS 14. The bundled speech runtime was built for macOS 15.5. Use `CLEAR_ENGLISH_ASSETS` to point to Clear English speech assets. If the sibling project is absent, `build.sh` can reuse the installed NotchDock voice pack.

```bash
./build.sh
```

The app is assembled at `build/NotchDock.app`. To build and launch in one step:

```bash
./script/build_and_run.sh
```

Launch flags: `--pin-drawer` keeps the drawer open, and `--module <name>` opens a given tab (`today`, `calendar`, `reminders`, `notes`, `shelf`, `timer`, `music`, `pronunciation`).
