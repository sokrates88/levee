import Foundation

/// A folder the user granted access to.
///
/// On iOS a folder chosen in `UIDocumentPickerViewController` is only readable
/// while its security scope is open, and the URL itself is not durable — only
/// a bookmark is. Absolute paths are never stored (an app update moves the
/// container and every stored path dies), which is why `BookmarkStore` keeps
/// bookmark data and resolves it into a fresh `VaultHandle` at launch.
public final class VaultHandle {
    public let rootURL: URL
    private var accessCount = 0

    public init(url: URL) {
        self.rootURL = url.standardizedFileURL
    }

    public var displayName: String {
        rootURL.lastPathComponent.isEmpty ? rootURL.path : rootURL.lastPathComponent
    }

    /// Returns false when the scope could not be opened, which in practice
    /// means the folder was deleted, moved, or the bookmark is stale.
    @discardableResult
    public func beginAccess() -> Bool {
        if accessCount == 0 {
            guard rootURL.startAccessingSecurityScopedResource() else { return false }
        }
        accessCount += 1
        return true
    }

    public func endAccess() {
        guard accessCount > 0 else { return }
        accessCount -= 1
        if accessCount == 0 {
            rootURL.stopAccessingSecurityScopedResource()
        }
    }

    /// Absolute URL for a vault-relative path.
    public func url(for path: String) -> URL {
        rootURL.appendingPathComponent(VaultPath.normalize(path))
    }

    /// Vault-relative path for an absolute URL, or nil when the URL is not
    /// inside the vault (a symlink pointing out, or another provider).
    public func relativePath(for url: URL) -> String? {
        let root = rootURL.standardizedFileURL.path
        let target = url.standardizedFileURL.path
        guard target.hasPrefix(root) else { return nil }
        var relative = String(target.dropFirst(root.count))
        while relative.hasPrefix("/") { relative.removeFirst() }
        return relative.isEmpty ? nil : relative
    }
}

/// Bookmark persistence for the last opened vault.
public final class BookmarkStore {
    public enum StoreError: Error, Equatable {
        case bookmarkCreationFailed(String)
        case unresolved(String)
        case staleAndUnrefreshable
    }

    private let defaults: UserDefaults
    private let key: String

    public init(defaults: UserDefaults = .standard, key: String = "vault.bookmark") {
        self.defaults = defaults
        self.key = key
    }

    public var hasStoredVault: Bool {
        defaults.data(forKey: key) != nil
    }

    public func clear() {
        defaults.removeObject(forKey: key)
    }

    /// Saves the bookmark for `url`. Security-scoped bookmarks need the URL to
    /// come from the document picker; a plain folder (app container, tests)
    /// falls back to a minimal bookmark so the same code path works.
    public func save(_ url: URL) throws {
        let data = try makeBookmark(for: url)
        defaults.set(data, forKey: key)
    }

    private func makeBookmark(for url: URL) throws -> Data {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }

        // iOS bookmarks taken from a document-picker URL are security scoped
        // implicitly; `.withSecurityScope` is macOS-only and does not exist in
        // the iOS SDK. macOS needs it explicitly for the same guarantee.
        #if os(macOS)
        if scoped {
            do {
                return try url.bookmarkData(options: [.withSecurityScope],
                                            includingResourceValuesForKeys: nil,
                                            relativeTo: nil)
            } catch {
                // Fall through: a container folder is not scope-managed.
            }
        }
        #endif

        do {
            return try url.bookmarkData(options: [.minimalBookmark],
                                        includingResourceValuesForKeys: nil,
                                        relativeTo: nil)
        } catch {
            throw StoreError.bookmarkCreationFailed(error.localizedDescription)
        }
    }

    /// Resolves the stored bookmark. A stale bookmark (the folder moved) is
    /// rewritten in place and the new URL returned, so the next launch is
    /// clean without asking the user again.
    public func load() throws -> URL? {
        guard let data = defaults.data(forKey: key) else { return nil }
        var isStale = false
        var resolved: URL?

        #if os(macOS)
        resolved = try? URL(resolvingBookmarkData: data,
                            options: [.withSecurityScope],
                            relativeTo: nil,
                            bookmarkDataIsStale: &isStale)
        #endif

        if resolved == nil {
            do {
                resolved = try URL(resolvingBookmarkData: data,
                                   options: [],
                                   relativeTo: nil,
                                   bookmarkDataIsStale: &isStale)
            } catch {
                throw StoreError.unresolved(error.localizedDescription)
            }
        }

        guard let url = resolved else {
            throw StoreError.unresolved("bookmark resolved to no URL")
        }
        if isStale {
            do {
                try save(url)
            } catch {
                throw StoreError.staleAndUnrefreshable
            }
        }
        return url
    }
}
