import Foundation
import SwiftUI
import VaultKit

/// A note row in the list.
struct NoteSummary: Identifiable, Hashable {
    let path: String
    let title: String
    let snippet: String
    let modified: Date?
    let isCloudPlaceholder: Bool
    let tags: [String]

    var id: String { path }

    /// The folder the note sits in, relative to the vault root ("" at the top).
    var folder: String { (path as NSString).deletingLastPathComponent }
}

/// Owns the open vault.
///
/// The vault folder can live anywhere the document picker reaches — including
/// **iCloud Drive**, which is the normal case for an Obsidian vault. Two
/// consequences are handled here rather than in the views:
///  - the folder is remembered as a security-scoped bookmark, never as a path;
///  - refresh reuses entries whose modification date and size did not change,
///    so a launch does not re-read the whole vault.
@MainActor
final class VaultStore: ObservableObject {
    @Published private(set) var notes: [NoteSummary] = []
    @Published private(set) var vaultName: String?
    @Published private(set) var isDemo = true
    @Published var errorMessage: String?
    /// Notes lifted to the top of the list. Kept by path in UserDefaults, so a
    /// pin survives the app being closed.
    @Published private(set) var pinnedPaths: Set<String> {
        didSet {
            UserDefaults.standard.set(Array(pinnedPaths), forKey: Self.pinnedKey)
        }
    }

    private static let pinnedKey = "levee.pinned"

    init() {
        pinnedPaths = Set(UserDefaults.standard.stringArray(forKey: Self.pinnedKey) ?? [])
    }

    private var handle: VaultHandle?
    private var store: FileStore?
    private var index: NoteIndex?
    private let bookmarks = BookmarkStore()
    private var didRestore = false

    // MARK: - Lifecycle

    /// Restores the last vault once per launch.
    func restoreIfNeeded() {
        guard !didRestore else { return }
        didRestore = true
        // `load()` is `URL?` and throws; `try?` already flattens, so unwrap
        // the optional result once.
        guard let url = (try? bookmarks.load()) ?? nil else { return }
        open(url: url)
    }

    /// Opens a folder chosen in the document picker (iCloud Drive, "On My
    /// iPhone", a shared folder, …) and remembers it.
    func open(url: URL) {
        if let existing = handle { existing.endAccess() }

        let newHandle = VaultHandle(url: url)
        // A folder inside our own container has no scope; that is not an error.
        newHandle.beginAccess()

        handle = newHandle
        store = FileStore(vault: newHandle)
        vaultName = newHandle.displayName
        isDemo = false
        index = nil

        try? bookmarks.save(url)
        refresh()
    }

    func closeVault() {
        handle?.endAccess()
        handle = nil
        store = nil
        index = nil
        vaultName = nil
        isDemo = true
        notes = DemoNotes.summaries
        bookmarks.clear()
    }

    // MARK: - Listing

    func refresh() {
        guard let store else {
            notes = DemoNotes.summaries
            return
        }
        do {
            let built = try NoteIndex.build(store: store, previous: index)
            index = built
            notes = built.entries.map {
                NoteSummary(path: $0.path,
                            title: $0.title,
                            snippet: $0.snippet,
                            modified: $0.modified,
                            isCloudPlaceholder: $0.isCloudPlaceholder,
                            tags: $0.tags)
            }
            errorMessage = nil
        } catch {
            errorMessage = "Vault konnte nicht gelesen werden: \(error)"
        }
    }

    /// Every folder the vault has notes in, sorted. Nested folders show their
    /// whole relative path so two `Journal` folders cannot be confused.
    var folders: [String] {
        var seen = Set<String>()
        return notes
            .map(\.folder)
            .filter { !$0.isEmpty && seen.insert($0).inserted }
            .sorted()
    }

    /// Every tag in the vault, without duplicates.
    var allTags: [String] {
        var seen = Set<String>()
        return notes
            .flatMap(\.tags)
            .filter { seen.insert($0).inserted }
            .sorted()
    }

    // MARK: - Pinning

    func isPinned(path: String) -> Bool {
        pinnedPaths.contains(path)
    }

    func togglePin(path: String) {
        if pinnedPaths.contains(path) {
            pinnedPaths.remove(path)
        } else {
            pinnedPaths.insert(path)
        }
    }

    // MARK: - Notes

    func snapshot(path: String) -> NoteSnapshot? {
        guard let store else { return nil }
        return try? store.read(path: path)
    }

    /// Fetches an iCloud note that has not been downloaded yet. Returns the
    /// note afterwards, or nil when it is still unavailable.
    func download(path: String) -> NoteSnapshot? {
        guard let store else { return nil }
        _ = store.download(path: path)
        return try? store.read(path: path)
    }

    /// Finds the image an embed points at. Obsidian resolves the shortest path
    /// first, so the vault root, the note's folder and `attachments/` are all
    /// tried before giving up.
    func image(for source: String, notePath: String) -> UIImage? {
        guard let store else { return nil }
        let decoded = VaultPath.decode(source)
        guard !decoded.isEmpty else { return nil }

        var candidates = [decoded,
                          VaultPath.resolve(decoded, relativeTo: notePath),
                          Attachments.vaultPath(folder: Attachments.defaultFolder, fileName: decoded)]
        if let exact = index?.entries.first(where: {
            $0.path.caseInsensitiveCompare(decoded) == .orderedSame
        }) { candidates.insert(exact.path, at: 0) }

        for candidate in candidates {
            if let url = store.url(for: candidate), let image = UIImage(contentsOfFile: url.path) {
                return image
            }
        }
        return nil
    }

    @discardableResult
    func save(text: String, path: String, expectedModified: Date?) -> SaveOutcome? {
        guard let store else { return nil }
        do {
            let outcome = try store.save(text: text, to: path, expectedModified: expectedModified)
            if case .unchanged = outcome { return outcome }
            refresh()
            return outcome
        } catch FileStoreError.conflict {
            errorMessage = "The note was changed somewhere else in the meantime."
            return .conflict
        } catch {
            errorMessage = "Could not save: \(error)"
            return nil
        }
    }

    /// Resolves a `[[target]]` to a note path: exact path, then title, then a
    /// trailing folder match. Handles `[[Note|Alias]]` and `[[Note#Heading]]`.
    func resolveWikilink(_ target: String) -> String? {
        var name = target
        if let pipe = name.firstIndex(of: "|") { name = String(name[..<pipe]) }
        if let hash = name.firstIndex(of: "#") { name = String(name[..<hash]) }
        name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return nil }

        if let exact = notes.first(where: {
            $0.path.caseInsensitiveCompare(name) == .orderedSame
                || $0.path.caseInsensitiveCompare(name + ".md") == .orderedSame
        }) { return exact.path }

        if let byTitle = notes.first(where: {
            $0.title.caseInsensitiveCompare(name) == .orderedSame
        }) { return byTitle.path }

        let suffix = "/" + name.lowercased() + ".md"
        return notes.first { $0.path.lowercased().hasSuffix(suffix) }?.path
    }

    @discardableResult
    func createNote(named name: String = "Untitled") -> String? {
        guard let store else {
            errorMessage = "Open a vault first (folder button at the top) — then + can create a note in it."
            return nil
        }
        var candidate = "\(name).md"
        var counter = 2
        while store.exists(path: candidate) {
            candidate = "\(name) \(counter).md"
            counter += 1
        }
        do {
            try store.createNote(path: candidate, text: "# \(name)\n\n")
            refresh()
            return candidate
        } catch {
            errorMessage = "Could not create the note: \(error)"
            return nil
        }
    }

    /// A file URL for the system share sheet.
    func fileURL(for path: String) -> URL? {
        store?.url(for: path)
    }

    /// Copies a note next to itself as "Name 2.md".
    @discardableResult
    func duplicate(path: String) -> String? {
        guard let store, let snapshot = snapshot(path: path) else {
            errorMessage = "Open a vault first."
            return nil
        }
        let folder = (path as NSString).deletingLastPathComponent
        let name = (path as NSString).lastPathComponent
        let ext = (name as NSString).pathExtension
        let stem = (name as NSString).deletingPathExtension
        var counter = 2
        var candidate: String
        repeat {
            let newName = ext.isEmpty ? "\(stem) \(counter)" : "\(stem) \(counter).\(ext)"
            candidate = folder.isEmpty ? newName : folder + "/" + newName
            counter += 1
        } while store.exists(path: candidate)

        do {
            try store.createNote(path: candidate, text: snapshot.text)
            refresh()
            return candidate
        } catch {
            errorMessage = "Could not duplicate the note: \(error)"
            return nil
        }
    }

    /// Renames a note, keeping the folder it lives in. Slashes are not allowed
    /// in a title, so they become dashes rather than creating folders by
    /// accident.
    @discardableResult
    func rename(path: String, to title: String) -> String? {
        guard let store else {
            errorMessage = "Open a vault first."
            return nil
        }
        let cleaned = title
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "/", with: "-")
        guard !cleaned.isEmpty else { return nil }

        let folder = (path as NSString).deletingLastPathComponent
        let candidate = folder.isEmpty ? "\(cleaned).md" : "\(folder)/\(cleaned).md"
        guard candidate != path else { return path }
        do {
            try store.rename(path: path, to: candidate)
            refresh()
            return candidate
        } catch FileStoreError.alreadyExists(let existing) {
            errorMessage = "A note named \(existing) already exists."
            return nil
        } catch {
            errorMessage = "Rename failed: \(error)"
            return nil
        }
    }

    /// Deletes into the vault's trash, so a swipe can be undone.
    func deleteNote(path: String) {
        guard let store else {
            errorMessage = "Open a vault first."
            return
        }
        do {
            try store.moveToTrash(path: path)
            pinnedPaths.remove(path)
            refresh()
            refreshTrash()
        } catch {
            errorMessage = "Delete failed: \(error)"
        }
    }

    // MARK: - Trash

    @Published private(set) var trashed: [TrashItem] = []

    func refreshTrash() {
        guard let store else {
            trashed = []
            return
        }
        trashed = (try? store.trashedItems()) ?? []
    }

    func restore(_ item: TrashItem) {
        guard let store else { return }
        do {
            try store.restore(item)
            refresh()
            refreshTrash()
        } catch {
            errorMessage = "Restore failed: \(error)"
        }
    }

    func emptyTrash() {
        guard let store else { return }
        do {
            try store.emptyTrash()
            refreshTrash()
        } catch {
            errorMessage = "Emptying the trash failed: \(error)"
        }
    }

    /// Stores pasted/imported image bytes in `attachments/` and returns the
    /// `![[…]]` snippet to insert.
    func storeImage(data: Data, originalName: String?, fileExtension: String) -> String? {
        guard let store else {
            errorMessage = "Open a vault first, then images can be stored."
            return nil
        }
        do {
            let path = try store.storeAttachment(data: data,
                                                 originalName: originalName,
                                                 fileExtension: fileExtension,
                                                 folder: Attachments.defaultFolder)
            return Attachments.obsidianEmbed(path: path)
        } catch {
            errorMessage = "Could not store the image: \(error)"
            return nil
        }
    }
}

/// Content shown before a vault is opened, so the app is never an empty box.
enum DemoNotes {
    static let summaries: [NoteSummary] = [
        NoteSummary(path: "Welcome.md",
                    title: "Welcome to Levee ✦",
                    snippet: NoteIndex.snippet(of: DemoNotes.welcome),
                    modified: Date(),
                    isCloudPlaceholder: false,
                    tags: ["start", "writing"]),
        NoteSummary(path: "Books/Reading List.md",
                    title: "Reading List 📚",
                    snippet: NoteIndex.snippet(of: DemoNotes.readingList),
                    modified: Date().addingTimeInterval(-3600),
                    isCloudPlaceholder: false,
                    tags: ["books", "reading"]),
        NoteSummary(path: "Books/Finished.md",
                    title: "Finished",
                    snippet: NoteIndex.snippet(of: DemoNotes.finished),
                    modified: Date().addingTimeInterval(-86400),
                    isCloudPlaceholder: false,
                    tags: ["books"])
    ]

    static let welcome = """
    # Welcome to Levee ✦

    A fast, focused home for your **Markdown** notes — the plain-text files you already keep in `iCloud` or on your device.

    > Your notes are just text files. No account, no lock-in.

    ## What you can do

    - [x] Write in clean, live Markdown
    - [x] Link ideas with [[Reading List]]
    - [ ] Organize with #tags and folders

    Ready when you are — tap the folder button to open your vault.
    """

    static let finished = """
    # Finished

    Books I have read this year — the short list, so it stays honest.

    - [[The Order of Time]]
    - [[Four Thousand Weeks]]
    - The Left Hand of Darkness — Ursula K. Le Guin

    #books #reading
    """

    static let readingList = """
    # Reading List 📚

    ## Currently reading

    - [[The Order of Time]] — Carlo Rovelli
    - [[Four Thousand Weeks]] — Oliver Burkeman

    ## Up next

    | Title | Author | Genre |
    | --- | --- | --- |
    | Piranesi | Susanna Clarke | Fantasy |
    | The Overstory | Richard Powers | Fiction |

    #books #someday
    """

    static func text(for path: String) -> String {
        path.contains("Reading") ? readingList : welcome
    }
}
