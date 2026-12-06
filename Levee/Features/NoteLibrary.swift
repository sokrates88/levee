import Foundation
import VaultKit

/// One note in the library.
struct Note: Identifiable, Hashable {
    let id: String
    var title: String
    var snippet: String
    var modified: Date
    var text: String
}

/// In-memory stand-in for the vault.
///
/// M0/M2 shape only: the file system side (security-scoped bookmark, tree,
/// atomic writes, round-trip guard) lands in M1 and replaces this class
/// without touching the views.
final class NoteLibrary: ObservableObject {
    @Published var notes: [Note]

    init() {
        notes = NoteLibrary.welcomeNotes
    }

    func note(id: String) -> Note? {
        notes.first { $0.id == id }
    }

    func update(id: String, text: String) {
        guard let index = notes.firstIndex(where: { $0.id == id }) else { return }
        notes[index].text = text
        notes[index].snippet = NoteLibrary.snippet(of: text)
        notes[index].modified = Date()
    }

    /// The list shows raw Markdown, like the reference screenshots: the reader
    /// recognises their own file, not a prettified guess.
    static func snippet(of text: String) -> String {
        let lines = text.split(separator: "\n", omittingEmptySubsequences: true)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty && !$0.allSatisfy { $0 == "-" } }
        return lines.prefix(3).joined(separator: " ")
    }

    static let welcomeNotes: [Note] = [
        Note(id: "welcome",
             title: "Welcome to Levee ✦",
             snippet: "A fast, focused home for your **Markdown** notes — the plain-text files you already keep in iCloud or on your device.",
             modified: Date(),
             text: """
             # Welcome to Levee ✦

             A fast, focused home for your **Markdown** notes — the plain-text files you already keep in `iCloud` or on your device.

             > Your notes are just text files. No account, no lock-in. Delete the app and every note is still right there.

             ## What you can do

             - [x] Write in clean, live Markdown
             - [x] Link ideas with [[Reading List]]
             - [ ] Organize with #tags and folders
             - [ ] Make it yours with seven themes

             ## A quick taste

             Inline `code`, **bold**, *italic*, and tables that render as you type:

             | Feature | Levee |
             | --- | --- |
             | Local files | Yes |
             | Wiki-links | Yes |
             | Speed | Instant |

             Ready when you are — tap + to start writing.
             """),
        Note(id: "reading-list",
             title: "Reading List 📚",
             snippet: "## Currently reading - [[The Order of Time]] - Carlo Rovelli",
             modified: Date().addingTimeInterval(-3600),
             text: """
             # Reading List 📚

             ## Currently reading

             - [[The Order of Time]] — Carlo Rovelli
             - [[Four Thousand Weeks]] — Oliver Burkeman

             ## Up next

             | Title | Author | Genre |
             | --- | --- | --- |
             | Piranesi | Susanna Clarke | Fantasy |
             | The Overstory | Richard Powers | Fiction |
             | Tomorrow ×3 | Gabrielle Zevin | Literary |

             > "The measure of intelligence is the ability to change."

             #books #someday
             """),
        Note(id: "aurora",
             title: "Aurora — Project Plan",
             snippet: "## Milestones - [x] Kickoff & scope - [x] Design review",
             modified: Date().addingTimeInterval(-7200),
             text: """
             # Aurora — Project Plan

             ## Milestones

             - [x] Kickoff & scope
             - [x] Design review
             - [ ] Beta build
             - [ ] Public launch

             ## Notes

             Ship the onboarding flow first. Decisions live in [[Meeting — Aurora Sync]].

             ```swift
             func launch() {
                 print("Aurora is go 🚀")
             }
             ```

             Keep it small. Keep it fast.
             """)
    ]
}
