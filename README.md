<div align="center">

<img src="Resources/AppIcon-1024.png" width="128" alt="ClipCap icon">

# ClipCap

**A fast, native, Windows-style clipboard history for macOS.**
Press <kbd>⌃ Control</kbd> + <kbd>V</kbd> anywhere and pick from everything you've copied.

[![CI](https://github.com/Rahulupadhyay02/ClipCap/actions/workflows/ci.yml/badge.svg)](https://github.com/Rahulupadhyay02/ClipCap/actions/workflows/ci.yml)
![macOS 13+](https://img.shields.io/badge/macOS-13%2B-blue)
![Universal](https://img.shields.io/badge/Apple%20Silicon%20%2B%20Intel-Universal-success)
[![License: MIT](https://img.shields.io/badge/License-MIT-yellow.svg)](LICENSE)

<img src="docs/screenshot-panel.jpg" width="380" alt="ClipCap floating panel running on macOS">

</div>

---

macOS keeps only **one** thing on the clipboard: copying something new throws away whatever was there. Windows has had <kbd>Win</kbd> + <kbd>V</kbd> clipboard history for years. ClipCap brings that to the Mac as a small, native utility: **100% Swift, SwiftUI and AppKit, no Electron, nothing sent over the network.**

## Features

- **⌃V from anywhere.** A translucent panel opens right under your text cursor, in any app, any Space and over full-screen apps. It doesn't steal focus from what you're doing.
- **Text, code, links, images and files.** Code gets syntax colouring, images get thumbnails with size and dimensions, and links and files are shown clearly.
- **Paste without the mouse.** Use <kbd>↑</kbd> <kbd>↓</kbd> and <kbd>⏎</kbd>, or <kbd>⌘1</kbd>…<kbd>⌘9</kbd>. ClipCap pastes straight into the app you were in.
- **Instant search** and **All / Text / Images** filters.
- **Pin** the things you reuse (emails, addresses, snippets). Pinned clips survive restarts and history clears.
- **Paste as plain text**: hold <kbd>⇧</kbd> while pasting, or make it the default.
- **Auto-delete.** Delete clips after 1 hour, 8 hours, 24 hours, 7 days, 30 days or any custom number of hours. You can also clear the history when ClipCap quits or the screen locks, or delete just the last hour.
- **You choose what's saved.** Turn text, images or files off separately. Password managers, anything marked *concealed* or *transient*, and text that looks like a password, login code, card number or API key are skipped by default. You can add your own ignored apps.
- **Touch ID lock (optional).** Ask for Touch ID or your Mac password before the history opens.
- **Light on your Mac.** Polling `changeCount` is nearly free, images and long text live on disk and not in RAM, and nearly all disk work runs off the main thread.
- **Menu bar utility** with pause, clear, Launch at Login, and optional Sparkle auto-updates.

## Install

### Download

1. Download the latest **`ClipCap-x.y.z.dmg`** from [Releases](https://github.com/Rahulupadhyay02/ClipCap/releases).
2. Open it and drag **ClipCap** into **Applications**.
3. Open ClipCap. It appears in the menu bar, not the Dock.

> **"ClipCap can't be opened because Apple cannot check it"**
> Early releases aren't notarized yet. Either open **System Settings › Privacy & Security** and click **Open Anyway**, or run:
> ```bash
> xattr -dr com.apple.quarantine /Applications/ClipCap.app
> ```

### Homebrew

```bash
brew install --cask Rahulupadhyay02/tap/clipcap
```

If Homebrew says the tap is untrusted, run `brew trust Rahulupadhyay02/tap` once and install again.

### Build from source

Requires **Xcode 16+** (Swift 6 toolchain) on macOS 13 or later.

```bash
git clone https://github.com/Rahulupadhyay02/ClipCap.git
cd ClipCap
./scripts/build-app.sh          # → build/ClipCap.app (Universal)
open build/ClipCap.app
```

Or open `Package.swift` in Xcode and press **Run**.

## Using ClipCap

| Action | Shortcut |
|---|---|
| Open / close the panel | <kbd>⌃V</kbd> (customisable) |
| Move selection | <kbd>↑</kbd> <kbd>↓</kbd> (<kbd>⌘↑</kbd> / <kbd>⌘↓</kbd> jumps to the ends) |
| Paste selected clip | <kbd>⏎</kbd> or click |
| Paste as plain text | <kbd>⇧⏎</kbd> or <kbd>⇧</kbd>-click |
| Quick paste the 1st–9th clip | <kbd>⌘1</kbd> … <kbd>⌘9</kbd> |
| Search | just type |
| Switch filter (All / Text / Images) | <kbd>⇥</kbd> / <kbd>⇧⇥</kbd> |
| Pin / unpin selected | <kbd>⌘P</kbd> |
| Delete selected | <kbd>⌘⌫</kbd> |
| Settings | <kbd>⌘,</kbd> |
| Clear search / close | <kbd>esc</kbd> |

### Accessibility permission (for auto-paste)

To paste the clip you pick straight into your app, ClipCap sends a <kbd>⌘V</kbd> keystroke for you. macOS requires **Accessibility** permission for that. ClipCap asks on first launch and explains why. It doesn't read your screen or log your keystrokes.

Without the permission, ClipCap still copies your choice to the clipboard, and you press <kbd>⌘V</kbd> yourself.

> **Building from source?** Every local build has a new code signature, so macOS may treat it as a new app. If auto-paste stops working after a rebuild, remove ClipCap from **Privacy & Security › Accessibility** with **−** and enable it again.

### Why ⌃V and not Fn+V?

- **No clash with ⌘V**: Mac paste uses Command, so Control+V is free in nearly every app.
- **Works on every keyboard**: the Fn/Globe key is handled in hardware and often doesn't register on external or Windows keyboards. Control does.
- **Muscle memory for Windows switchers.**
- In Terminal-style apps, ⌃V can mean "insert next character literally". You can turn the shortcut off per app (**Settings › Shortcut**) or pick any other shortcut.

## Privacy

- **No network calls**, except Sparkle checking GitHub for updates if you enable it. No accounts, telemetry or analytics.
- Items carrying `org.nspasteboard.ConcealedType`, `TransientType` or `AutoGeneratedType` are skipped. So is anything copied from known password managers or from apps you ignore.
- Text that looks like a password, 6-digit login code, card number or API key is skipped too. This is a best guess, so it can miss a secret or skip an ordinary 6-digit number. Turn it off in **Settings › Privacy**.
- **Auto-delete** (**Settings › History**) removes each clip a set time after you last copied or pasted it. It's off by default. Pinned clips are kept unless you include them.
- History is stored at `~/Library/Application Support/ClipCap/` (SQLite plus an `Images` folder). Delete that folder to erase everything.
- The history is **not encrypted** by ClipCap. Touch ID protects the panel, not the files. Turn on FileVault to protect them if your Mac is lost.

## How it compares

| Project | Layout | ClipCap's angle |
|---|---|---|
| Maccy | Minimal dropdown list | Visual cards, inline image previews, filter tabs |
| Paste-style shelves | Full-width bottom shelf | Compact panel that opens where you type, like Win + V |
| Spotlight-style managers | Modal with snippets and tags | Zero setup, familiar to Windows switchers |

## Contributing

Contributions are very welcome. See [CONTRIBUTING.md](CONTRIBUTING.md) and the [architecture guide](docs/ARCHITECTURE.md). Good first steps:

```bash
swift test                 # run the unit tests
./scripts/run-dev.sh       # build for this Mac and relaunch ClipCap
```

## License

[MIT](LICENSE) © 2026 Rahul Kumar
