# Levee

A native iOS Markdown editor (iOS 16+, SwiftUI + TextKit 2) with true WYSIWYG
editing and Obsidian-compatible vaults.

- The buffer **is** the Markdown source. Rendering only adds attributes, so
  saving is byte-identical unless you typed something.
- **Hide Active Line Markers is ON by default**: no `#`, `**` or `[[` while you
  write. Turn it off in Settings to get the Typora-style reveal-on-caret mode.
- Attachments go to `attachments/` in the vault root and are embedded as
  `![[bild.png]]` / `![alt](attachments/bild.png)`.

## Your Obsidian vault in iCloud Drive

Levee does not own your notes; it opens the folder they are already in.

1. Tap the folder button (top right) → **iCloud Drive** → your vault folder.
2. The folder is remembered as a security-scoped bookmark; it reopens on the
   next launch without asking again.
3. Edits are written straight back to the file through `NSFileCoordinator`, so
   iCloud syncs them like any other app's change.

Notes still stored in the cloud (shown as `.<name>.md.icloud` before download)
are listed with a small iCloud badge and downloaded when you open them — the
list never pulls the whole vault down.

## Layout

| Path | What |
| --- | --- |
| `Levee/` | The app target (SwiftUI shell, TextKit 2 editor, design tokens) |
| `Packages/MarkdownCore` | Scanner: blocks, inline spans, marker visibility — no UI |
| `Packages/VaultKit` | Document model, frontmatter, wikilinks, paths, attachments |
| `Fixtures/`, `*/Tests/` | Fixtures and XCTest suites |
| `scripts/verify-local.sh` | Runs the probes on a machine without Xcode |

## Build

Requires **Xcode 14.2 or newer** (iOS 16 SDK). The project file uses the
classic format, so both Xcode 14.2 and Xcode 16 open it; the local machine here
runs macOS 12 with 14.2, CI runs 16.

```sh
open Levee.xcworkspace   # then ⌘R
```

Open the **workspace**, not the project: Xcode 14.2 only resolves the two local
packages when they are part of `Levee.xcworkspace`. Building
`-project Levee.xcodeproj` fails with *Missing package product 'MarkdownCore'*.

Or from the command line:

```sh
xcodebuild -workspace Levee.xcworkspace -scheme Levee \
  -destination 'platform=iOS Simulator,name=iPhone 14' build
```

Verify the logic without Xcode (Command Line Tools are enough):

```sh
./scripts/verify-local.sh
```

## Install on an iPhone via SideStore

The CI workflow produces an **unsigned** IPA that SideStore signs with your own
Apple ID:

1. Push to `main` (or run the *iOS* workflow manually).
2. Download the `levee-unsigned-ipa` artifact.
3. SideStore → *Install* → pick the `.ipa`.

The most recent CI build is fetched into `build/ipa/Levee-unsigned.ipa` (that
folder is git-ignored). It is unsigned and arm64, as SideStore expects.

Bundle identifier: `app.levee.editor`. No entitlements that a free Apple ID
cannot sign (no iCloud container, no App Groups, no push) — folder access goes
through the document picker and security-scoped bookmarks.

## Status

See [STATUS.md](STATUS.md) for what is verified and what is still open.
