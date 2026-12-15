# NotchDock

I wanted to start a timer, check my next meeting or jot down a thought without leaving the app I was using. With AI’s help, I built a small drawer that opens when I move the pointer over my MacBook’s notch.

| Focus timer | Calendar |
| --- | --- |
| ![Focus timer in the notch](docs/screenshots/timer.png) | ![Calendar in the drawer](docs/screenshots/calendar.png) |

**This is a personal experiment.** There’s no packaged download here. Building the app requires separate speech files, even if you only want the timer.

## Using the drawer

- **Today** shows upcoming events and tasks. Press Return to save a note, or choose **Remind today** to add a reminder.
- **Calendar and Reminders** let you edit an item with the pencil or a two-finger swipe. Use Apple Calendar for invitations and recurring events.
- **Shelf** holds files until you drag them into another app.
- **Timer** keeps your countdown visible when the drawer closes.
- **Music** controls YouTube and YouTube Music in your browser.
- **Word** reads words and example sentences aloud in a British voice on your Mac.

With the drawer focused, press **⇧⌘F** to search, **⌘1** to **⌘8** to switch tabs and **Esc** to close search.

<details>
<summary>See the music controls, file shelf and pronunciation tool</summary>

| Music | Shelf |
| --- | --- |
| ![YouTube controls](docs/screenshots/music.png) | ![Files on the shelf](docs/screenshots/shelf.png) |

![Pronunciation tool](docs/screenshots/word.png)

</details>

## Build on a Mac

The project targets macOS 14 and uses Swift 6. The speech runtime was built for Apple silicon and macOS 15.5.

1. Check the library and model files listed in [build.sh](build.sh). The default folder is `../Clear English/.speech-assets`. For a different folder, set `CLEAR_ENGLISH_ASSETS`. If the default folder is missing, the script can reuse the voice pack in an installed copy of NotchDock.
2. Run `./build.sh` from the project folder.
3. Open `build/NotchDock.app` and hover over the notch.

To build and relaunch in one step, run [`./script/build_and_run.sh`](script/build_and_run.sh). It quits any running copy first, which can interrupt speech. Timers survive restarts.

For testing, `--pin-drawer` keeps the drawer open and `--module timer` opens the timer tab when passed to the app.
