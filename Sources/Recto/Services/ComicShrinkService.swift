import Foundation
import CRectoCbzShrink
import RectoCore

/// Outcome of running the Blood CBZ shrinker on one staged file.
enum ComicShrinkOutcome: Equatable, Sendable {
    /// The destination holds a smaller rewrite of the archive.
    case shrunk(originalBytes: Int64, shrunkBytes: Int64)
    /// Nothing got smaller, so the destination holds the unchanged input.
    case keptOriginal(bytes: Int64)
    /// The shrinker refused the file; the caller should keep the import as-is.
    case failed(Int32)
}

/// Thin Swift bridge to the Blood `cbz_shrink` static library.
///
/// The heavy lifting (decoding pages, optional downscaling, JPEG/PNG
/// re-encoding, ZIP rewriting) happens in Blood (`Blood/CbzShrink`). This
/// wrapper only marshals paths and maps the C status code.
enum ComicShrinkService {
    static func shrink(
        from sourceURL: URL,
        to destinationURL: URL,
        maxLongEdge: UInt32 = ComicShrinkPolicy.maxLongEdge,
        jpegQuality: UInt32 = ComicShrinkPolicy.jpegQuality,
        targetBytes: UInt64 = ComicShrinkPolicy.targetBytes
    ) -> ComicShrinkOutcome {
        let originalBytes = fileSize(at: sourceURL)
        let status = sourceURL.path.withCString { sourcePath in
            destinationURL.path.withCString { destinationPath in
                recto_cbz_shrink_path(
                    sourcePath,
                    destinationPath,
                    maxLongEdge,
                    jpegQuality,
                    targetBytes
                )
            }
        }
        let resultBytes = fileSize(at: destinationURL)
        switch status {
        case 0:
            return .shrunk(originalBytes: originalBytes, shrunkBytes: resultBytes)
        case 1:
            return .keptOriginal(bytes: resultBytes)
        default:
            return .failed(status)
        }
    }

    private static func fileSize(at url: URL) -> Int64 {
        let attributes = try? FileManager.default.attributesOfItem(atPath: url.path)
        return (attributes?[.size] as? NSNumber)?.int64Value ?? 0
    }
}
