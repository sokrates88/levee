# Levee

A native iOS Markdown editor (iOS 17+, SwiftUI + TextKit 2) with true WYSIWYG
editing and Obsidian-compatible vaults.

- The buffer **is** the Markdown source. Rendering only adds attributes, so
  saving is byte-identical unless you typed something.
- **Hide Active Line Markers is ON by default**: no `#`, `**` or `[[` while you
  write. Turn it off in Settings to get the Typora-style reveal-on-caret mode.
- Attachments go to `attachments/` in the vault root and are embedded as
  `![[bild.png]]` / `![alt](attachments/bild.png)`.

## Layout

| Path | What |
| --- | --- |
| `Levee/` | The app target (SwiftUI shell, TextKit 2 editor, design tokens) |
| `Packages/MarkdownCore` | Scanner: blocks, inline spans, marker visibility — no UI |
| `Packages/VaultKit` | Document model, frontmatter, wikilinks, paths, attachments |
| `Fixtures/`, `*/Tests/` | Fixtures and XCTest suites |
| `scripts/verify-local.sh` | Runs the probes on a machine without Xcode |

## Build

Requires **Xcode 16** (iOS 17 SDK).

```sh
open Levee.xcodeproj     # then ⌘R
```

Or from the command line:

```sh
xcodebuild -project Levee.xcodeproj -scheme Levee \
  -destination 'generic/platform=iOS Simulator' build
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

Bundle identifier: `app.levee.editor`. No entitlements that a free Apple ID
cannot sign (no iCloud container, no App Groups, no push) — folder access goes
through the document picker and security-scoped bookmarks.

## Status

See [STATUS.md](STATUS.md) for what is verified and what is still open.
