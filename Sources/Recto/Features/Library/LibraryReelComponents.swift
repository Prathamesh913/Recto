import SwiftUI
import UIKit
import RectoCore

// MARK: - Shelf presentation helpers

enum LibraryShelf {
    static func filter(for status: BookStatus) -> LibraryFilter {
        switch status {
        case .reading: return .reading
        case .unread: return .unread
        case .finished: return .finished
        }
    }

    static func tabTitle(for filter: LibraryFilter) -> String {
        switch filter {
        case .all: return "All"
        case .reading: return "Reading"
        case .unread: return "Up next"
        case .finished: return "Finished"
        case .unassigned: return "Unassigned"
        }
    }

    static func statusName(for status: BookStatus) -> String {
        switch status {
        case .reading: return "Reading"
        case .unread: return "Up next"
        case .finished: return "Finished"
        }
    }

    static func detail(for status: BookStatus) -> String {
        switch status {
        case .reading: return "Reading"
        case .unread: return "Not started"
        case .finished: return "Finished"
        }
    }

    static func color(for status: BookStatus) -> Color {
        switch status {
        case .reading: return RectoColors.statusReading
        case .unread: return RectoColors.statusUnread
        case .finished: return RectoColors.statusFinished
        }
    }

    static func statusInk(for status: BookStatus) -> Color {
        switch status {
        case .reading: return RectoColors.statusInkReading
        case .unread: return RectoColors.statusInkUnread
        case .finished: return RectoColors.statusInkFinished
        }
    }

    static func highlightColor(for key: HighlightColorKey) -> Color {
        Color(hex: RectoHighlightSpecs.spec(for: key).swatchHex)
    }

    static func percent(_ progress: Double) -> Int {
        Int((min(max(progress, 0), 1) * 100).rounded())
    }

    static func compactWordCount(_ count: Int?) -> String {
        guard let count, count > 0 else { return "—" }
        if count >= 1_000_000 {
            return String(format: "%.1fM", Double(count) / 1_000_000)
        }
        if count >= 1_000 {
            return "\(Int((Double(count) / 1_000).rounded()))k"
        }
        return "\(count)"
    }

    /// Plain-text synopsis from book metadata: strips markup and collapses
    /// whitespace so it can sit cleanly in the Jacket card.
    static func plainText(from raw: String?) -> String? {
        guard let raw else { return nil }
        var text = raw.replacingOccurrences(of: "<[^>]+>", with: " ", options: .regularExpression)
        let entities: [(String, String)] = [
            ("&nbsp;", " "), ("&#160;", " "), ("&amp;", "&"), ("&quot;", "\""),
            ("&#39;", "'"), ("&apos;", "'"), ("&lt;", "<"), ("&gt;", ">"),
        ]
        for (entity, replacement) in entities {
            text = text.replacingOccurrences(of: entity, with: replacement)
        }
        text = text.replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return text.isEmpty ? nil : text
    }

    /// Parses inline Markdown (`**bold**`, `*italic*`) after stripping HTML so
    /// synopsis copy renders with real `Literata` weights instead of literal
    /// asterisks. Falls back cleanly to plain text on malformed input.
    static func attributedSynopsis(from plain: String) -> AttributedString {
        let options = AttributedString.MarkdownParsingOptions(
            interpretedSyntax: .inlineOnlyPreservingWhitespace
        )
        if let parsed = try? AttributedString(markdown: plain, options: options) {
            return parsed
        }
        return AttributedString(plain)
    }
}

// MARK: - Jacket model

enum LibraryJacketTab: String, CaseIterable, Identifiable, Hashable {
    case about
    case highlight
    case details

    var id: String { rawValue }

    var label: String {
        switch self {
        case .about: return "About"
        case .highlight: return "Highlight"
        case .details: return "Details"
        }
    }
}

struct LibraryJacketModel {
    let book: Book
    let progress: Double
    let annotation: Annotation?
    let synopsis: String?
    let readingSeconds: Int

    init(book: Book, progress: Double, annotation: Annotation?, synopsis: String?, readingSeconds: Int = 0) {
        self.book = book
        self.progress = min(max(progress, 0), 1)
        let usableAnnotation = book.status == .unread ? nil : annotation
        self.annotation = usableAnnotation
        self.synopsis = LibraryShelf.plainText(from: synopsis)
        self.readingSeconds = max(readingSeconds, 0)
    }

    var percent: Int { LibraryShelf.percent(progress) }
    var statusLabel: String { LibraryShelf.statusName(for: book.status) }

    var annotationQuote: String? {
        guard let quote = annotation?.quoteExact.trimmingCharacters(in: .whitespacesAndNewlines), !quote.isEmpty else {
            return nil
        }
        return quote
    }

    var annotationNote: String? {
        guard let note = annotation?.noteBody?.trimmingCharacters(in: .whitespacesAndNewlines), !note.isEmpty else {
            return nil
        }
        return note
    }

    var displayAnnotation: Annotation? {
        guard let annotation, annotationQuote != nil || annotationNote != nil else {
            return nil
        }
        return annotation
    }

    var availableTabs: [LibraryJacketTab] {
        LibraryJacketTab.allCases
    }

    func sourceLabel(for annotation: Annotation) -> String {
        let pct = LibraryShelf.percent(annotation.totalProgression)
        let chapter = (annotation.chapterTitle ?? "")
            .replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        if !chapter.isEmpty {
            return "\(chapter) · \(pct)%"
        }
        return "\(pct)%"
    }

    var details: [(label: String, value: String)] {
        var rows: [(label: String, value: String)] = [
            ("Status", statusLabel),
            ("Progress", "\(percent)%"),
        ]
        if book.format.supportsReflowableText {
            rows.append(("Words", LibraryShelf.compactWordCount(book.wordCount)))
        }
        if readingSeconds > 0 {
            rows.append(("Time read", ReadingDurationFormatter.compact(readingSeconds)))
        }
        let size = book.fileSizeBytes > 0
            ? RectoFormatting.byteCount(Int64(book.fileSizeBytes))
            : "—"
        rows.append(contentsOf: [
            ("Format", book.format.label),
            ("Size", size),
            ("Rating", book.rating.map { "\($0)/5" } ?? "—"),
            ("Completed", book.dateRead.flatMap { $0.isEmpty ? nil : $0 } ?? "—"),
        ])
        return rows
    }
}

// MARK: - Folio panel

enum BookDescriptionLookupState: Equatable {
    case idle
    case loading
    case notFound
    case failed(String)
}

struct LibraryJacketCard: View {
    let model: LibraryJacketModel
    let selectedTab: LibraryJacketTab
    let onSelectTab: (LibraryJacketTab) -> Void
    let onOpenNotes: () -> Void
    var lookupState: BookDescriptionLookupState = .idle
    var onLookupDescription: () -> Void = {}

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ScaledMetric(relativeTo: .subheadline) private var baseEvidenceHeight: CGFloat = 96
    @Namespace private var tabIndicatorNamespace

    private var evidenceHeight: CGFloat {
        min(max(baseEvidenceHeight, 96), 148)
    }

    private var book: Book { model.book }
    private var isComic: Bool { book.format == .cbz }
    private var tabs: [LibraryJacketTab] { model.availableTabs }
    private var statusColor: Color { LibraryShelf.color(for: book.status) }
    private var statusInk: Color { LibraryShelf.statusInk(for: book.status) }
    private var stackContextBelowTabs: Bool { dynamicTypeSize >= .xLarge }

    private var availableHighlightContextLabel: String? {
        guard let annotation = model.displayAnnotation else { return nil }
        return model.sourceLabel(for: annotation)
    }

    private var highlightContextLabel: String? {
        guard selectedTab == .highlight else { return nil }
        return availableHighlightContextLabel
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            progressRow
            tabStrip
                .padding(.top, 2)
            evidenceContent
                .padding(.top, 8)
        }
    }

    // MARK: Progress row

    private var progressRow: some View {
        Group {
            if dynamicTypeSize.isAccessibilitySize {
                VStack(alignment: .leading, spacing: 6) {
                    HStack(alignment: .firstTextBaseline, spacing: 10) {
                        percentText
                        Spacer(minLength: 8)
                        statusIndicator
                    }
                    segmentedBar
                }
            } else {
                HStack(alignment: .center, spacing: 12) {
                    percentText
                    segmentedBar
                    statusIndicator
                }
            }
        }
        .frame(height: dynamicTypeSize.isAccessibilitySize ? nil : 34)
        .frame(minHeight: 34)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(model.percent)% read, \(model.statusLabel)")
    }

    private var percentText: some View {
        Text("\(model.percent)%")
            .font(RectoType.readingSerif(14.5, weight: model.percent > 0 ? .semibold : .medium, relativeTo: .subheadline))
            .tracking(-0.2)
            .foregroundStyle(model.percent > 0 ? RectoColors.textPrimary : RectoColors.textSecondary)
            .monospacedDigit()
            .fixedSize(horizontal: true, vertical: false)
    }

    private var segmentedBar: some View {
        GeometryReader { proxy in
            let width = max(proxy.size.width, 1)
            let clamped = CGFloat(min(max(model.progress, 0), 1))
            let filledWidth = width * clamped
            ZStack(alignment: .leading) {
                Capsule(style: .continuous)
                    .fill(Color.primary.opacity(0.14))
                    .frame(height: 2)

                ForEach([0.25, 0.5, 0.75], id: \.self) { mark in
                    Rectangle()
                        .fill(RectoColors.bgPrimary)
                        .frame(width: 2, height: 5)
                        .offset(x: width * CGFloat(mark) - 1)
                }

                if clamped > 0 {
                    Capsule(style: .continuous)
                        .fill(statusColor)
                        .frame(width: max(2, filledWidth), height: 2)
                }

                if clamped > 0 && clamped < 1 {
                    Circle()
                        .fill(statusColor)
                        .frame(width: 6, height: 6)
                        .shadow(color: statusColor.opacity(0.45), radius: 3, x: 0, y: 0)
                        .offset(x: min(max(filledWidth - 3, 0), max(width - 6, 0)))
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        }
        .frame(height: 8)
        .animation(reduceMotion ? nil : .easeOut(duration: 0.24), value: model.progress)
        .accessibilityHidden(true)
    }

    private var statusIndicator: some View {
        HStack(spacing: 6) {
            Circle()
                .fill(statusColor)
                .frame(width: 6, height: 6)
                .accessibilityHidden(true)
            Text(model.statusLabel)
                .font(.footnote.weight(.semibold))
                .foregroundStyle(statusInk)
                .lineLimit(1)
                .fixedSize(horizontal: true, vertical: false)
        }
    }

    // MARK: Tabs

    private var tabStrip: some View {
        VStack(alignment: .leading, spacing: 0) {
            if stackContextBelowTabs {
                tabButtons
                HairlineDivider()
                if let context = availableHighlightContextLabel {
                    Text(context)
                        .font(.caption.weight(.medium))
                        .monospacedDigit()
                        .foregroundStyle(RectoColors.textSecondary)
                        .lineLimit(2)
                        .opacity(selectedTab == .highlight ? 1 : 0)
                        .accessibilityHidden(selectedTab != .highlight)
                        .padding(.top, 8)
                }
            } else {
                HStack(alignment: .center, spacing: 10) {
                    tabButtons
                        .layoutPriority(1)
                    if let context = highlightContextLabel {
                        Spacer(minLength: 0)
                        Text(context)
                            .font(.caption.weight(.medium))
                            .monospacedDigit()
                            .foregroundStyle(RectoColors.textSecondary)
                            .lineLimit(1)
                            .truncationMode(.tail)
                            .frame(maxWidth: 124, alignment: .trailing)
                    }
                }
                HairlineDivider()
            }
        }
    }

    @ViewBuilder
    private var tabButtons: some View {
        if dynamicTypeSize.isAccessibilitySize {
            ScrollViewReader { proxy in
                ScrollView(.horizontal, showsIndicators: false) {
                    tabButtonsRow
                }
                .frame(height: 44)
                .onAppear {
                    proxy.scrollTo(selectedTab.rawValue, anchor: .center)
                }
                .onChange(of: selectedTab) { _, newValue in
                    if reduceMotion {
                        proxy.scrollTo(newValue.rawValue, anchor: .center)
                    } else {
                        withAnimation(.easeOut(duration: 0.18)) {
                            proxy.scrollTo(newValue.rawValue, anchor: .center)
                        }
                    }
                }
            }
        } else {
            tabButtonsRow
        }
    }

    private var tabButtonsRow: some View {
        HStack(spacing: 12) {
            ForEach(tabs) { tab in
                let isSelected = tab == selectedTab
                Button {
                    onSelectTab(tab)
                } label: {
                    VStack(spacing: 0) {
                        Spacer(minLength: 0)
                        HStack(spacing: 5) {
                            Text(tab.label)
                                .font(.subheadline.weight(isSelected ? .semibold : .medium))
                                .foregroundStyle(isSelected ? RectoColors.textPrimary : RectoColors.textSecondary)
                                .lineLimit(1)
                                .fixedSize(horizontal: true, vertical: false)
                            if tab == .highlight, let annotation = model.displayAnnotation {
                                Circle()
                                    .fill(LibraryShelf.highlightColor(for: annotation.colorKey))
                                    .frame(width: 5, height: 5)
                                    .accessibilityHidden(true)
                            }
                        }
                        Spacer(minLength: 0)
                        ZStack(alignment: .bottom) {
                            Color.clear.frame(height: 2)
                            if isSelected {
                                Capsule(style: .continuous)
                                    .fill(RectoColors.accent)
                                    .frame(height: 2)
                                    .matchedGeometryEffect(id: "jacketTabUnderline", in: tabIndicatorNamespace)
                            }
                        }
                    }
                    .frame(minHeight: 44)
                    .padding(.horizontal, 4)
                    .contentShape(Rectangle())
                }
                .buttonStyle(RectoTactileButtonStyle(reduceMotion: reduceMotion))
                .accessibilityLabel(tabAccessibilityLabel(for: tab))
                .accessibilityAddTraits(isSelected ? .isSelected : [])
                .id(tab.rawValue)
            }
        }
        .frame(height: 44)
        .animation(reduceMotion ? nil : .easeOut(duration: 0.18), value: selectedTab)
    }

    private func tabAccessibilityLabel(for tab: LibraryJacketTab) -> String {
        if tab == .highlight, model.displayAnnotation != nil {
            return "\(tab.label) for \(book.title), has highlight"
        }
        return "\(tab.label) for \(book.title)"
    }

    // MARK: Tab content

    /// Keeps a single constant height across every book, tab and lookup state
    /// so swiping between books never resizes the cover Reel or shifts the
    /// progress bar and tabs. Any tab content taller than the slot (such as a
    /// long highlight with a note) scrolls cleanly inside it.
    private var shouldFadeBottom: Bool {
        selectedTab == .about && (model.synopsis?.isEmpty == false)
    }

    private var evidenceContent: some View {
        ScrollView(.vertical, showsIndicators: false) {
            Group {
                switch selectedTab {
                case .about:
                    aboutContent
                case .highlight:
                    highlightContent
                case .details:
                    detailsContent
                }
            }
            .padding(.bottom, shouldFadeBottom ? 14 : 0)
            .frame(maxWidth: .infinity, alignment: .topLeading)
        }
        .id("\(book.id)-\(selectedTab.rawValue)")
        .frame(height: evidenceHeight, alignment: .topLeading)
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .mask {
            if shouldFadeBottom {
                VStack(spacing: 0) {
                    Color.black
                    LinearGradient(
                        colors: [.black, .black.opacity(0.08)],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                    .frame(height: 18)
                }
            } else {
                Color.black
            }
        }
    }

    @ViewBuilder
    private var aboutContent: some View {
        if let synopsis = model.synopsis, !synopsis.isEmpty {
            Text(LibraryShelf.attributedSynopsis(from: synopsis))
                .font(RectoType.readingSerif(14, relativeTo: .subheadline))
                .lineSpacing(3.5)
                .foregroundStyle(RectoColors.textSecondary)
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
        } else {
            aboutLookupContent
        }
    }

    /// The missing-description state keeps the same message line plus one
    /// 44pt action row across idle, loading, not-found and error states.
    private var aboutLookupContent: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(aboutFallbackMessage)
                .font(.custom("Literata", size: 14, relativeTo: .subheadline).italic())
                .lineSpacing(2.5)
                .foregroundStyle(RectoColors.textSecondary)
                .lineLimit(2)
                .fixedSize(horizontal: false, vertical: true)

            aboutLookupActionRow
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var aboutFallbackMessage: String {
        switch lookupState {
        case .idle, .loading:
            return isComic
                ? "No description in this comic’s metadata."
                : "No description in this book’s metadata."
        case .notFound:
            return isComic
                ? "No description found for this comic."
                : "Open Library has no description for this book."
        case let .failed(message):
            return message
        }
    }

    @ViewBuilder
    private var aboutLookupActionRow: some View {
        switch lookupState {
        case .idle, .loading:
            HStack(spacing: 8) {
                ProgressView()
                    .controlSize(.small)
                Text(isComic ? "Looking up comic description…" : "Looking up on Open Library…")
                    .font(.footnote.weight(.medium))
                    .foregroundStyle(RectoColors.textSecondary)
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(minHeight: 44, alignment: .leading)
            .accessibilityElement(children: .combine)
            .accessibilityLabel(isComic ? "Looking up comic description" : "Looking up description on Open Library")
        case .notFound, .failed:
            aboutRetryButton(
                action: onLookupDescription
            )
        }
    }

    private func aboutRetryButton(action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Text("Try again")
                    .font(.footnote.weight(.medium))
                    .foregroundStyle(RectoColors.textPrimary)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
                Image(systemName: "arrow.clockwise")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(RectoColors.accent)
                    .accessibilityHidden(true)
            }
            .frame(minHeight: 44, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(RectoTactileButtonStyle(reduceMotion: reduceMotion))
        .accessibilityLabel(
            isComic
                ? "Try looking up this comic’s description again"
                : "Try looking up the description on Open Library again"
        )
        .accessibilityHint(
            isComic
                ? "Looks up the title on AniList, comic wikis and Wikipedia and saves the description locally."
                : "Sends this book’s title to openlibrary.org and saves the description on this device."
        )
    }

    @ViewBuilder
    private var highlightContent: some View {
        if let annotation = model.displayAnnotation {
            let color = LibraryShelf.highlightColor(for: annotation.colorKey)
            VStack(alignment: .leading, spacing: 0) {
                HStack(alignment: .top, spacing: 11) {
                    RoundedRectangle(cornerRadius: 1.5, style: .continuous)
                        .fill(color)
                        .frame(width: 3)
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 5) {
                        if let quote = model.annotationQuote {
                            HStack(alignment: .firstTextBaseline, spacing: 3) {
                                Text("“")
                                    .font(RectoType.readingSerif(18, weight: .bold, relativeTo: .headline))
                                    .foregroundStyle(color)
                                    .accessibilityHidden(true)
                                Text(quote)
                                    .font(.custom("Literata", size: 14, relativeTo: .subheadline).italic())
                                    .lineSpacing(2.5)
                                    .foregroundStyle(RectoColors.textPrimary)
                                    .multilineTextAlignment(.leading)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                        if let note = model.annotationNote {
                            Text("Note · \(note)")
                                .font(.footnote)
                                .foregroundStyle(RectoColors.textSecondary)
                                .multilineTextAlignment(.leading)
                                .fixedSize(horizontal: false, vertical: true)
                                .padding(.leading, 12)
                        }
                    }
                }
                .fixedSize(horizontal: false, vertical: true)

                HairlineDivider()
                    .padding(.top, 10)

                Button(action: onOpenNotes) {
                    HStack(spacing: 10) {
                        Text("All highlights in Notes")
                            .font(.footnote.weight(.medium))
                            .foregroundStyle(RectoColors.textPrimary)
                        Spacer(minLength: 8)
                        Image(systemName: "arrow.right")
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(RectoColors.accent)
                            .accessibilityHidden(true)
                    }
                    .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                    .contentShape(Rectangle())
                }
                .buttonStyle(RectoTactileButtonStyle(reduceMotion: reduceMotion))
                .accessibilityLabel("All highlights in Notes for \(book.title)")
            }
        } else {
            Text(book.status == .unread ? "Not started yet — no highlights." : "No highlights yet.")
                .font(.custom("Literata", size: 14, relativeTo: .subheadline).italic())
                .lineSpacing(2.5)
                .foregroundStyle(RectoColors.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var detailColumnCount: Int {
        dynamicTypeSize > .xLarge ? 2 : 3
    }

    private var detailsContent: some View {
        let rows = stride(from: 0, to: model.details.count, by: detailColumnCount).map { start in
            Array(start..<min(start + detailColumnCount, model.details.count))
        }
        return VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(rows.enumerated()), id: \.offset) { rowIndex, row in
                if rowIndex > 0 {
                    HairlineDivider()
                        .padding(.vertical, 8)
                }
                HStack(alignment: .top, spacing: 0) {
                    ForEach(Array(row.enumerated()), id: \.element) { colIndex, index in
                        let item = model.details[index]
                        VStack(alignment: .leading, spacing: 2) {
                            Text(item.label.uppercased())
                                .font(.system(size: 9.5, weight: .semibold))
                                .tracking(0.6)
                                .foregroundStyle(RectoColors.textSecondary.opacity(0.85))
                                .lineLimit(1)
                            Text(item.value)
                                .font(RectoType.readingSerif(13, weight: .medium, relativeTo: .footnote))
                                .foregroundStyle(RectoColors.textPrimary)
                                .lineLimit(1)
                                .minimumScaleFactor(0.8)
                                .monospacedDigit()
                        }
                        .padding(.leading, colIndex == 0 ? 0 : 10)
                        .padding(.trailing, colIndex == row.count - 1 ? 0 : 6)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .overlay(alignment: .leading) {
                            if colIndex > 0 {
                                Rectangle()
                                    .fill(RectoColors.hairline)
                                    .frame(width: 0.5)
                                    .accessibilityHidden(true)
                            }
                        }
                        .accessibilityElement(children: .combine)
                    }
                    if row.count < detailColumnCount {
                        ForEach(0..<(detailColumnCount - row.count), id: \.self) { _ in
                            Color.clear.frame(maxWidth: .infinity)
                        }
                    }
                }
            }
        }
    }
}

// MARK: - Scrub haptics

final class ScrubHapticEngine {
    private let selection = UISelectionFeedbackGenerator()
    private let soft = UIImpactFeedbackGenerator(style: .soft)

    func start(enabled: Bool) {
        guard enabled else { return }
        soft.prepare()
        soft.impactOccurred(intensity: 0.55)
        selection.prepare()
    }

    func tick(enabled: Bool) {
        guard enabled else { return }
        selection.selectionChanged()
        selection.prepare()
    }

    func end(enabled: Bool) {
        guard enabled else { return }
        soft.prepare()
        soft.impactOccurred(intensity: 0.4)
    }
}

final class DiceRollHaptics {
    private let selection = UISelectionFeedbackGenerator()
    private let startImpact = UIImpactFeedbackGenerator(style: .soft)
    private let landImpact = UIImpactFeedbackGenerator(style: .medium)

    func begin(enabled: Bool) {
        guard enabled else { return }
        startImpact.prepare()
        selection.prepare()
        startImpact.impactOccurred(intensity: 0.45)
    }

    func tick(enabled: Bool) {
        guard enabled else { return }
        selection.selectionChanged()
        selection.prepare()
    }

    func land(enabled: Bool) {
        guard enabled else { return }
        landImpact.prepare()
        landImpact.impactOccurred(intensity: 0.78)
    }
}

// MARK: - Bottom scrubber + preview

struct LibraryReelScrubber: View {
    let books: [Book]
    let focusedBookID: String?
    let rollingBookID: String?
    let isDiceBusy: Bool
    var showRollingPreview: Bool = true
    let progressProvider: (Book) -> Double
    let coverURLProvider: (Book) -> URL?
    let hapticsEnabled: Bool
    let onSelect: (Book) -> Void

    @State private var isScrubbing = false
    @State private var targetIndex: Int?
    @State private var haptics = ScrubHapticEngine()
    @GestureState private var isTouching = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private static let previewWidth: CGFloat = 216

    private var focusedIndex: Int? {
        guard let focusedBookID else { return nil }
        return books.firstIndex { $0.id == focusedBookID }
    }

    private var rollingIndex: Int? {
        guard let rollingBookID else { return nil }
        return books.firstIndex { $0.id == rollingBookID }
    }

    /// While scrubbing this is the thumb target; during a dice roll it is the
    /// random book currently shown by the floating preview card.
    private var previewIndex: Int? {
        isScrubbing ? targetIndex : rollingIndex
    }

    private var accessibilityValueText: String {
        guard let focusedIndex, books.indices.contains(focusedIndex) else {
            return "\(books.count) books"
        }
        return "\(focusedIndex + 1) of \(books.count), \(books[focusedIndex].title)"
    }

    var body: some View {
        GeometryReader { geo in
            let trackWidth = max(1, geo.size.width)
            timeline(trackWidth: trackWidth)
                .frame(width: trackWidth, height: 44)
                .overlay(alignment: .bottomLeading) {
                    previewOverlay(trackWidth: trackWidth, totalWidth: geo.size.width)
                }
        }
        .frame(height: 44)
        .onChange(of: isTouching) { _, touching in
            guard !touching else { return }
            if isScrubbing {
                cancelScrub()
            }
        }
    }

    private func timeline(trackWidth: CGFloat) -> some View {
        Canvas { context, size in
            guard !books.isEmpty else { return }
            let usable = max(size.width - 3, 0.001)
            let centerY = size.height / 2

            func tickX(for index: Int) -> CGFloat {
                let fraction = books.count > 1 ? CGFloat(index) / CGFloat(books.count - 1) : 0.5
                return 1.5 + fraction * usable
            }

            let activePreviewIndex = previewIndex
            let isPreviewing = activePreviewIndex != nil
            let anchorIndex = activePreviewIndex ?? focusedIndex

            for (index, book) in books.enumerated() {
                let x = tickX(for: index)
                let isTarget = isPreviewing && activePreviewIndex == index
                let isFocused = focusedIndex == index
                var width: CGFloat = 1.75
                var height: CGFloat = 6
                var opacity: Double = 0.42
                var color = LibraryShelf.color(for: book.status)

                // Camera-dial graduation near the active needle.
                if let anchorIndex {
                    let distance = abs(index - anchorIndex)
                    switch distance {
                    case 0: height = 18
                    case 1: height = 13; opacity = 0.72
                    case 2: height = 10; opacity = 0.58
                    case 3: height = 8; opacity = 0.48
                    default: height = 6
                    }
                }

                // Softly fade the outermost ticks on dense shelves.
                if books.count > 12 {
                    let edgeDist = min(index, books.count - 1 - index)
                    if edgeDist == 0 { opacity *= 0.42 }
                    else if edgeDist == 1 { opacity *= 0.65 }
                    else if edgeDist == 2 { opacity *= 0.85 }
                }

                if isPreviewing {
                    if isTarget {
                        width = 2.5
                        height = 18
                        opacity = 1
                        color = LibraryShelf.color(for: book.status)
                    } else if isFocused {
                        width = 2
                        height = max(6, height * 0.75)
                        opacity = 0.34
                        color = RectoColors.textPrimary
                    }
                } else if isFocused {
                    width = 2.5
                    height = 18
                    opacity = 1
                    color = RectoColors.textPrimary
                }

                let rect = CGRect(x: x - width / 2, y: centerY - height / 2, width: width, height: height)
                context.fill(Path(roundedRect: rect, cornerRadius: 1.25), with: .color(color.opacity(opacity)))
            }

            if let activePreviewIndex, books.indices.contains(activePreviewIndex) {
                let x = tickX(for: activePreviewIndex)
                let rect = CGRect(x: x - 1.25, y: centerY - 11, width: 2.5, height: 22)
                context.fill(Path(roundedRect: rect, cornerRadius: 1.25), with: .color(RectoColors.accent))
            }
        }
        .frame(width: trackWidth, height: 44)
        .contentShape(Rectangle())
        .gesture(scrubGesture(trackWidth: trackWidth))
        .allowsHitTesting(!isDiceBusy)
        .accessibilityElement()
        .accessibilityLabel("Scrub through books")
        .accessibilityValue(accessibilityValueText)
        .accessibilityHint("Swipe up or down to change the selected book")
        .accessibilityAdjustableAction { direction in
            guard !isDiceBusy, let focusedIndex else { return }
            let next: Int
            switch direction {
            case .increment:
                next = min(focusedIndex + 1, books.count - 1)
            case .decrement:
                next = max(focusedIndex - 1, 0)
            @unknown default:
                return
            }
            if next != focusedIndex, books.indices.contains(next) {
                onSelect(books[next])
            }
        }
    }

    @ViewBuilder
    private func previewOverlay(trackWidth: CGFloat, totalWidth: CGFloat) -> some View {
        if let previewIndex, books.indices.contains(previewIndex), isScrubbing || showRollingPreview {
            let book = books[previewIndex]
            let fraction = books.count > 1 ? CGFloat(previewIndex) / CGFloat(books.count - 1) : 0.5
            let usable = max(trackWidth - 3, 0.001)
            let thumbX = 1.5 + fraction * usable
            let edgeInset: CGFloat = 6
            let cardWidth = min(Self.previewWidth, max(1, totalWidth - edgeInset * 2))
            let maxLeft = max(totalWidth - cardWidth - edgeInset, edgeInset)
            let left = min(max(thumbX - cardWidth / 2, edgeInset), maxLeft)
            let caretOffset = min(max(thumbX - left, 18), cardWidth - 18)
            ScrubPreviewCard(
                book: book,
                progress: progressProvider(book),
                coverURL: coverURLProvider(book),
                positionText: "\(previewIndex + 1) / \(books.count)",
                caretOffset: caretOffset
            )
            .frame(width: cardWidth)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.bottom, 52)
            .offset(x: left)
            .transition(reduceMotion ? .identity : .opacity.combined(with: .scale(scale: 0.96, anchor: .bottom)))
            .allowsHitTesting(false)
        }
    }

    private func scrubGesture(trackWidth: CGFloat) -> some Gesture {
        DragGesture(minimumDistance: 0, coordinateSpace: .local)
            .updating($isTouching) { _, touching, _ in
                touching = true
            }
            .onChanged { value in
                guard !books.isEmpty else { return }
                let index = index(atX: value.location.x, width: trackWidth)
                if !isScrubbing {
                    isScrubbing = true
                    targetIndex = index
                    haptics.start(enabled: hapticsEnabled)
                } else if targetIndex != index {
                    targetIndex = index
                    haptics.tick(enabled: hapticsEnabled)
                }
            }
            .onEnded { value in
                guard !books.isEmpty else { return }
                let committedIndex = targetIndex ?? index(atX: value.location.x, width: trackWidth)
                let targetBook = books.indices.contains(committedIndex) ? books[committedIndex] : nil
                withAnimation(reduceMotion ? nil : .easeOut(duration: 0.14)) {
                    isScrubbing = false
                    targetIndex = nil
                }
                haptics.end(enabled: hapticsEnabled)
                if let targetBook {
                    onSelect(targetBook)
                }
            }
    }

    private func cancelScrub() {
        guard isScrubbing else { return }
        withAnimation(reduceMotion ? nil : .easeOut(duration: 0.14)) {
            isScrubbing = false
            targetIndex = nil
        }
        haptics.end(enabled: hapticsEnabled)
    }

    private func index(atX x: CGFloat, width: CGFloat) -> Int {
        guard !books.isEmpty else { return 0 }
        let usable = max(width - 3, 0.001)
        let fraction = min(max((x - 1.5) / usable, 0), 1)
        return Int((fraction * CGFloat(books.count - 1)).rounded())
    }
}

struct ScrubPreviewCard: View {
    let book: Book
    let progress: Double
    let coverURL: URL?
    var positionText: String? = nil
    var caretOffset: CGFloat = 108

    private var percent: Int { LibraryShelf.percent(progress) }
    private var statusColor: Color { LibraryShelf.color(for: book.status) }
    private var statusInk: Color { LibraryShelf.statusInk(for: book.status) }

    var body: some View {
        HStack(alignment: .center, spacing: 11) {
            CoverView(book: book, coverURL: coverURL, progress: 0)
                .frame(width: 54, height: 81)
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 5) {
                    Circle()
                        .fill(statusColor)
                        .frame(width: 5, height: 5)
                    Text(LibraryShelf.statusName(for: book.status))
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(statusInk)
                        .lineLimit(1)
                    if let positionText {
                        Spacer(minLength: 4)
                        Text(positionText)
                            .font(.caption2.weight(.medium))
                            .monospacedDigit()
                            .foregroundStyle(RectoColors.textSecondary)
                            .lineLimit(1)
                    }
                }
                Text(book.title)
                    .font(RectoType.editorialTitle(14))
                    .tracking(-0.2)
                    .foregroundStyle(RectoColors.textPrimary)
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
                Text(book.authors)
                    .font(.caption)
                    .foregroundStyle(RectoColors.textSecondary)
                    .lineLimit(1)
                ProgressHairline(
                    progress: progress,
                    tint: RectoColors.accent,
                    track: Color.primary.opacity(0.12),
                    height: 2
                )
                .padding(.top, 2)
                Text("\(percent)% · \(LibraryShelf.detail(for: book.status))")
                    .font(.caption.weight(.medium))
                    .foregroundStyle(RectoColors.textSecondary)
                    .lineLimit(1)
                    .monospacedDigit()
            }
        }
        .padding(10)
        .background(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .fill(RectoColors.bgElevated)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .strokeBorder(RectoColors.hairline, lineWidth: 0.5)
        )
        .overlay(alignment: .bottom) {
            Rectangle()
                .fill(RectoColors.bgElevated)
                .frame(width: 11, height: 11)
                .rotationEffect(.degrees(45))
                .offset(x: caretOffset - 108, y: 5)
        }
        .shadow(color: Color.black.opacity(0.16), radius: 18, x: 0, y: 10)
        .transaction { transaction in
            // Prevent rapid dice-roll / scrub updates from crossfading titles
            // and covers over each other.
            transaction.animation = nil
        }
        .accessibilityHidden(true)
    }
}
