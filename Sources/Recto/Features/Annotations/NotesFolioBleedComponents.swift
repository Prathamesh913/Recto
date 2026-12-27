import SwiftUI
import UIKit
import RectoCore
import RectoData

// MARK: - Starred highlights store (local, schema-free)

@MainActor
@Observable
final class StarredNotesStore {
    private static let storageKey = "recto.notes.starred.v1"
    private(set) var ids: Set<String>

    init() {
        let saved = UserDefaults.standard.stringArray(forKey: Self.storageKey) ?? []
        self.ids = Set(saved)
    }

    func contains(_ id: String) -> Bool {
        ids.contains(id)
    }

    @discardableResult
    func toggle(_ id: String) -> Bool {
        let added: Bool
        if ids.contains(id) {
            ids.remove(id)
            added = false
        } else {
            ids.insert(id)
            added = true
        }
        UserDefaults.standard.set(Array(ids), forKey: Self.storageKey)
        return added
    }
}

// MARK: - Drawer tabs & share finish

enum NotesBleedDrawerTab: String, CaseIterable, Identifiable {
    case note
    case book

    var id: String { rawValue }

    var label: String {
        switch self {
        case .note: return "Note"
        case .book: return "Book"
        }
    }
}

enum QuoteCardFinish: String, CaseIterable, Identifiable {
    case cover
    case dark
    case paper

    var id: String { rawValue }

    var label: String {
        switch self {
        case .cover: return "Cover"
        case .dark: return "Dark"
        case .paper: return "Paper"
        }
    }
}

// MARK: - Shared palette helper

@MainActor
enum NotesBleedPalette {
    static let paperSurfaceHex = "#F6F2EA"
    static let darkSurfaceHex = "#141413"

    static func surface(isDark: Bool) -> Color {
        Color(hex: isDark ? darkSurfaceHex : paperSurfaceHex)
    }

    static func surfaceInk(isDark: Bool) -> Color {
        Color(hex: isDark ? "#F2EFE9" : "#1C1B18")
    }

    static func surfaceMutedInk(isDark: Bool) -> Color {
        Color(hex: isDark ? "#B8B3A8" : "#636059")
    }

    static func baseColor(for book: Book?, coverURL: URL?, grayscale: Bool) -> Color? {
        guard !grayscale else { return nil }
        if let coverURL, let sampled = CoverImageCache.shared.dominantColor(for: coverURL) {
            return sampled
        }
        if let book {
            return CoverView.fallbackGlowColor(for: book)
        }
        return nil
    }

    static func gradient(for book: Book?, coverURL: URL?, isDark: Bool, grayscale: Bool) -> LinearGradient {
        if let tint = baseColor(for: book, coverURL: coverURL, grayscale: grayscale) {
            if isDark {
                return LinearGradient(
                    colors: [
                        tint.opacity(0.42),
                        tint.opacity(0.18),
                        Color(hex: "#131211"),
                    ],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
            } else {
                return LinearGradient(
                    colors: [
                        tint.opacity(0.18),
                        tint.opacity(0.06),
                        RectoColors.bgPrimary,
                    ],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
            }
        }
        return LinearGradient(
            colors: [RectoColors.bgElevated, RectoColors.bgPrimary],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
    }

    static func inkColor(for key: HighlightColorKey, isDark: Bool) -> Color {
        let spec = RectoHighlightSpecs.spec(for: key)
        if isDark { return spec.swatchColor }
        switch key {
        case .ochre: return Color(hex: "#9E720E")
        case .sage: return Color(hex: "#377A52")
        case .cobalt: return Color(hex: "#2D67B2")
        case .terracotta: return Color(hex: "#BC432B")
        }
    }

    static func kineticFontSize(for text: String) -> CGFloat {
        let count = text.trimmingCharacters(in: .whitespacesAndNewlines).count
        if count <= 68 { return 25 }
        if count <= 120 { return 21.5 }
        if count <= 210 { return 18 }
        return 16
    }

    static func chapterLabel(for annotation: Annotation) -> String {
        guard let chapter = annotation.chapterTitle?.trimmingCharacters(in: .whitespacesAndNewlines),
              !chapter.isEmpty else {
            return "No chapter"
        }
        return chapter
    }
}

// MARK: - Vertical Paging Folio Bleed Feed

struct NotesFolioBleedFeed: View {
    let notes: [AnnotationWithBook]
    let booksByID: [String: Book]
    let progressByBook: [String: Double]
    let coverURLProvider: (Book) -> URL?
    let starredStore: StarredNotesStore
    let hapticsEnabled: Bool
    let grayscale: Bool
    let onOpenBook: (AnnotationWithBook) -> Void
    let onSaveNoteBody: (Annotation, String) -> Void
    let onCycleInk: (Annotation) -> Void
    let onShareCard: (AnnotationWithBook) -> Void
    let onDelete: (Annotation) -> Void
    let onToast: (String) -> Void

    @State private var activeID: String?
    @State private var drawerTab: NotesBleedDrawerTab = .note
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let motionReduced = reduceMotion
        return GeometryReader { geo in
            let cardWidth = max(1, geo.size.width)
            let cardHeight = max(240, geo.size.height)

            ScrollView(.vertical, showsIndicators: false) {
                LazyVStack(spacing: 0) {
                    ForEach(Array(notes.enumerated()), id: \.element.id) { index, item in
                        let book = booksByID[item.annotation.bookId]
                        NotesFolioBleedCard(
                            item: item,
                            index: index,
                            totalCount: notes.count,
                            book: book,
                            bookProgress: progress(for: book),
                            coverURL: book.flatMap(coverURLProvider),
                            isStarred: starredStore.contains(item.annotation.id),
                            grayscale: grayscale,
                            drawerTab: $drawerTab,
                            onToggleStar: {
                                let added = starredStore.toggle(item.annotation.id)
                                RectoHaptics.selection(enabled: hapticsEnabled)
                                onToast(added ? "Added to favorites" : "Removed from favorites")
                            },
                            onOpenBook: { onOpenBook(item) },
                            onSaveNoteBody: { text in
                                onSaveNoteBody(item.annotation, text)
                            },
                            onCycleInk: {
                                onCycleInk(item.annotation)
                            },
                            onShareCard: { onShareCard(item) },
                            onDelete: { onDelete(item.annotation) }
                        )
                        .padding(.horizontal, 14)
                        .padding(.top, 2)
                        .padding(.bottom, 10)
                        .frame(width: cardWidth, height: cardHeight)
                        .scrollTransition(.interactive, axis: .vertical) { content, phase in
                            content
                                .scaleEffect(motionReduced || phase.isIdentity ? 1 : 0.96)
                                .opacity(motionReduced || phase.isIdentity ? 1 : 0.72)
                        }
                        .id(item.id)
                    }
                }
                .scrollTargetLayout()
            }
            .scrollTargetBehavior(.paging)
            .scrollPosition(id: $activeID)
            .scrollDismissesKeyboard(.interactively)
            .onAppear {
                if activeID == nil {
                    activeID = notes.first?.id
                }
            }
            .onChange(of: notes.map(\.id)) { _, ids in
                guard !ids.isEmpty else {
                    activeID = nil
                    return
                }
                if let current = activeID, ids.contains(current) { return }
                activeID = ids.first
            }
            .onChange(of: activeID) { _, newValue in
                guard newValue != nil else { return }
                RectoHaptics.selection(enabled: hapticsEnabled)
            }
        }
    }

    private func progress(for book: Book?) -> Double {
        guard let book else { return 0 }
        switch book.status {
        case .unread: return 0
        case .finished: return 1
        case .reading: return min(max(progressByBook[book.id] ?? 0, 0), 1)
        }
    }
}

// MARK: - Single Folio Bleed Card

private struct NotesFolioBleedCard: View {
    let item: AnnotationWithBook
    let index: Int
    let totalCount: Int
    let book: Book?
    let bookProgress: Double
    let coverURL: URL?
    let isStarred: Bool
    let grayscale: Bool
    @Binding var drawerTab: NotesBleedDrawerTab
    let onToggleStar: () -> Void
    let onOpenBook: () -> Void
    let onSaveNoteBody: (String) -> Void
    let onCycleInk: () -> Void
    let onShareCard: () -> Void
    let onDelete: () -> Void

    @State private var showStarFlash = false
    @State private var isEditingNote = false
    @State private var draftNoteText = ""
    @FocusState private var noteFieldFocused: Bool
    @Namespace private var tabNamespace
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var annotation: Annotation { item.annotation }
    private var isDark: Bool { colorScheme == .dark }
    private var inkSpec: HighlightInkSpec { RectoHighlightSpecs.spec(for: annotation.colorKey) }
    private var inkColor: Color { NotesBleedPalette.inkColor(for: annotation.colorKey, isDark: isDark) }
    private var quoteText: String { annotation.quoteExact.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var noteText: String { annotation.noteBody?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "" }

    private var initialLetter: String {
        let trimmed = item.bookTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.first.map { String($0).uppercased() } ?? "R"
    }

    var body: some View {
        ZStack {
            NotesBleedPalette.surface(isDark: isDark)

            VStack(spacing: 0) {
                topMetaRow
                    .padding(.top, 14)
                    .padding(.horizontal, 16)

                quoteSection
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .padding(.horizontal, 22)
                    .padding(.vertical, 8)

                frostedDrawer
                    .padding(.horizontal, 8)
                    .padding(.bottom, 8)
            }

            // Double-tap favorite flash
            if showStarFlash {
                Image(systemName: "heart.fill")
                    .font(.system(size: 28, weight: .semibold))
                    .foregroundStyle(RectoColors.accent)
                    .frame(width: 66, height: 66)
                    .background(RectoColors.accent.opacity(0.20), in: Circle())
                    .overlay(Circle().strokeBorder(RectoColors.accent.opacity(0.55), lineWidth: 1))
                    .transition(reduceMotion ? .opacity : .scale(scale: 0.65).combined(with: .opacity))
                    .allowsHitTesting(false)
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 26, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 26, style: .continuous)
                .strokeBorder(
                    Color.dynamic(
                        light: UIColor.black.withAlphaComponent(0.10),
                        dark: UIColor.white.withAlphaComponent(0.14)
                    ),
                    lineWidth: 0.5
                )
        )
        .contextMenu {
            Button(action: onOpenBook) {
                Label("Open in Book", systemImage: "book")
            }
            Button(action: onToggleStar) {
                Label(
                    isStarred ? "Remove Favorite" : "Favorite Highlight",
                    systemImage: isStarred ? "heart.slash" : "heart"
                )
            }
            Button(action: onShareCard) {
                Label("Share Quote Card", systemImage: "square.and.arrow.up")
            }
            Button {
                UIPasteboard.general.string = annotation.quoteExact
            } label: {
                Label("Copy Passage", systemImage: "doc.on.doc")
            }
            Divider()
            Button(role: .destructive, action: onDelete) {
                Label("Delete", systemImage: "trash")
            }
        }
    }

    // MARK: Card top meta

    private var topMetaRow: some View {
        HStack(spacing: 8) {
            HStack(spacing: 7) {
                Text(initialLetter)
                    .font(RectoType.serif(10, weight: .bold))
                    .foregroundStyle(NotesBleedPalette.surfaceInk(isDark: isDark))
                    .frame(width: 21, height: 21)
                    .background(
                        (NotesBleedPalette.baseColor(for: book, coverURL: coverURL, grayscale: grayscale) ?? RectoColors.bgSubtle)
                            .opacity(isDark ? 0.85 : 0.35),
                        in: Circle()
                    )
                Text(item.bookTitle)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(NotesBleedPalette.surfaceInk(isDark: isDark))
                    .lineLimit(1)
            }
            .padding(.leading, 4)
            .padding(.trailing, 10)
            .padding(.vertical, 3.5)
            .background(
                (isDark ? Color.black.opacity(0.45) : Color.white.opacity(0.68)),
                in: Capsule(style: .continuous)
            )
            .overlay(
                Capsule(style: .continuous)
                    .strokeBorder(isDark ? Color.white.opacity(0.14) : Color.black.opacity(0.08), lineWidth: 0.5)
            )

            Spacer(minLength: 8)

            HStack(spacing: 5) {
                if isStarred {
                    Image(systemName: "heart.fill")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(RectoColors.accent)
                }
                Text("\(index + 1) / \(totalCount)")
                    .font(.caption2.weight(.semibold))
                    .monospacedDigit()
                    .foregroundStyle(NotesBleedPalette.surfaceMutedInk(isDark: isDark))
            }
        }
    }

    // MARK: Quote section

    private var quoteSection: some View {
        let size = NotesBleedPalette.kineticFontSize(for: quoteText)
        return GeometryReader { proxy in
            ScrollView(.vertical, showsIndicators: false) {
                VStack(spacing: 0) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("“")
                            .font(RectoType.readingSerif(38, weight: .bold, relativeTo: .title))
                            .foregroundStyle(inkColor.opacity(0.85))
                            .frame(height: 25, alignment: .bottom)
                            .accessibilityHidden(true)

                        Text(quoteText)
                            .font(RectoType.readingSerif(size, weight: .regular, relativeTo: .title3))
                            .lineSpacing(size >= 22 ? 4 : 3.5)
                            .tracking(-0.2)
                            .foregroundStyle(NotesBleedPalette.surfaceInk(isDark: isDark))
                            .multilineTextAlignment(.leading)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
                    .onTapGesture(count: 2) {
                        onToggleStar()
                        triggerStarFlash()
                    }

                    quoteActions
                        .padding(.top, 2)
                }
                .frame(maxWidth: .infinity, minHeight: proxy.size.height, alignment: .center)
            }
            .scrollBounceBehavior(.basedOnSize)
            .mask {
                VStack(spacing: 0) {
                    Color.black
                    LinearGradient(
                        colors: [.black, .black.opacity(0.12)],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                    .frame(height: 16)
                }
            }
        }
    }

    private var quoteActions: some View {
        HStack(spacing: 4) {
            Button(action: onToggleStar) {
                Image(systemName: isStarred ? "heart.fill" : "heart")
                    .font(.system(size: 16, weight: .medium))
                    .foregroundStyle(isStarred ? RectoColors.accent : NotesBleedPalette.surfaceMutedInk(isDark: isDark))
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(isStarred ? "Remove favorite" : "Favorite highlight")
            .accessibilityAddTraits(isStarred ? .isSelected : [])

            Button(action: onShareCard) {
                Image(systemName: "square.and.arrow.up")
                    .font(.system(size: 15, weight: .medium))
                    .foregroundStyle(NotesBleedPalette.surfaceMutedInk(isDark: isDark))
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Share quote card")
        }
    }

    private func triggerStarFlash() {
        withAnimation(reduceMotion ? nil : .easeOut(duration: 0.16)) {
            showStarFlash = true
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.55) {
            withAnimation(reduceMotion ? nil : .easeOut(duration: 0.22)) {
                showStarFlash = false
            }
        }
    }

    // MARK: Frosted 2-tab drawer

    private var frostedDrawer: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 14) {
                ForEach(NotesBleedDrawerTab.allCases) { tab in
                    let isSelected = drawerTab == tab
                    Button {
                        isEditingNote = false
                        withAnimation(reduceMotion ? nil : .easeOut(duration: 0.16)) {
                            drawerTab = tab
                        }
                    } label: {
                        VStack(spacing: 6) {
                            Text(tab.label)
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(
                                    isSelected
                                        ? NotesBleedPalette.surfaceInk(isDark: isDark)
                                        : NotesBleedPalette.surfaceMutedInk(isDark: isDark)
                                )
                            ZStack {
                                Color.clear.frame(height: 2)
                                if isSelected {
                                    Capsule(style: .continuous)
                                        .fill(RectoColors.accent)
                                        .frame(height: 2)
                                        .matchedGeometryEffect(id: "bleedTabUnderline", in: tabNamespace)
                                }
                            }
                        }
                        .frame(minHeight: 32)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(isSelected ? .isSelected : [])
                }

                Spacer(minLength: 6)

                Button(action: onCycleInk) {
                    HStack(spacing: 5) {
                        Circle()
                            .fill(inkColor)
                            .frame(width: 6.5, height: 6.5)
                        Text(inkSpec.semanticLabel)
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(inkColor)
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 5)
                    .background(inkColor.opacity(0.14), in: Capsule(style: .continuous))
                    .frame(minHeight: 32)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Highlight category: \(inkSpec.semanticLabel). Tap to change.")
            }
            .overlay(alignment: .bottom) {
                HairlineDivider()
            }

            drawerPanel
                .frame(minHeight: 90, maxHeight: 118, alignment: .center)
                .padding(.top, 9)
        }
        .padding(.horizontal, 14)
        .padding(.top, 8)
        .padding(.bottom, 12)
        .background {
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .fill(NotesBleedPalette.surface(isDark: isDark).opacity(isDark ? 0.72 : 0.84))
                .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        }
        .overlay(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .strokeBorder(isDark ? Color.white.opacity(0.14) : Color.black.opacity(0.10), lineWidth: 0.5)
        )
    }

    @ViewBuilder
    private var drawerPanel: some View {
        switch drawerTab {
        case .note:
            noteTabContent
        case .book:
            bookTabContent
        }
    }

    @ViewBuilder
    private var noteTabContent: some View {
        if isEditingNote {
            VStack(spacing: 8) {
                TextField("Write a note…", text: $draftNoteText, axis: .vertical)
                    .font(.footnote)
                    .foregroundStyle(NotesBleedPalette.surfaceInk(isDark: isDark))
                    .lineLimit(2...3)
                    .padding(8)
                    .background(
                        NotesBleedPalette.surfaceMutedInk(isDark: isDark).opacity(0.08),
                        in: RoundedRectangle(cornerRadius: 10, style: .continuous)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .strokeBorder(RectoColors.accent.opacity(0.6), lineWidth: 0.75)
                    )
                    .focused($noteFieldFocused)
                HStack(spacing: 8) {
                    Spacer(minLength: 0)
                    Button("Cancel") {
                        isEditingNote = false
                        noteFieldFocused = false
                    }
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(NotesBleedPalette.surfaceMutedInk(isDark: isDark))
                    .padding(.horizontal, 10)
                    .frame(minHeight: 32)

                    Button("Save") {
                        onSaveNoteBody(draftNoteText)
                        isEditingNote = false
                        noteFieldFocused = false
                    }
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(RectoColors.onAccent)
                    .padding(.horizontal, 12)
                    .frame(minHeight: 32)
                    .background(RectoColors.accent, in: Capsule(style: .continuous))
                }
            }
        } else {
            Button {
                draftNoteText = noteText
                isEditingNote = true
                noteFieldFocused = true
            } label: {
                HStack(alignment: .top, spacing: 8) {
                    Image(systemName: "pencil")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(NotesBleedPalette.surfaceMutedInk(isDark: isDark))
                        .padding(.top, 1)
                    Group {
                        if noteText.isEmpty {
                            Text("Add a note…")
                                .font(.custom("Literata", size: 13, relativeTo: .footnote).italic())
                                .foregroundStyle(NotesBleedPalette.surfaceMutedInk(isDark: isDark))
                        } else {
                            Text(noteText)
                                .font(.footnote)
                                .foregroundStyle(NotesBleedPalette.surfaceInk(isDark: isDark))
                                .lineLimit(3)
                                .multilineTextAlignment(.leading)
                        }
                    }
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 9)
                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                .background(
                    NotesBleedPalette.surfaceMutedInk(isDark: isDark).opacity(0.07),
                    in: RoundedRectangle(cornerRadius: 12, style: .continuous)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .strokeBorder(NotesBleedPalette.surfaceMutedInk(isDark: isDark).opacity(0.16), lineWidth: 0.5)
                )
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(noteText.isEmpty ? "Add a note" : "Edit note: \(noteText)")
        }
    }

    private var bookTabContent: some View {
        HStack(alignment: .center, spacing: 11) {
            if let book {
                CoverView(book: book, coverURL: coverURL, progress: 0)
                    .frame(width: 38, height: 57)
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(item.bookTitle)
                    .font(RectoType.editorialTitle(13.5, relativeTo: .footnote))
                    .foregroundStyle(NotesBleedPalette.surfaceInk(isDark: isDark))
                    .lineLimit(1)
                Text(bookSubtitle)
                    .font(.caption2)
                    .foregroundStyle(NotesBleedPalette.surfaceMutedInk(isDark: isDark))
                    .lineLimit(1)
                Text(annotationMeta)
                    .font(.caption2.weight(.medium))
                    .monospacedDigit()
                    .foregroundStyle(NotesBleedPalette.surfaceMutedInk(isDark: isDark))
                    .lineLimit(1)
                    .truncationMode(.tail)
                ProgressHairline(
                    progress: bookProgress,
                    tint: RectoColors.accent,
                    track: NotesBleedPalette.surfaceMutedInk(isDark: isDark).opacity(0.20),
                    height: 2.5
                )
                .padding(.top, 2)
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            Button(action: onOpenBook) {
                Text("Read")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(RectoColors.onAccent)
                    .frame(width: 58, height: 28)
                    .background(RectoColors.accent, in: Capsule(style: .continuous))
            }
            .buttonStyle(.plain)
            .frame(minWidth: 58, minHeight: 44)
            .contentShape(Rectangle())
        }
    }

    private var bookSubtitle: String {
        var parts = [item.bookAuthors]
        if let rating = book?.rating {
            parts.append("\(rating)/5")
        }
        return parts.joined(separator: " · ")
    }

    private var annotationMeta: String {
        "\(NotesBleedPalette.chapterLabel(for: annotation)) · \(RectoFormatting.percent(annotation.totalProgression))"
    }
}

// MARK: - 4:5 Quote Card Share Sheet

struct NotesQuoteShareSheet: View {
    let item: AnnotationWithBook
    let book: Book?
    let coverURL: URL?
    let grayscale: Bool

    @State private var finish: QuoteCardFinish = .cover
    @State private var renderedImage: UIImage?
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            VStack(spacing: 16) {
                posterView(finish: finish)
                    .aspectRatio(4.0 / 5.0, contentMode: .fit)
                    .frame(maxWidth: 340)
                    .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
                    .shadow(color: Color.black.opacity(0.32), radius: 22, x: 0, y: 12)

                HStack(spacing: 8) {
                    ForEach(QuoteCardFinish.allCases) { option in
                        let selected = finish == option
                        Button {
                            finish = option
                            renderImage()
                        } label: {
                            Text(option.label)
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(selected ? RectoColors.invertedText : RectoColors.textSecondary)
                                .padding(.horizontal, 16)
                                .frame(height: 34)
                                .background(
                                    selected ? RectoColors.textPrimary : RectoColors.bgSubtle,
                                    in: Capsule(style: .continuous)
                                )
                        }
                        .buttonStyle(.plain)
                    }
                }

                if let renderedImage {
                    ShareLink(
                        item: Image(uiImage: renderedImage),
                        preview: SharePreview(item.bookTitle, image: Image(uiImage: renderedImage))
                    ) {
                        Label("Share Quote Card", systemImage: "square.and.arrow.up")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(RectoColors.onAccent)
                            .frame(maxWidth: .infinity, minHeight: 46)
                            .background(RectoColors.accent, in: Capsule(style: .continuous))
                    }
                    .padding(.horizontal, 20)
                }

                Spacer(minLength: 0)
            }
            .padding(.top, 12)
            .padding(.horizontal, 20)
            .background(RectoColors.bgPrimary.ignoresSafeArea())
            .navigationTitle("Share Quote")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
            .onAppear {
                renderImage()
            }
        }
    }

    @ViewBuilder
    private func posterView(finish: QuoteCardFinish) -> some View {
        let isLightPoster = finish == .paper
        let fg = NotesBleedPalette.surfaceInk(isDark: !isLightPoster)
        let muted = NotesBleedPalette.surfaceMutedInk(isDark: !isLightPoster)
        let accentInk = NotesBleedPalette.inkColor(for: item.annotation.colorKey, isDark: !isLightPoster)
        let quote = item.annotation.quoteExact.trimmingCharacters(in: .whitespacesAndNewlines)
        let inkRole = RectoHighlightSpecs.spec(for: item.annotation.colorKey).semanticLabel.uppercased()

        ZStack {
            switch finish {
            case .cover:
                NotesBleedPalette.gradient(for: book, coverURL: coverURL, isDark: true, grayscale: grayscale)
            case .dark:
                NotesBleedPalette.surface(isDark: true)
            case .paper:
                NotesBleedPalette.surface(isDark: false)
            }

            VStack(alignment: .leading, spacing: 0) {
                HStack {
                    Text(inkRole)
                        .font(.system(size: 10.5, weight: .semibold))
                        .tracking(0.8)
                        .foregroundStyle(accentInk)
                    Spacer()
                    Text("\(NotesBleedPalette.chapterLabel(for: item.annotation)) · \(RectoFormatting.percent(item.annotation.totalProgression))")
                        .font(.system(size: 10.5, weight: .medium))
                        .monospacedDigit()
                        .foregroundStyle(muted)
                        .lineLimit(1)
                }

                Spacer(minLength: 16)

                Text("“")
                    .font(RectoType.serif(40, weight: .bold))
                    .foregroundStyle(accentInk.opacity(0.85))
                    .frame(height: 26, alignment: .bottom)
                Text(quote)
                    .font(RectoType.serif(NotesBleedPalette.kineticFontSize(for: quote), weight: .regular))
                    .lineSpacing(4)
                    .foregroundStyle(fg)
                    .multilineTextAlignment(.leading)

                Spacer(minLength: 16)

                Rectangle()
                    .fill(isLightPoster ? Color.black.opacity(0.12) : Color.white.opacity(0.16))
                    .frame(height: 0.5)
                    .padding(.bottom, 12)

                HStack(spacing: 10) {
                    if let book {
                        CoverView(book: book, coverURL: coverURL, progress: 0)
                            .frame(width: 32, height: 48)
                    }
                    VStack(alignment: .leading, spacing: 2) {
                        Text(item.bookTitle)
                            .font(RectoType.serif(12.5, weight: .semibold))
                            .foregroundStyle(fg)
                            .lineLimit(1)
                        Text(item.bookAuthors)
                            .font(.system(size: 10.5))
                            .foregroundStyle(muted)
                            .lineLimit(1)
                    }
                    Spacer()
                    HStack(spacing: 4) {
                        Image(systemName: "bookmark.fill")
                            .font(.system(size: 9))
                            .foregroundStyle(isLightPoster ? Color(hex: "#BC432B") : Color(hex: "#E3674C"))
                        Text("Recto")
                            .font(RectoType.serif(11, weight: .semibold))
                            .foregroundStyle(fg.opacity(0.82))
                    }
                }
            }
            .padding(24)
        }
    }

    private func renderImage() {
        let renderer = ImageRenderer(
            content: posterView(finish: finish)
                .frame(width: 1080 / 3, height: 1350 / 3)
        )
        renderer.scale = 3.0
        renderedImage = renderer.uiImage
    }
}
