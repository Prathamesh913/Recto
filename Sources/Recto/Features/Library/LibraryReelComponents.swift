import SwiftUI
import UIKit
import RectoCore

// MARK: - Shelf presentation helpers

enum LibraryShelf {
    static let statusTabs: [LibraryFilter] = [.all, .reading, .unread, .finished]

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

    static func filterLabel(for filter: LibraryFilter) -> String {
        switch filter {
        case .all: return "All books"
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

    /// Plain-text synopsis from EPUB metadata: strips markup and collapses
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
            ("Words", LibraryShelf.compactWordCount(book.wordCount)),
        ]
        if readingSeconds > 0 {
            rows.append(("Time read", ReadingDurationFormatter.compact(readingSeconds)))
        }
        rows.append(contentsOf: [
            ("Format", "EPUB"),
            ("Rating", book.rating.map { "\($0)/5" } ?? "—"),
            ("Completed", book.dateRead.flatMap { $0.isEmpty ? nil : $0 } ?? "—"),
        ])
        return rows
    }
}

// MARK: - Status tabs

struct LibraryStatusTabs: View {
    let counts: [LibraryFilter: Int]
    let selected: LibraryFilter
    let onSelect: (LibraryFilter) -> Void

    @Namespace private var selectionNamespace
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    private var usesScrollableTabs: Bool {
        dynamicTypeSize >= .xLarge
    }

    /// At regular sizes on iOS 26 the selected glass lens is drawn in the
    /// glass-only background layer. Scrollable (large Dynamic Type) rows and
    /// pre-iOS 26 instead use a glass capsule behind the labels with a plain
    /// sliding selected fill.
    private var usesSeparateGlassThumb: Bool {
        if #available(iOS 26.0, *) {
            return !usesScrollableTabs
        }
        return false
    }

    var body: some View {
        statusSwitcher
            .animation(reduceMotion ? nil : .easeOut(duration: 0.18), value: selected)
    }

    @ViewBuilder
    private var statusSwitcher: some View {
        if #available(iOS 26.0, *), !usesScrollableTabs {
            tabsContent
                .background {
                    glassTrackAndSelection
                }
        } else {
            tabsContent
                .rectoGlassCapsule()
        }
    }

    /// Only glass shapes live inside `GlassEffectContainer`. The labels and
    /// buttons stay in `tabsContent` above this background layer: iOS 26's
    /// glass container composites its material over plain sibling content, so
    /// keeping text out of the container is what keeps it visible and crisp.
    @available(iOS 26.0, *)
    private var glassTrackAndSelection: some View {
        GeometryReader { proxy in
            let count = CGFloat(max(LibraryShelf.statusTabs.count, 1))
            let inset: CGFloat = 3
            let gap: CGFloat = 2
            let availableWidth = max(proxy.size.width - inset * 2 - gap * (count - 1), 0)
            let segmentWidth = availableWidth / count
            let selectedIndex = CGFloat(
                LibraryShelf.statusTabs.firstIndex(of: selected) ?? 0
            )
            let thumbHeight = max(proxy.size.height - inset * 2, 0)

            GlassEffectContainer(spacing: 0) {
                ZStack(alignment: .topLeading) {
                    Capsule(style: .continuous)
                        .fill(Color.clear)
                        .glassEffect(.regular, in: Capsule())

                    Capsule(style: .continuous)
                        .fill(Color.clear)
                        .frame(width: segmentWidth, height: thumbHeight)
                        .glassEffect(
                            .regular.interactive().tint(RectoColors.bgElevated.opacity(0.45)),
                            in: Capsule()
                        )
                        .offset(
                            x: inset + selectedIndex * (segmentWidth + gap),
                            y: inset
                        )
                }
                .frame(
                    width: proxy.size.width,
                    height: proxy.size.height,
                    alignment: .topLeading
                )
            }
            .frame(width: proxy.size.width, height: proxy.size.height)
        }
    }

    @ViewBuilder
    private var tabsContent: some View {
        Group {
            if usesScrollableTabs {
                ScrollViewReader { proxy in
                    ScrollView(.horizontal, showsIndicators: false) {
                        tabRow(expand: false)
                    }
                    .frame(height: 44)
                    .onAppear {
                        proxy.scrollTo(selected, anchor: .center)
                    }
                    .onChange(of: selected) { _, newValue in
                        if reduceMotion {
                            proxy.scrollTo(newValue, anchor: .center)
                        } else {
                            withAnimation(.easeOut(duration: 0.18)) {
                                proxy.scrollTo(newValue, anchor: .center)
                            }
                        }
                    }
                }
            } else {
                tabRow(expand: true)
            }
        }
        .padding(3)
    }

    private func tabRow(expand: Bool) -> some View {
        HStack(spacing: 2) {
            ForEach(LibraryShelf.statusTabs) { filter in
                let isSelected = selected == filter
                Button {
                    onSelect(filter)
                } label: {
                    HStack(spacing: 4) {
                        Text(LibraryShelf.tabTitle(for: filter))
                            .font(.footnote.weight(isSelected ? .semibold : .medium))
                            .foregroundStyle(isSelected ? RectoColors.textPrimary : RectoColors.textSecondary)
                            .lineLimit(1)
                            .fixedSize(horizontal: !expand, vertical: false)
                        Text("\(counts[filter] ?? 0)")
                            .font(.caption2.weight(.semibold))
                            .monospacedDigit()
                            .foregroundStyle(isSelected ? RectoColors.textPrimary : RectoColors.textSecondary)
                            .fixedSize(horizontal: !expand, vertical: false)
                    }
                    .padding(.horizontal, expand ? 2 : 12)
                    .frame(maxWidth: expand ? .infinity : nil)
                    .frame(minHeight: 44)
                    .background {
                        if isSelected && !usesSeparateGlassThumb {
                            selectedTabFill
                        }
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(RectoTactileButtonStyle(reduceMotion: reduceMotion))
                .accessibilityLabel("\(LibraryShelf.filterLabel(for: filter)), \(counts[filter] ?? 0) books")
                .accessibilityAddTraits(isSelected ? .isSelected : [])
                .id(filter)
            }
        }
    }

    private var selectedTabFill: some View {
        Capsule(style: .continuous)
            .fill(RectoColors.bgElevated)
            .shadow(color: Color.black.opacity(0.12), radius: 3, x: 0, y: 1)
            .matchedGeometryEffect(id: "libraryStatusSelection", in: selectionNamespace)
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
    @Namespace private var tabIndicatorNamespace

    private var book: Book { model.book }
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
                .padding(.top, 12)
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
        .frame(minHeight: 34)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(model.percent)% read, \(model.statusLabel)")
    }

    private var percentText: some View {
        Text("\(model.percent)%")
            .font(RectoType.readingSerif(17, weight: .semibold, relativeTo: .headline))
            .tracking(-0.3)
            .foregroundStyle(RectoColors.textPrimary)
            .monospacedDigit()
            .fixedSize(horizontal: true, vertical: false)
    }

    private var segmentedBar: some View {
        HStack(spacing: 4) {
            ForEach(0..<4, id: \.self) { index in
                let start = Double(index) * 0.25
                let fillFraction = min(max((model.progress - start) / 0.25, 0), 1)
                GeometryReader { proxy in
                    ZStack(alignment: .leading) {
                        Capsule(style: .continuous)
                            .fill(Color.primary.opacity(0.14))
                        if fillFraction > 0 {
                            Capsule(style: .continuous)
                                .fill(statusColor)
                                .frame(width: proxy.size.width * CGFloat(fillFraction))
                        }
                    }
                }
            }
        }
        .frame(height: 3)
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
                                    .fill(RectoColors.textPrimary)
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

    /// All three tab bodies stay laid out together in one top-aligned stack,
    /// with only the selected one visible and interactive. The stack always
    /// takes the height of the tallest tab for the current book and Dynamic
    /// Type size, so switching tabs never resizes the Folio card, shifts the
    /// tabs or squeezes the cover Reel.
    private var evidenceContent: some View {
        ZStack(alignment: .topLeading) {
            aboutContent
                .opacity(selectedTab == .about ? 1 : 0)
                .allowsHitTesting(selectedTab == .about)
                .disabled(selectedTab != .about)
                .accessibilityHidden(selectedTab != .about)

            highlightContent
                .opacity(selectedTab == .highlight ? 1 : 0)
                .allowsHitTesting(selectedTab == .highlight)
                .disabled(selectedTab != .highlight)
                .accessibilityHidden(selectedTab != .highlight)

            detailsContent
                .opacity(selectedTab == .details ? 1 : 0)
                .allowsHitTesting(selectedTab == .details)
                .disabled(selectedTab != .details)
                .accessibilityHidden(selectedTab != .details)
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)
    }

    @ViewBuilder
    private var aboutContent: some View {
        if let synopsis = model.synopsis, !synopsis.isEmpty {
            Text(synopsis)
                .font(RectoType.readingSerif(14, relativeTo: .subheadline))
                .lineSpacing(3)
                .foregroundStyle(RectoColors.textSecondary)
                .lineLimit(3)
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
            return "No description in this EPUB’s metadata."
        case .notFound:
            return "Open Library has no description for this book."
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
                Text("Looking up on Open Library…")
                    .font(.footnote.weight(.medium))
                    .foregroundStyle(RectoColors.textSecondary)
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(minHeight: 44, alignment: .leading)
            .accessibilityElement(children: .combine)
            .accessibilityLabel("Looking up description on Open Library")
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
        .accessibilityLabel("Try looking up the description on Open Library again")
        .accessibilityHint("Sends this book’s title to openlibrary.org and saves the description on this device.")
    }

    @ViewBuilder
    private var highlightContent: some View {
        if let annotation = model.displayAnnotation {
            let color = LibraryShelf.highlightColor(for: annotation.colorKey)
            VStack(alignment: .leading, spacing: 0) {
                HStack(alignment: .top, spacing: 11) {
                    RoundedRectangle(cornerRadius: 1.5, style: .continuous)
                        .fill(color)
                        .frame(width: 2.5)
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 5) {
                        if let quote = model.annotationQuote {
                            Text("“\(quote)”")
                                .font(.custom("Literata", size: 14, relativeTo: .subheadline).italic())
                                .lineSpacing(2.5)
                                .foregroundStyle(RectoColors.textPrimary)
                                .lineLimit(3)
                                .multilineTextAlignment(.leading)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        if let note = model.annotationNote {
                            Text("Note · \(note)")
                                .font(.footnote)
                                .foregroundStyle(RectoColors.textSecondary)
                                .lineLimit(2)
                                .multilineTextAlignment(.leading)
                                .fixedSize(horizontal: false, vertical: true)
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
        dynamicTypeSize > .xLarge ? 2 : 4
    }

    private var detailsContent: some View {
        let rows = stride(from: 0, to: model.details.count, by: detailColumnCount).map { start in
            Array(start..<min(start + detailColumnCount, model.details.count))
        }
        return VStack(alignment: .leading, spacing: 12) {
            ForEach(Array(rows.enumerated()), id: \.offset) { _, row in
                HStack(alignment: .top, spacing: 0) {
                    ForEach(Array(row.enumerated()), id: \.element) { colIndex, index in
                        let item = model.details[index]
                        VStack(alignment: .leading, spacing: 3) {
                            Text(item.label)
                                .font(.caption)
                                .foregroundStyle(RectoColors.textSecondary)
                                .lineLimit(1)
                            Text(item.value)
                                .font(RectoType.readingSerif(13.5, weight: .medium, relativeTo: .subheadline))
                                .foregroundStyle(RectoColors.textPrimary)
                                .lineLimit(1)
                                .monospacedDigit()
                        }
                        .padding(.leading, colIndex == 0 ? 0 : 11)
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

// MARK: - Bottom scrubber + preview

struct LibraryReelScrubber: View {
    let books: [Book]
    let focusedBookID: String?
    let progressProvider: (Book) -> Double
    let coverURLProvider: (Book) -> URL?
    let hapticsEnabled: Bool
    let onSelect: (Book) -> Void
    let onIndex: () -> Void

    @State private var isScrubbing = false
    @State private var targetIndex: Int?
    @State private var haptics = ScrubHapticEngine()
    @GestureState private var isTouching = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ScaledMetric(relativeTo: .footnote) private var scaledIndexButtonWidth: CGFloat = 82

    private var indexButtonWidth: CGFloat {
        min(max(scaledIndexButtonWidth, 82), 148)
    }

    private static let previewWidth: CGFloat = 216

    private var focusedIndex: Int? {
        guard let focusedBookID else { return nil }
        return books.firstIndex { $0.id == focusedBookID }
    }

    private var accessibilityValueText: String {
        guard let focusedIndex, books.indices.contains(focusedIndex) else {
            return "\(books.count) books"
        }
        return "\(focusedIndex + 1) of \(books.count), \(books[focusedIndex].title)"
    }

    var body: some View {
        GeometryReader { geo in
            let trackWidth = max(1, geo.size.width - indexButtonWidth - 12)
            HStack(spacing: 12) {
                timeline(trackWidth: trackWidth)
                indexButton
            }
            .frame(height: 44)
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

            for (index, book) in books.enumerated() {
                let x = tickX(for: index)
                let isTarget = isScrubbing && targetIndex == index
                let isFocused = focusedIndex == index
                var width: CGFloat = 2
                var height: CGFloat = 6
                var opacity: Double = 0.42
                var color = LibraryShelf.color(for: book.status)

                if isScrubbing {
                    if isTarget {
                        width = 2.5
                        height = 16
                        opacity = 1
                        color = LibraryShelf.color(for: book.status)
                    } else if isFocused {
                        width = 2
                        height = 6
                        opacity = 0.28
                        color = RectoColors.textPrimary
                    }
                } else if isFocused {
                    width = 2.5
                    height = 16
                    opacity = 1
                    color = RectoColors.textPrimary
                }

                let rect = CGRect(x: x - width / 2, y: centerY - height / 2, width: width, height: height)
                context.fill(Path(roundedRect: rect, cornerRadius: 1.25), with: .color(color.opacity(opacity)))
            }

            if isScrubbing, let targetIndex, books.indices.contains(targetIndex) {
                let x = tickX(for: targetIndex)
                let rect = CGRect(x: x - 1.5, y: centerY - 12, width: 3, height: 24)
                context.fill(Path(roundedRect: rect, cornerRadius: 1.5), with: .color(RectoColors.accent))
            }
        }
        .frame(width: trackWidth, height: 44)
        .contentShape(Rectangle())
        .gesture(scrubGesture(trackWidth: trackWidth))
        .accessibilityElement()
        .accessibilityLabel("Scrub through books")
        .accessibilityValue(accessibilityValueText)
        .accessibilityHint("Swipe up or down to change the selected book")
        .accessibilityAdjustableAction { direction in
            guard let focusedIndex else { return }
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

    private var indexButton: some View {
        Button(action: onIndex) {
            HStack(spacing: 5) {
                Image(systemName: "list.bullet")
                    .font(.footnote.weight(.semibold))
                Text("Index")
                    .font(.footnote.weight(.semibold))
            }
            .foregroundStyle(RectoColors.textPrimary)
            .frame(width: indexButtonWidth, height: 36)
            .background(RectoColors.bgElevated, in: Capsule())
            .overlay(Capsule().strokeBorder(RectoColors.hairline, lineWidth: 0.5))
            .shadow(color: Color.black.opacity(0.08), radius: 8, x: 0, y: 5)
            .frame(width: indexButtonWidth, height: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Open index")
    }

    @ViewBuilder
    private func previewOverlay(trackWidth: CGFloat, totalWidth: CGFloat) -> some View {
        if isScrubbing, let targetIndex, books.indices.contains(targetIndex) {
            let book = books[targetIndex]
            let fraction = books.count > 1 ? CGFloat(targetIndex) / CGFloat(books.count - 1) : 0.5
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
        .accessibilityHidden(true)
    }
}
