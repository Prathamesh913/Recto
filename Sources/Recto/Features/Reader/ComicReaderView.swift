import ImageIO
import SwiftUI
import UIKit
import ReadiumShared
import RectoCore

// MARK: - SwiftUI entry point

@MainActor
struct ComicReaderContainer: UIViewControllerRepresentable {
    let publication: Publication
    let pages: [ReadiumShared.Link]
    let settings: ComicReaderSettings
    let effectiveRTL: Bool
    let currentPage: Int
    let hudVisible: Bool
    let theme: ReadingThemeSpec
    let tapZoneMode: TapZoneMode
    let brightnessEdgeEnabled: Bool
    let onPageChange: (Int) -> Void
    let onToggleHUD: () -> Void
    let onInteraction: () -> Void
    let onBrightnessFeedback: (CGFloat?) -> Void
    let onTurnHandlerReady: ((@escaping @MainActor (Bool) -> Bool) -> Void)?

    func makeUIViewController(context: Context) -> ComicReaderViewController {
        let controller = ComicReaderViewController(
            publication: publication,
            pages: pages,
            settings: settings,
            effectiveRTL: effectiveRTL,
            initialPage: currentPage,
            hudVisible: hudVisible,
            theme: theme,
            tapZoneMode: tapZoneMode,
            brightnessEdgeEnabled: brightnessEdgeEnabled
        )
        configureCallbacks(on: controller)
        return controller
    }

    func updateUIViewController(_ controller: ComicReaderViewController, context: Context) {
        configureCallbacks(on: controller)
        controller.apply(
            publication: publication,
            pages: pages,
            settings: settings,
            effectiveRTL: effectiveRTL,
            currentPage: currentPage,
            hudVisible: hudVisible,
            theme: theme,
            tapZoneMode: tapZoneMode,
            brightnessEdgeEnabled: brightnessEdgeEnabled
        )
    }

    static func dismantleUIViewController(_ controller: ComicReaderViewController, coordinator: ()) {
        controller.teardown()
    }

    private func configureCallbacks(on controller: ComicReaderViewController) {
        controller.onPageChange = onPageChange
        controller.onToggleHUD = onToggleHUD
        controller.onInteraction = onInteraction
        controller.onBrightnessFeedback = onBrightnessFeedback
        onTurnHandlerReady? { [weak controller] forward in
            controller?.turnPage(forward: forward) ?? false
        }
    }
}

// MARK: - Comic settings sheet

struct ComicSettingsSheet: View {
    @Environment(\.dismiss) private var dismiss
    let model: ReaderViewModel

    var body: some View {
        VStack(spacing: 0) {
            SheetHeader(
                title: "Comic Settings",
                subtitle: model.book?.title,
                onClose: { dismiss() }
            )
            ScrollView {
                VStack(alignment: .leading, spacing: RectoSpacing.xl) {
                    modeSection
                    directionSection
                    displaySection
                    if model.comicSettings.mode == .page {
                        spreadSection
                    }
                    backgroundSection
                }
                .padding(.horizontal, RectoSpacing.lg)
                .padding(.top, RectoSpacing.xs)
                .padding(.bottom, RectoSpacing.xxl)
            }
        }
        .background(RectoColors.bgElevated.ignoresSafeArea())
        .presentationDetents([.medium])
        .presentationDragIndicator(.visible)
    }

    private func settingBinding<Value>(_ keyPath: WritableKeyPath<ComicReaderSettings, Value>) -> Binding<Value> {
        Binding(
            get: { model.comicSettings[keyPath: keyPath] },
            set: { newValue in
                var next = model.comicSettings
                next[keyPath: keyPath] = newValue
                model.setComicSettings(next)
            }
        )
    }

    private var modeSection: some View {
        VStack(alignment: .leading, spacing: RectoSpacing.xs) {
            SectionLabel(title: "Reading mode")
            Picker("Reading mode", selection: settingBinding(\.mode)) {
                Text(ComicReadingMode.page.label).tag(ComicReadingMode.page)
                Text(ComicReadingMode.webtoon.label).tag(ComicReadingMode.webtoon)
            }
            .pickerStyle(.segmented)
        }
    }

    private var directionSection: some View {
        VStack(alignment: .leading, spacing: RectoSpacing.xs) {
            SectionLabel(title: "Direction")
            Picker("Reading direction", selection: directionBinding) {
                Text("L → R").tag(false)
                Text("R → L").tag(true)
            }
            .pickerStyle(.segmented)
            HStack(spacing: RectoSpacing.xs) {
                Text(directionHint)
                    .font(.caption)
                    .foregroundStyle(RectoColors.textSecondary)
                Spacer(minLength: RectoSpacing.xs)
                if model.comicSettings.isRTLOverride != nil {
                    Button("Use Auto") {
                        var next = model.comicSettings
                        next.isRTLOverride = nil
                        model.setComicSettings(next)
                    }
                    .font(.caption.weight(.medium))
                    .foregroundStyle(RectoColors.accent)
                    .frame(minHeight: 32)
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private var directionBinding: Binding<Bool> {
        Binding(
            get: {
                model.comicSettings.isRTLOverride ?? model.comicDetectedIsRTL
            },
            set: { newValue in
                var next = model.comicSettings
                next.isRTLOverride = newValue == model.comicDetectedIsRTL ? nil : newValue
                model.setComicSettings(next)
            }
        )
    }

    private var directionHint: String {
        let auto = model.comicDetectedIsRTL ? "R → L" : "L → R"
        if model.comicSettings.isRTLOverride == nil {
            return "Auto · \(auto) from ComicInfo.xml"
        }
        return "Custom · Auto is \(auto)"
    }

    private var displaySection: some View {
        VStack(alignment: .leading, spacing: RectoSpacing.xs) {
            SectionLabel(title: "Page display")
            Toggle(isOn: settingBinding(\.trimMargins)) {
                Text("Trim white margins")
                    .font(.subheadline)
                    .foregroundStyle(RectoColors.textPrimary)
            }
            .tint(RectoColors.accent)
            .frame(minHeight: 44)
        }
    }

    private var spreadSection: some View {
        VStack(alignment: .leading, spacing: RectoSpacing.xs) {
            SectionLabel(title: "Spreads")
            Toggle(isOn: settingBinding(\.doublePageInLandscape)) {
                Text("Double-page spreads in landscape")
                    .font(.subheadline)
                    .foregroundStyle(RectoColors.textPrimary)
            }
            .tint(RectoColors.accent)
            .frame(minHeight: 44)
            if model.comicSettings.doublePageInLandscape {
                Toggle(isOn: settingBinding(\.offsetSpreadsByOne)) {
                    Text("Offset spreads by 1 page")
                        .font(.subheadline)
                        .foregroundStyle(RectoColors.textPrimary)
                }
                .tint(RectoColors.accent)
                .frame(minHeight: 44)
            }
        }
    }

    private var backgroundSection: some View {
        VStack(alignment: .leading, spacing: RectoSpacing.xs) {
            SectionLabel(title: "Background")
            HStack(spacing: RectoSpacing.xs) {
                ForEach(ComicBackgroundStyle.allCases) { style in
                    let selected = model.comicSettings.background == style
                    Button {
                        var next = model.comicSettings
                        next.background = style
                        model.setComicSettings(next)
                    } label: {
                        VStack(spacing: 6) {
                            RoundedRectangle(cornerRadius: 4, style: .continuous)
                                .fill(style.swatchColor(theme: model.themeSpec))
                                .frame(height: 30)
                                .overlay(
                                    RoundedRectangle(cornerRadius: 4, style: .continuous)
                                        .strokeBorder(Color.primary.opacity(0.15), lineWidth: 0.5)
                                )
                            Text(style.label)
                                .font(.caption.weight(selected ? .semibold : .regular))
                                .foregroundStyle(selected ? RectoColors.accent : RectoColors.textSecondary)
                        }
                        .padding(6)
                        .frame(maxWidth: .infinity, minHeight: 64)
                        .background(RectoColors.bgSubtle)
                        .clipShape(RoundedRectangle(cornerRadius: RectoRadius.chip, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: RectoRadius.chip, style: .continuous)
                                .strokeBorder(selected ? RectoColors.accent : Color.clear, lineWidth: 1.5)
                        )
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("\(style.label) background")
                    .accessibilityAddTraits(selected ? .isSelected : [])
                }
            }
        }
    }
}

extension ComicBackgroundStyle {
    func swatchColor(theme: ReadingThemeSpec) -> Color {
        switch self {
        case .black: return Color(hex: "#000000")
        case .theme: return theme.backgroundColor
        case .white: return Color(hex: "#FFFFFF")
        }
    }
}

// MARK: - Thumbnail scrubber

@MainActor
final class ComicThumbnailLoader {
    private let publication: Publication
    private let pages: [ReadiumShared.Link]
    private let cache = NSCache<NSNumber, UIImage>()
    private var tasks: [Int: LoadTask] = [:]

    private struct LoadTask {
        let id: UUID
        let task: Task<Void, Never>
    }

    init(publication: Publication, pages: [ReadiumShared.Link]) {
        self.publication = publication
        self.pages = pages
        cache.countLimit = 80
    }

    func matches(publication: Publication, pageCount: Int) -> Bool {
        self.publication === publication && self.pages.count == pageCount
    }

    func cachedThumbnail(at index: Int) -> UIImage? {
        guard pages.indices.contains(index) else { return nil }
        return cache.object(forKey: NSNumber(value: index))
    }

    func loadThumbnail(at index: Int) async -> UIImage? {
        guard pages.indices.contains(index) else { return nil }
        if let cached = cachedThumbnail(at: index) { return cached }
        if let existing = tasks[index] {
            await existing.task.value
            return cachedThumbnail(at: index)
        }
        guard let load = startLoad(at: index) else { return cachedThumbnail(at: index) }
        await load.task.value
        return cachedThumbnail(at: index)
    }

    func cancelAll() {
        for (_, load) in tasks {
            load.task.cancel()
        }
        tasks.removeAll()
    }

    @discardableResult
    private func startLoad(at index: Int) -> LoadTask? {
        guard pages.indices.contains(index) else { return nil }
        if cachedThumbnail(at: index) != nil { return nil }
        if let existing = tasks[index] { return existing }
        let id = UUID()
        let link = pages[index]
        let publication = self.publication
        let task = Task<Void, Never> { @MainActor [weak self] in
            guard let self else { return }
            defer {
                if self.tasks[index]?.id == id {
                    self.tasks[index] = nil
                }
            }
            guard !Task.isCancelled else { return }
            guard let resource = publication.get(link) else { return }
            let result = await resource.read()
            guard !Task.isCancelled else { return }
            guard case let .success(data) = result, !data.isEmpty else { return }
            let decoded = await Task.detached(priority: .utility) {
                Self.decodeThumbnail(from: data)
            }.value
            guard let decoded, !Task.isCancelled else { return }
            let cost = max(Int(decoded.size.width * decoded.size.height * 4), 1)
            self.cache.setObject(decoded, forKey: NSNumber(value: index), cost: cost)
        }
        let load = LoadTask(id: id, task: task)
        tasks[index] = load
        return load
    }

    nonisolated private static func decodeThumbnail(from data: Data) -> UIImage? {
        let maxPixelSize: CGFloat = 160
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixelSize,
        ]
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        guard let cgImage = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else { return nil }
        return UIImage(cgImage: cgImage, scale: 1, orientation: .up)
    }
}

@MainActor
struct ComicThumbnailStrip: View {
    let pages: [ReadiumShared.Link]
    let currentPage: Int
    let isRTL: Bool
    let theme: ReadingThemeSpec
    let onSelect: (Int) -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let loader: ComicThumbnailLoader

    init(
        loader: ComicThumbnailLoader,
        pages: [ReadiumShared.Link],
        currentPage: Int,
        isRTL: Bool,
        theme: ReadingThemeSpec,
        onSelect: @escaping (Int) -> Void
    ) {
        self.loader = loader
        self.pages = pages
        self.currentPage = currentPage
        self.isRTL = isRTL
        self.theme = theme
        self.onSelect = onSelect
    }

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(spacing: 6) {
                    ForEach(pages.indices, id: \.self) { index in
                        ComicThumbnailItem(
                            index: index,
                            total: pages.count,
                            isActive: index == currentPage,
                            loader: loader,
                            theme: theme
                        ) {
                            onSelect(index)
                        }
                        .id(index)
                    }
                }
                .padding(.horizontal, RectoSpacing.md)
                .frame(height: 62)
            }
            .environment(\.layoutDirection, isRTL ? .rightToLeft : .leftToRight)
            .frame(height: 62)
            .onAppear {
                DispatchQueue.main.async {
                    scrollToCurrent(proxy, target: currentPage, animated: false)
                }
            }
            .onChange(of: currentPage) { _, newValue in
                scrollToCurrent(proxy, target: newValue, animated: !reduceMotion)
            }
            .onDisappear {
                loader.cancelAll()
            }
        }
    }

    private func scrollToCurrent(_ proxy: ScrollViewProxy, target: Int, animated: Bool) {
        guard pages.indices.contains(target) else { return }
        if animated {
            withAnimation(.easeInOut(duration: 0.2)) {
                proxy.scrollTo(target, anchor: .center)
            }
        } else {
            proxy.scrollTo(target, anchor: .center)
        }
    }
}

@MainActor
private struct ComicThumbnailItem: View {
    let index: Int
    let total: Int
    let isActive: Bool
    let loader: ComicThumbnailLoader
    let theme: ReadingThemeSpec
    let onTap: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var image: UIImage?

    var body: some View {
        Button(action: onTap) {
            VStack(spacing: 2) {
                ZStack {
                    RoundedRectangle(cornerRadius: RectoRadius.cover, style: .continuous)
                        .fill(Color(hex: theme.bodyInkHex).opacity(0.08))
                    if let image {
                        Image(uiImage: image)
                            .resizable()
                            .scaledToFill()
                    }
                }
                .frame(width: 30, height: 44)
                .clipShape(RoundedRectangle(cornerRadius: RectoRadius.cover, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: RectoRadius.cover, style: .continuous)
                        .strokeBorder(
                            isActive ? Color(hex: theme.linkHex) : theme.hairlineColor,
                            lineWidth: isActive ? 2 : 0.5
                        )
                )
                .scaleEffect(isActive && !reduceMotion ? 1.04 : 1)
                .animation(reduceMotion ? nil : .easeInOut(duration: 0.15), value: isActive)

                Text(verbatim: String(index + 1))
                    .font(.system(size: 10, weight: isActive ? .semibold : .regular, design: .monospaced))
                    .monospacedDigit()
                    .foregroundStyle(isActive ? Color(hex: theme.linkHex) : theme.mutedInkColor)
            }
            .padding(.top, 2)
            .frame(minWidth: 44, minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Page \(index + 1) of \(total)")
        .accessibilityAddTraits(isActive ? .isSelected : [])
        .task(id: index) {
            if image == nil {
                image = await loader.loadThumbnail(at: index)
            }
        }
    }
}

// MARK: - Page loader

private struct DecodedComicImage: @unchecked Sendable {
    let image: UIImage
    let size: CGSize
}

@MainActor
final class ComicPageLoader {
    static let defaultAspectRatio: CGFloat = 1.42

    private let publication: Publication
    private var pages: [ReadiumShared.Link]
    private let imageCache = NSCache<NSNumber, UIImage>()
    private let trimmedImageCache = NSCache<NSNumber, UIImage>()
    private var pageSizes: [Int: CGSize] = [:]
    private var trimmedPageSizes: [Int: CGSize] = [:]
    private var tasks: [Int: LoadTask] = [:]
    private var closed = false

    private struct LoadTask {
        let id: UUID
        let task: Task<Void, Never>
    }

    init(publication: Publication, pages: [ReadiumShared.Link]) {
        self.publication = publication
        self.pages = pages
        imageCache.countLimit = 24
        imageCache.totalCostLimit = 120 * 1024 * 1024
        trimmedImageCache.countLimit = 24
        trimmedImageCache.totalCostLimit = 120 * 1024 * 1024
    }

    func cachedImage(at index: Int) -> UIImage? {
        guard pages.indices.contains(index) else { return nil }
        return imageCache.object(forKey: NSNumber(value: index))
    }

    func cachedSize(at index: Int) -> CGSize? {
        guard pages.indices.contains(index) else { return nil }
        return pageSizes[index]
    }

    func aspectRatio(for index: Int) -> CGFloat? {
        displayAspectRatio(for: index, trimMargins: false)
    }

    func displayImage(at index: Int, trimMargins: Bool) -> UIImage? {
        guard pages.indices.contains(index) else { return nil }
        let key = NSNumber(value: index)
        if trimMargins {
            return trimmedImageCache.object(forKey: key)
        }
        return imageCache.object(forKey: key)
    }

    func displaySize(at index: Int, trimMargins: Bool) -> CGSize? {
        guard pages.indices.contains(index) else { return nil }
        if trimMargins, let trimmed = trimmedPageSizes[index] {
            return trimmed
        }
        return pageSizes[index]
    }

    func displayAspectRatio(for index: Int, trimMargins: Bool) -> CGFloat? {
        guard let size = displaySize(at: index, trimMargins: trimMargins), size.width > 0 else { return nil }
        return size.height / size.width
    }

    func loadImage(at index: Int) async -> UIImage? {
        guard !closed, pages.indices.contains(index) else { return nil }
        if let cached = cachedImage(at: index) { return cached }
        if let existing = tasks[index] {
            await existing.task.value
            if let cached = cachedImage(at: index) { return cached }
            guard !Task.isCancelled, !closed else { return nil }
            if tasks[index] == nil {
                // The prefetch window evicted this load while it was still on
                // screen; restart it on demand.
                guard let retry = startLoad(at: index) else { return cachedImage(at: index) }
                await retry.task.value
                return cachedImage(at: index)
            }
            return nil
        }
        guard let load = startLoad(at: index) else { return cachedImage(at: index) }
        await load.task.value
        return cachedImage(at: index)
    }

    func loadDisplayImage(at index: Int, trimMargins: Bool) async -> UIImage? {
        guard !closed, pages.indices.contains(index) else { return nil }
        guard trimMargins else { return await loadImage(at: index) }
        if let cached = trimmedImage(at: index) { return cached }
        guard let rawImage = await loadImage(at: index) else { return nil }
        if let cached = trimmedImage(at: index) { return cached }
        guard !closed else { return nil }
        let source = DecodedComicImage(image: rawImage, size: rawImage.size)
        let trimmed = await Task.detached(priority: .userInitiated) {
            let result = Self.trimWhiteMargins(from: source.image)
            return DecodedComicImage(image: result.image, size: result.size)
        }.value
        guard !closed else { return nil }
        if let cached = trimmedImage(at: index) { return cached }
        storeTrimmed(trimmed, at: index)
        return trimmed.image
    }

    func prefetch(around index: Int, radius: Int = 2) {
        guard !closed, !pages.isEmpty else { return }
        let lower = max(index - radius, 0)
        let upper = min(index + radius, pages.count - 1)
        guard lower <= upper else { return }
        let desired = Set(lower...upper)
        let obsolete = tasks.keys.filter { !desired.contains($0) }
        for pageIndex in obsolete {
            tasks[pageIndex]?.task.cancel()
            tasks[pageIndex] = nil
        }
        for pageIndex in lower...upper where cachedImage(at: pageIndex) == nil && tasks[pageIndex] == nil {
            _ = startLoad(at: pageIndex)
        }
    }

    func cancelPrefetch() {
        for (_, load) in tasks {
            load.task.cancel()
        }
        tasks.removeAll()
    }

    func close() {
        closed = true
        cancelPrefetch()
        imageCache.removeAllObjects()
        pageSizes.removeAll()
        trimmedImageCache.removeAllObjects()
        trimmedPageSizes.removeAll()
    }

    private func trimmedImage(at index: Int) -> UIImage? {
        guard pages.indices.contains(index) else { return nil }
        return trimmedImageCache.object(forKey: NSNumber(value: index))
    }

    private func storeTrimmed(_ decoded: DecodedComicImage, at index: Int) {
        trimmedPageSizes[index] = decoded.size
        let bytes = Int(decoded.size.width * decoded.size.height * 4)
        trimmedImageCache.setObject(
            decoded.image,
            forKey: NSNumber(value: index),
            cost: max(bytes, 1)
        )
    }

    @discardableResult
    private func startLoad(at index: Int) -> LoadTask? {
        guard !closed, pages.indices.contains(index) else { return nil }
        if cachedImage(at: index) != nil { return nil }
        if let existing = tasks[index] { return existing }
        let id = UUID()
        let link = pages[index]
        let publication = self.publication
        let task = Task<Void, Never> { @MainActor [weak self] in
            guard let self else { return }
            defer {
                if self.tasks[index]?.id == id {
                    self.tasks[index] = nil
                }
            }
            guard !Task.isCancelled, !self.closed else { return }
            guard let resource = publication.get(link) else { return }
            let result = await resource.read()
            guard !Task.isCancelled, !self.closed else { return }
            guard case let .success(data) = result, !data.isEmpty else { return }
            let decoded = await Task.detached(priority: .userInitiated) {
                Self.decodeImage(from: data)
            }.value
            guard let decoded else { return }
            guard !Task.isCancelled, !self.closed else { return }
            self.pageSizes[index] = decoded.size
            let bytes = Int(decoded.size.width * decoded.size.height * 4)
            self.imageCache.setObject(
                decoded.image,
                forKey: NSNumber(value: index),
                cost: max(bytes, 1)
            )
        }
        let load = LoadTask(id: id, task: task)
        tasks[index] = load
        return load
    }

    nonisolated private static func decodeImage(from data: Data) -> DecodedComicImage? {
        let maxPixelSize: CGFloat = 2400
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixelSize,
        ]
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        guard let cgImage = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else { return nil }
        let image = UIImage(cgImage: cgImage, scale: 1, orientation: .up)
        let size = CGSize(width: CGFloat(cgImage.width), height: CGFloat(cgImage.height))
        return DecodedComicImage(image: image, size: size)
    }

    nonisolated private static func trimWhiteMargins(from image: UIImage) -> (image: UIImage, size: CGSize) {
        let original = (image: image, size: image.size)
        guard image.imageOrientation == .up, let cgImage = image.cgImage else { return original }
        let pixelWidth = cgImage.width
        let pixelHeight = cgImage.height
        guard pixelWidth > 0, pixelHeight > 0 else { return original }

        let maxSampleDimension: CGFloat = 160
        let scale = min(1, maxSampleDimension / CGFloat(max(pixelWidth, pixelHeight)))
        let sampleWidth = max(Int((CGFloat(pixelWidth) * scale).rounded()), 1)
        let sampleHeight = max(Int((CGFloat(pixelHeight) * scale).rounded()), 1)

        var pixels = [UInt8](repeating: 0, count: sampleWidth * sampleHeight)
        let drewImage = pixels.withUnsafeMutableBytes { buffer -> Bool in
            guard let baseAddress = buffer.baseAddress,
                  let context = CGContext(
                      data: baseAddress,
                      width: sampleWidth,
                      height: sampleHeight,
                      bitsPerComponent: 8,
                      bytesPerRow: sampleWidth,
                      space: CGColorSpaceCreateDeviceGray(),
                      bitmapInfo: CGImageAlphaInfo.none.rawValue
                  )
            else { return false }
            context.interpolationQuality = .low
            context.draw(cgImage, in: CGRect(x: 0, y: 0, width: sampleWidth, height: sampleHeight))
            return true
        }
        guard drewImage else { return original }

        let whiteThreshold: UInt8 = 242

        var whitePixelCount = 0
        for value in pixels where value >= whiteThreshold {
            whitePixelCount += 1
        }
        let totalSamplePixels = sampleWidth * sampleHeight
        if whitePixelCount * 50 >= totalSamplePixels * 49 {
            return original
        }

        func rowIsNearWhite(_ y: Int) -> Bool {
            let rowStart = y * sampleWidth
            var bright = 0
            for x in 0..<sampleWidth where pixels[rowStart + x] >= whiteThreshold {
                bright += 1
            }
            return bright * 50 >= sampleWidth * 49
        }

        func columnIsNearWhite(_ x: Int) -> Bool {
            var bright = 0
            for y in 0..<sampleHeight where pixels[y * sampleWidth + x] >= whiteThreshold {
                bright += 1
            }
            return bright * 50 >= sampleHeight * 49
        }

        var topSamples = 0
        while topSamples < sampleHeight, rowIsNearWhite(topSamples) {
            topSamples += 1
        }
        var bottomSamples = 0
        while bottomSamples < sampleHeight - topSamples,
              rowIsNearWhite(sampleHeight - 1 - bottomSamples) {
            bottomSamples += 1
        }
        var leftSamples = 0
        while leftSamples < sampleWidth, columnIsNearWhite(leftSamples) {
            leftSamples += 1
        }
        var rightSamples = 0
        while rightSamples < sampleWidth - leftSamples,
              columnIsNearWhite(sampleWidth - 1 - rightSamples) {
            rightSamples += 1
        }

        let maxCropX = Int(floor(CGFloat(pixelWidth) * 0.18))
        let maxCropY = Int(floor(CGFloat(pixelHeight) * 0.18))
        let minCropX = Int(ceil(CGFloat(pixelWidth) * 0.02))
        let minCropY = Int(ceil(CGFloat(pixelHeight) * 0.02))

        func fullPixelCrop(
            samples: Int,
            sampleDimension: Int,
            pixelDimension: Int,
            maxCrop: Int,
            minCrop: Int
        ) -> Int {
            guard samples > 0 else { return 0 }
            let mapped = Int((Double(samples) / Double(sampleDimension) * Double(pixelDimension)).rounded())
            guard mapped >= minCrop else { return 0 }
            return min(mapped, maxCrop)
        }

        let cropTop = fullPixelCrop(
            samples: topSamples,
            sampleDimension: sampleHeight,
            pixelDimension: pixelHeight,
            maxCrop: maxCropY,
            minCrop: minCropY
        )
        let cropBottom = fullPixelCrop(
            samples: bottomSamples,
            sampleDimension: sampleHeight,
            pixelDimension: pixelHeight,
            maxCrop: maxCropY,
            minCrop: minCropY
        )
        let cropLeft = fullPixelCrop(
            samples: leftSamples,
            sampleDimension: sampleWidth,
            pixelDimension: pixelWidth,
            maxCrop: maxCropX,
            minCrop: minCropX
        )
        let cropRight = fullPixelCrop(
            samples: rightSamples,
            sampleDimension: sampleWidth,
            pixelDimension: pixelWidth,
            maxCrop: maxCropX,
            minCrop: minCropX
        )

        guard cropTop > 0 || cropBottom > 0 || cropLeft > 0 || cropRight > 0 else { return original }

        let cropWidth = pixelWidth - cropLeft - cropRight
        let cropHeight = pixelHeight - cropTop - cropBottom
        guard cropWidth > 0, cropHeight > 0 else { return original }

        let cropRect = CGRect(
            x: cropLeft,
            y: cropTop,
            width: cropWidth,
            height: cropHeight
        )
        guard let croppedImage = cgImage.cropping(to: cropRect) else { return original }
        let trimmedImage = UIImage(cgImage: croppedImage, scale: image.scale, orientation: .up)
        let trimmedSize = CGSize(
            width: CGFloat(croppedImage.width) / image.scale,
            height: CGFloat(croppedImage.height) / image.scale
        )
        return (image: trimmedImage, size: trimmedSize)
    }
}

// MARK: - Zoomable scroll view

@MainActor
final class ComicZoomScrollView: UIScrollView, UIScrollViewDelegate {
    private(set) var zoomContainer: UIView?
    var onZoomChanged: ((CGFloat) -> Void)?
    private var lastZoomedState: Bool?

    override init(frame: CGRect) {
        super.init(frame: frame)
        delegate = self
        showsHorizontalScrollIndicator = false
        showsVerticalScrollIndicator = false
        bouncesZoom = true
        alwaysBounceHorizontal = false
        alwaysBounceVertical = false
        contentInsetAdjustmentBehavior = .never
        delaysContentTouches = false
        backgroundColor = .clear
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func setZoomView(_ view: UIView, minZoom: CGFloat, maxZoom: CGFloat) {
        if zoomContainer !== view {
            zoomContainer?.removeFromSuperview()
            zoomContainer = view
            addSubview(view)
        }
        minimumZoomScale = minZoom
        maximumZoomScale = maxZoom
        zoomScale = minZoom
        view.transform = .identity
        view.frame = CGRect(origin: .zero, size: bounds.size)
        contentSize = bounds.size
        contentInset = .zero
        contentOffset = .zero
        lastZoomedState = nil
    }

    func resetZoomContent(to size: CGSize) {
        if zoomScale != minimumZoomScale {
            setZoomScale(minimumZoomScale, animated: false)
        }
        guard let zoomContainer else { return }
        zoomContainer.transform = .identity
        zoomContainer.frame = CGRect(origin: .zero, size: size)
        contentSize = size
        contentInset = .zero
        contentOffset = .zero
        notifyZoomState(force: true)
    }

    private func notifyZoomState(force: Bool = false) {
        let zoomed = zoomScale > 1.01
        guard force || lastZoomedState != zoomed else { return }
        lastZoomedState = zoomed
        onZoomChanged?(zoomScale)
    }

    func viewForZooming(in scrollView: UIScrollView) -> UIView? {
        zoomContainer
    }

    func scrollViewDidZoom(_ scrollView: UIScrollView) {
        let insetX = max((bounds.width - contentSize.width) * 0.5, 0)
        let insetY = max((bounds.height - contentSize.height) * 0.5, 0)
        contentInset = UIEdgeInsets(top: insetY, left: insetX, bottom: insetY, right: insetX)
        notifyZoomState()
    }

    override func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
        if gestureRecognizer === panGestureRecognizer {
            return zoomScale > 1.01
        }
        return super.gestureRecognizerShouldBegin(gestureRecognizer)
    }

    func zoomToggle(at point: CGPoint, targetScale: CGFloat = 2.2) {
        if zoomScale > 1.01 {
            setZoomScale(minimumZoomScale, animated: true)
            return
        }
        guard bounds.width > 0, bounds.height > 0 else { return }
        let scale = min(max(targetScale, minimumZoomScale), maximumZoomScale)
        let size = CGSize(width: bounds.width / scale, height: bounds.height / scale)
        let maxX = max(bounds.width - size.width, 0)
        let maxY = max(bounds.height - size.height, 0)
        let origin = CGPoint(
            x: min(max(point.x - size.width / 2, 0), maxX),
            y: min(max(point.y - size.height / 2, 0), maxY)
        )
        zoom(to: CGRect(origin: origin, size: size), animated: true)
    }
}

// MARK: - Page cell

@MainActor
final class ComicSpreadView: UIView {
    let imageViews: [UIImageView] = [UIImageView(), UIImageView()]
    private(set) var pageCount = 0
    private(set) var isRTL = false

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .clear
        for imageView in imageViews {
            imageView.contentMode = .scaleAspectFit
            imageView.clipsToBounds = true
            imageView.isUserInteractionEnabled = false
            imageView.backgroundColor = .clear
            addSubview(imageView)
        }
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func configure(pageCount: Int, isRTL: Bool, canvasColor: UIColor) {
        self.pageCount = min(max(pageCount, 0), 2)
        self.isRTL = isRTL
        backgroundColor = canvasColor
        for (index, imageView) in imageViews.enumerated() {
            let visible = index < self.pageCount
            imageView.isHidden = !visible
            if !visible { imageView.image = nil }
        }
        setNeedsLayout()
    }

    func resetImages() {
        for imageView in imageViews {
            imageView.image = nil
        }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        guard pageCount > 0, bounds.width > 0, bounds.height > 0 else { return }
        if pageCount == 1 {
            imageViews[0].frame = bounds
            imageViews[1].frame = .zero
            return
        }

        // Aspect-fit each page and join both flush at the spine (zero center
        // gap). Previously each imageView filled half the landscape width
        // with `.scaleAspectFit`, splitting portrait pages apart with empty
        // black margins on both sides of the spine.
        let leftView = isRTL ? imageViews[1] : imageViews[0]
        let rightView = isRTL ? imageViews[0] : imageViews[1]

        let maxHalfWidth = bounds.width / 2
        var leftSize = Self.fittedSize(for: leftView.image, maxWidth: maxHalfWidth, maxHeight: bounds.height)
        var rightSize = Self.fittedSize(for: rightView.image, maxWidth: maxHalfWidth, maxHeight: bounds.height)

        let totalWidth = leftSize.width + rightSize.width
        if totalWidth > bounds.width, totalWidth > 0 {
            let scale = bounds.width / totalWidth
            leftSize = CGSize(width: leftSize.width * scale, height: leftSize.height * scale)
            rightSize = CGSize(width: rightSize.width * scale, height: rightSize.height * scale)
        }

        let joinedWidth = leftSize.width + rightSize.width
        let startX = (bounds.width - joinedWidth) / 2
        let leftY = (bounds.height - leftSize.height) / 2
        let rightY = (bounds.height - rightSize.height) / 2

        leftView.frame = CGRect(x: startX, y: leftY, width: leftSize.width, height: leftSize.height)
        rightView.frame = CGRect(x: startX + leftSize.width, y: rightY, width: rightSize.width, height: rightSize.height)
    }

    private static func fittedSize(for image: UIImage?, maxWidth: CGFloat, maxHeight: CGFloat) -> CGSize {
        let natural = image?.size ?? CGSize(width: 1, height: ComicPageLoader.defaultAspectRatio)
        guard natural.width > 0, natural.height > 0, maxWidth > 0, maxHeight > 0 else {
            return CGSize(width: maxWidth, height: maxHeight)
        }
        let scale = min(maxWidth / natural.width, maxHeight / natural.height)
        return CGSize(width: natural.width * scale, height: natural.height * scale)
    }
}

@MainActor
final class ComicPageCell: UICollectionViewCell {
    static let reuseIdentifier = "ComicPageCell"

    let zoomScrollView = ComicZoomScrollView()
    let spreadView = ComicSpreadView()
    let spinner = UIActivityIndicatorView(style: .medium)

    private var loadTask: Task<Void, Never>?
    private var loadToken = UUID()
    private var configuredSize: CGSize = .zero
    var onZoomChanged: ((Bool) -> Void)?

    override init(frame: CGRect) {
        super.init(frame: frame)
        contentView.clipsToBounds = true
        contentView.backgroundColor = .black
        zoomScrollView.frame = contentView.bounds
        zoomScrollView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        contentView.addSubview(zoomScrollView)
        zoomScrollView.setZoomView(spreadView, minZoom: 1, maxZoom: 4)
        zoomScrollView.onZoomChanged = { [weak self] scale in
            self?.onZoomChanged?(scale > 1.01)
        }
        spinner.hidesWhenStopped = true
        spinner.isUserInteractionEnabled = false
        contentView.addSubview(spinner)
        contentView.bringSubviewToFront(spinner)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        zoomScrollView.frame = contentView.bounds
        spinner.center = CGPoint(x: contentView.bounds.midX, y: contentView.bounds.midY)
        if configuredSize != contentView.bounds.size {
            configuredSize = contentView.bounds.size
            zoomScrollView.resetZoomContent(to: contentView.bounds.size)
        }
    }

    override func prepareForReuse() {
        super.prepareForReuse()
        onZoomChanged = nil
        loadTask?.cancel()
        loadTask = nil
        loadToken = UUID()
        spreadView.resetImages()
        zoomScrollView.resetZoomContent(to: contentView.bounds.size)
        spinner.stopAnimating()
    }

    func applyCanvasColor(_ color: UIColor) {
        contentView.backgroundColor = color
        zoomScrollView.backgroundColor = color
        spreadView.backgroundColor = color
        spinner.color = color.isLightCanvas ? .darkGray : .white
    }

    func resetZoom() {
        zoomScrollView.resetZoomContent(to: contentView.bounds.size)
    }

    func configure(
        loader: ComicPageLoader,
        pageIndices: [Int],
        isRTL: Bool,
        trimMargins: Bool,
        canvasColor: UIColor,
        onZoomChanged: @escaping (Bool) -> Void
    ) {
        loadTask?.cancel()
        loadTask = nil
        self.onZoomChanged = nil
        let token = UUID()
        loadToken = token
        applyCanvasColor(canvasColor)
        spreadView.configure(pageCount: pageIndices.count, isRTL: isRTL, canvasColor: canvasColor)
        zoomScrollView.resetZoomContent(to: contentView.bounds.size)
        self.onZoomChanged = onZoomChanged

        var missing: [(slot: Int, page: Int)] = []
        for (slot, page) in pageIndices.enumerated() {
            if let cached = loader.displayImage(at: page, trimMargins: trimMargins) {
                spreadView.imageViews[slot].image = cached
            } else {
                spreadView.imageViews[slot].image = nil
                missing.append((slot, page))
            }
        }

        guard !missing.isEmpty else {
            spinner.stopAnimating()
            return
        }

        spinner.color = canvasColor.isLightCanvas ? .darkGray : .white
        spinner.startAnimating()
        loadTask = Task { @MainActor [weak self] in
            for item in missing {
                let image = await loader.loadDisplayImage(at: item.page, trimMargins: trimMargins)
                guard let self, !Task.isCancelled, self.loadToken == token else { return }
                if let image {
                    self.spreadView.imageViews[item.slot].image = image
                    self.spreadView.setNeedsLayout()
                }
            }
            guard let self, !Task.isCancelled, self.loadToken == token else { return }
            self.spinner.stopAnimating()
        }
    }
}

// MARK: - Webtoon cell

@MainActor
final class ComicWebtoonCell: UICollectionViewCell {
    static let reuseIdentifier = "ComicWebtoonCell"

    let imageView = UIImageView()
    let spinner = UIActivityIndicatorView(style: .medium)

    private var loadTask: Task<Void, Never>?
    private var loadToken = UUID()
    var onAspectRatioResolved: ((Int) -> Void)?

    override init(frame: CGRect) {
        super.init(frame: frame)
        contentView.clipsToBounds = true
        imageView.contentMode = .scaleAspectFit
        imageView.clipsToBounds = true
        imageView.isUserInteractionEnabled = false
        contentView.addSubview(imageView)
        spinner.hidesWhenStopped = true
        spinner.isUserInteractionEnabled = false
        contentView.addSubview(spinner)
        contentView.bringSubviewToFront(spinner)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        imageView.frame = contentView.bounds
        spinner.center = CGPoint(x: contentView.bounds.midX, y: contentView.bounds.midY)
    }

    override func prepareForReuse() {
        super.prepareForReuse()
        loadTask?.cancel()
        loadTask = nil
        loadToken = UUID()
        imageView.image = nil
        spinner.stopAnimating()
        onAspectRatioResolved = nil
    }

    func applyCanvasColor(_ color: UIColor) {
        contentView.backgroundColor = color
        spinner.color = color.isLightCanvas ? .darkGray : .white
    }

    func configure(
        loader: ComicPageLoader,
        index: Int,
        trimMargins: Bool,
        canvasColor: UIColor,
        onAspectRatioResolved: @escaping (Int) -> Void
    ) {
        loadTask?.cancel()
        loadTask = nil
        let token = UUID()
        loadToken = token
        self.onAspectRatioResolved = onAspectRatioResolved
        applyCanvasColor(canvasColor)

        if let cached = loader.displayImage(at: index, trimMargins: trimMargins) {
            imageView.image = cached
            spinner.stopAnimating()
            return
        }

        imageView.image = nil
        spinner.color = canvasColor.isLightCanvas ? .darkGray : .white
        spinner.startAnimating()
        loadTask = Task { @MainActor [weak self] in
            let image = await loader.loadDisplayImage(at: index, trimMargins: trimMargins)
            guard let self, !Task.isCancelled, self.loadToken == token else { return }
            if let image {
                self.imageView.image = image
                self.spinner.stopAnimating()
                self.onAspectRatioResolved?(index)
            } else {
                self.spinner.stopAnimating()
            }
        }
    }
}

// MARK: - Reader view controller

@MainActor
final class ComicReaderViewController: UIViewController {
    private var publication: Publication
    private var pages: [ReadiumShared.Link]
    private var settings: ComicReaderSettings
    private var effectiveRTL: Bool
    private var displayedPageIndex: Int
    private var hudVisible: Bool
    private var theme: ReadingThemeSpec
    private var tapZoneMode: TapZoneMode
    private var brightnessEdgeEnabled: Bool
    private var loader: ComicPageLoader

    var onPageChange: ((Int) -> Void)?
    var onToggleHUD: (() -> Void)?
    var onInteraction: (() -> Void)?
    var onBrightnessFeedback: ((CGFloat?) -> Void)?

    private var pageCollectionView: UICollectionView?
    private var pageLayout: UICollectionViewFlowLayout?
    private var spreads: [[Int]] = []
    private var isPageZoomed = false

    private var webtoonZoomScrollView: ComicZoomScrollView?
    private var webtoonContentView: UIView?
    private var webtoonCollectionView: UICollectionView?
    private var webtoonLayout: UICollectionViewFlowLayout?
    private var webtoonInvalidatedRatioIndices: Set<Int> = []
    private var lastWebtoonWidth: CGFloat = 0

    private var lastLayoutSize: CGSize = .zero
    private var isAdjustingWebtoonLayout = false
    private var isProgrammaticWebtoonScroll = false

    private var brightnessController: EdgeBrightnessController?

    init(
        publication: Publication,
        pages: [ReadiumShared.Link],
        settings: ComicReaderSettings,
        effectiveRTL: Bool,
        initialPage: Int,
        hudVisible: Bool,
        theme: ReadingThemeSpec,
        tapZoneMode: TapZoneMode,
        brightnessEdgeEnabled: Bool
    ) {
        self.publication = publication
        self.pages = pages
        self.settings = settings
        self.effectiveRTL = effectiveRTL
        self.displayedPageIndex = min(max(initialPage, 0), max(pages.count - 1, 0))
        self.hudVisible = hudVisible
        self.theme = theme
        self.tapZoneMode = tapZoneMode
        self.brightnessEdgeEnabled = brightnessEdgeEnabled
        self.loader = ComicPageLoader(publication: publication, pages: pages)
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = canvasColor
        view.clipsToBounds = true

        let singleTap = UITapGestureRecognizer(target: self, action: #selector(handleSingleTap(_:)))
        singleTap.numberOfTapsRequired = 1
        let doubleTap = UITapGestureRecognizer(target: self, action: #selector(handleDoubleTap(_:)))
        doubleTap.numberOfTapsRequired = 2
        singleTap.require(toFail: doubleTap)
        view.addGestureRecognizer(singleTap)
        view.addGestureRecognizer(doubleTap)

        let brightness = EdgeBrightnessController(
            view: view,
            isEnabled: { [weak self] in self?.brightnessEdgeEnabled ?? false },
            onIndicator: { [weak self] value in self?.onBrightnessFeedback?(value) }
        )
        brightness.install()
        brightnessController = brightness

        configureModeView()
    }

    func apply(
        publication: Publication,
        pages: [ReadiumShared.Link],
        settings: ComicReaderSettings,
        effectiveRTL: Bool,
        currentPage: Int,
        hudVisible: Bool,
        theme: ReadingThemeSpec,
        tapZoneMode: TapZoneMode,
        brightnessEdgeEnabled: Bool
    ) {
        self.hudVisible = hudVisible
        self.tapZoneMode = tapZoneMode
        self.brightnessEdgeEnabled = brightnessEdgeEnabled

        let themeChanged = self.theme != theme
        self.theme = theme

        if self.publication !== publication || self.pages != pages {
            loader.close()
            self.publication = publication
            self.pages = pages
            self.loader = ComicPageLoader(publication: publication, pages: pages)
            self.settings = settings
            self.effectiveRTL = effectiveRTL
            self.displayedPageIndex = min(max(currentPage, 0), max(pages.count - 1, 0))
            self.webtoonInvalidatedRatioIndices.removeAll()
            if isViewLoaded {
                lastLayoutSize = .zero
                removePageMode()
                removeWebtoonMode()
                configureModeView()
            }
            return
        }

        guard isViewLoaded else {
            self.settings = settings
            self.effectiveRTL = effectiveRTL
            return
        }

        let oldSettings = self.settings
        let oldRTL = self.effectiveRTL
        self.settings = settings
        self.effectiveRTL = effectiveRTL

        let modeChanged = oldSettings.mode != settings.mode
        let rtlChanged = oldRTL != effectiveRTL
        let doubleChanged = oldSettings.doublePageInLandscape != settings.doublePageInLandscape
        let offsetChanged = oldSettings.offsetSpreadsByOne != settings.offsetSpreadsByOne
        let trimChanged = oldSettings.trimMargins != settings.trimMargins
        let backgroundChanged = oldSettings.background != settings.background
            || (settings.background == .theme && themeChanged)

        if modeChanged {
            configureModeView()
            if currentPage != displayedPageIndex {
                navigate(toPage: currentPage, animated: false, notify: false)
            }
            return
        }

        if settings.mode == .page {
            if backgroundChanged { applyCanvasColor() }
            if rtlChanged || doubleChanged || offsetChanged {
                rebuildPageSpreads(preserving: displayedPageIndex)
            } else if trimChanged {
                pageLayout?.invalidateLayout()
                pageCollectionView?.reloadData()
                pageCollectionView?.layoutIfNeeded()
                scrollPageMode(toPage: displayedPageIndex, animated: false, notify: false)
            }
            if currentPage != displayedPageIndex {
                scrollPageMode(toPage: currentPage, animated: false, notify: false)
            }
        } else {
            if backgroundChanged { applyCanvasColor() }
            if trimChanged {
                webtoonInvalidatedRatioIndices.removeAll()
                webtoonLayout?.invalidateLayout()
                webtoonCollectionView?.reloadData()
                webtoonCollectionView?.layoutIfNeeded()
                scrollWebtoon(toPage: displayedPageIndex, animated: false, notify: false)
            }
            if currentPage != displayedPageIndex {
                scrollWebtoon(toPage: currentPage, animated: true, notify: false)
            }
        }
    }

    func teardown() {
        loader.close()
        pageCollectionView?.dataSource = nil
        pageCollectionView?.delegate = nil
        webtoonCollectionView?.dataSource = nil
        webtoonCollectionView?.delegate = nil
        webtoonCollectionView?.isScrollEnabled = true
        removePageMode()
        removeWebtoonMode()
        onPageChange = nil
        onToggleHUD = nil
        onInteraction = nil
        onBrightnessFeedback = nil
    }

    // MARK: Layout

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        let size = view.bounds.size
        guard size.width > 0, size.height > 0 else { return }
        guard size != lastLayoutSize else { return }
        let wasFirst = lastLayoutSize == .zero
        lastLayoutSize = size
        layoutCurrentMode(in: size, firstLayout: wasFirst)
    }

    private func layoutCurrentMode(in size: CGSize, firstLayout: Bool) {
        if settings.mode == .page {
            guard let cv = pageCollectionView, let layout = pageLayout else { return }
            layout.itemSize = size
            cv.frame = view.bounds
            let newSpreads = makeSpreads()
            let spreadsChanged = newSpreads != spreads
            if spreadsChanged {
                spreads = newSpreads
                resetAllPageZoom()
                cv.reloadData()
            }
            layout.invalidateLayout()
            cv.layoutIfNeeded()
            scrollPageMode(toPage: displayedPageIndex, animated: false, notify: false)
        } else {
            guard
                let zoom = webtoonZoomScrollView,
                let content = webtoonContentView,
                let cv = webtoonCollectionView
            else { return }
            zoom.frame = view.bounds
            let widthChanged = abs(lastWebtoonWidth - size.width) > 0.5 || firstLayout
            lastWebtoonWidth = size.width
            zoom.resetZoomContent(to: size)
            content.frame = CGRect(origin: .zero, size: size)
            cv.frame = content.bounds
            if widthChanged {
                webtoonLayout?.invalidateLayout()
                cv.layoutIfNeeded()
                scrollWebtoon(toPage: displayedPageIndex, animated: false, notify: false)
            }
        }
    }

    // MARK: Mode configuration

    private func configureModeView() {
        guard isViewLoaded else { return }
        lastLayoutSize = .zero
        if settings.mode == .page {
            removeWebtoonMode()
            setupPageMode()
        } else {
            removePageMode()
            setupWebtoonMode()
        }
    }

    private func setupPageMode() {
        guard pageCollectionView == nil else { return }
        let layout = UICollectionViewFlowLayout()
        layout.scrollDirection = .horizontal
        layout.minimumLineSpacing = 0
        layout.minimumInteritemSpacing = 0
        layout.sectionInset = .zero
        layout.estimatedItemSize = .zero
        layout.itemSize = CGSize(width: max(view.bounds.width, 1), height: max(view.bounds.height, 1))

        let cv = UICollectionView(frame: view.bounds, collectionViewLayout: layout)
        cv.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        cv.backgroundColor = canvasColor
        cv.isPagingEnabled = true
        cv.showsHorizontalScrollIndicator = false
        cv.bounces = false
        cv.contentInsetAdjustmentBehavior = .never
        cv.dataSource = self
        cv.delegate = self
        cv.register(ComicPageCell.self, forCellWithReuseIdentifier: ComicPageCell.reuseIdentifier)
        cv.panGestureRecognizer.maximumNumberOfTouches = 1
        view.insertSubview(cv, at: 0)

        pageCollectionView = cv
        pageLayout = layout
        spreads = makeSpreads()
        isPageZoomed = false
        cv.reloadData()
        cv.layoutIfNeeded()
        scrollPageMode(toPage: displayedPageIndex, animated: false, notify: false)
    }

    private func removePageMode() {
        pageCollectionView?.dataSource = nil
        pageCollectionView?.delegate = nil
        pageCollectionView?.removeFromSuperview()
        pageCollectionView = nil
        pageLayout = nil
        spreads = []
        isPageZoomed = false
    }

    private func setupWebtoonMode() {
        guard webtoonZoomScrollView == nil else { return }
        let zoom = ComicZoomScrollView(frame: view.bounds)
        zoom.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        zoom.backgroundColor = canvasColor

        let content = UIView(frame: zoom.bounds)
        content.backgroundColor = canvasColor
        content.clipsToBounds = false

        let layout = UICollectionViewFlowLayout()
        layout.scrollDirection = .vertical
        layout.minimumLineSpacing = 0
        layout.minimumInteritemSpacing = 0
        layout.sectionInset = .zero
        layout.estimatedItemSize = .zero

        let cv = UICollectionView(frame: content.bounds, collectionViewLayout: layout)
        cv.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        cv.backgroundColor = canvasColor
        cv.showsVerticalScrollIndicator = false
        cv.alwaysBounceVertical = true
        cv.contentInsetAdjustmentBehavior = .never
        cv.dataSource = self
        cv.delegate = self
        cv.register(ComicWebtoonCell.self, forCellWithReuseIdentifier: ComicWebtoonCell.reuseIdentifier)
        cv.panGestureRecognizer.maximumNumberOfTouches = 1
        content.addSubview(cv)

        zoom.setZoomView(content, minZoom: 1, maxZoom: 3.5)
        zoom.onZoomChanged = { [weak self] scale in
            guard let self else { return }
            let zoomed = scale > 1.01
            self.webtoonCollectionView?.isScrollEnabled = !zoomed
            if !zoomed {
                self.webtoonZoomScrollView?.contentOffset = .zero
            }
        }
        view.insertSubview(zoom, at: 0)

        webtoonZoomScrollView = zoom
        webtoonContentView = content
        webtoonCollectionView = cv
        webtoonLayout = layout
        webtoonInvalidatedRatioIndices.removeAll()
        lastWebtoonWidth = 0

        cv.reloadData()
        cv.layoutIfNeeded()
        scrollWebtoon(toPage: displayedPageIndex, animated: false, notify: false)
    }

    private func removeWebtoonMode() {
        webtoonCollectionView?.dataSource = nil
        webtoonCollectionView?.delegate = nil
        webtoonZoomScrollView?.onZoomChanged = nil
        webtoonZoomScrollView?.removeFromSuperview()
        webtoonContentView?.removeFromSuperview()
        webtoonZoomScrollView = nil
        webtoonContentView = nil
        webtoonCollectionView = nil
        webtoonLayout = nil
        lastWebtoonWidth = 0
        isAdjustingWebtoonLayout = false
        isProgrammaticWebtoonScroll = false
    }

    private var canvasColor: UIColor {
        switch settings.background {
        case .black: return UIColor(hex: "#000000")
        case .white: return UIColor(hex: "#FFFFFF")
        case .theme: return theme.backgroundColorUI
        }
    }

    private func applyCanvasColor() {
        let color = canvasColor
        view.backgroundColor = color
        pageCollectionView?.backgroundColor = color
        webtoonZoomScrollView?.backgroundColor = color
        webtoonContentView?.backgroundColor = color
        webtoonCollectionView?.backgroundColor = color
        for cell in pageCollectionView?.visibleCells ?? [] {
            (cell as? ComicPageCell)?.applyCanvasColor(color)
        }
        for cell in webtoonCollectionView?.visibleCells ?? [] {
            (cell as? ComicWebtoonCell)?.applyCanvasColor(color)
        }
    }

    // MARK: Spreads & navigation

    private func makeSpreads() -> [[Int]] {
        let count = pages.count
        guard count > 0 else { return [] }
        let doubleEnabled = settings.mode == .page
            && settings.doublePageInLandscape
            && view.bounds.width > view.bounds.height
        guard doubleEnabled else { return (0..<count).map { [$0] } }
        if count == 1 { return [[0]] }
        var result: [[Int]] = []
        var index = 0
        if settings.offsetSpreadsByOne {
            result.append([0])
            if count >= 2 {
                result.append([1])
            }
            index = 2
        } else {
            result.append([0])
            index = 1
        }
        while index < count {
            if index + 1 < count {
                result.append([index, index + 1])
                index += 2
            } else {
                result.append([index])
                index += 1
            }
        }
        return result
    }

    private func spreadIndex(containing page: Int) -> Int {
        guard !spreads.isEmpty else { return 0 }
        if let index = spreads.firstIndex(where: { $0.contains(page) }) {
            return index
        }
        return min(max(page, 0), spreads.count - 1)
    }

    private func spreadIndex(forSlot slot: Int) -> Int {
        guard !spreads.isEmpty else { return 0 }
        let clamped = min(max(slot, 0), spreads.count - 1)
        return effectiveRTL ? (spreads.count - 1 - clamped) : clamped
    }

    private func spatialSlot(forSpread index: Int) -> Int {
        guard !spreads.isEmpty else { return 0 }
        let clamped = min(max(index, 0), spreads.count - 1)
        return effectiveRTL ? (spreads.count - 1 - clamped) : clamped
    }

    private func resetAllPageZoom() {
        for cell in pageCollectionView?.visibleCells ?? [] {
            (cell as? ComicPageCell)?.resetZoom()
        }
        isPageZoomed = false
        pageCollectionView?.isScrollEnabled = true
    }

    private func rebuildPageSpreads(preserving page: Int) {
        guard let cv = pageCollectionView else { return }
        spreads = makeSpreads()
        resetAllPageZoom()
        cv.reloadData()
        cv.layoutIfNeeded()
        scrollPageMode(toPage: page, animated: false, notify: false)
    }

    private func navigate(toPage page: Int, animated: Bool, notify: Bool) {
        if settings.mode == .page {
            scrollPageMode(toPage: page, animated: animated, notify: notify)
        } else {
            scrollWebtoon(toPage: page, animated: animated, notify: notify)
        }
    }

    private func scrollPageMode(toPage page: Int, animated: Bool, notify: Bool) {
        guard !pages.isEmpty else { return }
        let clamped = min(max(page, 0), pages.count - 1)
        displayedPageIndex = clamped
        loader.prefetch(around: clamped, radius: 2)
        guard
            let cv = pageCollectionView,
            !spreads.isEmpty,
            cv.bounds.width > 0
        else { return }
        let targetSpread = spreadIndex(containing: clamped)
        let slot = spatialSlot(forSpread: targetSpread)
        resetAllPageZoom()
        cv.layoutIfNeeded()
        let offset = CGPoint(x: CGFloat(slot) * cv.bounds.width, y: 0)
        if abs(cv.contentOffset.x - offset.x) > 0.5 {
            cv.setContentOffset(offset, animated: animated)
        }
        if notify {
            onPageChange?(clamped)
        }
    }

    private func scrollWebtoon(toPage page: Int, animated: Bool, notify: Bool) {
        guard !pages.isEmpty else { return }
        let clamped = min(max(page, 0), pages.count - 1)
        displayedPageIndex = clamped
        loader.prefetch(around: clamped, radius: 2)
        guard
            let cv = webtoonCollectionView,
            cv.bounds.width > 0,
            cv.bounds.height > 0,
            cv.numberOfSections > 0,
            cv.numberOfItems(inSection: 0) > clamped
        else { return }
        cv.layoutIfNeeded()
        guard let attributes = cv.layoutAttributesForItem(at: IndexPath(item: clamped, section: 0)) else { return }
        let minY = -cv.adjustedContentInset.top
        let maxY = max(cv.contentSize.height - cv.bounds.height - cv.adjustedContentInset.bottom, minY)
        let targetY = min(max(attributes.frame.minY, minY), maxY)
        let shouldAnimate = animated && !UIAccessibility.isReduceMotionEnabled && abs(cv.contentOffset.y - targetY) > 0.5
        isProgrammaticWebtoonScroll = shouldAnimate
        cv.setContentOffset(CGPoint(x: 0, y: targetY), animated: shouldAnimate)
        if notify {
            onPageChange?(clamped)
        }
    }

    @discardableResult
    func turnPage(forward: Bool) -> Bool {
        onInteraction?()
        if settings.mode == .webtoon {
            guard !pages.isEmpty else { return true }
            let target = min(max(displayedPageIndex + (forward ? 1 : -1), 0), pages.count - 1)
            guard target != displayedPageIndex else { return true }
            scrollWebtoon(toPage: target, animated: true, notify: true)
            return true
        }
        guard !isPageZoomed, !spreads.isEmpty else { return false }
        let currentSpread = spreadIndex(containing: displayedPageIndex)
        let targetSpread = currentSpread + (forward ? 1 : -1)
        guard spreads.indices.contains(targetSpread) else { return true }
        let targetPage = spreads[targetSpread].first ?? displayedPageIndex
        scrollPageMode(toPage: targetPage, animated: true, notify: true)
        return true
    }

    // MARK: Collection sync

    private func syncPageFromPageCollection(notify: Bool) {
        guard let cv = pageCollectionView, !spreads.isEmpty, cv.bounds.width > 0 else { return }
        let slot = Int((cv.contentOffset.x / cv.bounds.width).rounded())
        let clampedSlot = min(max(slot, 0), spreads.count - 1)
        let visibleSpread = spreadIndex(forSlot: clampedSlot)
        guard spreads.indices.contains(visibleSpread) else { return }
        let currentSpread = spreadIndex(containing: displayedPageIndex)
        guard visibleSpread != currentSpread else { return }
        let page = spreads[visibleSpread].first ?? 0
        displayedPageIndex = page
        loader.prefetch(around: page, radius: 2)
        if notify {
            onPageChange?(page)
        }
    }

    private func webtoonVisiblePage(in cv: UICollectionView) -> Int {
        let count = pages.count
        guard count > 0 else { return 0 }
        let contentHeight = cv.contentSize.height
        let viewportHeight = max(cv.bounds.height, 1)
        let offsetY = cv.contentOffset.y
        if contentHeight > 0, offsetY + viewportHeight >= contentHeight - 2 {
            return count - 1
        }
        let maxY = max(contentHeight - 1, 0)
        let sampleY = min(max(offsetY + viewportHeight * 0.25, 0), maxY)
        let point = CGPoint(x: max(cv.bounds.width * 0.5, 1), y: sampleY)
        if let indexPath = cv.indexPathForItem(at: point) {
            return min(max(indexPath.item, 0), count - 1)
        }
        if let last = cv.indexPathsForVisibleItems.max(by: { $0.item < $1.item }) {
            return min(max(last.item, 0), count - 1)
        }
        return min(max(displayedPageIndex, 0), count - 1)
    }

    private func updateWebtoonPageFromScroll() {
        guard let cv = webtoonCollectionView, !pages.isEmpty else { return }
        let page = webtoonVisiblePage(in: cv)
        guard page != displayedPageIndex else { return }
        displayedPageIndex = page
        loader.prefetch(around: page, radius: 2)
        onPageChange?(page)
    }

    private func handleWebtoonAspectRatioResolved(_ index: Int) {
        guard settings.mode == .webtoon, let cv = webtoonCollectionView, cv.bounds.width > 0 else { return }
        guard loader.displayImage(at: index, trimMargins: settings.trimMargins) != nil else { return }
        guard loader.displayAspectRatio(for: index, trimMargins: settings.trimMargins) != nil else { return }
        guard !webtoonInvalidatedRatioIndices.contains(index) else { return }
        webtoonInvalidatedRatioIndices.insert(index)

        isAdjustingWebtoonLayout = true
        defer { isAdjustingWebtoonLayout = false }
        let anchor = cv.indexPathsForVisibleItems.min { $0.item < $1.item }
        let anchorFrameBefore = anchor.flatMap { cv.layoutAttributesForItem(at: $0)?.frame }
        let offsetBefore = cv.contentOffset
        UIView.performWithoutAnimation {
            cv.collectionViewLayout.invalidateLayout()
            cv.layoutIfNeeded()
        }
        if let anchor, let anchorFrameBefore, let anchorFrameAfter = cv.layoutAttributesForItem(at: anchor)?.frame {
            let deltaY = anchorFrameAfter.minY - anchorFrameBefore.minY
            if abs(deltaY) > 0.5 {
                let maxY = max(cv.contentSize.height - cv.bounds.height, 0)
                let y = min(max(offsetBefore.y + deltaY, 0), maxY)
                cv.setContentOffset(CGPoint(x: 0, y: y), animated: false)
            }
        }
    }

    // MARK: Gestures

    @objc private func handleSingleTap(_ gesture: UITapGestureRecognizer) {
        onInteraction?()
        if hudVisible {
            onToggleHUD?()
            return
        }
        if settings.mode == .webtoon {
            onToggleHUD?()
            return
        }
        if isPageZoomed {
            onToggleHUD?()
            return
        }
        let width = max(view.bounds.width, 1)
        let x = gesture.location(in: view).x
        switch tapZoneMode {
        case .swipeOnly:
            onToggleHUD?()
        case .standard:
            if x < width * 0.25 {
                if effectiveRTL {
                    _ = turnPage(forward: true)
                } else {
                    _ = turnPage(forward: false)
                }
            } else if x > width * 0.75 {
                if effectiveRTL {
                    _ = turnPage(forward: false)
                } else {
                    _ = turnPage(forward: true)
                }
            } else {
                onToggleHUD?()
            }
        case .oneHandedForward:
            if x < width * 0.25 || x > width * 0.75 {
                _ = turnPage(forward: true)
            } else {
                onToggleHUD?()
            }
        }
    }

    @objc private func handleDoubleTap(_ gesture: UITapGestureRecognizer) {
        if settings.mode == .webtoon {
            guard let zoom = webtoonZoomScrollView else { return }
            zoom.zoomToggle(at: gesture.location(in: zoom), targetScale: 2.2)
            return
        }
        guard let cv = pageCollectionView else { return }
        let locationInCollection = gesture.location(in: cv)
        let cell: ComicPageCell?
        if let indexPath = cv.indexPathForItem(at: locationInCollection),
           let target = cv.cellForItem(at: indexPath) as? ComicPageCell {
            cell = target
        } else {
            cell = cv.visibleCells.compactMap { $0 as? ComicPageCell }.first
        }
        guard let cell else { return }
        let point = gesture.location(in: cell.zoomScrollView)
        cell.zoomScrollView.zoomToggle(at: point, targetScale: 2.2)
    }

    private func handlePageCellZoomChanged(zoomed: Bool) {
        guard let cv = pageCollectionView else { return }
        if zoomed {
            isPageZoomed = true
        } else {
            let anyZoomed = cv.visibleCells
                .compactMap { $0 as? ComicPageCell }
                .contains { $0.zoomScrollView.zoomScale > 1.01 }
            isPageZoomed = anyZoomed
        }
        cv.isScrollEnabled = !isPageZoomed
    }
}

// MARK: - Collection data source & delegate

extension ComicReaderViewController: UICollectionViewDataSource, UICollectionViewDelegateFlowLayout {
    func numberOfSections(in collectionView: UICollectionView) -> Int {
        1
    }

    func collectionView(_ collectionView: UICollectionView, numberOfItemsInSection section: Int) -> Int {
        if collectionView === pageCollectionView {
            return spreads.count
        }
        if collectionView === webtoonCollectionView {
            return pages.count
        }
        return 0
    }

    func collectionView(_ collectionView: UICollectionView, cellForItemAt indexPath: IndexPath) -> UICollectionViewCell {
        if collectionView === pageCollectionView {
            let cell = collectionView.dequeueReusableCell(
                withReuseIdentifier: ComicPageCell.reuseIdentifier,
                for: indexPath
            ) as! ComicPageCell
            let spreadIndexValue = spreadIndex(forSlot: indexPath.item)
            guard spreads.indices.contains(spreadIndexValue) else { return cell }
            let pageIndices = spreads[spreadIndexValue]
            let color = canvasColor
            cell.configure(
                loader: loader,
                pageIndices: pageIndices,
                isRTL: effectiveRTL,
                trimMargins: settings.trimMargins,
                canvasColor: color
            ) { [weak self] zoomed in
                self?.handlePageCellZoomChanged(zoomed: zoomed)
            }
            return cell
        }

        let cell = collectionView.dequeueReusableCell(
            withReuseIdentifier: ComicWebtoonCell.reuseIdentifier,
            for: indexPath
        ) as! ComicWebtoonCell
        let index = indexPath.item
        let color = canvasColor
        cell.configure(
            loader: loader,
            index: index,
            trimMargins: settings.trimMargins,
            canvasColor: color
        ) { [weak self] resolvedIndex in
            self?.handleWebtoonAspectRatioResolved(resolvedIndex)
        }
        return cell
    }

    func collectionView(
        _ collectionView: UICollectionView,
        layout collectionViewLayout: UICollectionViewLayout,
        sizeForItemAt indexPath: IndexPath
    ) -> CGSize {
        if collectionView === pageCollectionView {
            return collectionView.bounds.size
        }
        if collectionView === webtoonCollectionView {
            let width = max(collectionView.bounds.width, 1)
            let ratio = loader.displayAspectRatio(for: indexPath.item, trimMargins: settings.trimMargins)
                ?? ComicPageLoader.defaultAspectRatio
            return CGSize(width: width, height: max(width * ratio, 1))
        }
        return .zero
    }

    func scrollViewDidScroll(_ scrollView: UIScrollView) {
        guard scrollView === webtoonCollectionView else { return }
        guard !isAdjustingWebtoonLayout, !isProgrammaticWebtoonScroll else { return }
        updateWebtoonPageFromScroll()
    }

    func scrollViewWillBeginDragging(_ scrollView: UIScrollView) {
        if scrollView === webtoonCollectionView {
            isProgrammaticWebtoonScroll = false
        }
    }

    func scrollViewDidEndDecelerating(_ scrollView: UIScrollView) {
        if scrollView === pageCollectionView {
            syncPageFromPageCollection(notify: true)
        }
    }

    func scrollViewDidEndDragging(_ scrollView: UIScrollView, willDecelerate decelerate: Bool) {
        if scrollView === pageCollectionView, !decelerate {
            syncPageFromPageCollection(notify: true)
        }
    }

    func scrollViewDidEndScrollingAnimation(_ scrollView: UIScrollView) {
        if scrollView === pageCollectionView {
            syncPageFromPageCollection(notify: true)
        } else if scrollView === webtoonCollectionView {
            isProgrammaticWebtoonScroll = false
            updateWebtoonPageFromScroll()
        }
    }
}

// MARK: - Helpers

private extension UIColor {
    var isLightCanvas: Bool {
        var red: CGFloat = 0
        var green: CGFloat = 0
        var blue: CGFloat = 0
        var alpha: CGFloat = 0
        guard getRed(&red, green: &green, blue: &blue, alpha: &alpha) else { return false }
        let luminance = 0.2126 * red + 0.7152 * green + 0.0722 * blue
        return luminance > 0.6
    }
}
