import UIKit

/// Turns whatever an image arrives as (pasteboard, drop, photo picker) into
/// bytes with a sensible file extension.
enum ImageIngest {

    /// Detects the real format from the bytes; providers lie about extensions.
    static func fileExtension(for data: Data) -> String {
        let bytes = [UInt8](data.prefix(12))
        if bytes.count >= 8, bytes[0] == 0x89, bytes[1] == 0x50, bytes[2] == 0x4E, bytes[3] == 0x47 {
            return "png"
        }
        if bytes.count >= 3, bytes[0] == 0xFF, bytes[1] == 0xD8, bytes[2] == 0xFF {
            return "jpg"
        }
        if bytes.count >= 4, bytes[0] == 0x47, bytes[1] == 0x49, bytes[2] == 0x46 {
            return "gif"
        }
        if bytes.count >= 12, bytes[4] == 0x66, bytes[5] == 0x74, bytes[6] == 0x79, bytes[7] == 0x70 {
            // ISO-BMFF: "heic"/"heix"/"mif1" all mean HEIF.
            let brand = String(bytes: bytes[8..<12], encoding: .ascii) ?? ""
            return brand.contains("avif") ? "avif" : "heic"
        }
        return "png"
    }

    /// Image bytes currently on the pasteboard, with the name the source app
    /// attached if there is one.
    static func imageFromPasteboard() -> (data: Data, name: String?)? {
        let pasteboard = UIPasteboard.general
        if let data = pasteboard.data(forPasteboardType: "public.png") {
            return (data, pasteboard.string ?? nil)
        }
        if let data = pasteboard.data(forPasteboardType: "public.jpeg") {
            return (data, pasteboard.string ?? nil)
        }
        guard let image = pasteboard.image, let data = image.pngData() else { return nil }
        return (data, nil)
    }

    /// Loads image bytes from a dropped `NSItemProvider`.
    static func load(from provider: NSItemProvider, completion: @escaping (Data?) -> Void) {
        if provider.hasItemConformingToTypeIdentifier("public.image"),
           provider.registeredTypeIdentifiers.contains("public.png") {
            provider.loadDataRepresentation(forTypeIdentifier: "public.png") { data, _ in
                DispatchQueue.main.async { completion(data) }
            }
            return
        }
        provider.loadDataRepresentation(forTypeIdentifier: "public.image") { data, _ in
            DispatchQueue.main.async {
                if let data {
                    completion(data)
                } else {
                    provider.loadObject(ofClass: UIImage.self) { object, _ in
                        let data = (object as? UIImage)?.pngData()
                        DispatchQueue.main.async { completion(data) }
                    }
                }
            }
        }
    }
}
