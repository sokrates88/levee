import Foundation

/// Attachment (image) naming and the Markdown/`![[…]]` forms we write.
///
/// Files go to `attachments/` in the vault root by default, exactly as the
/// spec decided, so an Obsidian vault keeps working without configuration.
public enum Attachments {

    public static let defaultFolder = "attachments"

    /// `20261206-101500-foto.png`, with `-2`, `-3` … on collision.
    /// `existing` are file names already present in the target folder.
    public static func fileName(originalName: String?,
                                fileExtension rawExtension: String,
                                date: Date,
                                timeZone: TimeZone = .current,
                                existing: Set<String> = []) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = timeZone
        formatter.dateFormat = "yyyyMMdd-HHmmss"
        let stamp = formatter.string(from: date)

        let ext = sanitizedExtension(rawExtension)
        let slug = originalName.map { self.slug($0) } ?? "image"
        let base = "\(stamp)-\(slug.isEmpty ? "image" : slug)"

        var candidate = "\(base).\(ext)"
        var counter = 2
        while existing.contains(candidate.lowercased()) {
            candidate = "\(base)-\(counter).\(ext)"
            counter += 1
        }
        return candidate
    }

    public static func sanitizedExtension(_ raw: String) -> String {
        let cleaned = raw.lowercased().filter { $0.isLetter || $0.isNumber }
        if cleaned == "jpeg" { return "jpg" }
        return cleaned.isEmpty ? "png" : cleaned
    }

    /// Lowercase ASCII-folded slug: "Mein Foto (1).PNG" → "mein-foto-1".
    public static func slug(_ input: String) -> String {
        let base = (input as NSString).deletingPathExtension
        let folded = base.folding(options: [.diacriticInsensitive, .widthInsensitive], locale: Locale(identifier: "en_US_POSIX"))
        var out = ""
        var lastWasDash = false
        for scalar in folded.lowercased().unicodeScalars {
            let isAlphaNum = CharacterSet.alphanumerics.contains(scalar) && scalar.isASCII
            if isAlphaNum {
                out.unicodeScalars.append(scalar)
                lastWasDash = false
            } else if !lastWasDash, !out.isEmpty {
                out.append("-")
                lastWasDash = true
            }
        }
        while out.hasSuffix("-") { out.removeLast() }
        return out
    }

    /// Vault-relative path for a new attachment.
    public static func vaultPath(folder: String = defaultFolder, fileName: String) -> String {
        let base = folder.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        return base.isEmpty ? fileName : VaultPath.normalize("\(base)/\(fileName)")
    }

    // MARK: - Markdown forms

    /// `![[attachments/x.png]]` or with a width: `![[attachments/x.png|300]]`.
    public static func obsidianEmbed(path: String, width: Int? = nil) -> String {
        if let width, width > 0 {
            return "![[\(path)|\(width)]]"
        }
        return "![[\(path)]]"
    }

    /// `![alt](path)` with `%20` encoding and angle brackets for spaces,
    /// matching what Obsidian itself writes.
    public static func markdownImage(alt: String, path: String) -> String {
        let label = alt.replacingOccurrences(of: "]", with: "\\]")
        let url: String
        if path.contains(" ") {
            url = "<" + path + ">"
        } else {
            url = path
        }
        return "![\(label)](\(url))"
    }

    /// Width already present on an embed, e.g. `x.png|300`.
    public static func width(fromEmbedPath path: String) -> Int? {
        guard let pipe = path.lastIndex(of: "|") else { return nil }
        return Int(path[path.index(after: pipe)...])
    }
}
