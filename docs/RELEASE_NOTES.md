## What's new in 0.6 to 0.6.3

A clearer interface, with the same look.

- **Every screen starts with its answer:** one sentence says what Hector found ("2 items are worth a look"), and the bottom of the window shows the matching `hector` command, copied with a click. Changes waiting to be applied show there too, on every screen.
- **Quieter colors:** live, signed and passed are now plain text, so what needs a look stands out. Sidebar entries take one line, with a figure, or a label when something needs you.
- **Blocklists in four tabs:** Active, Lists, Countries and My rules, instead of one long page.
- **Settings in the main window** (⌘,), at the bottom of the sidebar: General, Helper, Notifications and API keys. Installing, updating and removing the helper are now in Settings → Helper.
- **Fix: your blocklist could be lost.** While the helper did not answer, Hector took your list for one never applied, and Discard emptied it. Remove All Rules also emptied it when you cancelled the password dialog.
- **Fix:** the toolbar said "Blocking on" as soon as the helper answered, even when nothing was blocked.
- The window is at least 1000 points wide (it was 900), so that the details panel fits.

- **0.6.1:** Persistence says when macOS keeps a browser's folder closed. Since macOS 27, Chrome, Brave and Edge folders are protected, and Hector showed no extension for them, as if there were none. It now names the folders it could not read and, from macOS 27.3, opens the Files & Folders settings, where you can allow those folders only. Hector does not need Full Disk Access. The same goes for `hector persistence`.
- **0.6.2:** allowing one browser's folder no longer hides a new extension in another. Hector now remembers extensions browser by browser: before, a change in which folders macOS keeps closed made it take every extension as already seen. A folder closed and opened again shows as "New" what was added in between. The first time Hector reads a browser, what is there is still taken as known.
- **0.6.3:** when macOS keeps a browser's folder closed, "Allow…" opens a panel on that folder: confirm there, and Hector can read it, without a trip to System Settings. Persistence can show only the items worth a look, says why when the pointer is on a warning, and tells a missing program from one behind a broken link or in a folder it may not read.
  - **Fix: the rest of `/etc/hosts` could be erased.** When that file held a character in an encoding other than UTF-8, the helper took it for empty and wrote only Hector's part. It now keeps every byte that is not its own, and changes nothing when the file cannot be read. **Update the helper to get this fix.**
  - **Persistence says "Changed"** when a launch agent, daemon, login item or background task you already had runs another program, with other arguments, or is signed by someone else. The notification for new items covers it too. What is there at the first scan is taken as known.
  - A program replaced while Hector runs has its signature read again; the previous one stayed until Hector was restarted.
  - An item that only calls itself `com.apple.…` no longer hides among Apple's: login items, background tasks, Safari and system extensions must be part of macOS or signed by Apple. Some may show up as "New" once. Helpers inside an app are now found, so their signature shows.
  - The helper replaces its country database every 30 days while a country is blocked; it used to keep the first one forever. Settings → Helper shows its date.
  - **Hector says when its own databases are old.** The countries and network names of the map were never renewed either. After 30 days a "Data" label appears beside Settings, and "Update Now" downloads both, with a progress bar. Nothing is downloaded until you click.
  - **The labels in the sidebar can be clicked:** the one of Persistence or Processes shows only what needs a look, "Helper" opens its settings, and "pending" shows the changes that wait.

The sidebar asks you to update the helper after installing. Do it if you block anything: the fixes for `/etc/hosts` and the country database are in the helper.

## What's new in 0.5

- **Notifications:** four switches in Settings → Notifications, all off by default: a camera or microphone turning on, an app starting to read keystrokes, something new set to start by itself, and an app connecting for the first time. They are made on this Mac and go nowhere else.
- **Persistence:** launch folders are watched while that notification is on, new items are labeled "New" until marked as seen, and the screen says which crontabs it could read.
- **Checkup:** five more checks (screen lock, Find My Mac, AirDrop, third-party kernel extensions, Lockdown Mode), and it now says what changed since the last run.
- **Processes:** CPU, memory and listening ports, with who can reach them; click a column header to sort, and use the "Show" menu or `hector processes --listening` to keep only what listens on the network.
- **Connections:** zoom the map with ⌘ and the scroll wheel; the details panel stays closed once hidden, and has its own close button (⌥⌘I).
- **Fix: blocking a country** failed with "Operation not permitted" when the helper had to download the country database: its sandbox refused the download. Update the helper to get the fix.
- **Hector** watches the lines again, at no measurable cost, and holds his shield while blocking is on.
- **0.5.1:** Persistence covers what a forensic review looks at first: the crontabs of root and every user, `at` jobs, sudoers, authorized SSH keys and shell startup files of every account, login and logout hooks, PAM services and modules, authorization plugins, and `DYLD_*` variables in launchd jobs. What only root can read comes from the helper, cut down to what is safe to give: facts and red flags for shell files and sudoers, never their text. What root's cron jobs, login hooks and SSH keys say is shown after "Show Root's Details…" and your password, for five minutes. The helper was reviewed again: installing it no longer carries over access control lists from the app bundle, a client that reads its answer too slowly is dropped, and its log stays under 8 MB (see SECURITY.md).
- **0.5.2:** Persistence no longer shows four warnings about folders of macOS's own service accounts, which the system keeps even from the helper.
- **0.5.3:** updating the helper is more reliable, and Hector says when it is needed. The sidebar now shows "Update the helper" whenever the installed helper is older than the app (before, only Blocklists did). The app no longer freezes while the password dialog is open, no longer waits ten seconds after a cancelled dialog, and no longer offers to "update" a helper that is newer than the app (an old copy of Hector would have downgraded it). The installer waits for the old helper to be gone before it starts the new one, which could fail with "launchctl bootstrap failed". The new helper answers as soon as it starts instead of after it has restored the rules, so the app no longer reports "The Hector helper does not answer" after an update with large lists. Also fixed: the helper stopped accepting connections while an apply was running, so the live view lost system processes for the length of a list or country download.

Update the helper from Blocklists after installing: the new Persistence sections and the helper fixes need it.

## What's new in 0.4

Netbite becomes **Hector**, a small all-in-one security app for macOS. Netbite stays the name of its network module, and 0.3 installs move over on their own: helper, blocklist, country database and VirusTotal key.

- **Connections:** an interactive map, with one line and a count bubble per country, a country filter, and zoom and pan. Network names (AS numbers and organizations) come from a second free DB-IP database.
- **Blocklists:** StevenBlack Unified and EasyPrivacy hosts lists, downloaded and checked by the helper every week.
- **Persistence:** launch agents and daemons, login items, background tasks, extensions, cron, profiles and browser extensions, each with its code signature.
- **Processes:** the process tree with signatures, arguments, connections and flags for code running from odd places.
- **Checkup:** SIP, Gatekeeper, XProtect, FileVault, firewall, updates, sharing services and more, each with how to fix it.
- **Keyboard taps:** apps that receive your keystrokes.
- **Camera & mic:** a log of when they turn on and off, naming the app (from the microphone's clients, and the camera's green indicator).
- **VirusTotal:** look up files by hash with your own free key (Settings → VirusTotal). Files are never uploaded.
- The `hector` command-line tool does all of this from a terminal.
- **Lighter and harder to abuse** (0.4.1 and 0.4.2): nothing is refreshed while the window is hidden, the IP databases take about 4 MB each instead of 110 MB, the camera and microphone monitor sleeps while no microphone runs, and the root helper downloads as `nobody` and runs in a sandbox that only lets it write its own files and start its own tools. Update the helper from Blocklists after installing.
- **0.4.3:** Hector can live in the menu bar: closing the window keeps it running (camera and microphone log included), and Settings → General has "Open Hector at login" and "Keep running in the menu bar". Fixes: the blocking status now counts hosts lists; dates and numbers use English words whatever the system language; tools installed in versioned folders get their real name; Persistence dims empty leftover jobs, judges `open` jobs by the app they open, and recognizes Hector's own helper.
- **0.4.4:** an allowlist in Blocklists (it wins over the lists and your own domain rules, and says so on each rule it cancels), the HaGeZi Light list, and a tidier interface: search and the details panel only where they apply, the panel opens when you pick something, Processes hides Apple's own processes by default, Keyboard taps groups identical taps and hides switched-off ones, Camera & mic shows what is on first, Connections shows one row per address with its ports, keyboard shortcuts for the map, and optional automatic VirusTotal lookups. Update the helper from Blocklists after installing: the allowlist needs it.
- **0.4.5:** fixes 0.4.4 hanging at launch (100% CPU, no window) when macOS hides the menu bar icon because the menu bar is full. Releases are now launched on CI before they are published.
- **0.4.6:** fixes hosts lists failing to download with the 0.4.5 helper ("error 1"): download children now make their own temporary folder after giving up root, and errors say what went wrong. Update the helper from Blocklists, then Update Now.
- **0.4.7:** Processes has a right-click menu on every row (Reveal in Finder, Copy path, Copy PID, Open Activity Monitor) and can quit your own processes after asking; apps are asked to quit normally, so they can offer to save. Other users' and the system's processes cannot be quit from Hector.
- **0.4.8:** Connections: the app filter sits next to the country filter and now narrows the map as well as the list; zoomed in, the map switches to finer land dots so countries keep their shape; if the helper does not answer in time, the status bar says so instead of quietly showing only your own processes (it now waits 10 seconds, for Macs where an endpoint security agent slows it down). `hector helper status` splits /etc/hosts into personal and list domains. Install with Homebrew: `brew install --cask 0xrd/tap/hector`.
- **0.4.9:** buttons in the details panels (Quit, Reveal in Finder, Copy path, VirusTotal) now respond in the released builds. Processes: click a value in the details panel to copy it, block or unblock each connection's address, and the Network column shows how many connections go to blocked addresses. Checkup has a new "macOS up to date" check (from what Software Update already found, without contacting Apple), and no longer raises false alarms for a leftover guest setting or the App Store's automatic updates on macOS 26 and later. Without a VirusTotal key, Check opens the file's page on virustotal.com (only its SHA-256 is in the address). An optional check for new Hector versions: off unless you accept it at the first launch, at most once a week, and nothing is downloaded or installed by itself. Finder and the Dock show Hector's icon before it runs. Thanks to @HermessNRJ.

## Install

With Homebrew: `brew install --cask 0xrd/tap/hector` (or `brew upgrade` if you installed it that way), then step 3 below; after an upgrade, open **Settings → Helper** and click **Update Helper…**. Otherwise:

1. Download **Hector-{{VERSION}}-macOS.zip** below and open it.
2. Move **Hector.app** to your Applications folder.
3. Open it. Hector is not notarized by Apple (that needs a paid developer account), so macOS refuses the first launch:
   - open **System Settings → Privacy & Security**, scroll down, and click **Open Anyway** next to the Hector message;
   - or, in Terminal: `xattr -dr com.apple.quarantine /Applications/Hector.app`
4. To block destinations, open **Settings → Helper** and click **Install Helper…**. macOS asks for an administrator password once.

Hector runs on macOS 15 or later, on Apple silicon. Intel Macs are no longer supported by the release builds.

The command-line tool ships inside the app. To use it from a terminal:

```
sudo mkdir -p /usr/local/bin && sudo ln -sf /Applications/Hector.app/Contents/Helpers/hector /usr/local/bin/hector
```

## Uninstall

Choose **Hector → Uninstall Hector…** in the menu bar, or **Settings → General → Uninstall Hector…**. It removes every rule, the helper and its logs, your blocklist, the country database, preferences, caches and the VirusTotal key, then moves the app to the Trash. macOS asks for an administrator password once.

## Verify the download

SHA-256 of the zip: `{{SHA256}}`

```
shasum -a 256 Hector-{{VERSION}}-macOS.zip
```

The app is built by GitHub Actions from the tagged source, with the workflow in `.github/workflows/release.yml`.
