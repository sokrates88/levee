import Foundation

/// Vault-relative path handling.
///
/// Everything in the app talks in vault-relative POSIX paths ("daily/2026-12-06.md").
/// Absolute URLs only exist at the edges (document picker, file coordination,
/// image loading), which is what keeps the model testable and portable.
public enum VaultPath {

    /// Collapses `.`/`..`, unifies separators, drops duplicate slashes.
    public static func normalize(_ path: String) -> String {
        let unified = path.replacingOccurrences(of: "\\", with: "/")
        let isAbsolute = unified.hasPrefix("/")
        var stack: [String] = []
        for segment in unified.split(separator: "/", omittingEmptySubsequences: true) {
            switch segment {
            case ".":
                continue
            case "..":
                if let last = stack.last, last != ".." {
                    stack.removeLast()
                } else if !isAbsolute {
                    stack.append("..")
                }
            default:
                stack.append(String(segment))
            }
        }
        let joined = stack.joined(separator: "/")
        return isAbsolute ? "/" + joined : joined
    }

    /// Percent-decoding plus the `<path with spaces>` form Markdown allows.
    public static func decode(_ raw: String) -> String {
        var value = raw.trimmingCharacters(in: .whitespaces)
        if value.hasPrefix("<"), value.hasSuffix(">"), value.count >= 2 {
            value = String(value.dropFirst().dropLast())
        }
        if let hash = value.firstIndex(of: "#") {
            value = String(value[..<hash])
        }
        return value.removingPercentEncoding ?? value
    }

    /// Resolves a link written inside `notePath` to a vault-relative path.
    /// Absolute-looking references are returned normalized but not rebased —
    /// Obsidian treats a leading `/` as vault-root, which is what we do too.
    public static func resolve(_ reference: String, relativeTo notePath: String) -> String {
        let decoded = decode(reference)
        if decoded.hasPrefix("/") {
            return normalize(String(decoded.dropFirst()))
        }
        let folder = (notePath as NSString).deletingLastPathComponent
        return normalize(folder.isEmpty ? decoded : folder + "/" + decoded)
    }

    /// The path to write into Markdown when linking from `notePath` to
    /// `target` — relative, never absolute, so the vault stays portable.
    /// `style == .fileNameOnly` reproduces Obsidian's "shortest path when
    /// possible" setting for attachments.
    public enum LinkStyle {
        case relativeToNote
        case vaultRoot
        case fileNameOnly
    }

    public static func link(from notePath: String, to target: String, style: LinkStyle = .relativeToNote) -> String {
        let normalizedTarget = normalize(target)
        switch style {
        case .vaultRoot:
            return normalizedTarget
        case .fileNameOnly:
            return (normalizedTarget as NSString).lastPathComponent
        case .relativeToNote:
            let from = normalize((notePath as NSString).deletingLastPathComponent)
            if from.isEmpty || from == "." { return normalizedTarget }
            let fromParts = from.split(separator: "/").map(String.init)
            let toParts = normalizedTarget.split(separator: "/").map(String.init)

            var common = 0
            while common < fromParts.count, common < toParts.count, fromParts[common] == toParts[common] {
                common += 1
            }
            let up = Array(repeating: "..", count: fromParts.count - common)
            let down = Array(toParts.dropFirst(common))
            let result = (up + down).joined(separator: "/")
            return result.isEmpty ? (toParts.last ?? normalizedTarget) : result
        }
    }

    public static func fileExtension(_ path: String) -> String {
        (path as NSString).pathExtension.lowercased()
    }

    public static func isMarkdown(_ path: String) -> Bool {
        ["md", "markdown", "mdown", "mkd"].contains(fileExtension(path))
    }

    public static func isImage(_ path: String) -> Bool {
        ["png", "jpg", "jpeg", "gif", "webp", "heic", "heif", "svg", "bmp", "tiff", "avif"]
            .contains(fileExtension(path))
    }
}
