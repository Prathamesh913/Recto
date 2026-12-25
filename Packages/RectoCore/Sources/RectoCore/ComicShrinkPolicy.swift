import Foundation

/// Defaults for shrinking CBZ comics on import.
///
/// The image decoding, resizing, re-encoding and ZIP rewriting run in the
/// Blood `cbz_shrink` package (`Blood/CbzShrink`). These values are passed
/// across the C entry point so every page stays visually sharp while large
/// archives get much smaller.
public enum ComicShrinkPolicy {
    /// Longest edge kept for a page after optional downscaling. 2560 px
    /// matches the native long edge of current iPhones and stays sharp on iPad.
    public static let maxLongEdge: UInt32 = 2560
    /// JPEG quality (IJG scale, 4:2:0 chroma) for re-encoded pages.
    public static let jpegQuality: UInt32 = 85
    /// Byte budget the shrunk CBZ tries not to exceed (15 MB).
    public static let targetBytes: UInt64 = 15_000_000
}
