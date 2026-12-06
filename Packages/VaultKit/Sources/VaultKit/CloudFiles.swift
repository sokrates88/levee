import Foundation

/// iCloud Drive support.
///
/// A vault in iCloud Drive is not just "a folder with files". Two things are
/// different and both break a naive implementation:
///
///  1. **Undownloaded files are placeholders.** An evicted note is named
///     `.<name>.md.icloud` on disk. `contentsOfDirectory(options: .skipsHiddenFiles)`
///     hides it, so the note silently disappears from the list.
///  2. **Files can be mid-sync.** Reading or writing without coordinating with
///     iCloud can return a partial file or fail; `NSFileCoordinator` is the
///     documented way to make the system materialise and hand over the file.
///
/// This file is deliberately small and dependency-free so the behaviour can be
/// unit-tested with ordinary local folders, and the iCloud-specific parts stay
/// verifiable by inspection.
public enum CloudFiles {

    public static let placeholderSuffix = ".icloud"

    /// `.Note.md.icloud` → `Note.md`. Returns nil for a normal file name.
    public static func realName(forPlaceholder name: String) -> String? {
        guard name.hasPrefix("."), name.hasSuffix(placeholderSuffix) else { return nil }
        var inner = String(name.dropFirst())              // "Note.md.icloud"
        inner = String(inner.dropLast(placeholderSuffix.count)) // "Note.md"
        guard !inner.isEmpty, !inner.hasPrefix(".") else { return nil }
        return inner
    }

    public static func isPlaceholder(_ name: String) -> Bool {
        realName(forPlaceholder: name) != nil
    }

    /// True for files managed by iCloud Drive (or another FileProvider that
    /// reports a ubiquitous status).
    public static func isUbiquitous(_ url: URL) -> Bool {
        let values = try? url.resourceValues(forKeys: [.isUbiquitousItemKey])
        return values?.isUbiquitousItem ?? false
    }

    /// True when the file's bytes are present locally.
    public static func isDownloaded(_ url: URL) -> Bool {
        let values = try? url.resourceValues(forKeys: [.ubiquitousItemDownloadingStatusKey])
        guard let status = values?.ubiquitousItemDownloadingStatus else { return true }
        return status == .current || status == .downloaded
    }

    /// Asks iCloud for the bytes and waits until they are local (bounded).
    /// Returns false on timeout, but never throws: a read attempt afterwards
    /// still gives the caller a chance to succeed on a slow connection.
    @discardableResult
    public static func ensureDownloaded(_ url: URL, timeout: TimeInterval = 15) -> Bool {
        guard isUbiquitous(url), !isDownloaded(url) else { return true }
        try? FileManager.default.startDownloadingUbiquitousItem(at: url)

        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            if isDownloaded(url) { return true }
            Thread.sleep(forTimeInterval: 0.1)
        }
        return isDownloaded(url)
    }

    /// Coordinated read: iCloud hands over a consistent snapshot, and a
    /// placeholder is materialised as a side effect.
    public static func coordinatedRead(_ url: URL) throws -> Data {
        var coordinationError: NSError?
        var result: Result<Data, Error>?
        let coordinator = NSFileCoordinator(filePresenter: nil)
        coordinator.coordinate(readingItemAt: url, options: [], error: &coordinationError) { readURL in
            result = Result { try Data(contentsOf: readURL) }
        }
        if let coordinationError { throw coordinationError }
        guard let result else { throw CocoaError(.fileReadUnknown) }
        return try result.get()
    }

    /// Coordinated write. `.forReplacing` is the option iCloud expects when
    /// overwriting an existing document.
    public static func coordinatedWrite(_ data: Data, to url: URL) throws {
        var coordinationError: NSError?
        var writeError: Error?
        let coordinator = NSFileCoordinator(filePresenter: nil)
        let options: NSFileCoordinator.WritingOptions =
            FileManager.default.fileExists(atPath: url.path) ? .forReplacing : []
        coordinator.coordinate(writingItemAt: url, options: options, error: &coordinationError) { writeURL in
            do {
                try data.write(to: writeURL, options: .atomic)
            } catch {
                writeError = error
            }
        }
        if let coordinationError { throw coordinationError }
        if let writeError { throw writeError }
    }
}
