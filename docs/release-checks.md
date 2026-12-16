# NotchDock release checks

**Local testing passed on one Apple silicon Mac on 16 December 2026. The GitHub preview is ad-hoc signed. Developer ID signing and notarisation are pending.** NotchDock stores each person’s data on their Mac. There is no shared NotchDock service to load-test. The checks below cover local behaviour. They cannot establish the crash rate across 10,000 Macs.

## What passed

Run `NOTCHDOCK_RENDER=1 bash script/check_all.sh` from the project folder with a logged-in Mac desktop, Swift 6, Homebrew Python and Node. All 21 checks passed on macOS 27.3 with Swift 6.3.3. Timings are single-run observations of the debug build.

| Area | Evidence |
| --- | --- |
| Day change | 100 notifications posted from a background thread reached the main actor. The previous build had crashed at midnight in this handler. |
| Preferences | 10,000 separate in-memory profiles restored drawer tabs, timer presets and study histories. These ran sequentially. |
| Notes and Saved Cards | 10,000 synthetic notes loaded in 32 ms. Looking up 10,000 cards after indexing took 15 ms. Corrupt files, stale writers and backup recovery were exercised separately. |
| Maths and Coding | Ten selections across 10,000 concepts caused no full-history writes. All 25 maths players and 13 coding examples were checked. Tests covered output limits, cancellation and timeouts. |
| Calendar and Reminders | Month indexing processed 10,000 references to a synthetic event. Checks covered daylight saving, stale edits, protected rows, recurring items and background callbacks. |
| Drawer | Three passes through all ten tools and five overlays in an off-screen window. Draft retention and focus session transitions passed. |
| Music | Local fixtures covered tab matching, timeouts, output limits and artwork changes. |
| Packaging | Both Apple silicon ZIPs passed strict code-signature checks after extraction. The system-voice build targets macOS 14. The Emma build targets macOS 15.5. The bundled engine generated non-empty audio for a word and two sentences. |

## Before wider distribution

1. **Check real Macs.** Try fresh installs and upgrades on each supported macOS version, on a Mac with a notch and on an external display. Exercise sleep, wake, a real midnight rollover, several hours of idle use and extended timer sessions. Check CPU, memory and energy use in Instruments.
2. **Check permissions and integrations.** Test both approval and denial for Calendar, Reminders, microphone, Accessibility and browser automation. Use a test account to verify sync, recurring items and edits from another device. Listen to both speech variants, play back a recording, control a real YouTube tab and test login launch.
3. **Choose a build.** The system-voice version needs no third-party voice pack. The Emma preview includes the model licence and third-party notices. Run `NOTCHDOCK_VOICE=neural bash script/package.sh --preview` to build and check the downloadable ZIP. Coding exercises currently rely on runtimes under `/opt/homebrew/bin`.
4. **Sign and notarise.** Set `NOTCHDOCK_SIGN_IDENTITY` to the full Developer ID Application identity and run `NOTCHDOCK_VOICE=system bash script/package.sh --distribution` or select `neural`. The script signs the app, checks the hardened runtime and timestamp, and verifies the extracted archive. It does not submit the archive. Follow [Apple’s notarisation guidance](https://developer.apple.com/documentation/security/notarizing-macos-software-before-distribution), staple the accepted ticket to the app, repackage it and test the downloaded build with Gatekeeper on a clean Mac. Local ad-hoc builds are for testing only.
5. **Pilot the release.** Keep an earlier signed build and a verified data backup for rollback. Collect crash reports and reproducible issues from a small group with their consent. Expand in stages after checking for crashes, data loss and permission failures. Avoid collecting note content, study cards or file paths.
