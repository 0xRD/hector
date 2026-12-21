# Contributing to Hector

Thanks for helping. Hector runs with root privileges once the helper is installed, so correctness and a small attack surface matter more than features.

## Ground rules

- Everything in the project is in English: code, comments, docs, UI text, commit messages.
- `HectorCore` stays free of UI code and privileged code. Code that needs root belongs in the helper and should be as small as possible.
- No new third-party dependencies without discussing them in an issue first.
- No telemetry, analytics or network calls other than the user-triggered DB-IP database downloads (countries, network names), the hosts lists the user subscribed to, and the update check (off until the user accepts it).

## Workflow

1. Open an issue describing the bug or the feature, unless it is trivial.
2. Create a branch, make the change, and add tests in `Tests/HectorCoreTests` for anything in the core library.
3. Make sure `swift build` and `scripts/test.sh` (which runs `swift test`) pass. If your toolchain is broken, use `scripts/build.sh` and say so in the pull request.
4. Open a pull request that explains what changed and how you tested it.

## Style

- Swift 6 language mode, strict concurrency.
- Follow the existing code: small types, `///` doc comments on public API, comments that explain *why* rather than what.
- Prefer clear names over abbreviations.

## Checking the app without clicking around

Debug builds of the app read these environment variables, so UI changes can be checked from a script:

- `HECTOR_SNAPSHOT=/tmp/shot.png` writes the window to a PNG after `HECTOR_SNAPSHOT_DELAY` seconds (6 by default), then quits;
- `HECTOR_DEBUG_HOVER=N` simulates the pointer over the N-th line of the map;
- `HECTOR_DEBUG_SELECT=N` selects the N-th line of the map;
- `HECTOR_DEBUG_SCREEN=NAME` opens a screen at launch: `blocklists`, `persistence`, `processes`, `checkup`, `taps` or `devices`;
- `HECTOR_DEBUG_BLOCKLIST_TAB=NAME` opens a tab of Blocklists: `active`, `lists`, `countries` or `rules`;
- `HECTOR_DEBUG_APP=NAME` narrows Connections (map and list) to the app with that name;
- `HECTOR_DEBUG_PROCESS=PID` selects that process on the Processes screen and opens its details;
- `HECTOR_DEBUG_CLICK=X,Y` clicks the window at that point (in points from its top-left corner) just before the snapshot, through the window like a real click; `X,Y;X,Y` clicks several points in turn;
- `HECTOR_DEBUG_SCROLL=X,Y,LINES` scrolls the wheel that many lines with ⌘ held at that point, through the event queue like a real scroll (positive zooms the map in); it skips the check that no other app's window covers the point;
- `HECTOR_DEBUG_COUNTRY=US` filters Connections to one country; `HECTOR_DEBUG_HOVER_COUNTRY=US` hovers its bubble on the world map;
- `HECTOR_DEBUG_SETTINGS=NAME` opens a section of Settings: `general`, `helper`, `notifications` or `apiKeys`;
- `HECTOR_DEBUG_HELPER=STATE`, with `HECTOR_DEMO=1`, shows the helper as `missing`, `silent` or `old`;
- `HECTOR_APPEARANCE=light` or `dark` forces the appearance;
- `HECTOR_DEBUG_CLOSE_WINDOW=1` closes the window 3 s after launch (Hector should stay in the menu bar); `HECTOR_DEBUG_PANEL=/path/panel.png` writes the menu bar panel to a PNG;
- `HECTOR_DEMO=1` shows fixed sample data (documentation IP ranges, `example.com` hosts, made-up apps) instead of this Mac's, and never contacts the helper or saves anything; the README screenshots use it;
- `HECTOR_RENDER_BRAND=DIR` writes the app icon and the wordmark as PNGs into `DIR`, then quits.

`scripts/readme-images.sh` regenerates every image in `docs/images` with these switches. Run it after a visible change to the brand or to one of the screens it shows.

`HECTOR_SNAPSHOT` draws the window itself; it does not show how AppKit placed the split views. For layout bugs, take a real capture of the window with `screencapture -o -l <window id>` (the window id comes from `CGWindowListCopyWindowInfo`).

```bash
HECTOR_SNAPSHOT=/tmp/shot.png HECTOR_DEBUG_HOVER=0 swift run HectorApp
```

## Testing changes that touch the firewall

Never test blocking on your daily machine first. Use a macOS virtual machine (UTM or Tart), and keep this command at hand; it removes every Netbite pf rule:

```bash
sudo pfctl -a com.apple/250.Netbite -F all
```

## License

By contributing, you agree that your contributions are licensed under the GNU General Public License v3.0.
