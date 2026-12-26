import SwiftUI
import UIKit
import ImageIO
import RectoCore

// MARK: - Cover thumbnail cache

@MainActor
final class CoverImageCache {
    static let shared = CoverImageCache()
    private let cache = NSCache<NSString, UIImage>()
    private let colorCache = NSCache<NSString, UIColor>()

    private init() {
        cache.countLimit = 240
        colorCache.countLimit = 240
    }

    /// Extracts and caches a muted dominant color from the cover image for the
    /// subtle ambient glow behind the Library Reel. Returns `nil` when the
    /// cover is essentially monochrome gray/black/white.
    func dominantColor(for url: URL) -> Color? {
        let key = url.path as NSString
        if let cached = colorCache.object(forKey: key) {
            return cached.cgColor.alpha == 0 ? nil : Color(uiColor: cached)
        }
        guard let image = thumbnail(for: url, maxPixel: 120), let cgImage = image.cgImage else {
            return nil
        }
        guard let sampled = Self.extractDominantUIColor(from: cgImage) else {
            colorCache.setObject(UIColor.clear, forKey: key)
            return nil
        }
        colorCache.setObject(sampled, forKey: key)
        return Color(uiColor: sampled)
    }

    private nonisolated static func extractDominantUIColor(from cgImage: CGImage) -> UIColor? {
        let width = 16
        let height = 16
        var pixels = [UInt8](repeating: 0, count: width * height * 4)
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        guard let context = CGContext(
            data: &pixels,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: width * 4,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return nil }
        context.draw(cgImage, in: CGRect(x: 0, y: 0, width: width, height: height))

        var weightedR: Double = 0
        var weightedG: Double = 0
        var weightedB: Double = 0
        var totalWeight: Double = 0

        for i in stride(from: 0, to: pixels.count, by: 4) {
            let a = Double(pixels[i + 3]) / 255
            guard a > 0.5 else { continue }
            let r = Double(pixels[i]) / 255
            let g = Double(pixels[i + 1]) / 255
            let b = Double(pixels[i + 2]) / 255
            let maxC = max(r, max(g, b))
            let minC = min(r, min(g, b))
            let saturation = maxC > 0 ? (maxC - minC) / maxC : 0
            // Ignore clipped near-black / near-white borders so the glow picks
            // up the actual cover ink rather than paper margins.
            guard maxC > 0.14 && minC < 0.90 else { continue }
            let weight = 0.25 + saturation * 2.2
            weightedR += r * weight
            weightedG += g * weight
            weightedB += b * weight
            totalWeight += weight
        }

        guard totalWeight > 0.01 else { return nil }
        let avgR = weightedR / totalWeight
        let avgG = weightedG / totalWeight
        let avgB = weightedB / totalWeight
        let maxC = max(avgR, max(avgG, avgB))
        let minC = min(avgR, min(avgG, avgB))
        let avgSat = maxC > 0 ? (maxC - minC) / maxC : 0
        guard avgSat > 0.08 else { return nil }
        return UIColor(red: avgR, green: avgG, blue: avgB, alpha: 1)
    }

    func thumbnail(for url: URL, maxPixel: Int = 900) -> UIImage? {
        let key = Self.cacheKey(for: url, maxPixel: maxPixel) as NSString
        if let cached = cache.object(forKey: key) {
            return cached
        }
        guard let image = Self.decodeThumbnail(from: url, maxPixel: maxPixel) else { return nil }
        cache.setObject(image, forKey: key)
        return image
    }

    /// Decodes book covers off the main thread before a dice roll so the
    /// scrubber preview card never stalls on synchronous image loading.
    func prewarm(urls: [URL], maxPixel: Int = 900) async {
        let uniqueURLs = Set(urls)
        let missing = uniqueURLs.filter {
            cache.object(forKey: Self.cacheKey(for: $0, maxPixel: maxPixel) as NSString) == nil
        }
        guard !missing.isEmpty else { return }
        let urlsToDecode = Array(missing)
        let decoded: [(String, UIImage)] = await Task.detached(priority: .userInitiated) {
            urlsToDecode.compactMap { url in
                guard let image = Self.decodeThumbnail(from: url, maxPixel: maxPixel) else { return nil }
                return (Self.cacheKey(for: url, maxPixel: maxPixel), image)
            }
        }.value
        for (key, image) in decoded {
            cache.setObject(image, forKey: key as NSString)
        }
    }

    private nonisolated static func cacheKey(for url: URL, maxPixel: Int) -> String {
        "\(url.path)|\(maxPixel)"
    }

    private nonisolated static func decodeThumbnail(from url: URL, maxPixel: Int) -> UIImage? {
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
            return UIImage(contentsOfFile: url.path)
        }
        return UIImage(cgImage: cgImage)
    }

    func invalidate() {
        cache.removeAllObjects()
        colorCache.removeAllObjects()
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
            .overlay(alignment: .trailing) {
                if proxy.size.width >= 100 {
                    PageEdgeStrip()
                }
            }
            .overlay(alignment: .bottom) {
                if showsProgress {
                    CoverProgressHairline(progress: progress)
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .strokeBorder(
                        Color.dynamic(
                            light: UIColor.black.withAlphaComponent(0.09),
                            dark: UIColor.white.withAlphaComponent(0.14)
                        ),
                        lineWidth: 0.5
                    )
            )
        }
        .aspectRatio(RectoLayout.coverAspectRatio, contentMode: .fit)
        .clipped()
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityLabel)
    }

    static func fallbackGlowColor(for book: Book) -> Color {
        let palette = RectoCoverPalettes.palette(for: FallbackCoverArt.paletteIndex(for: book.contentHash))
        return palette.backgroundColor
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
                colors: [Color.black.opacity(0.20), Color.black.opacity(0.04), Color.clear],
                startPoint: .leading,
                endPoint: .trailing
            )
            .frame(width: 9)

            Rectangle()
                .fill(Color.white.opacity(0.24))
                .frame(width: 1)
                .offset(x: 5)

            Rectangle()
                .fill(Color.black.opacity(0.16))
                .frame(width: 0.75)
                .offset(x: 6)
        }
        .frame(maxHeight: .infinity, alignment: .leading)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

private struct PageEdgeStrip: View {
    var body: some View {
        LinearGradient(
            colors: [
                Color.clear,
                Color(hex: "#EDE7DB", alpha: 0.16),
                Color(hex: "#F4EFE6", alpha: 0.30),
            ],
            startPoint: .leading,
            endPoint: .trailing
        )
        .frame(width: 3)
        .frame(maxHeight: .infinity)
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

    static func paletteIndex(for contentHash: String) -> Int {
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
        let inset = 8 * scale
        return ZStack(alignment: .topLeading) {
            palette.backgroundColor
            LinearGradient(
                colors: [
                    Color.white.opacity(0.08),
                    Color.clear,
                    Color.black.opacity(0.18),
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
            RoundedRectangle(cornerRadius: 2, style: .continuous)
                .strokeBorder(palette.ruleColor.opacity(0.45), lineWidth: 0.75)
                .padding(inset)
            VStack(alignment: .leading, spacing: 0) {
                Text(book.title)
                    .font(RectoType.serif(max(9, 13.5 * scale), weight: .semibold))
                    .foregroundStyle(palette.foregroundColor)
                    .lineLimit(5)
                    .minimumScaleFactor(0.72)
                    .multilineTextAlignment(.leading)
                Spacer(minLength: 6)
                Rectangle()
                    .fill(palette.ruleColor.opacity(0.65))
                    .frame(width: min(28 * scale, width * 0.28), height: 1)
                    .padding(.bottom, 6 * scale)
                Text(book.authors)
                    .font(.system(size: max(6.5, 7.6 * scale), weight: .medium).smallCaps())
                    .tracking(0.5 * scale)
                    .foregroundStyle(palette.foregroundColor.opacity(0.84))
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
            }
            .padding(.horizontal, 14 * scale)
            .padding(.vertical, 15 * scale)
        }
    }
}
