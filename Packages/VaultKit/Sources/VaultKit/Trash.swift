import Foundation

/// A note that was deleted and can still be brought back.
public struct TrashItem: Equatable, Identifiable {
    /// Where the file sits now, relative to the vault (`.trash/<original path>`).
    public let path: String
    /// Where it came from, and where restoring puts it back.
    public let originalPath: String
    public let deletedAt: Date?

    public var id: String { path }

    /// The file name without its extension, for the list.
    public var title: String {
        let name = (originalPath as NSString).lastPathComponent
        return name.lowercased().hasSuffix(".md") ? String(name.dropLast(3)) : name
    }

    public init(path: String, originalPath: String, deletedAt: Date?) {
        self.path = path
        self.originalPath = originalPath
        self.deletedAt = deletedAt
    }
}
