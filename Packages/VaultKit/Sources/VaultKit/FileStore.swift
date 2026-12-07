import Foundation

public enum FileStoreError: Error, Equatable {
    case outsideVault(String)
    case notMarkdown(String)
    case unreadable(String)
    case alreadyExists(String)
    case conflict
    case roundTripBroken(String)
}

/// A note as it exists on disk.
public struct NoteSnapshot: Equatable {
    public let path: String
    public let document: MarkdownDocument
    public let modified: Date?
    public let size: Int

    public var text: String { document.text }
}

public enum SaveOutcome: Equatable {
    /// Bytes written (never touched when the text did not change).
    case written(bytes: Int)
    /// The text was identical — the file was not opened for writing at all.
    case unchanged
    /// Someone else wrote the file since it was read.
    case conflict
}

/// Reads and writes Markdown inside a vault.
///
/// Three promises, in order of importance:
///  1. **Nothing is lost.** A save writes the text it was given, in the
///     encoding and with the byte-order mark the file already had. A file that
///     did not change is not written at all.
///  2. **Nothing is silently overwritten.** Callers pass the modification date
///     they read; if the file changed underneath, the save fails with
///     `.conflict` instead of clobbering the other writer.
///  3. **Nothing escapes the vault.** Every path is normalized and checked to
///     resolve inside the vault root.
public final class FileStore {
    public let vault: VaultHandle

    public init(vault: VaultHandle) {
        self.vault = vault
    }

    // MARK: - Reading

    public func read(path: String) throws -> NoteSnapshot {
        let url = try resolve(path)
        // In an iCloud vault the bytes may not be on this device yet; this
        // materialises them (bounded) before the coordinated read below.
        _ = CloudFiles.ensureDownloaded(url)
        guard let data = try? CloudFiles.coordinatedRead(url) else {
            throw FileStoreError.unreadable(path)
        }
        guard let document = MarkdownDocument.decode(data) else {
            throw FileStoreError.unreadable(path)
        }
        let values = try? url.resourceValues(forKeys: [.contentModificationDateKey])
        return NoteSnapshot(path: VaultPath.normalize(path),
                            document: document,
                            modified: values?.contentModificationDate,
                            size: data.count)
    }

    /// Downloads a note from iCloud without reading it (used by the list when
    /// the user opens a note that is still a placeholder).
    @discardableResult
    public func download(path: String) -> Bool {
        guard let url = try? resolve(path) else { return false }
        return CloudFiles.ensureDownloaded(url)
    }

    /// Resolves a vault-relative path to a URL, or nil when it escapes the
    /// vault or the file is not there. Used for images and other attachments.
    public func url(for path: String) -> URL? {
        guard let url = try? resolve(path) else { return nil }
        return FileManager.default.fileExists(atPath: url.path) ? url : nil
    }

    public func exists(path: String) -> Bool {
        guard let url = try? resolve(path) else { return false }
        return FileManager.default.fileExists(atPath: url.path)
    }

    // MARK: - Writing

    @discardableResult
    public func save(text: String,
                     to path: String,
                     expectedModified: Date? = nil) throws -> SaveOutcome {
        let url = try resolve(path)

        var existing: MarkdownDocument?
        var onDiskModification: Date?

        if FileManager.default.fileExists(atPath: url.path) {
            _ = CloudFiles.ensureDownloaded(url)
            guard let data = try? CloudFiles.coordinatedRead(url) else {
                throw FileStoreError.unreadable(path)
            }
            // A file we cannot decode and re-encode identically must not be
            // rewritten by us; that is the only way bytes could be lost.
            guard MarkdownDocument.isByteFaithful(data) else {
                throw FileStoreError.roundTripBroken(path)
            }
            existing = MarkdownDocument.decode(data)
            onDiskModification = try? url.resourceValues(forKeys: [.contentModificationDateKey])
                .contentModificationDate

            if let expectedModified, let onDiskModification,
               abs(onDiskModification.timeIntervalSince(expectedModified)) > 0.001 {
                throw FileStoreError.conflict
            }
            if existing?.text == text {
                return .unchanged
            }
        }

        let document = existing.map { old in
            MarkdownDocument(text: text,
                             encoding: old.encoding,
                             hadByteOrderMark: old.hadByteOrderMark,
                             lineEnding: old.lineEnding)
        } ?? MarkdownDocument(text: text)

        let data = document.encoded()
        do {
            try CloudFiles.coordinatedWrite(data, to: url)
        } catch {
            throw FileStoreError.unreadable(path)
        }
        return .written(bytes: data.count)
    }

    public func createNote(path: String, text: String = "") throws {
        let url = try resolve(path)
        guard !FileManager.default.fileExists(atPath: url.path) else {
            throw FileStoreError.alreadyExists(path)
        }
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(),
                                                withIntermediateDirectories: true)
        try Data(text.utf8).write(to: url, options: .atomic)
    }

    /// Moves a note to another path inside the vault. An existing file is
    /// never overwritten, so a rename cannot swallow another note.
    public func rename(path: String, to newPath: String) throws {
        guard newPath.lowercased().hasSuffix(".md") else {
            throw FileStoreError.notMarkdown(newPath)
        }
        let source = try resolve(path)
        let target = try resolve(newPath)
        guard FileManager.default.fileExists(atPath: source.path) else {
            throw FileStoreError.unreadable(path)
        }
        guard !FileManager.default.fileExists(atPath: target.path) else {
            throw FileStoreError.alreadyExists(newPath)
        }
        try FileManager.default.createDirectory(at: target.deletingLastPathComponent(),
                                                withIntermediateDirectories: true)
        try FileManager.default.moveItem(at: source, to: target)
    }

    /// Deletes a note. A file that is already gone is not an error.
    public func delete(path: String) throws {
        let url = try resolve(path)
        guard FileManager.default.fileExists(atPath: url.path) else { return }
        try FileManager.default.removeItem(at: url)
    }

    // MARK: - Trash

    /// Where deleted notes wait. Inside the vault on purpose: the delete then
    /// syncs like any other change, so a note removed on the phone is also
    /// gone from iCloud — and restoring writes the file back where it was.
    public static let trashFolder = ".trash"

    /// Moves a note into `.trash/`, keeping its folders. Returns the new path.
    @discardableResult
    public func moveToTrash(path: String, date: Date = Date()) throws -> String {
        let source = try resolve(path)
        guard FileManager.default.fileExists(atPath: source.path) else {
            throw FileStoreError.unreadable(path)
        }
        let trashedPath = try freeTrashPath(for: path)
        let target = try resolve(trashedPath)
        try FileManager.default.createDirectory(at: target.deletingLastPathComponent(),
                                                withIntermediateDirectories: true)
        try FileManager.default.moveItem(at: source, to: target)
        return trashedPath
    }

    /// Everything waiting in the trash, newest first.
    public func trashedItems() throws -> [TrashItem] {
        let root = try resolve(Self.trashFolder)
        guard FileManager.default.fileExists(atPath: root.path) else { return [] }
        let keys: Set<URLResourceKey> = [.contentModificationDateKey, .creationDateKey]
        var items: [TrashItem] = []
        let enumerator = FileManager.default.enumerator(at: root,
                                                       includingPropertiesForKeys: Array(keys),
                                                       options: [.skipsHiddenFiles])
        // `/var` and `/private/var` are the same folder, and the enumerator
        // returns the resolved one, so both sides are resolved before the
        // prefix is cut off.
        let rootPath = root.resolvingSymlinksInPath().path
        while let url = enumerator?.nextObject() as? URL {
            guard url.pathExtension.lowercased() == "md" else { continue }
            let fullPath = url.resolvingSymlinksInPath().path
            guard fullPath.hasPrefix(rootPath) else { continue }
            let relative = String(fullPath.dropFirst(rootPath.count))
                .trimmingCharacters(in: CharacterSet(charactersIn: "/"))
            let values = try? url.resourceValues(forKeys: keys)
            items.append(TrashItem(path: Self.trashFolder + "/" + relative,
                                   originalPath: relative,
                                   deletedAt: values?.contentModificationDate ?? values?.creationDate))
        }
        return items.sorted { ($0.deletedAt ?? .distantPast) > ($1.deletedAt ?? .distantPast) }
    }

    /// Puts a trashed note back where it was, numbering the name if that place
    /// is taken in the meantime. Returns the path it now has.
    @discardableResult
    public func restore(_ item: TrashItem) throws -> String {
        let source = try resolve(item.path)
        guard FileManager.default.fileExists(atPath: source.path) else {
            throw FileStoreError.unreadable(item.path)
        }
        let targetPath = try freeRestorePath(for: item.originalPath)
        let target = try resolve(targetPath)
        try FileManager.default.createDirectory(at: target.deletingLastPathComponent(),
                                                withIntermediateDirectories: true)
        try FileManager.default.moveItem(at: source, to: target)
        return targetPath
    }

    /// Removes everything in the trash for good.
    public func emptyTrash() throws {
        let root = try resolve(Self.trashFolder)
        guard FileManager.default.fileExists(atPath: root.path) else { return }
        try FileManager.default.removeItem(at: root)
    }

    private func freeTrashPath(for path: String) throws -> String {
        var candidate = Self.trashFolder + "/" + path
        var counter = 2
        while FileManager.default.fileExists(atPath: try resolve(candidate).path) {
            candidate = Self.trashFolder + "/" + numbered(path, counter: counter)
            counter += 1
        }
        return candidate
    }

    private func freeRestorePath(for path: String) throws -> String {
        var candidate = path
        var counter = 2
        while FileManager.default.fileExists(atPath: try resolve(candidate).path) {
            candidate = numbered(path, counter: counter)
            counter += 1
        }
        return candidate
    }

    private func numbered(_ path: String, counter: Int) -> String {
        let folder = (path as NSString).deletingLastPathComponent
        let name = (path as NSString).lastPathComponent
        let ext = (name as NSString).pathExtension
        let stem = (name as NSString).deletingPathExtension
        let newName = ext.isEmpty ? "\(stem) \(counter)" : "\(stem) \(counter).\(ext)"
        return folder.isEmpty ? newName : folder + "/" + newName
    }

    public func ensureFolder(path: String) throws {
        let url = try resolve(path)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    }

    // MARK: - Attachments

    /// Writes image/attachment bytes into `folder` (default `attachments/`)
    /// and returns the vault-relative path to embed. The name is generated and
    /// de-duplicated, so two pastes in the same second cannot collide.
    @discardableResult
    public func storeAttachment(data: Data,
                                originalName: String?,
                                fileExtension: String,
                                folder: String = Attachments.defaultFolder,
                                date: Date = Date(),
                                timeZone: TimeZone = .current) throws -> String {
        let folderURL = try resolve(folder)
        try FileManager.default.createDirectory(at: folderURL, withIntermediateDirectories: true)

        let existing = Set(
            (try? FileManager.default.contentsOfDirectory(atPath: folderURL.path))?
                .map { $0.lowercased() } ?? []
        )
        let name = Attachments.fileName(originalName: originalName,
                                        fileExtension: fileExtension,
                                        date: date,
                                        timeZone: timeZone,
                                        existing: existing)
        let url = folderURL.appendingPathComponent(name)
        try data.write(to: url, options: .atomic)
        return Attachments.vaultPath(folder: folder, fileName: name)
    }

    /// Removes an attachment (used when an image is deleted from a note).
    public func deleteAttachment(path: String) throws {
        let url = try resolve(path)
        guard FileManager.default.fileExists(atPath: url.path) else { return }
        try FileManager.default.removeItem(at: url)
    }

    // MARK: - Path safety

    private func resolve(_ path: String) throws -> URL {
        let normalized = VaultPath.normalize(path)
        guard !normalized.hasPrefix(".."), !normalized.isEmpty else {
            throw FileStoreError.outsideVault(path)
        }
        let url = vault.url(for: normalized).standardizedFileURL
        let root = vault.rootURL.standardizedFileURL.path
        guard url.path == root || url.path.hasPrefix(root.hasSuffix("/") ? root : root + "/") else {
            throw FileStoreError.outsideVault(path)
        }
        return url
    }
}
