# Contributing to ClipCap

Thanks for helping make ClipCap better! This guide gets you from clone to running app in a couple of minutes.

## Setup

1. Install **Xcode 16 or later**.
2. Clone and build:
   ```bash
   git clone https://github.com/Rahulupadhyay02/ClipCap.git
   cd ClipCap
   swift test              # unit tests
   ./scripts/run-dev.sh    # builds for your Mac and launches ClipCap.app
   ```
3. Or open `Package.swift` in Xcode, choose the **ClipCap** scheme, and press **Run** (⌘R).

> Running from Xcode launches the bare executable rather than a `.app` bundle. It keeps its own history in `~/Library/Application Support/ClipCap-Dev`, Sparkle stays off and Accessibility permission is granted to the Xcode-built binary. Use `./scripts/run-dev.sh` to test the real bundle.

## Project layout

```
Sources/
  ClipCapCore/   Models, SQLite storage, clipboard capture, privacy rules (no UI, unit-tested)
  ClipCap/       The menu-bar app: floating panel, hotkey, auto-paste, settings
Tests/           XCTest suite for ClipCapCore
Resources/       Info.plist template and app icon
scripts/         build-app.sh, make-dmg.sh, run-dev.sh
docs/            Architecture guide, release guide, mockup
```

Read [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md) before larger changes.

## Guidelines

- **Keep the main thread free.** Disk, image and database work goes on `ClipStore`'s work queue or a background task.
- **Never crash on clipboard data.** Treat every pasteboard payload as untrusted: size-check it, and unwrap optionals safely.
- **Privacy first.** No network calls, analytics or logging of clipboard contents.
- **Native only.** Swift, SwiftUI and AppKit. Please discuss new dependencies in an issue first.
- Run `swiftlint` (config in `.swiftlint.yml`) and `swift test` before opening a PR.
- Add tests for logic in `ClipCapCore`.
- Keep PRs focused. One feature or fix per PR is easiest to review.

## Reporting bugs

Use the **Bug report** issue template and include your macOS version, Mac model (Apple Silicon or Intel), the ClipCap version, and the app you were copying from or pasting into.

## Code of conduct

Be kind and constructive. We're all here to build something useful together.
