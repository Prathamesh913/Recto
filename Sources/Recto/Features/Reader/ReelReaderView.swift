import SwiftUI
import UIKit
import WebKit
import ReadiumShared
import RectoCore

struct ReelReaderView: View {
    let model: ReaderViewModel
    let onExitReel: () -> Void

    @Environment(AppModel.self) private var appModel
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var accessibilityReduceMotion

    @State private var chapterIndex = 0
    @State private var chapterBlocks: [ReelContentBlock] = []
    @State private var beats: [ReelBeat] = []
    @State private var currentBeatIndex: Int? = 0
    @State private var isLoadingChapter = true
    @State private var didBootstrap = false
    @State private var loadGeneration = 0
    @State private var flashedBeatID: String?
    @State private var flashToken: UUID?
    @State private var shareItem: AnnotationWithBook?
    @State private var highlightTarget: ReelHighlightTarget?
    @State private var pendingHighlightQuotes: Set<String> = []
    @State private var imageLoader: ReelImageLoader?
    @State private var lastLayoutKey = ""
    @State private var pendingRestoreProgression: Double?
    @State private var lastTextWidth: CGFloat = 305
    @State private var lastTextHeight: CGFloat = 610
    @State private var pendingNoteAnnotation: Annotation?
    @State private var chapterImageAspectRatios: [String: Double] = [:]

    var body: some View {
        GeometryReader { geometry in
            let safeTop = geometry.safeAreaInsets.top
            let safeBottom = geometry.safeAreaInsets.bottom
            let topContentInset = safeTop + 60
            let bottomContentInset = safeBottom + 78
            let textWidth = max(geometry.size.width - 24 - 64, 180)
            let textHeight = max(geometry.size.height - topContentInset - bottomContentInset, 220)
            let layoutKey = Self.makeLayoutKey(
                size: geometry.size,
                safeTop: safeTop,
                safeBottom: safeBottom,
                fontSize: reelBodyFontSize
            )

            ZStack {
                washGradient(for: currentBeat?.washVariant ?? 0)
                    .ignoresSafeArea()

                if isLoadingChapter && beats.isEmpty {
                    loadingView
                } else if beats.isEmpty {
                    emptyChapterView
                } else {
                    pagingFeed(
                        topContentInset: topContentInset,
                        bottomContentInset: bottomContentInset
                    )
                    if isLoadingChapter {
                        loadingIndicator
                    }
                }
            }
            .overlay(alignment: .top) {
                ProgressiveBlurEdge(
                    edge: .top,
                    height: safeTop + 82,
                    tintColor: edgeTintColor(for: currentBeat?.washVariant ?? 0)
                )
                .ignoresSafeArea(edges: .top)
            }
            .overlay(alignment: .bottom) {
                ProgressiveBlurEdge(
                    edge: .bottom,
                    height: safeBottom + 102,
                    tintColor: edgeTintColor(for: currentBeat?.washVariant ?? 0)
                )
                .ignoresSafeArea(edges: .bottom)
            }
            .overlay(alignment: .top) {
                topBar
                    .padding(.horizontal, 16)
                    .padding(.top, 4)
            }
            .overlay(alignment: .trailing) {
                if !beats.isEmpty {
                    progressRail
                        .padding(.trailing, 12)
                }
            }
            .overlay(alignment: .bottomLeading) {
                if !beats.isEmpty {
                    bottomStats
                        .padding(.leading, 24)
                        .padding(.trailing, 78)
                        .padding(.bottom, 22)
                }
            }
            .overlay(alignment: .bottomTrailing) {
                if !beats.isEmpty {
                    thumbStack
                        .padding(.trailing, 16)
                        .padding(.bottom, 18)
                }
            }
            .task {
                guard !didBootstrap else { return }
                didBootstrap = true
                lastLayoutKey = layoutKey
                lastTextWidth = textWidth
                lastTextHeight = textHeight
                syncImageLoader()
                await loadInitialChapter(textWidth: textWidth, textHeight: textHeight)
            }
            .onChange(of: layoutKey) { _, newKey in
                lastTextWidth = textWidth
                lastTextHeight = textHeight
                guard didBootstrap, newKey != lastLayoutKey else { return }
                lastLayoutKey = newKey
                if !chapterBlocks.isEmpty {
                    let currentProg = currentBeat?.chapterProgression ?? 0
                    pendingRestoreProgression = currentProg
                    repaginateCurrentChapter(textWidth: textWidth, textHeight: textHeight)
                }
            }
            .onChange(of: currentBeatIndex) { oldValue, newValue in
                guard oldValue != newValue, newValue != nil else { return }
                RectoHaptics.selection(enabled: appModel.defaults.hapticsEnabled)
            }
            .sheet(item: $shareItem) { item in
                let book = model.book
                NotesQuoteShareSheet(
                    item: item,
                    book: book,
                    coverURL: book.flatMap { appModel.container.fileStore.coverURL(for: $0) },
                    grayscale: appModel.defaults.einkGrayscaleEnabled
                )
                .rectoAppGrayscale()
            }
            .sheet(item: $highlightTarget, onDismiss: {
                if let pending = pendingNoteAnnotation {
                    pendingNoteAnnotation = nil
                    model.editNote(for: pending)
                }
            }) { target in
                ReelHighlightSheet(
                    model: model,
                    beatText: target.beatText,
                    existingAnnotation: target.existingAnnotation,
                    chapterLabel: chapterLabel,
                    theme: highlightThemeID,
                    isDark: isDark,
                    isGrayscale: isGrayscale,
                    hapticsEnabled: appModel.defaults.hapticsEnabled,
                    onCommit: { selectedText, color, style, existing in
                        await commitReelHighlight(
                            for: target.beat,
                            selectedText: selectedText,
                            color: color,
                            style: style,
                            replacing: existing
                        )
                    },
                    onAddNote: { selectedText, color, style, existing in
                        if let existing {
                            pendingNoteAnnotation = existing
                            highlightTarget = nil
                            return
                        }
                        let saved = await commitReelHighlight(
                            for: target.beat,
                            selectedText: selectedText,
                            color: color,
                            style: style,
                            replacing: nil
                        )
                        pendingNoteAnnotation = saved
                        highlightTarget = nil
                    },
                    onDelete: { annotation in
                        model.deleteAnnotation(id: annotation.id)
                        appModel.bumpDataRevision()
                        highlightTarget = nil
                    }
                )
                .rectoAppGrayscale()
            }
        }
    }

    // MARK: - Sizing & layout helpers

    private static func makeLayoutKey(
        size: CGSize,
        safeTop: CGFloat,
        safeBottom: CGFloat,
        fontSize: CGFloat
    ) -> String {
        let w = Int((size.width / 2).rounded())
        let h = Int((size.height / 2).rounded())
        let t = Int(safeTop.rounded())
        let b = Int(safeBottom.rounded())
        let f = Int((fontSize * 2).rounded())
        return "\(w)x\(h)-\(t)-\(b)-\(f)"
    }

    /// Reading font size for Reel cards, matching normal reader density so
    /// each vertical card holds roughly one book page of prose.
    private var reelBodyFontSize: CGFloat {
        let base = 16.5 * CGFloat(model.resolved.fontSizeScale)
        return min(max(base, 15.0), 20.5)
    }

    // MARK: - Palette & surfaces

    private var isDark: Bool { colorScheme == .dark }

    private var isGrayscale: Bool { appModel.defaults.einkGrayscaleEnabled }

    private var highlightThemeID: ReadingThemeID {
        if isGrayscale { return .eink }
        return isDark ? (model.resolved.themeId.isDark ? model.resolved.themeId : .slate) : .paper
    }

    private var palette: EditorialWashPalette {
        EditorialWashPalette(
            ink: isGrayscale
                ? RectoColors.textPrimary
                : Color(hex: isDark ? "#F5F0E8" : "#181715"),
            muted: isGrayscale
                ? RectoColors.textSecondary
                : Color(hex: isDark ? "#A9A49B" : "#636059"),
            isDark: isDark,
            isGrayscale: isGrayscale,
            themeID: highlightThemeID
        )
    }

    private func edgeTintColor(for variant: Int) -> Color {
        if isGrayscale {
            return RectoColors.bgElevated
        }
        switch variant % 3 {
        case 0:
            return Color(hex: isDark ? "#1B1816" : "#FBF8F3")
        case 1:
            return Color(hex: isDark ? "#181817" : "#FAF7F2")
        default:
            return Color(hex: isDark ? "#1E1916" : "#FCF8F3")
        }
    }

    private func washGradient(for variant: Int) -> LinearGradient {
        if isGrayscale {
            return LinearGradient(
                colors: [RectoColors.bgElevated, RectoColors.bgPrimary],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
        }

        let stops: [Gradient.Stop]
        switch variant % 3 {
        case 0:
            if isDark {
                stops = [
                    .init(color: Color(hex: "#1B1816"), location: 0),
                    .init(color: Color(hex: "#161311"), location: 0.58),
                    .init(color: Color(hex: "#2E1D18"), location: 1),
                ]
            } else {
                stops = [
                    .init(color: Color(hex: "#FBF8F3"), location: 0),
                    .init(color: Color(hex: "#F4ECE1"), location: 0.56),
                    .init(color: Color(hex: "#E8CFC0"), location: 1),
                ]
            }
        case 1:
            if isDark {
                stops = [
                    .init(color: Color(hex: "#181817"), location: 0),
                    .init(color: Color(hex: "#131312"), location: 0.58),
                    .init(color: Color(hex: "#22231F"), location: 1),
                ]
            } else {
                stops = [
                    .init(color: Color(hex: "#FAF7F2"), location: 0),
                    .init(color: Color(hex: "#EFEAE2"), location: 0.58),
                    .init(color: Color(hex: "#E1E0D6"), location: 1),
                ]
            }
        default:
            if isDark {
                stops = [
                    .init(color: Color(hex: "#1E1916"), location: 0),
                    .init(color: Color(hex: "#151210"), location: 0.58),
                    .init(color: Color(hex: "#311F17"), location: 1),
                ]
            } else {
                stops = [
                    .init(color: Color(hex: "#FCF8F3"), location: 0),
                    .init(color: Color(hex: "#F2E6DA"), location: 0.62),
                    .init(color: Color(hex: "#E5C7B6"), location: 1),
                ]
            }
        }

        return LinearGradient(
            stops: stops,
            startPoint: UnitPoint(x: 0.396, y: 0),
            endPoint: UnitPoint(x: 0.604, y: 1)
        )
    }

    // MARK: - Paging feed

    private func pagingFeed(
        topContentInset: CGFloat,
        bottomContentInset: CGFloat
    ) -> some View {
        let chapterLink = currentChapterLink
        return ScrollView(.vertical, showsIndicators: false) {
            LazyVStack(spacing: 0) {
                ForEach(Array(beats.enumerated()), id: \.offset) { index, beat in
                    ReelBeatCard(
                        beat: beat,
                        chapterLabel: chapterLabel,
                        chapterLink: chapterLink,
                        imageLoader: imageLoader,
                        matchingAnnotations: matchingAnnotations(for: beat),
                        isFlashing: flashedBeatID == beat.id,
                        isFinalBeat: index == beats.count - 1,
                        hasNextChapter: hasNextChapter,
                        bodyFontSize: reelBodyFontSize,
                        topInset: topContentInset,
                        bottomInset: bottomContentInset,
                        gradient: washGradient(for: beat.washVariant),
                        palette: palette,
                        reduceMotion: accessibilityReduceMotion,
                        onDoubleTap: { handleDoubleTap(on: beat) },
                        onOpenLightbox: { payload in
                            model.lightbox = payload
                        },
                        onNextChapter: { advanceToNextChapter() }
                    )
                    .containerRelativeFrame([.horizontal, .vertical])
                }
            }
            .scrollTargetLayout()
        }
        .scrollTargetBehavior(.paging)
        .scrollPosition(id: $currentBeatIndex)
        .scrollIndicators(.hidden)
        .ignoresSafeArea()
        .id(chapterIndex)
    }

    // MARK: - Floating chrome

    private var topBar: some View {
        HStack(spacing: 12) {
            circularGlassButton(
                systemName: "chevron.left",
                label: "Back to Library"
            ) {
                Task { @MainActor in await model.close() }
            }

            VStack(alignment: .leading, spacing: 2) {
                Text(model.book?.title ?? "Untitled")
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(palette.ink)
                    .lineLimit(1)
                    .truncationMode(.tail)
                Text("\(chapterLabel) · \(chapterETA)")
                    .font(.system(size: 11, weight: .medium))
                    .monospacedDigit()
                    .foregroundStyle(palette.muted)
                    .lineLimit(1)
                    .truncationMode(.tail)
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            circularGlassButton(
                systemName: "book.pages",
                label: "Switch to page view"
            ) {
                onExitReel()
            }
        }
    }

    private var progressRail: some View {
        GeometryReader { proxy in
            ZStack(alignment: .top) {
                Capsule(style: .continuous)
                    .fill(palette.muted.opacity(isDark ? 0.22 : 0.16))
                Capsule(style: .continuous)
                    .fill(RectoColors.accent)
                    .frame(height: proxy.size.height * progressFraction)
            }
        }
        .frame(width: 3, height: 156)
        .clipShape(Capsule(style: .continuous))
        .animation(
            accessibilityReduceMotion ? nil : .easeOut(duration: 0.24),
            value: progressFraction
        )
        .accessibilityHidden(true)
    }

    private var bottomStats: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text("\(percent)% · \(chapterETA)")
                .font(.system(size: 12.5, weight: .semibold))
                .monospacedDigit()
                .foregroundStyle(palette.ink)
            Text("\(Int(model.measuredWordsPerMinute.rounded())) WPM")
                .font(.system(size: 11, weight: .medium))
                .monospacedDigit()
                .foregroundStyle(palette.muted)
        }
        .lineLimit(1)
        .minimumScaleFactor(0.78)
        .allowsHitTesting(false)
    }

    private var thumbStack: some View {
        VStack(spacing: 10) {
            if let beat = currentBeat, !beat.isMedia {
                let hasHighlight = !matchingAnnotations(for: beat).isEmpty
                circularGlassButton(
                    systemName: "highlighter",
                    label: hasHighlight ? "Edit highlight" : "Highlight passage",
                    active: hasHighlight
                ) {
                    presentHighlightSelector(for: beat)
                }
            }

            circularGlassButton(
                systemName: model.isCurrentLocationBookmarked ? "bookmark.fill" : "bookmark",
                label: model.isCurrentLocationBookmarked ? "Remove bookmark" : "Add bookmark"
            ) {
                Task { @MainActor in await model.toggleBookmark() }
            }

            if let beat = currentBeat, !beat.isMedia {
                circularGlassButton(
                    systemName: "square.and.arrow.up",
                    label: "Share quote"
                ) {
                    presentShareSheet(for: beat)
                }
            }
        }
    }

    private func circularGlassButton(
        systemName: String,
        label: String,
        active: Bool = false,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(active ? RectoColors.onAccent : palette.ink)
                .frame(width: 44, height: 44)
                .background {
                    glassCircleBackground(active: active)
                }
                .contentShape(Circle())
        }
        .buttonStyle(RectoTactileButtonStyle(reduceMotion: accessibilityReduceMotion))
        .accessibilityLabel(label)
    }

    @ViewBuilder
    private func glassCircleBackground(active: Bool) -> some View {
        if active {
            Circle()
                .fill(RectoColors.accent)
                .shadow(color: Color.black.opacity(isDark ? 0.24 : 0.10), radius: 8, x: 0, y: 4)
        } else if #available(iOS 26.0, *) {
            Color.clear
                .glassEffect(.regular.interactive(), in: Circle())
        } else {
            Circle()
                .fill(.ultraThinMaterial)
                .overlay(Circle().strokeBorder(RectoColors.hairline, lineWidth: 0.5))
                .shadow(color: Color.black.opacity(isDark ? 0.24 : 0.08), radius: 10, x: 0, y: 4)
        }
    }

    // MARK: - Loading & fallback

    private var loadingView: some View {
        ProgressView()
            .progressViewStyle(.circular)
            .tint(palette.ink)
            .scaleEffect(0.9)
            .accessibilityLabel("Loading chapter")
    }

    private var loadingIndicator: some View {
        ProgressView()
            .progressViewStyle(.circular)
            .tint(palette.ink)
            .scaleEffect(0.75)
            .padding(12)
            .background(.ultraThinMaterial, in: Capsule(style: .continuous))
            .accessibilityLabel("Loading chapter")
    }

    private var emptyChapterView: some View {
        VStack(spacing: 16) {
            Text("No readable content in this chapter.")
                .font(.system(size: 16, weight: .medium))
                .foregroundStyle(palette.ink)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)

            Button {
                onExitReel()
            } label: {
                Text("Switch to Page View")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(RectoColors.onAccent)
                    .padding(.horizontal, 20)
                    .frame(height: 44)
                    .background(RectoColors.accent, in: Capsule(style: .continuous))
                    .contentShape(Rectangle())
            }
            .buttonStyle(RectoTactileButtonStyle(reduceMotion: accessibilityReduceMotion))
            .accessibilityLabel("Switch to Page View")
        }
        .padding(.horizontal, 32)
    }

    // MARK: - Beat state

    private var safeBeatIndex: Int {
        guard !beats.isEmpty else { return 0 }
        return min(max(currentBeatIndex ?? 0, 0), beats.count - 1)
    }

    private var currentBeat: ReelBeat? {
        guard beats.indices.contains(safeBeatIndex) else { return nil }
        return beats[safeBeatIndex]
    }

    private var currentChapterLink: ReadiumShared.Link? {
        guard let publication = model.publication,
              chapterIndex >= 0,
              chapterIndex < publication.readingOrder.count else {
            return nil
        }
        return publication.readingOrder[chapterIndex]
    }

    private var progressFraction: Double {
        guard !beats.isEmpty else { return 0 }
        return Double(safeBeatIndex + 1) / Double(max(beats.count, 1))
    }

    private var percent: Int {
        Int((progressFraction * 100).rounded())
    }

    private var chapterLabel: String {
        guard let publication = model.publication,
              chapterIndex >= 0,
              chapterIndex < publication.readingOrder.count else {
            return model.chapterTitle.isEmpty ? "Chapter \(chapterIndex + 1)" : model.chapterTitle
        }
        return chapterTitle(for: chapterIndex, publication: publication)
    }

    private var hasNextChapter: Bool {
        guard let publication = model.publication else { return false }
        return chapterIndex + 1 < publication.readingOrder.count
    }

    private var chapterETA: String {
        guard !beats.isEmpty else { return "—" }
        let remaining = beats.dropFirst(safeBeatIndex + 1)
        guard !remaining.isEmpty else { return "End of chapter" }
        let remainingWords = remaining.reduce(0) { total, beat in
            guard !beat.isMedia else { return total }
            return total + beat.text.split(whereSeparator: { $0.isWhitespace }).count
        }
        guard remainingWords > 0 else { return "End of chapter" }
        let wordsPerMinute = max(model.measuredWordsPerMinute, 1)
        let seconds = max(Int((Double(remainingWords) / wordsPerMinute * 60).rounded()), 1)
        if seconds < 60 {
            return "\(seconds)s left"
        }
        return "\(Int((Double(seconds) / 60).rounded(.up)))m left"
    }

    // MARK: - Chapter loading & pagination

    private func syncImageLoader() {
        guard let publication = model.publication else {
            imageLoader = nil
            return
        }
        if imageLoader?.matches(publication: publication) == true {
            return
        }
        imageLoader = ReelImageLoader(publication: publication)
    }

    private func loadInitialChapter(textWidth: CGFloat, textHeight: CGFloat) async {
        guard let publication = model.publication, !publication.readingOrder.isEmpty else {
            chapterBlocks = []
            beats = []
            currentBeatIndex = nil
            isLoadingChapter = false
            return
        }
        let start = resolveInitialChapterIndex(in: publication)
        chapterIndex = start
        currentBeatIndex = 0
        await loadChapter(
            startingAt: start,
            allowSkippingEmpty: true,
            hopsRemaining: 3,
            textWidth: textWidth,
            textHeight: textHeight
        )
    }

    private func resolveInitialChapterIndex(in publication: Publication) -> Int {
        let order = publication.readingOrder
        guard !order.isEmpty else { return 0 }
        guard let currentHref = model.currentLocation?.href.string else { return 0 }
        let target = strippedFragment(currentHref)
        if let match = order.firstIndex(where: { link in
            let linkHref = strippedFragment(link.url().string)
            return linkHref == target
                || linkHref.removingPercentEncoding == target.removingPercentEncoding
        }) {
            return match
        }
        return 0
    }

    private func strippedFragment(_ value: String) -> String {
        guard let hashIndex = value.firstIndex(of: "#") else { return value }
        return String(value[..<hashIndex])
    }

    private func chapterTitle(for index: Int, publication: Publication) -> String {
        let order = publication.readingOrder
        guard index >= 0, index < order.count else { return "Chapter \(index + 1)" }
        let link = order[index]
        let href = link.url().string
        if let title = model.tocTitleByHref[href]?.trimmingCharacters(in: .whitespacesAndNewlines),
           !title.isEmpty {
            return title
        }
        if let title = link.title?.trimmingCharacters(in: .whitespacesAndNewlines),
           !title.isEmpty {
            return title
        }
        return "Chapter \(index + 1)"
    }

    private func loadChapter(
        startingAt start: Int,
        allowSkippingEmpty: Bool,
        hopsRemaining: Int,
        textWidth: CGFloat,
        textHeight: CGFloat
    ) async {
        guard let publication = model.publication else {
            chapterBlocks = []
            beats = []
            currentBeatIndex = nil
            isLoadingChapter = false
            return
        }
        let order = publication.readingOrder
        guard !order.isEmpty else {
            chapterBlocks = []
            beats = []
            currentBeatIndex = nil
            isLoadingChapter = false
            return
        }

        loadGeneration += 1
        let generation = loadGeneration
        isLoadingChapter = true
        chapterBlocks = []
        beats = []
        currentBeatIndex = 0

        var index = min(max(start, 0), order.count - 1)
        var hops = max(hopsRemaining, 0)

        while index < order.count {
            let link = order[index]
            var blocks: [ReelContentBlock] = []
            if let resource = publication.get(link),
               case let .success(html) = await resource.read().asString() {
                blocks = ReelBeatExtractor.extractBlocks(fromHTML: html)
            }

            guard generation == loadGeneration else { return }

            if !blocks.isEmpty || !allowSkippingEmpty || hops == 0 {
                // Pre-inspect image dimensions for this chapter so wide, thin
                // heading banners (like "CHAPTER 1") embed cleanly at the top
                // of the opening text page instead of creating a blank page.
                var ratios: [String: Double] = [:]
                if let loader = imageLoader {
                    for block in blocks {
                        if case let .image(src, _) = block {
                            let media = await loader.load(src: src, relativeTo: link)
                            if case let .image(uiImage, _) = media,
                               uiImage.size.height > 0 {
                                ratios[src] = Double(uiImage.size.width / uiImage.size.height)
                            }
                        }
                    }
                }
                guard generation == loadGeneration else { return }

                chapterIndex = index
                chapterBlocks = blocks
                chapterImageAspectRatios = ratios
                let paginated = paginate(
                    blocks: blocks,
                    chapterIndex: index,
                    textWidth: textWidth,
                    textHeight: textHeight
                )
                beats = paginated
                currentBeatIndex = paginated.isEmpty ? nil : 0
                isLoadingChapter = false
                return
            }

            let nextIndex = index + 1
            guard nextIndex < order.count else {
                chapterIndex = index
                chapterBlocks = []
                beats = []
                currentBeatIndex = nil
                isLoadingChapter = false
                return
            }
            index = nextIndex
            hops -= 1
        }

        if generation == loadGeneration {
            chapterBlocks = []
            beats = []
            currentBeatIndex = nil
            isLoadingChapter = false
        }
    }

    private func repaginateCurrentChapter(textWidth: CGFloat, textHeight: CGFloat) {
        let targetProg = pendingRestoreProgression ?? currentBeat?.chapterProgression ?? 0
        pendingRestoreProgression = nil
        let paginated = paginate(
            blocks: chapterBlocks,
            chapterIndex: chapterIndex,
            textWidth: textWidth,
            textHeight: textHeight
        )
        beats = paginated
        guard !paginated.isEmpty else {
            currentBeatIndex = nil
            return
        }
        let nearestIndex = paginated.enumerated().min { lhs, rhs in
            abs(lhs.element.chapterProgression - targetProg) < abs(rhs.element.chapterProgression - targetProg)
        }?.offset ?? 0
        currentBeatIndex = nearestIndex
    }

    private func paginate(
        blocks: [ReelContentBlock],
        chapterIndex: Int,
        textWidth: CGFloat,
        textHeight: CGFloat
    ) -> [ReelBeat] {
        // Reserve modest vertical allowance for first-page chapter eyebrow and
        // final-page "Next Chapter" button so zero text ever clips.
        ReelViewportPaginator.paginate(
            blocks: blocks,
            chapterIndex: chapterIndex,
            textWidth: textWidth,
            regularTextHeight: textHeight - 10,
            firstPageTextHeight: max(textHeight - 36, 160),
            fontSize: reelBodyFontSize,
            imageAspectRatios: chapterImageAspectRatios
        )
    }

    private func advanceToNextChapter() {
        guard let publication = model.publication, !isLoadingChapter else { return }
        let nextIndex = chapterIndex + 1
        guard nextIndex < publication.readingOrder.count else { return }
        let width = lastTextWidth
        let height = lastTextHeight
        chapterIndex = nextIndex
        currentBeatIndex = 0
        flashedBeatID = nil
        Task { @MainActor in
            await loadChapter(
                startingAt: nextIndex,
                allowSkippingEmpty: true,
                hopsRemaining: 3,
                textWidth: width,
                textHeight: height
            )
        }
    }

    // MARK: - Highlighting

    private func trimmedQuote(_ text: String) -> String {
        text.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func matchingAnnotations(for beat: ReelBeat) -> [Annotation] {
        guard !beat.isMedia else { return [] }
        let pageText = trimmedQuote(beat.text)
        guard !pageText.isEmpty else { return [] }
        let pendingMatch = pendingHighlightQuotes.contains(pageText)
        var results = model.annotations.filter { ann in
            let q = trimmedQuote(ann.quoteExact)
            guard !q.isEmpty else { return false }
            return pageText.contains(q)
        }
        if pendingMatch && !results.contains(where: { trimmedQuote($0.quoteExact) == pageText }) {
            results.append(makeTransientAnnotation(for: beat, quote: pageText, color: model.lastUsedColor, style: model.selectedStyle))
        }
        return results
    }

    private func exactAnnotation(for beat: ReelBeat, quote: String) -> Annotation? {
        let target = trimmedQuote(quote)
        return model.annotations.first { trimmedQuote($0.quoteExact) == target }
    }

    private func presentHighlightSelector(for beat: ReelBeat) {
        let existing = matchingAnnotations(for: beat).first {
            !pendingHighlightQuotes.contains(trimmedQuote($0.quoteExact))
        }
        highlightTarget = ReelHighlightTarget(
            beat: beat,
            beatText: beat.text,
            existingAnnotation: existing
        )
    }

    private func handleDoubleTap(on beat: ReelBeat) {
        guard !beat.isMedia else { return }
        triggerFlash(for: beat)
        let pageQuote = trimmedQuote(beat.text)
        guard exactAnnotation(for: beat, quote: pageQuote) == nil,
              !pendingHighlightQuotes.contains(pageQuote) else {
            return
        }
        RectoHaptics.impact(.light, enabled: appModel.defaults.hapticsEnabled)
        Task { @MainActor in
            _ = await commitReelHighlight(
                for: beat,
                selectedText: beat.text,
                color: model.lastUsedColor,
                style: model.selectedStyle,
                replacing: nil
            )
        }
    }

    @discardableResult
    private func commitReelHighlight(
        for beat: ReelBeat,
        selectedText: String,
        color: HighlightColorKey,
        style: AnnotationStyle,
        replacing existing: Annotation?
    ) async -> Annotation? {
        let quote = trimmedQuote(selectedText)
        guard !quote.isEmpty else { return nil }

        model.lastUsedColor = color
        model.selectedStyle = style

        // If editing an existing annotation whose exact text still matches, update it in place.
        if let existing, trimmedQuote(existing.quoteExact) == quote,
           let idx = model.annotations.firstIndex(where: { $0.id == existing.id }) {
            model.annotations[idx].colorKey = color
            model.annotations[idx].style = style
            model.annotations[idx].updatedAtMs = nowMs()
            let updated = model.annotations[idx]
            RectoHaptics.selection(enabled: appModel.defaults.hapticsEnabled)
            try? await appModel.container.annotationRepo.save(updated)
            appModel.bumpDataRevision()
            return updated
        }

        // If another annotation already matches this exact quote, update its color/style.
        if let dup = exactAnnotation(for: beat, quote: quote),
           let idx = model.annotations.firstIndex(where: { $0.id == dup.id }) {
            model.annotations[idx].colorKey = color
            model.annotations[idx].style = style
            model.annotations[idx].updatedAtMs = nowMs()
            let updated = model.annotations[idx]
            RectoHaptics.selection(enabled: appModel.defaults.hapticsEnabled)
            try? await appModel.container.annotationRepo.save(updated)
            appModel.bumpDataRevision()
            return updated
        }

        // Otherwise create a brand-new annotation for the selected text.
        guard let annotation = makeAnnotation(for: beat, quote: quote, color: color, style: style) else {
            return nil
        }

        pendingHighlightQuotes.insert(quote)
        defer { pendingHighlightQuotes.remove(quote) }

        do {
            try await appModel.container.annotationRepo.save(annotation)
            // If the user explicitly narrowed an existing whole-page highlight, replace it cleanly.
            if let existing, trimmedQuote(existing.quoteExact) != quote {
                model.deleteAnnotation(id: existing.id)
            }
            model.annotations.append(annotation)
            appModel.bumpDataRevision()
            RectoHaptics.selection(enabled: appModel.defaults.hapticsEnabled)
            triggerFlash(for: beat)
            return annotation
        } catch {
            return nil
        }
    }

    private func makeAnnotation(
        for beat: ReelBeat,
        quote: String,
        color: HighlightColorKey,
        style: AnnotationStyle
    ) -> Annotation? {
        guard let book = model.book,
              let publication = model.publication,
              let locator = makeLocator(for: beat, quote: quote, publication: publication) else {
            return nil
        }
        let now = nowMs()
        return Annotation(
            bookId: book.id,
            locatorJson: LocatorCodec.encode(locator),
            totalProgression: overallProgression(for: beat, publication: publication),
            chapterTitle: chapterLabel,
            quoteExact: quote,
            quotePrefix: nil,
            quoteSuffix: nil,
            noteBody: nil,
            colorKey: color,
            style: style,
            deviceId: appModel.container.deviceID,
            createdAtMs: now,
            updatedAtMs: now
        )
    }

    private func makeLocator(for beat: ReelBeat, quote: String, publication: Publication) -> Locator? {
        let order = publication.readingOrder
        guard chapterIndex >= 0, chapterIndex < order.count else { return nil }
        let link = order[chapterIndex]
        let mediaType = link.mediaType ?? MediaType("application/xhtml+xml")!
        return Locator(
            href: link.url(),
            mediaType: mediaType,
            title: chapterLabel,
            locations: Locator.Locations(
                progression: beat.chapterProgression,
                totalProgression: overallProgression(for: beat, publication: publication)
            ),
            text: Locator.Text(highlight: quote)
        )
    }

    private func overallProgression(for beat: ReelBeat, publication: Publication) -> Double {
        let count = max(publication.readingOrder.count, 1)
        let chapterShare = 1.0 / Double(count)
        let value = Double(chapterIndex) * chapterShare + beat.chapterProgression * chapterShare
        return min(max(value, 0), 1)
    }

    private func triggerFlash(for beat: ReelBeat) {
        let token = UUID()
        flashToken = token
        if accessibilityReduceMotion {
            flashedBeatID = beat.id
        } else {
            withAnimation(.easeOut(duration: 0.16)) {
                flashedBeatID = beat.id
            }
        }
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 260_000_000)
            guard flashToken == token else { return }
            if accessibilityReduceMotion {
                flashedBeatID = nil
            } else {
                withAnimation(.easeOut(duration: 0.22)) {
                    flashedBeatID = nil
                }
            }
        }
    }

    // MARK: - Sharing

    private func presentShareSheet(for beat: ReelBeat) {
        let existing = matchingAnnotations(for: beat).first
        let annotation = existing ?? makeTransientAnnotation(
            for: beat,
            quote: beat.text,
            color: model.lastUsedColor,
            style: model.selectedStyle
        )
        let bookTitle = model.book?.title ?? "Unknown"
        let bookAuthors = model.book?.authors ?? ""
        shareItem = AnnotationWithBook(
            annotation: annotation,
            bookTitle: bookTitle,
            bookAuthors: bookAuthors
        )
    }

    private func makeTransientAnnotation(
        for beat: ReelBeat,
        quote: String,
        color: HighlightColorKey,
        style: AnnotationStyle
    ) -> Annotation {
        let now = nowMs()
        let locator = model.publication.flatMap { makeLocator(for: beat, quote: quote, publication: $0) }
        let progression = model.publication.map {
            overallProgression(for: beat, publication: $0)
        } ?? 0
        return Annotation(
            bookId: model.book?.id ?? "",
            locatorJson: locator.map(LocatorCodec.encode) ?? "{}",
            totalProgression: progression,
            chapterTitle: chapterLabel,
            quoteExact: quote,
            quotePrefix: nil,
            quoteSuffix: nil,
            noteBody: nil,
            colorKey: color,
            style: style,
            deviceId: appModel.container.deviceID,
            createdAtMs: now,
            updatedAtMs: now
        )
    }
}

// MARK: - Highlight target

private struct ReelHighlightTarget: Identifiable {
    let id = UUID()
    let beat: ReelBeat
    let beatText: String
    let existingAnnotation: Annotation?
}

// MARK: - Palette

private struct EditorialWashPalette {
    let ink: Color
    let muted: Color
    let isDark: Bool
    let isGrayscale: Bool
    let themeID: ReadingThemeID

    var flashFill: Color {
        Color(hex: "#FFF0D2", alpha: 0.24)
    }

    func highlightBackground(for key: HighlightColorKey) -> Color {
        if isGrayscale {
            return RectoColors.textPrimary.opacity(isDark ? 0.22 : 0.14)
        }
        return RectoHighlightSpecs.spec(for: key).fillColor(for: themeID)
    }

    func highlightUnderline(for key: HighlightColorKey) -> Color {
        if isGrayscale {
            return RectoColors.textPrimary
        }
        return RectoHighlightSpecs.spec(for: key).baseColor(for: themeID)
    }
}

// MARK: - Progressive blur edge

/// Smooth progressive blur + wash-color veil separating floating chrome from
/// scrolling card typography on both the top and bottom edges.
private struct ProgressiveBlurEdge: View {
    enum Edge {
        case top
        case bottom
    }

    let edge: Edge
    let height: CGFloat
    let tintColor: Color

    var body: some View {
        let startPoint: UnitPoint = edge == .top ? .top : .bottom
        let endPoint: UnitPoint = edge == .top ? .bottom : .top

        ZStack {
            Rectangle()
                .fill(.ultraThinMaterial)
                .mask(
                    LinearGradient(
                        stops: [
                            .init(color: .white.opacity(0.95), location: 0.0),
                            .init(color: .white.opacity(0.55), location: 0.45),
                            .init(color: .clear, location: 1.0),
                        ],
                        startPoint: startPoint,
                        endPoint: endPoint
                    )
                )

            Rectangle()
                .fill(.ultraThinMaterial)
                .mask(
                    LinearGradient(
                        stops: [
                            .init(color: .white, location: 0.0),
                            .init(color: .white.opacity(0.65), location: 0.52),
                            .init(color: .clear, location: 0.78),
                        ],
                        startPoint: startPoint,
                        endPoint: endPoint
                    )
                )

            LinearGradient(
                stops: [
                    .init(color: tintColor.opacity(0.84), location: 0.0),
                    .init(color: tintColor.opacity(0.46), location: 0.52),
                    .init(color: tintColor.opacity(0.0), location: 1.0),
                ],
                startPoint: startPoint,
                endPoint: endPoint
            )
        }
        .frame(height: height)
        .frame(maxWidth: .infinity)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

// MARK: - Viewport-accurate paginator

private enum ReelViewportPaginator {
    static let lineSpacing: CGFloat = 3.5
    static let paragraphSpacing: CGFloat = 9
    static let bannerAspectThreshold: Double = 2.4

    static func literataFont(size: CGFloat) -> UIFont {
        UIFont(name: "Literata", size: size)
            ?? UIFont(name: "Georgia", size: size)
            ?? UIFont.systemFont(ofSize: size)
    }

    static func paragraphStyle(lineSpacing: CGFloat) -> NSParagraphStyle {
        let style = NSMutableParagraphStyle()
        style.lineSpacing = lineSpacing
        style.paragraphSpacing = 0
        style.lineBreakMode = .byWordWrapping
        return style
    }

    static func measuredHeight(
        ofParagraphs paragraphs: [String],
        width: CGFloat,
        font: UIFont
    ) -> CGFloat {
        guard !paragraphs.isEmpty else { return 0 }
        let attrs: [NSAttributedString.Key: Any] = [
            .font: font,
            .paragraphStyle: paragraphStyle(lineSpacing: lineSpacing),
            .kern: -0.1,
        ]
        var total: CGFloat = 0
        for (idx, paragraph) in paragraphs.enumerated() {
            let rect = NSAttributedString(string: paragraph, attributes: attrs).boundingRect(
                with: CGSize(width: width, height: .greatestFiniteMagnitude),
                options: [.usesLineFragmentOrigin, .usesFontLeading],
                context: nil
            )
            total += ceil(rect.height)
            if idx > 0 {
                total += paragraphSpacing
            }
        }
        return total
    }

    static func paginate(
        blocks: [ReelContentBlock],
        chapterIndex: Int,
        textWidth: CGFloat,
        regularTextHeight: CGFloat,
        firstPageTextHeight: CGFloat,
        fontSize: CGFloat,
        imageAspectRatios: [String: Double] = [:]
    ) -> [ReelBeat] {
        let font = literataFont(size: fontSize)

        struct TextPage {
            var paragraphs: [String]
            var bannerSrc: String?
            var bannerAlt: String?
            var bannerRatio: Double?
        }

        enum RawPage {
            case text(TextPage)
            case image(src: String, alt: String?)
            case svg(markup: String, alt: String?)
        }

        var pages: [RawPage] = []
        var currentParagraphs: [String] = []
        var pendingBanner: (src: String, alt: String?, ratio: Double)?

        func currentLimit() -> CGFloat {
            var limit = pages.isEmpty ? firstPageTextHeight : regularTextHeight
            if let banner = pendingBanner {
                let estimatedHeight = min(max(textWidth / CGFloat(max(banner.ratio, 1)), 28), 110)
                limit -= (estimatedHeight + 16)
            }
            return max(limit, 120)
        }

        func flush() {
            if !currentParagraphs.isEmpty {
                pages.append(.text(TextPage(
                    paragraphs: currentParagraphs,
                    bannerSrc: pendingBanner?.src,
                    bannerAlt: pendingBanner?.alt,
                    bannerRatio: pendingBanner?.ratio
                )))
                currentParagraphs = []
                pendingBanner = nil
            }
        }

        func appendUnit(_ unit: String) {
            let cleaned = unit.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !cleaned.isEmpty else { return }

            let limit = currentLimit()
            var candidate = currentParagraphs
            candidate.append(cleaned)
            if measuredHeight(ofParagraphs: candidate, width: textWidth, font: font) <= limit {
                currentParagraphs = candidate
                return
            }

            if currentParagraphs.isEmpty {
                // Single paragraph exceeds an entire page: split cleanly at sentence boundaries.
                let sentences = ReelBeatExtractor.splitSentences(cleaned)
                var sentenceChunk = ""
                for sentence in sentences {
                    let sLimit = currentLimit()
                    let proposed = sentenceChunk.isEmpty ? sentence : (sentenceChunk + " " + sentence)
                    if measuredHeight(ofParagraphs: [proposed], width: textWidth, font: font) <= sLimit {
                        sentenceChunk = proposed
                    } else if !sentenceChunk.isEmpty {
                        currentParagraphs = [sentenceChunk]
                        flush()
                        sentenceChunk = sentence
                    } else {
                        currentParagraphs = [sentence]
                        flush()
                        sentenceChunk = ""
                    }
                }
                if !sentenceChunk.isEmpty {
                    currentParagraphs = [sentenceChunk]
                }
            } else {
                flush()
                appendUnit(cleaned)
            }
        }

        for block in blocks {
            switch block {
            case .sceneBreak:
                flush()
            case let .image(src, alt):
                if let ratio = imageAspectRatios[src], ratio >= bannerAspectThreshold {
                    flush()
                    pendingBanner = (src: src, alt: alt, ratio: ratio)
                } else {
                    flush()
                    pages.append(.image(src: src, alt: alt))
                }
            case let .svg(markup, alt):
                flush()
                pages.append(.svg(markup: markup, alt: alt))
            case let .text(paragraph):
                appendUnit(paragraph)
            }
        }
        flush()

        // If a chapter ended with only a banner image and no following prose, emit it as a standalone media card.
        if let banner = pendingBanner {
            pages.append(.image(src: banner.src, alt: banner.alt))
            pendingBanner = nil
        }

        let total = pages.count
        return pages.enumerated().map { index, page in
            let progression = min(max(Double(index) / Double(max(total - 1, 1)), 0), 1)
            switch page {
            case let .text(textPage):
                let joined = textPage.paragraphs.joined(separator: "\n")
                let isShort = textPage.paragraphs.count == 1 && joined.count <= 135 && textPage.bannerSrc == nil
                return ReelBeat(
                    id: "ch-\(chapterIndex)-p-\(index)",
                    index: index,
                    text: joined,
                    isShort: isShort,
                    chapterProgression: progression,
                    washVariant: index % 3,
                    kind: .text,
                    leadingBannerSrc: textPage.bannerSrc,
                    leadingBannerAlt: textPage.bannerAlt,
                    leadingBannerAspectRatio: textPage.bannerRatio
                )
            case let .image(src, alt):
                return ReelBeat(
                    id: "ch-\(chapterIndex)-img-\(index)",
                    index: index,
                    text: alt ?? "",
                    isShort: false,
                    chapterProgression: progression,
                    washVariant: index % 3,
                    kind: .image(src: src, alt: alt)
                )
            case let .svg(markup, alt):
                return ReelBeat(
                    id: "ch-\(chapterIndex)-svg-\(index)",
                    index: index,
                    text: alt ?? "",
                    isShort: false,
                    chapterProgression: progression,
                    washVariant: index % 3,
                    kind: .svg(markup: markup, alt: alt)
                )
            }
        }
    }
}

// MARK: - Media loader & cache

@MainActor
private final class ReelImageLoader {
    enum LoadedMedia {
        case image(UIImage, Data)
        case svg(String)
        case failed
    }

    private let publication: Publication
    private var cache: [String: LoadedMedia] = [:]

    init(publication: Publication) {
        self.publication = publication
    }

    func matches(publication: Publication) -> Bool {
        ObjectIdentifier(self.publication) == ObjectIdentifier(publication)
    }

    func load(src: String, relativeTo chapterLink: ReadiumShared.Link?) async -> LoadedMedia {
        let cacheKey = "\(chapterLink?.url().string ?? "")::\(src)"
        if let cached = cache[cacheKey] {
            return cached
        }

        let resource = resolveResource(src: src, relativeTo: chapterLink)
        guard let resource, case let .success(data) = await resource.read() else {
            cache[cacheKey] = .failed
            return .failed
        }

        let lowerSrc = src.lowercased()
        let looksLikeSVG = lowerSrc.hasSuffix(".svg")
            || String(data: data.prefix(256), encoding: .utf8)?.lowercased().contains("<svg") == true
        if looksLikeSVG, let svgString = String(data: data, encoding: .utf8) {
            let loaded: LoadedMedia = .svg(svgString)
            cache[cacheKey] = loaded
            return loaded
        }

        if let image = UIImage(data: data) {
            let loaded: LoadedMedia = .image(image, data)
            cache[cacheKey] = loaded
            return loaded
        }

        cache[cacheKey] = .failed
        return .failed
    }

    private func resolveResource(src: String, relativeTo chapterLink: ReadiumShared.Link?) -> Resource? {
        let trimmed = src.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }

        // 1. Standard Readium relative resolution against the chapter document URL.
        if let chapterURL = chapterLink?.url().relativeURL,
           let relativeImg = RelativeURL(string: trimmed) ?? RelativeURL(path: trimmed),
           let resolved = chapterURL.resolve(relativeImg),
           let resource = publication.get(resolved) {
            return resource
        }

        // 2. Fallback: direct path lookup (handles EPUBs with leading slashes or root-relative paths).
        let stripped = trimmed.hasPrefix("/") ? String(trimmed.dropFirst()) : trimmed
        if let direct = RelativeURL(string: stripped) ?? RelativeURL(path: stripped),
           let resource = publication.get(direct) {
            return resource
        }

        // 3. Fallback: percent-decoded direct lookup.
        if let decoded = stripped.removingPercentEncoding,
           let rel = RelativeURL(path: decoded),
           let resource = publication.get(rel) {
            return resource
        }

        return nil
    }
}

// MARK: - Single Editorial Wash card (text or media)

private struct ReelBeatCard: View {
    let beat: ReelBeat
    let chapterLabel: String
    let chapterLink: ReadiumShared.Link?
    let imageLoader: ReelImageLoader?
    let matchingAnnotations: [Annotation]
    let isFlashing: Bool
    let isFinalBeat: Bool
    let hasNextChapter: Bool
    let bodyFontSize: CGFloat
    let topInset: CGFloat
    let bottomInset: CGFloat
    let gradient: LinearGradient
    let palette: EditorialWashPalette
    let reduceMotion: Bool
    let onDoubleTap: () -> Void
    let onOpenLightbox: (LightboxPayload) -> Void
    let onNextChapter: () -> Void

    @State private var loadedMedia: ReelImageLoader.LoadedMedia?
    @State private var loadedBanner: ReelImageLoader.LoadedMedia?

    private var eyebrow: String? {
        if beat.index == 0 && beat.leadingBannerSrc == nil { return chapterLabel }
        if isFinalBeat && hasNextChapter { return "Chapter Complete" }
        return nil
    }

    private var paragraphs: [String] {
        beat.text.components(separatedBy: "\n").filter { !$0.isEmpty }
    }

    private var showsOpeningQuoteMark: Bool {
        guard !beat.isMedia, beat.isShort, let first = beat.text.first else { return false }
        return !["“", "\"", "‘", "'"].contains(first)
    }

    private var textSize: CGFloat {
        beat.isShort ? min(bodyFontSize + 4.0, 23) : bodyFontSize
    }

    var body: some View {
        ZStack {
            gradient
            if beat.isMedia {
                mediaContent
            } else {
                cardContent
            }
            if isFlashing {
                palette.flashFill
                    .transition(reduceMotion ? .identity : .opacity)
                    .allowsHitTesting(false)
            }
        }
        .clipped()
        .contentShape(Rectangle())
        .onTapGesture(count: 2) {
            onDoubleTap()
        }
    }

    // MARK: Text page

    private var cardContent: some View {
        ViewThatFits(in: .vertical) {
            contentColumn
            ScrollView(.vertical, showsIndicators: false) {
                contentColumn
            }
            .scrollBounceBehavior(.basedOnSize)
        }
    }

    private var contentColumn: some View {
        VStack(alignment: .leading, spacing: 0) {
            if let eyebrow {
                Text(eyebrow)
                    .font(.system(size: 10.5, weight: .bold))
                    .tracking(0.84)
                    .textCase(.uppercase)
                    .foregroundStyle(RectoColors.accent)
                    .padding(.bottom, 12)
            }

            if beat.leadingBannerSrc != nil {
                bannerHeader
                    .padding(.bottom, 16)
            }

            if showsOpeningQuoteMark {
                Text("“")
                    .font(RectoType.serif(48, weight: .regular))
                    .foregroundStyle(palette.ink.opacity(0.24))
                    .padding(.bottom, 6)
                    .accessibilityHidden(true)
            }

            VStack(alignment: .leading, spacing: ReelViewportPaginator.paragraphSpacing) {
                ForEach(Array(paragraphs.enumerated()), id: \.offset) { _, paragraph in
                    Text(highlightedAttributedText(for: paragraph))
                        .font(RectoType.readingSerif(textSize, weight: .regular, relativeTo: .body))
                        .lineSpacing(ReelViewportPaginator.lineSpacing)
                        .tracking(-0.1)
                        .foregroundStyle(palette.ink)
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }

            if isFinalBeat && hasNextChapter {
                Button(action: onNextChapter) {
                    Text("Next Chapter →")
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(RectoColors.onAccent)
                        .padding(.horizontal, 15)
                        .frame(height: 44)
                        .background(RectoColors.accent, in: Capsule(style: .continuous))
                        .contentShape(Rectangle())
                }
                .buttonStyle(RectoTactileButtonStyle(reduceMotion: reduceMotion))
                .padding(.top, 20)
                .accessibilityLabel("Next Chapter")
            }

            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .padding(.leading, 24)
        .padding(.trailing, 64)
        .padding(.top, topInset)
        .padding(.bottom, bottomInset)
        .task(id: beat.leadingBannerSrc) {
            guard let src = beat.leadingBannerSrc, let loader = imageLoader else { return }
            loadedBanner = await loader.load(src: src, relativeTo: chapterLink)
        }
    }

    @ViewBuilder
    private var bannerHeader: some View {
        switch loadedBanner {
        case let .image(uiImage, data):
            Button {
                onOpenLightbox(LightboxPayload(imageData: data, svg: nil, caption: beat.leadingBannerAlt, title: beat.leadingBannerAlt))
            } label: {
                Image(uiImage: uiImage)
                    .resizable()
                    .scaledToFit()
                    .frame(maxWidth: .infinity, maxHeight: 96, alignment: .leading)
                    .padding(.vertical, palette.isDark ? 6 : 0)
                    .padding(.horizontal, palette.isDark ? 8 : 0)
                    .background {
                        if palette.isDark {
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .fill(Color(hex: "#FAF7F2"))
                        }
                    }
            }
            .buttonStyle(.plain)
            .accessibilityLabel(beat.leadingBannerAlt ?? chapterLabel)
        default:
            Color.clear
                .frame(height: 36)
        }
    }

    private func highlightedAttributedText(for segment: String) -> AttributedString {
        var attributed = AttributedString(segment)
        guard !matchingAnnotations.isEmpty else { return attributed }

        for annotation in matchingAnnotations {
            let quote = annotation.quoteExact.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !quote.isEmpty else { continue }
            let candidateQuotes = quote.contains("\n")
                ? quote.components(separatedBy: "\n").map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
                : [quote]
            for piece in candidateQuotes {
                var searchStart = segment.startIndex
                while searchStart < segment.endIndex,
                      let found = segment.range(of: piece, range: searchStart..<segment.endIndex) {
                    if let attrStart = AttributedString.Index(found.lowerBound, within: attributed),
                       let attrEnd = AttributedString.Index(found.upperBound, within: attributed) {
                        if annotation.style == .underline {
                            attributed[attrStart..<attrEnd].underlineStyle = Text.LineStyle(
                                pattern: .solid,
                                color: palette.highlightUnderline(for: annotation.colorKey)
                            )
                        } else {
                            attributed[attrStart..<attrEnd].backgroundColor = palette.highlightBackground(for: annotation.colorKey)
                        }
                    }
                    searchStart = found.upperBound
                }
            }
        }
        return attributed
    }

    // MARK: Media page (images & SVGs)

    private var mediaContent: some View {
        VStack(spacing: 16) {
            if let eyebrow {
                Text(eyebrow)
                    .font(.system(size: 10.5, weight: .bold))
                    .tracking(0.84)
                    .textCase(.uppercase)
                    .foregroundStyle(RectoColors.accent)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }

            Spacer(minLength: 0)

            mediaFrame

            if let caption = mediaCaption {
                Text(caption)
                    .font(.footnote)
                    .foregroundStyle(palette.muted)
                    .multilineTextAlignment(.center)
                    .lineLimit(3)
                    .padding(.horizontal, 8)
            }

            if isFinalBeat && hasNextChapter {
                Button(action: onNextChapter) {
                    Text("Next Chapter →")
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(RectoColors.onAccent)
                        .padding(.horizontal, 15)
                        .frame(height: 44)
                        .background(RectoColors.accent, in: Capsule(style: .continuous))
                        .contentShape(Rectangle())
                }
                .buttonStyle(RectoTactileButtonStyle(reduceMotion: reduceMotion))
                .accessibilityLabel("Next Chapter")
            }

            Spacer(minLength: 0)
        }
        .padding(.horizontal, 24)
        .padding(.top, topInset)
        .padding(.bottom, bottomInset)
        .task(id: beat.id) {
            await loadMediaIfNeeded()
        }
    }

    private var mediaCaption: String? {
        switch beat.kind {
        case let .image(_, alt), let .svg(_, alt):
            let trimmed = alt?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            guard !trimmed.isEmpty else { return nil }
            let lower = trimmed.lowercased()
            // Suppress raw publisher cataloging alt strings and redundant chapter labels.
            if lower.hasPrefix("book title,") || lower == chapterLabel.lowercased() {
                return nil
            }
            if trimmed.count > 100 && trimmed.filter({ $0 == "," }).count >= 3 {
                return nil
            }
            return trimmed
        case .text:
            return nil
        }
    }

    @ViewBuilder
    private var mediaFrame: some View {
        switch beat.kind {
        case let .svg(markup, alt):
            Button {
                onOpenLightbox(LightboxPayload(imageData: nil, svg: markup, caption: alt, title: alt))
            } label: {
                SVGInlineCardView(svg: markup, isDark: palette.isDark)
                    .frame(maxWidth: .infinity, maxHeight: 460)
                    .background(
                        RoundedRectangle(cornerRadius: RectoRadius.sheet, style: .continuous)
                            .fill(palette.isDark ? Color(hex: "#FAF7F2") : Color.white.opacity(0.92))
                    )
                    .clipShape(RoundedRectangle(cornerRadius: RectoRadius.sheet, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: RectoRadius.sheet, style: .continuous)
                            .strokeBorder(RectoColors.hairline, lineWidth: 0.5)
                    )
            }
            .buttonStyle(.plain)
            .accessibilityLabel(alt ?? "Illustration. Tap to zoom.")

        case let .image(_, alt):
            switch loadedMedia {
            case let .image(uiImage, data):
                Button {
                    onOpenLightbox(LightboxPayload(imageData: data, svg: nil, caption: alt, title: alt))
                } label: {
                    Image(uiImage: uiImage)
                        .resizable()
                        .scaledToFit()
                        .padding(palette.isDark ? 10 : 0)
                        .background(
                            RoundedRectangle(cornerRadius: RectoRadius.sheet, style: .continuous)
                                .fill(palette.isDark ? Color(hex: "#FAF7F2") : Color.white.opacity(0.55))
                        )
                        .clipShape(RoundedRectangle(cornerRadius: RectoRadius.sheet, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: RectoRadius.sheet, style: .continuous)
                                .strokeBorder(RectoColors.hairline, lineWidth: 0.5)
                        )
                        .shadow(color: Color.black.opacity(palette.isDark ? 0.28 : 0.08), radius: 14, y: 6)
                        .frame(maxWidth: .infinity, maxHeight: 500)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(alt ?? "Book illustration. Tap to zoom.")

            case let .svg(svgMarkup):
                Button {
                    onOpenLightbox(LightboxPayload(imageData: nil, svg: svgMarkup, caption: alt, title: alt))
                } label: {
                    SVGInlineCardView(svg: svgMarkup, isDark: palette.isDark)
                        .frame(maxWidth: .infinity, maxHeight: 460)
                        .background(
                            RoundedRectangle(cornerRadius: RectoRadius.sheet, style: .continuous)
                                .fill(palette.isDark ? Color(hex: "#FAF7F2") : Color.white.opacity(0.92))
                        )
                        .clipShape(RoundedRectangle(cornerRadius: RectoRadius.sheet, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: RectoRadius.sheet, style: .continuous)
                                .strokeBorder(RectoColors.hairline, lineWidth: 0.5)
                        )
                }
                .buttonStyle(.plain)
                .accessibilityLabel(alt ?? "Book illustration. Tap to zoom.")

            case .failed:
                VStack(spacing: 8) {
                    Image(systemName: "photo")
                        .font(.system(size: 24))
                        .foregroundStyle(palette.muted)
                    Text("Illustration unavailable")
                        .font(.footnote)
                        .foregroundStyle(palette.muted)
                }
                .frame(maxWidth: .infinity, minHeight: 160)

            case nil:
                ProgressView()
                    .tint(palette.ink)
                    .frame(maxWidth: .infinity, minHeight: 200)
            }

        case .text:
            EmptyView()
        }
    }

    private func loadMediaIfNeeded() async {
        guard case let .image(src, _) = beat.kind, let loader = imageLoader else { return }
        loadedMedia = await loader.load(src: src, relativeTo: chapterLink)
    }
}

// MARK: - Inline SVG preview card

private struct SVGInlineCardView: UIViewRepresentable {
    let svg: String
    let isDark: Bool

    private var cleanedSVG: String {
        svg
            .replacingOccurrences(of: #"<\?xml[^>]*\?>"#, with: "", options: .regularExpression)
            .replacingOccurrences(of: #"<!DOCTYPE[^>]*>"#, with: "", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    func makeUIView(context: Context) -> WKWebView {
        let webView = WKWebView(frame: .zero, configuration: WKWebViewConfiguration())
        webView.isOpaque = false
        webView.backgroundColor = .clear
        webView.scrollView.isScrollEnabled = false
        webView.isUserInteractionEnabled = false
        let bg = isDark ? "#FAF7F2" : "transparent"
        let html = """
        <!doctype html>
        <html>
        <head>
        <meta name="viewport" content="width=device-width, initial-scale=1.0">
        <style>
          html, body { margin: 0; padding: 0; background: \(bg); width: 100%; height: 100%; overflow: hidden; }
          body { display: flex; align-items: center; justify-content: center; box-sizing: border-box; padding: 12px; }
          svg { max-width: 100%; max-height: 100%; width: auto; height: auto; }
        </style>
        </head>
        <body>\(cleanedSVG)</body>
        </html>
        """
        webView.loadHTMLString(html, baseURL: nil)
        return webView
    }

    func updateUIView(_ uiView: WKWebView, context: Context) {}
}

// MARK: - Highlight selector sheet (normal-mode palette + precise line selection)

private struct ReelHighlightSheet: View {
    let model: ReaderViewModel
    let beatText: String
    let existingAnnotation: Annotation?
    let chapterLabel: String
    let theme: ReadingThemeID
    let isDark: Bool
    let isGrayscale: Bool
    let hapticsEnabled: Bool
    let onCommit: (String, HighlightColorKey, AnnotationStyle, Annotation?) async -> Annotation?
    let onAddNote: (String, HighlightColorKey, AnnotationStyle, Annotation?) async -> Void
    let onDelete: (Annotation) -> Void

    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var selectedText: String
    @State private var selectedStyle: AnnotationStyle
    @State private var selectAllTrigger = 0
    @State private var isSaving = false

    init(
        model: ReaderViewModel,
        beatText: String,
        existingAnnotation: Annotation?,
        chapterLabel: String,
        theme: ReadingThemeID,
        isDark: Bool,
        isGrayscale: Bool,
        hapticsEnabled: Bool,
        onCommit: @escaping (String, HighlightColorKey, AnnotationStyle, Annotation?) async -> Annotation?,
        onAddNote: @escaping (String, HighlightColorKey, AnnotationStyle, Annotation?) async -> Void,
        onDelete: @escaping (Annotation) -> Void
    ) {
        self.model = model
        self.beatText = beatText
        self.existingAnnotation = existingAnnotation
        self.chapterLabel = chapterLabel
        self.theme = theme
        self.isDark = isDark
        self.isGrayscale = isGrayscale
        self.hapticsEnabled = hapticsEnabled
        self.onCommit = onCommit
        self.onAddNote = onAddNote
        self.onDelete = onDelete
        let initial = existingAnnotation?.quoteExact.trimmingCharacters(in: .whitespacesAndNewlines)
        let resolvedInitial = (initial?.isEmpty == false && beatText.contains(initial!)) ? initial! : beatText
        _selectedText = State(initialValue: resolvedInitial)
        _selectedStyle = State(initialValue: existingAnnotation?.style ?? model.selectedStyle)
    }

    private var style: ReaderOverlayStyle {
        ReaderOverlayStyle(theme: model.themeSpec)
    }

    private var isWholePageSelected: Bool {
        selectedText.trimmingCharacters(in: .whitespacesAndNewlines)
            == beatText.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var selectedWordCount: Int {
        selectedText.split(whereSeparator: { $0.isWhitespace }).count
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 14) {
                // Normal-mode highlight toolbar: 4 color swatches, underline toggle, note, copy, delete
                highlightToolbar
                    .padding(.horizontal, 16)
                    .padding(.top, 4)

                HStack {
                    Text(isWholePageSelected ? "Whole page selected" : "\(selectedWordCount) words selected")
                        .font(.caption.weight(.medium))
                        .monospacedDigit()
                        .foregroundStyle(style.secondary)

                    Spacer()

                    if !isWholePageSelected {
                        Button("Select whole page") {
                            selectedText = beatText
                            selectAllTrigger += 1
                        }
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(style.accent)
                        .frame(minHeight: 32)
                    }
                }
                .padding(.horizontal, 20)

                // Native selectable passage view pre-selected to the full page (or existing quote).
                SelectablePassageTextView(
                    text: beatText,
                    initialSelection: selectedText,
                    selectAllTrigger: selectAllTrigger,
                    isDark: isDark,
                    accentColor: isGrayscale ? RectoColors.textPrimary : RectoColors.accent,
                    onSelectionChange: { updated in
                        let trimmed = updated.trimmingCharacters(in: .whitespacesAndNewlines)
                        if !trimmed.isEmpty {
                            selectedText = updated
                        }
                    }
                )
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
                .background(
                    RoundedRectangle(cornerRadius: RectoRadius.sheet, style: .continuous)
                        .fill(isDark ? Color(hex: "#1B1816") : Color(hex: "#FBF8F3"))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: RectoRadius.sheet, style: .continuous)
                        .strokeBorder(style.hairline, lineWidth: 0.5)
                )
                .padding(.horizontal, 16)
                .padding(.bottom, 12)
            }
            .background(style.surface.ignoresSafeArea())
            .navigationTitle("Highlight")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
            }
        }
        .presentationDetents([.fraction(0.76), .large])
        .presentationDragIndicator(.visible)
    }

    private var highlightToolbar: some View {
        HStack(spacing: 0) {
            ForEach(HighlightColorKey.allCases) { key in
                let spec = RectoHighlightSpecs.spec(for: key)
                let isSelected = existingAnnotation?.colorKey == key
                Button {
                    guard !isSaving else { return }
                    isSaving = true
                    Task { @MainActor in
                        _ = await onCommit(selectedText, key, selectedStyle, existingAnnotation)
                        isSaving = false
                        dismiss()
                    }
                } label: {
                    Circle()
                        .fill(spec.swatchColor)
                        .frame(width: 24, height: 24)
                        .overlay(
                            Circle()
                                .stroke(isSelected ? style.ink : Color.black.opacity(0.15), lineWidth: isSelected ? 2 : 0.5)
                        )
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(RectoTactileButtonStyle(reduceMotion: reduceMotion))
                .accessibilityLabel("Highlight \(spec.label)")
                .accessibilityAddTraits(isSelected ? .isSelected : [])
            }

            Rectangle()
                .fill(style.hairline)
                .frame(width: 1, height: 24)
                .padding(.horizontal, 2)

            Button {
                selectedStyle = selectedStyle == .underline ? .highlight : .underline
            } label: {
                Image(systemName: "underline")
                    .font(.system(size: 16, weight: .regular))
                    .foregroundStyle(selectedStyle == .underline ? style.accent : style.ink)
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .background(
                        selectedStyle == .underline ? style.accent.opacity(0.15) : Color.clear,
                        in: RoundedRectangle(cornerRadius: 8, style: .continuous)
                    )
                    .contentShape(Rectangle())
            }
            .buttonStyle(RectoTactileButtonStyle(reduceMotion: reduceMotion))
            .accessibilityLabel("Underline style")
            .accessibilityAddTraits(selectedStyle == .underline ? .isSelected : [])

            Button {
                guard !isSaving else { return }
                isSaving = true
                Task { @MainActor in
                    await onAddNote(selectedText, existingAnnotation?.colorKey ?? model.lastUsedColor, selectedStyle, existingAnnotation)
                    isSaving = false
                }
            } label: {
                Image(systemName: "square.and.pencil")
                    .font(.system(size: 16, weight: .regular))
                    .foregroundStyle(style.ink)
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(RectoTactileButtonStyle(reduceMotion: reduceMotion))
            .accessibilityLabel(existingAnnotation?.hasNote == true ? "Edit note" : "Add note")

            Button {
                UIPasteboard.general.string = selectedText
                RectoHaptics.selection(enabled: hapticsEnabled)
                dismiss()
            } label: {
                Image(systemName: "doc.on.doc")
                    .font(.system(size: 16, weight: .regular))
                    .foregroundStyle(style.ink)
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(RectoTactileButtonStyle(reduceMotion: reduceMotion))
            .accessibilityLabel("Copy passage")

            if let existingAnnotation {
                Button {
                    onDelete(existingAnnotation)
                    dismiss()
                } label: {
                    Image(systemName: "trash")
                        .font(.system(size: 16, weight: .regular))
                        .foregroundStyle(style.destructive)
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(RectoTactileButtonStyle(reduceMotion: reduceMotion))
                .accessibilityLabel("Delete highlight")
            }
        }
        .padding(.horizontal, 4)
        .frame(maxWidth: .infinity)
        .frame(height: 52)
        .background(style.surface)
        .clipShape(RoundedRectangle(cornerRadius: RectoRadius.sheet, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: RectoRadius.sheet, style: .continuous)
                .strokeBorder(style.hairline, lineWidth: 0.5)
        )
        .shadow(color: style.shadow, radius: 10, y: 3)
    }
}

private struct SelectablePassageTextView: UIViewRepresentable {
    let text: String
    let initialSelection: String
    let selectAllTrigger: Int
    let isDark: Bool
    let accentColor: Color
    let onSelectionChange: (String) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(onSelectionChange: onSelectionChange)
    }

    func makeUIView(context: Context) -> UITextView {
        let textView = UITextView()
        textView.delegate = context.coordinator
        textView.isEditable = false
        textView.isSelectable = true
        textView.backgroundColor = .clear
        textView.showsVerticalScrollIndicator = true
        textView.textContainerInset = UIEdgeInsets(top: 6, left: 4, bottom: 6, right: 4)
        textView.textContainer.lineFragmentPadding = 0
        textView.tintColor = UIColor(accentColor)

        let paragraph = NSMutableParagraphStyle()
        paragraph.lineSpacing = ReelViewportPaginator.lineSpacing
        paragraph.paragraphSpacing = ReelViewportPaginator.paragraphSpacing
        let font = ReelViewportPaginator.literataFont(size: 16.5)
        let color = isDark ? UIColor(red: 0.96, green: 0.94, blue: 0.91, alpha: 1) : UIColor(red: 0.09, green: 0.09, blue: 0.08, alpha: 1)
        textView.attributedText = NSAttributedString(
            string: text,
            attributes: [
                .font: font,
                .foregroundColor: color,
                .paragraphStyle: paragraph,
            ]
        )

        context.coordinator.lastTrigger = selectAllTrigger
        DispatchQueue.main.async {
            textView.becomeFirstResponder()
            if let range = text.range(of: initialSelection) {
                textView.selectedRange = NSRange(range, in: text)
            } else {
                textView.selectedRange = NSRange(location: 0, length: (text as NSString).length)
            }
        }
        return textView
    }

    func updateUIView(_ uiView: UITextView, context: Context) {
        if context.coordinator.lastTrigger != selectAllTrigger {
            context.coordinator.lastTrigger = selectAllTrigger
            uiView.becomeFirstResponder()
            uiView.selectedRange = NSRange(location: 0, length: (text as NSString).length)
            onSelectionChange(text)
        }
    }

    final class Coordinator: NSObject, UITextViewDelegate {
        let onSelectionChange: (String) -> Void
        var lastTrigger = 0

        init(onSelectionChange: @escaping (String) -> Void) {
            self.onSelectionChange = onSelectionChange
        }

        func textViewDidChangeSelection(_ textView: UITextView) {
            let range = textView.selectedRange
            guard range.length > 0,
                  let text = textView.text,
                  let swiftRange = Range(range, in: text) else {
                return
            }
            onSelectionChange(String(text[swiftRange]))
        }
    }
}
