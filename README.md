# NotchDock

**[Download NotchDock with Emma, the British voice](https://github.com/scorpFi/NotchDock/releases/download/v2.0.1/NotchDock-British-Voice-arm64.zip)** · [Release notes and checksum](https://github.com/scorpFi/NotchDock/releases/tag/v2.0.1)

**Preview for Apple silicon Macs running macOS 15.5 or later.** The ZIP includes the app and voice files. No build tools or separate speech downloads are needed.

I wanted to start a timer, check my next meeting or jot down a thought without leaving the app I was using. With AI’s help, I built a small drawer that opens when I move the pointer over my MacBook’s notch.

| Focus timer | Calendar |
| --- | --- |
| ![Focus timer in the notch](docs/screenshots/timer.png) | ![Calendar in the drawer](docs/screenshots/calendar.png) |

## Install

1. Download the ZIP above and double-click it to extract **NotchDock.app**.
2. Quit any older copy. Drag **NotchDock** into **Applications** and open it.
3. Move the pointer over the top centre of your screen. Open **Word** to try Emma.

This preview is ad-hoc signed and has not been notarised by Apple. If macOS cannot verify the developer, review [Apple’s guidance](https://support.apple.com/en-us/102445). Only if you trust the download, go to **System Settings > Privacy & Security > Open Anyway** after trying to open the app. Stop if macOS reports damage or malware.

Emma runs locally. If a passage includes words outside her dictionary, the app requests the Mac’s British English voice for that passage. Only running code examples requires separate Python or Node installations.

## Using the drawer

- **Today** shows upcoming events and tasks. Press Return to save a note, or choose **Remind today** to add a reminder.
- **Calendar and Reminders** let you edit an item with the pencil or a two-finger swipe. Use Apple Calendar for invitations and recurring events.
- **Shelf** holds files until you drag them into another app.
- **Timer** keeps your countdown visible when the drawer closes.
- **Music** controls YouTube and YouTube Music in your browser.
- **Word** reads words and example sentences aloud in a British voice on your Mac.

With the drawer focused, press **⇧⌘F** to search, **⌘1** to **⌘9** and **⌘0** to switch tabs and **Esc** to close search.

<details>
<summary>See the music controls, file shelf and pronunciation tool</summary>

| Music | Shelf |
| --- | --- |
| ![YouTube controls](docs/screenshots/music.png) | ![Files on the shelf](docs/screenshots/shelf.png) |

![Pronunciation tool](docs/screenshots/word.png)

</details>

## Make it yours

Click the **Settings** gear at the top right of the drawer or choose **Settings** in the NotchDock menu bar. With the drawer focused, you can also press **Command+,**.

- Choose which tool or scratchpad opens on launch, how quickly the drawer opens and whether it appears in full screen or opens at login.
- Choose a bar or ring for the timer and turn on music or meeting indicators.
- Click **Customise tabs** to add or remove several tools and scratchpads. Changes save automatically. **Done** returns to your work.

For a single tab, click **+** beside Today.

- Choose a tool such as Maths, Word or Timer to add it and open it. A tick means it is already in the header.
- Type a scratchpad name and press Return, or choose **From Notes** to use an existing note. Edit its title to rename the tab. Changes appear in Notes too.
- Use **−** under **Your tabs** or right-click a tab and choose **Remove Tab**. The note stays in Notes. Today always stays in the header.

The down arrow lists tabs when space runs out. The grid opens any tool without adding it. Escape closes the tab editor or search first. Your choices stay on this Mac.

## Capture and review

Choose **Saved Cards** from the macOS menu bar to review ideas, practise words or try a lesson. **Option+Command+K** opens a capture. With Accessibility access, the shortcut reads up to 12,000 characters of selected text and the document reference or window title when the front app exposes them. Otherwise type or paste. Check the source before saving. A draft survives closing the drawer. NotchDock warns you before quitting with a capture still open.

## Privacy and recovery

Explain on Mac uses Apple's on-device model when available. It processes the title and original passage only after you press the button. Verify generated drafts against your source. Define uses the offline dictionary. On a Word card Record requests microphone permission for a take of up to 20 seconds held in memory. Play mine lets you compare it with Hear.

New cards, annotations, review history and sessions live in `~/Library/Application Support/NotchDock/Memory/Library-v1.json`. Before the first change to an existing file each UTC day the app keeps a local recovery copy. Use the Saved Cards menu to show or restore a backup. Restore saves a copy of the current file first. Existing notes, vocabulary and concepts remain in their original stores and are outside these snapshots.

Export a card from More or export the active cards and previous sessions from the Saved Cards menu. Choose a local folder or Obsidian vault. Each export creates a separate Markdown folder. Export is one-way and may include personal source links and file paths. No vault is connected automatically.

Run `bash script/check_memory.sh --topics --render` for topic tests and previews. Run `bash script/check_memory.sh --tabs --render` to test tab persistence, layout and scratchpad editing with isolated notes. Run `bash script/check_memory.sh --switching` to measure repeated Calendar and Notes layout times in a test window. Run `bash script/check_memory.sh --render` to exercise persistence, recovery, connections and timer protection with isolated test data and render sample views in build. The checks use the system-voice build and temporary data.

## Maths and Coding

- **Maths** saves concepts locally. Pick a Quick fill suggestion such as Chain rule or type your own title and press Return. Add an explanation, formula and worked example if you like. Click in a field before choosing a maths symbol. Command+Return saves the card. Choose a past concept to bring it back.
- **Coding** keeps its own history. Choose a starter or enter a concept, language, explanation and code sample. Type a language in the title field to filter suggestions. Press Run (Command+R) on a draft or saved card to see output or errors alongside the code. Close output to return to the list. Use print() for Python and console.log() for JavaScript. SQL runs in a fresh SQLite database containing products(name, price) and orders(region, amount).

The runner uses /opt/homebrew/bin/python3 for Python and SQL, /opt/homebrew/bin/node for JavaScript and macOS sandbox-exec. Use trusted, non-interactive exercises without secrets. Runs have a five-second limit, 32 KB source limit and 16 KB output limit. The sandbox restricts file access, subprocesses and networking. Python uses the standard library only.

## Topics in Maths and Coding

Click **+** next to **Topics**, type a name and press Return. Each subject has its own topics. Click a topic to collapse or expand it. NotchDock remembers your choice.

- Click **+** on a topic to start a concept there. **New concept** uses the current card’s topic.
- Use the folder menu beside a concept’s title to move it. Saved cards move immediately. For drafts, the choice takes effect when you save.
- **Quick fill** still offers examples while you write. Switch to **Topics** to see your groups or create one with **+**.
- Use **…** beside a topic to rename it or remove the group. Its concepts go to **Unsorted**, alongside earlier cards.

## Coding animations

Choose any of the 13 Coding examples and click Animate on its draft or saved card. The walkthrough highlights the active line, explains each operation and shows output as it builds. SQL follows the logical steps of the query. Use Pause, Previous step, Next step or the slider to review a step. Back returns to the same draft or saved card.

Edited Python examples have a Trace button. This executes the snippet locally under the same restrictions as Run and replays line events with a summary of local variables and recent output. Trace accepts up to 20 KB of Python and records up to 60 steps, with a smaller limit for verbose traces. Edited JavaScript and SQL can still use Run. Their guided animations are available with the original Quick fill code.

## Live maths

In Maths, choose any of the 25 Quick fill concepts and press Animate. All have built-in animations, including the calculus, statistics, probability and interest examples. These are fixed teaching examples selected by title. Editing formula text does not recalculate the animation. Play, pause, drag the slider or reset. The readout shows the nearest keyframe. Back returns to the card.

For a custom animation, enter a title and any relevant details. Choose Animate and Copy prompt. The prompt contains this card’s title, meaning, formula and example. Paste it into your chosen agent chat, copy its JSON response, then choose Paste animation. Preview it and check the maths. Click Save animation, Replace animation or Save concept & animation. Back discards an unsaved preview. Saved cards show Replay and a play icon in Topics. Built-in animations are linked automatically when you save a concept. The imported animation stays with the saved card until replaced. No agent credentials are needed. The renderer accepts only bounded point and polyline data up to 256 KB. It draws the frames locally and does not execute the reply.

## Build on a Mac

Use Swift 6 on macOS 14 or later. Run `./build.sh` and open `build/NotchDock.app`. Hover over the notch to open the drawer. If a previous build exists, the script keeps it in a separate folder.

| Voice | Build command | Requirements |
| --- | --- | --- |
| Mac system voice | `NOTCHDOCK_VOICE=system ./build.sh` | macOS 14 or later. No separate speech files. |
| Emma and phonetic transcriptions | `NOTCHDOCK_VOICE=neural ./build.sh` | Apple silicon, macOS 15.5 or later and the files listed in [build.sh](build.sh). |

The default build uses Emma when compatible assets are available, otherwise it uses the Mac voice. It looks in `../Clear English/.speech-assets` and can reuse the voice pack from an installed copy of NotchDock if the folder is absent. Set `CLEAR_ENGLISH_ASSETS` to select another pack. A missing or incomplete explicitly requested pack stops the build.

To build and relaunch, run [script/build_and_run.sh](script/build_and_run.sh). Relaunching interrupts speech. Timers survive restarts. For testing, `--pin-drawer` keeps the drawer open and `--module timer` selects Timer when passed to the app.

## Check a build

- Run `bash script/check_all.sh` for the regression suite. The coding exercises need the Python and Node paths listed above. Window checks need a logged-in Mac desktop.
- Run `bash script/check_voice.sh /path/to/NotchDock.app` to generate test audio without playback using a bundled Emma build.
- Run `bash script/package.sh --local` to create an ad-hoc signed ZIP in `build/packages`. The script unpacks it and checks the signature and executable.

[Release checks](docs/release-checks.md) explain what the tests cover and what still needs checking before distribution.
