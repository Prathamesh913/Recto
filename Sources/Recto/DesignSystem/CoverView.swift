import SwiftUI
import UIKit
import ImageIO
import RectoCore

// MARK: - Cover thumbnail cache

@MainActor
final class CoverImageCache {
    static let shared = CoverImageCache()
    private let cache = NSCache<NSString, UIImage>()

    private init() {
        cache.countLimit = 240
    }

    func thumbnail(for url: URL, maxPixel: Int = 900) -> UIImage? {
        let key = "\(url.path)|\(maxPixel)" as NSString
        if let cached = cache.object(forKey: key) {
            return cached
        }
        guard
            let source = CGImageSourceCreateWithURL(url as CFURL, nil)
        else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixel,
            kCGImageSourceShouldCacheImmediately: true,
        ]
        guard
            let cgImage = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
        else {
            let fallback = UIImage(contentsOfFile: url.path)
            if let fallback { cache.setObject(fallback, forKey: key) }
            return fallback
        }
        let image = UIImage(cgImage: cgImage)
        cache.setObject(image, forKey: key)
        return image
    }

    func invalidate() {
        cache.removeAllObjects()
    }
}

// MARK: - CoverView

struct CoverView: View {
    let book: Book
    let coverURL: URL?
    var progress: Double = 0

    private let cornerRadius = RectoRadius.cover

    private var showsProgress: Bool {
        progress > 0 && progress < 1
    }

    var body: some View {
        GeometryReader { proxy in
            ZStack {
                if let coverURL, let image = CoverImageCache.shared.thumbnail(for: coverURL) {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFill()
                } else {
                    FallbackCoverArt(book: book)
                }
            }
            .frame(width: proxy.size.width, height: proxy.size.height)
            .clipped()
            .overlay(alignment: .leading) {
                SpineCreaseOverlay()
            }
            .overlay(alignment: .bottom) {
                if showsProgress {
                    CoverProgressHairline(progress: progress)
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .strokeBorder(Color.primary.opacity(0.10), lineWidth: 0.5)
            )
        }
        .aspectRatio(RectoLayout.coverAspectRatio, contentMode: .fit)
        .clipped()
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityLabel)
    }

    private var accessibilityLabel: String {
        if progress > 0.001 {
            return "\(book.title), by \(book.authors), \(RectoFormatting.percent(progress)) read"
        }
        return "\(book.title), by \(book.authors)"
    }
}

private struct SpineCreaseOverlay: View {
    var body: some View {
        ZStack(alignment: .leading) {
            LinearGradient(
                colors: [Color.black.opacity(0.10), Color.clear],
                startPoint: .leading,
                endPoint: .trailing
            )
            .frame(width: 6)

            Rectangle()
                .fill(Color.white.opacity(0.22))
                .frame(width: 1)
                .offset(x: 4)
        }
        .frame(maxHeight: .infinity, alignment: .leading)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

private struct CoverProgressHairline: View {
    let progress: Double

    var body: some View {
        GeometryReader { proxy in
            let fraction = CGFloat(min(max(progress, 0), 1))
            ZStack(alignment: .leading) {
                Rectangle()
                    .fill(Color.primary.opacity(0.14))
                Rectangle()
                    .fill(RectoColors.accent)
                    .frame(width: max(2, proxy.size.width * fraction))
            }
        }
        .frame(height: 2)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

struct FallbackCoverArt: View {
    let book: Book

    private var palette: CoverPalette {
        RectoCoverPalettes.palette(for: Self.paletteIndex(for: book.contentHash))
    }

    private static func paletteIndex(for contentHash: String) -> Int {
        // FNV-1a: deterministic, stable across launches and platforms.
        var hash: UInt64 = 1_469_598_103_934_665_603
        for byte in contentHash.utf8 {
            hash ^= UInt64(byte)
            hash &*= 1_099_511_628_211
        }
        return Int(hash % UInt64(RectoCoverPalettes.all.count))
    }

    private var monogram: String {
        let words = book.title
            .split(whereSeparator: { !$0.isLetter && !$0.isNumber })
            .map(String.init)
        let initials = words.compactMap(\.first).prefix(2)
        if initials.isEmpty {
            return "R"
        }
        return String(initials).uppercased()
    }

    var body: some View {
        GeometryReader { proxy in
            let width = proxy.size.width
            if width < 60 {
                compactBody
            } else {
                standardBody(width: width)
            }
        }
        .accessibilityHidden(true)
    }

    private var compactBody: some View {
        ZStack {
            palette.backgroundColor
            Text(monogram)
                .font(RectoType.serif(17, weight: .semibold))
                .tracking(0.4)
                .foregroundStyle(palette.foregroundColor)
                .minimumScaleFactor(0.7)
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func standardBody(width: CGFloat) -> some View {
        let scale = max(width / 120, 0.8)
        return ZStack(alignment: .topLeading) {
            palette.backgroundColor
            VStack(alignment: .leading, spacing: 0) {
                Text(book.title)
                    .font(RectoType.serif(max(9, 13.5 * scale), weight: .semibold))
                    .foregroundStyle(palette.foregroundColor)
                    .lineLimit(5)
                    .minimumScaleFactor(0.72)
                    .multilineTextAlignment(.leading)
                Spacer(minLength: 5)
                Text(book.authors)
                    .font(.system(size: max(6.5, 7.6 * scale), weight: .medium).smallCaps())
                    .tracking(0.45 * scale)
                    .foregroundStyle(palette.foregroundColor.opacity(0.82))
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
            }
            .padding(.horizontal, 11 * scale)
            .padding(.vertical, 12 * scale)
        }
    }
}
