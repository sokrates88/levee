# Levee — Status

Last checkpoint: 2026-12-06 (M0 scaffold)

## Verified locally

Run `./scripts/verify-local.sh` — 61 checks, all green on a bare Command Line
Tools install (no Xcode, no XCTest).

- **MarkdownCore**: block/inline scanning, marker ranges, `MarkerVisibility`
  (default ON hides markers on the caret line), no overlapping styled spans,
  76 800 chars scanned in 0.13 s.
- **VaultKit**: byte-identical round trip over 4 fixtures (plain, Obsidian,
  tricky, CRLF), UTF-8 BOM and Latin-1 byte preservation, frontmatter splice
  keeps comments and the body, wikilink parsing, path resolution, attachment
  naming.

## Not verified

- **The app target never compiled.** This machine has no Xcode and no iOS SDK
  (macOS 12.7.6, 1.8 GB free). `Levee/*` is unbuilt Swift; first compile
  happens in CI.
- No simulator run, no screenshots, no touch/IME behaviour observed.
- `Levee.xcodeproj` is hand-written (objectVersion 77, file-system-synchronized
  group). It has been syntax-checked with `plutil` only.

## What exists

```
Levee/                      app target (SwiftUI shell + TextKit 2 editor)
  LeveeApp.swift            entry point, EditorSettings (hideActiveLineMarkers = true)
  RootView.swift            note list, header, editor screen
  DesignSystem/Tokens.swift colours, type scale, metrics from the spec
  Editor/MarkdownTextView.swift   UIViewRepresentable over UITextView (TextKit 2)
  Editor/MarkdownRenderer.swift   tokens → attributes, marker collapsing
  Features/NoteLibrary.swift       in-memory notes (vault I/O = M1)
Packages/MarkdownCore/      scanner, tokens, marker visibility (+ probe)
Packages/VaultKit/          document model, frontmatter, wikilinks, paths (+ probe)
Fixtures/                   (empty; package fixtures live under VaultKit/Tests)
scripts/verify-local.sh     bare-machine verification
.github/workflows/ios.yml   swift test ×2, simulator build, unsigned IPA
```

## Next (M1: vault)

1. Security-scoped bookmark store (picker, stale-bookmark refresh).
2. Vault tree + atomic writes through `MarkdownDocument`.
3. Replace `NoteLibrary` with the file-backed store; keep the views unchanged.
4. Wire attachment saving into `attachments/` and `![[…]]` insertion.

## Known gaps in the scanner

- Nested emphasis inside strong (e.g. `**bold _and italic_**`) is not split.
- Setext headings (`Title` + `===`) are treated as paragraph + thematic break.
- Table cell tokens are not emitted yet (needed for the cell editor).
