# Levee — Status

Last checkpoint: 2026-12-06, 06:05 CET (M0 + M1 vault layer + editing features)

## Verified

### Locally — `./scripts/verify-local.sh` → 99 checks, all green

Runs on a bare Command Line Tools install (no Xcode, no XCTest).

- **MarkdownCore** (25 checks): block + inline scanning, marker ranges,
  `MarkerVisibility` (default ON hides markers on the caret line), no
  overlapping *inline* spans (block containers may contain them), 76 800
  characters scanned in ~0.13 s.
- **VaultKit** (74 checks): byte-identical round trip over 4 fixtures, UTF-8
  BOM / Latin-1 / CRLF preservation, frontmatter splice that keeps comments and
  body, wikilink parsing, path resolution, attachment naming and de-duplication,
  vault tree rules, `.obsidian` and `attachments/` excluded from notes,
  iCloud placeholder handling, title/snippet/tag/backlink index, store
  create/read/save/unchanged/conflict, CRLF survives a store round trip, paths
  outside the vault are rejected, bookmarks save/resolve/clear.

### In CI — all three jobs green

`swift test` for both packages, simulator build, unsigned device archive, and a
`levee-unsigned-ipa` artifact for SideStore. **The app target compiles.**

## Not verified (important)

- **Nothing has run.** No simulator launch, no screenshot, no tap, no typing,
  no IME. CI proves the code compiles and links, not that it feels right.
- **iCloud was never exercised end to end.** The placeholder, coordination and
  bookmark code is written against Apple's documented behaviour and unit-tested
  with local folders; the real iCloud drive path needs a device or simulator
  with a signed-in account.
- The design tokens are read off thumbnails, not measured. Expect a calibration
  pass once the app can be seen.

## What exists

```
Levee/
  LeveeApp.swift            entry point, EditorSettings (hideActiveLineMarkers = true)
  RootView.swift            header, note list with folder picker, editor screen
  DesignSystem/Tokens.swift colours, type scale, metrics
  Editor/MarkdownTextView.swift   UITextView (TextKit 2) + attribute rendering
  Editor/MarkdownRenderer.swift   tokens → attributes, marker collapsing
  Features/VaultStore.swift       vault state, iCloud open/restore, demo fallback
Packages/MarkdownCore/      scanner, tokens, marker visibility (+ probe)
Packages/VaultKit/          document model, frontmatter, wikilinks, paths,
                            attachments, vault access, tree, store, index,
                            iCloud coordination (+ probe)
scripts/verify-local.sh     bare-machine verification
.github/workflows/ios.yml   swift test ×2, simulator build, archive, IPA
```

## iCloud behaviour (the part that matters for your vault)

- The vault folder is opened through the document picker (`UTType.folder`),
  which reaches **iCloud Drive**; the chosen folder is stored as a
  security-scoped bookmark, never as a path.
- Reads go through `NSFileCoordinator`; writes use `.forReplacing` and are
  atomic, so iCloud receives a complete file.
- A note iCloud has evicted appears as `.<name>.md.icloud` and is still listed
  (with an iCloud badge). It is downloaded **when opened**, not while the list
  is built — opening the app never pulls the whole vault.
- The index reuses entries whose modification date and size did not change.

## Editing features present

- **Markers hidden while writing** (default), toggle in Settings → Editor.
- **Images**: photo picker, paste (⌘V / long-press paste), drag & drop → bytes go
  to `attachments/`, an `![[…]]` embed is inserted, and the embed is drawn as the
  picture in the editor.
- **Wikilinks** are tappable and resolve by path, then title, then trailing
  folder; tapping pushes the target note.
- **Tables**: header row detected, cells carry trimmed ranges, rows render
  monospaced and the `|---|` line folds away.
- **Frontmatter** stays literal in the buffer, is splices on key change.
- Saves on leaving the screen and on backgrounding; unchanged text is not
  written at all.

## Next

1. Table cell editor (tap a cell → edit that range only).
2. Wikilink autocomplete while typing `[[`.
3. On-device pass: iCloud vault, typing latency, marker hiding feel, German +
   Chinese IME.
4. Design calibration against the reference screenshots.

## Known gaps

- Nested emphasis inside strong is not split (`**bold _and italic_**`).
- Setext headings are treated as paragraph + thematic break.
- The editor does not save per keystroke; a crash between edits loses the last
  of them.
- New notes are created in the vault root.
- Nothing in the UI has been seen running yet: layout, colours and tap targets
  are unverified until the IPA is on a device.
