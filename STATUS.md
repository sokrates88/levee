# Levee — Status

Last checkpoint: 2026-12-07, 02:15 CET (formatting bar, rendered tables, Notes-style home screen, vault trash)
Last checkpoint: 2026-12-06, 09:35 CET (first screenshots of the app running; three bugs found and fixed)

## Verified

### Locally — `./scripts/verify-local.sh` → 143 checks, all green

Runs on a bare Command Line Tools install (no Xcode, no XCTest).

- **MarkdownCore** (35 checks): block + inline scanning, marker ranges,
  `MarkerVisibility` (default ON hides markers on the caret line), no
  overlapping *inline* spans (block containers may contain them), 76 800
  characters scanned in ~0.13 s.
- **VaultKit** (108 checks): byte-identical round trip over 4 fixtures, UTF-8
  BOM / Latin-1 / CRLF preservation, frontmatter splice that keeps comments and
  body, wikilink parsing, path resolution, attachment naming and de-duplication,
  vault tree rules, `.obsidian` and `attachments/` excluded from notes,
  iCloud placeholder handling, title/snippet/tag/backlink index, store
  create/read/save/unchanged/conflict, CRLF survives a store round trip, paths
  outside the vault are rejected, bookmarks save/resolve/clear, rename keeps the
  bytes and refuses to overwrite, delete is idempotent, and the wikilink
  autocomplete's context/completion/matching rules (a closed `[[…]]` before the
  caret suggests nothing, an empty `[[` offers every title), the trash (moving
  keeps the folder and the bytes, the original path is remembered, restoring is
  numbered when the old name is taken, a second delete gets its own slot, empty
  trash removes everything), and titles (first line wins, markers and task boxes
  are stripped, an empty note falls back to its file name).

### Locally — Xcode 14.2, iOS 16.2 simulator

`xcodebuild -workspace Levee.xcworkspace -scheme Levee -destination
'platform=iOS Simulator,name=iPhone 14' build` succeeds on this Mac
(macOS 12.7.6, Xcode 14.2, deployment target 16.0). The app installs into the
iPhone 14 simulator and launches with `--demo`; the note list and the demo note
render. Screenshots: `build/screens/lokal-0*.png`.

Since that first launch the note list got a search field, notes got
rename/delete from a long-press menu, the info button in the editor opens a
sheet with path, character and word count, the typography was pulled back to the
reference (no extra paragraph spacing on top of the source's blank line, 1.5 line
height), and typing `[[` offers note titles in a strip above the keyboard.
Dark mode was checked on the note list and on the sidebar: dark paper with light
text, no leftover dark text on a dark background. The list became a real `List`
so a note can be swiped (left: Delete/Rename, right: Pin); pinned notes sort above
a NOTES divider and are kept in `UserDefaults`. A swipe from the left edge opens a
library drawer with the vault's folders and then its tags, and the editor scrolls
to keep two empty lines under the caret.

After using the app on a phone, six more things followed: the drawer no longer
opens when the system's back-swipe out of a note is released (the edge strip only
exists while the list is on top); a note is titled by its first line, in the list
and in the editor header; a floating formatting bar (bold, italic, underline,
lists, checklists, tables) sits above the keyboard and can be switched off in
Settings; tables are drawn as a grid with content-width columns and a hidden
`|---|` row; the home screen is grouped into Pinned/Today/Yesterday/… cards with
a count and a compose button at the bottom; a full swipe deletes into `.trash`
inside the vault, and Recently Deleted restores with a numbered name if needed.

Two things had to be right for this: the project file must be in the classic
format (Xcode 14 cannot read `objectVersion 77` / synchronized root groups), and
it must be built as `Levee.xcworkspace` — Xcode 14.2 does not resolve local
Swift packages from a bare `.xcodeproj`.

### In CI — all four jobs green

`swift test` for both packages, simulator build, unsigned device archive, and a
`levee-unsigned-ipa` artifact for SideStore. **The app target compiles.**

### Seen running — iOS simulator in CI

The `Simulator screenshots` job boots a simulator, installs the app, launches it
with `--demo` / `--open-note=<path>` and uploads the screens to
`levee-sim-screens`. Screenshots of the empty first launch, the note list and
both demo notes are attached to every run. Three real bugs came out of the first
run and are fixed:

1. The editor **crashed on the first layout pass** — a SwiftUI `Color` reached
   CoreText as `__SwiftValue` (`-[__SwiftValue CGColor]`). Attributes now take
   `UIColor`.
2. **Wikilinks were invisible**: the scanner marked `[[target]]` as syntax, so
   the renderer blanked the title with the brackets. Only the brackets are
   markers now; `[text](url)` had the same bug.
3. Links were drawn in the **view tint (amber)** because `UITextView` ignores
   `.foregroundColor` for `.link` spans. `linkTextAttributes` now gives them the
   design's blue.

## Not verified (important)

- **Nothing has been touched.** The app has been seen rendering on an iOS 16.2
  simulator locally and iOS 17 in CI, but it has never been tapped, typed into, or driven; typing
  latency, IME behaviour and drag & drop are unverified.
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
- Tables render as aligned monospaced text, not as laid-out columns; the cell
  editor does not exist yet.
- Vertical rhythm is airy on screen (12 pt paragraph spacing plus 1.65 line
  height); needs a pass against the reference screenshots now that it is
  visible.
