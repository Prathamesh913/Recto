import SwiftUI
import ReadiumShared
import RectoCore

struct ReelReaderView: View {
    let model: ReaderViewModel
    let onExitReel: () -> Void

    @Environment(AppModel.self) private var appModel
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var accessibilityReduceMotion

    @State private var chapterIndex = 0
    @State private var beats: [ReelBeat] = []
    @State private var currentBeatIndex: Int? = 0
    @State private var isLoadingChapter = true
    @State private var didBootstrap = false
    @State private var loadGeneration = 0
    @State private var flashedBeatID: String?
    @State private var flashToken: UUID?
    @State private var shareItem: AnnotationWithBook?
    @State private var pendingHighlightQuotes: Set<String> = []

    var body: some View {
        ZStack {
            washGradient(for: currentBeat?.washVariant ?? 0)
                .ignoresSafeArea()

            if isLoadingChapter && beats.isEmpty {
                loadingView
            } else if beats.isEmpty {
                emptyChapterView
            } else {
                pagingFeed
                if isLoadingChapter {
                    loadingIndicator
                }
            }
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
                    .padding(.bottom, 30)
            }
        }
        .overlay(alignment: .bottomTrailing) {
            if !beats.isEmpty {
                thumbStack
                    .padding(.trailing, 16)
                    .padding(.bottom, 24)
            }
        }
        .task {
            guard !didBootstrap else { return }
            didBootstrap = true
            await loadInitialChapter()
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
    }

    // MARK: - Palette & surfaces

    private var isDark: Bool { colorScheme == .dark }

    private var isGrayscale: Bool { appModel.defaults.einkGrayscaleEnabled }

    private var palette: EditorialWashPalette {
        EditorialWashPalette(
            ink: isGrayscale
                ? RectoColors.textPrimary
                : Color(hex: isDark ? "#F5F0E8" : "#181715"),
            muted: isGrayscale
                ? RectoColors.textSecondary
                : Color(hex: isDark ? "#A9A49B" : "#636059"),
            isDark: isDark,
            isGrayscale: isGrayscale
        )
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

    private var pagingFeed: some View {
        ScrollView(.vertical, showsIndicators: false) {
            LazyVStack(spacing: 0) {
                ForEach(Array(beats.enumerated()), id: \.offset) { index, beat in
                    ReelBeatCard(
                        beat: beat,
                        chapterLabel: chapterLabel,
                        isHighlighted: isHighlighted(beat),
                        isFlashing: flashedBeatID == beat.id,
                        isFinalBeat: index == beats.count - 1,
                        hasNextChapter: hasNextChapter,
                        gradient: washGradient(for: beat.washVariant),
                        palette: palette,
                        reduceMotion: accessibilityReduceMotion,
                        onDoubleTap: { handleDoubleTap(on: beat) },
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
            Text("\(safeBeatIndex + 1) / \(max(beats.count, 1)) · \(percent)%")
                .font(.system(size: 12.5, weight: .semibold))
                .monospacedDigit()
                .foregroundStyle(palette.ink)
            Text("Read reel · \(Int(model.measuredWordsPerMinute.rounded())) WPM · \(chapterETA)")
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
            circularGlassButton(
                systemName: "highlighter",
                label: currentBeatIsHighlighted ? "Remove highlight" : "Highlight",
                active: currentBeatIsHighlighted
            ) {
                guard let beat = currentBeat else { return }
                toggleHighlight(for: beat)
            }

            circularGlassButton(
                systemName: model.isCurrentLocationBookmarked ? "bookmark.fill" : "bookmark",
                label: model.isCurrentLocationBookmarked ? "Remove bookmark" : "Add bookmark"
            ) {
                Task { @MainActor in await model.toggleBookmark() }
            }

            circularGlassButton(
                systemName: "square.and.arrow.up",
                label: "Share quote"
            ) {
                presentShareSheet()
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
            .accessibilityLabel("Extracting chapter")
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
            Text("No readable text in this chapter.")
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

    private var currentBeatIsHighlighted: Bool {
        currentBeat.map { isHighlighted($0) } ?? false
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
            total + beat.text.split(whereSeparator: { $0.isWhitespace }).count
        }
        let wordsPerMinute = max(model.measuredWordsPerMinute, 1)
        let seconds = max(Int((Double(remainingWords) / wordsPerMinute * 60).rounded()), 1)
        if seconds < 60 {
            return "\(seconds)s left"
        }
        return "\(Int((Double(seconds) / 60).rounded(.up)))m left"
    }

    // MARK: - Chapter loading

    private func loadInitialChapter() async {
        guard let publication = model.publication, !publication.readingOrder.isEmpty else {
            beats = []
            currentBeatIndex = nil
            isLoadingChapter = false
            return
        }
        let start = resolveInitialChapterIndex(in: publication)
        chapterIndex = start
        currentBeatIndex = 0
        await loadChapter(startingAt: start, allowSkippingEmpty: true, hopsRemaining: 3)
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
        hopsRemaining: Int
    ) async {
        guard let publication = model.publication else {
            beats = []
            currentBeatIndex = nil
            isLoadingChapter = false
            return
        }
        let order = publication.readingOrder
        guard !order.isEmpty else {
            beats = []
            currentBeatIndex = nil
            isLoadingChapter = false
            return
        }

        loadGeneration += 1
        let generation = loadGeneration
        isLoadingChapter = true
        beats = []
        currentBeatIndex = 0

        var index = min(max(start, 0), order.count - 1)
        var hops = max(hopsRemaining, 0)

        while index < order.count {
            let link = order[index]
            let title = chapterTitle(for: index, publication: publication)
            var extracted: [ReelBeat] = []
            if let resource = publication.get(link),
               case let .success(html) = await resource.read().asString() {
                extracted = ReelBeatExtractor.extract(
                    fromHTML: html,
                    chapterTitle: title,
                    chapterIndex: index
                )
            }

            guard generation == loadGeneration else { return }

            if !extracted.isEmpty || !allowSkippingEmpty || hops == 0 {
                chapterIndex = index
                beats = extracted
                currentBeatIndex = extracted.isEmpty ? nil : 0
                isLoadingChapter = false
                return
            }

            let nextIndex = index + 1
            guard nextIndex < order.count else {
                chapterIndex = index
                beats = []
                currentBeatIndex = nil
                isLoadingChapter = false
                return
            }
            index = nextIndex
            hops -= 1
        }

        if generation == loadGeneration {
            beats = []
            currentBeatIndex = nil
            isLoadingChapter = false
        }
    }

    private func advanceToNextChapter() {
        guard let publication = model.publication, !isLoadingChapter else { return }
        let nextIndex = chapterIndex + 1
        guard nextIndex < publication.readingOrder.count else { return }
        chapterIndex = nextIndex
        currentBeatIndex = 0
        flashedBeatID = nil
        Task { @MainActor in
            await loadChapter(
                startingAt: nextIndex,
                allowSkippingEmpty: true,
                hopsRemaining: 3
            )
        }
    }

    // MARK: - Highlighting

    private func trimmedQuote(_ text: String) -> String {
        text.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func matchingAnnotation(for beat: ReelBeat) -> Annotation? {
        let quote = trimmedQuote(beat.text)
        return model.annotations.first { trimmedQuote($0.quoteExact) == quote }
    }

    private func isHighlighted(_ beat: ReelBeat) -> Bool {
        let quote = trimmedQuote(beat.text)
        if pendingHighlightQuotes.contains(quote) { return true }
        return model.annotations.contains { trimmedQuote($0.quoteExact) == quote }
    }

    private func handleDoubleTap(on beat: ReelBeat) {
        triggerFlash(for: beat)
        guard !isHighlighted(beat) else { return }
        RectoHaptics.impact(.light, enabled: appModel.defaults.hapticsEnabled)
        addHighlight(for: beat)
    }

    private func toggleHighlight(for beat: ReelBeat) {
        if matchingAnnotation(for: beat) != nil {
            removeHighlight(for: beat)
            RectoHaptics.selection(enabled: appModel.defaults.hapticsEnabled)
            return
        }
        let quote = trimmedQuote(beat.text)
        guard !pendingHighlightQuotes.contains(quote) else { return }
        addHighlight(for: beat)
        triggerFlash(for: beat)
        RectoHaptics.selection(enabled: appModel.defaults.hapticsEnabled)
    }

    private func addHighlight(for beat: ReelBeat) {
        let quote = trimmedQuote(beat.text)
        guard !pendingHighlightQuotes.contains(quote),
              matchingAnnotation(for: beat) == nil,
              let annotation = makeAnnotation(for: beat) else {
            return
        }
        pendingHighlightQuotes.insert(quote)
        Task { @MainActor in
            defer { pendingHighlightQuotes.remove(quote) }
            do {
                try await appModel.container.annotationRepo.save(annotation)
                model.annotations.append(annotation)
                appModel.bumpDataRevision()
            } catch {
                // On failure, the pending state clears and the beat stays unhighlighted.
            }
        }
    }

    private func removeHighlight(for beat: ReelBeat) {
        guard let existing = matchingAnnotation(for: beat) else { return }
        model.deleteAnnotation(id: existing.id)
        appModel.bumpDataRevision()
    }

    private func makeAnnotation(for beat: ReelBeat) -> Annotation? {
        guard let book = model.book,
              let publication = model.publication,
              let locator = makeLocator(for: beat, publication: publication) else {
            return nil
        }
        let now = nowMs()
        return Annotation(
            bookId: book.id,
            locatorJson: LocatorCodec.encode(locator),
            totalProgression: overallProgression(for: beat, publication: publication),
            chapterTitle: chapterLabel,
            quoteExact: beat.text,
            quotePrefix: nil,
            quoteSuffix: nil,
            noteBody: nil,
            colorKey: .ochre,
            style: .highlight,
            deviceId: appModel.container.deviceID,
            createdAtMs: now,
            updatedAtMs: now
        )
    }

    private func makeLocator(for beat: ReelBeat, publication: Publication) -> Locator? {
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
            text: Locator.Text(highlight: beat.text)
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

    private func presentShareSheet() {
        guard let beat = currentBeat else { return }
        let annotation = matchingAnnotation(for: beat) ?? makeTransientAnnotation(for: beat)
        let bookTitle = model.book?.title ?? "Unknown"
        let bookAuthors = model.book?.authors ?? ""
        shareItem = AnnotationWithBook(
            annotation: annotation,
            bookTitle: bookTitle,
            bookAuthors: bookAuthors
        )
    }

    private func makeTransientAnnotation(for beat: ReelBeat) -> Annotation {
        let now = nowMs()
        let locator = model.publication.flatMap { makeLocator(for: beat, publication: $0) }
        let progression = model.publication.map {
            overallProgression(for: beat, publication: $0)
        } ?? 0
        return Annotation(
            bookId: model.book?.id ?? "",
            locatorJson: locator.map(LocatorCodec.encode) ?? "{}",
            totalProgression: progression,
            chapterTitle: chapterLabel,
            quoteExact: beat.text,
            quotePrefix: nil,
            quoteSuffix: nil,
            noteBody: nil,
            colorKey: .ochre,
            style: .highlight,
            deviceId: appModel.container.deviceID,
            createdAtMs: now,
            updatedAtMs: now
        )
    }
}

// MARK: - Palette

private struct EditorialWashPalette {
    let ink: Color
    let muted: Color
    let isDark: Bool
    let isGrayscale: Bool

    var highlightFill: Color {
        if isGrayscale {
            return RectoColors.textPrimary.opacity(isDark ? 0.22 : 0.14)
        }
        return isDark
            ? Color(hex: "#FFE096", alpha: 0.26)
            : Color(hex: "#D9A53A", alpha: 0.32)
    }

    var flashFill: Color {
        Color(hex: "#FFF0D2", alpha: 0.24)
    }
}

// MARK: - Single Editorial Wash beat card

private struct ReelBeatCard: View {
    let beat: ReelBeat
    let chapterLabel: String
    let isHighlighted: Bool
    let isFlashing: Bool
    let isFinalBeat: Bool
    let hasNextChapter: Bool
    let gradient: LinearGradient
    let palette: EditorialWashPalette
    let reduceMotion: Bool
    let onDoubleTap: () -> Void
    let onNextChapter: () -> Void

    private var eyebrow: String {
        if beat.index == 0 { return chapterLabel }
        if isFinalBeat && hasNextChapter { return "Chapter Complete" }
        return "Beat \(beat.index + 1)"
    }

    private var paragraphs: [String] {
        beat.text.components(separatedBy: "\n\n").filter { !$0.isEmpty }
    }

    private var showsOpeningQuoteMark: Bool {
        guard beat.isShort, let first = beat.text.first else { return false }
        return !["“", "\"", "‘", "'"].contains(first)
    }

    private var textSize: CGFloat {
        beat.isShort ? 24 : 19
    }

    var body: some View {
        ZStack {
            gradient
            cardContent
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
            Text(eyebrow)
                .font(.system(size: 10.5, weight: .bold))
                .tracking(0.84)
                .textCase(.uppercase)
                .foregroundStyle(RectoColors.accent)
                .padding(.bottom, 16)

            if showsOpeningQuoteMark {
                Text("“")
                    .font(RectoType.serif(52, weight: .regular))
                    .foregroundStyle(palette.ink.opacity(0.24))
                    .padding(.bottom, 6)
                    .accessibilityHidden(true)
            }

            VStack(alignment: .leading, spacing: 14) {
                ForEach(Array(paragraphs.enumerated()), id: \.offset) { _, paragraph in
                    Text(paragraph)
                        .font(RectoType.readingSerif(textSize, weight: .regular, relativeTo: .body))
                        .lineSpacing(beat.isShort ? 5 : 5.5)
                        .tracking(-0.2)
                        .foregroundStyle(palette.ink)
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .padding(.horizontal, isHighlighted ? 8 : 0)
            .padding(.vertical, isHighlighted ? 6 : 0)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(isHighlighted ? palette.highlightFill : Color.clear)
            )
            .animation(
                reduceMotion ? nil : .easeOut(duration: 0.18),
                value: isHighlighted
            )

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
                .padding(.top, 22)
                .accessibilityLabel("Next Chapter")
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.leading, 24)
        .padding(.trailing, 48)
        .padding(.top, 88)
        .padding(.bottom, 132)
    }
}
