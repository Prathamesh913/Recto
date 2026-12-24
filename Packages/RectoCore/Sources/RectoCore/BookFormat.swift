import Foundation

/// Supported local publication formats. The format is carried by the stored
/// file path (`book.epub` or `book.cbz`), so existing libraries and backups
/// stay compatible without a database migration.
public enum BookFormat: String, Codable, CaseIterable, Hashable, Sendable {
    case epub
    case cbz

    public var fileExtension: String { rawValue }
    public var label: String { rawValue.uppercased() }
    public var standardBookFileName: String { "book.\(fileExtension)" }

    /// Whether the format flows and respects reading typography/annotations.
    public var supportsReflowableText: Bool { self == .epub }
    public var supportsTextAnnotations: Bool { self == .epub }

    /// Bitmap extensions Readium's comic parser treats as pages.
    public static let comicPageExtensions: Set<String> = [
        "avif", "bmp", "dib", "gif", "jif", "jfi", "jfif",
        "jpg", "jpeg", "jxl", "png", "tif", "tiff", "webp",
    ]

    public static func isComicPageExtension(_ fileExtension: String) -> Bool {
        comicPageExtensions.contains(fileExtension.lowercased())
    }

    public static func from(fileExtension: String) -> BookFormat? {
        let cleaned = fileExtension
            .trimmingCharacters(in: CharacterSet(charactersIn: "."))
            .lowercased()
        return BookFormat(rawValue: cleaned)
    }

    public static func detect(fromPath path: String) -> BookFormat {
        from(fileExtension: (path as NSString).pathExtension) ?? .epub
    }
}
