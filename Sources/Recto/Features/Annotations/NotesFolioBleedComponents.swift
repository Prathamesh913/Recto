import SwiftUI
import UIKit
import RectoCore
import RectoData

// MARK: - Card theme tokens

struct NotesCardTokens {
    let gradientStops: [Gradient.Stop]
    let cardInk: Color
    let cardMuted: Color
    let cardBorder: Color
    let tagBg: Color
    let tagBorder: Color
    let ctaBg: Color
    let ctaInk: Color
    let iconBg: Color
    let iconBorder: Color
    let sheetBg: Color

    var gradient: LinearGradient {
        LinearGradient(
            stops: gradientStops,
            startPoint: UnitPoint(x: 0.396, y: 0),
            endPoint: UnitPoint(x: 0.604, y: 1)
        )
    }
}

// MARK: - Share finish

enum QuoteCardFinish: String, CaseIterable, Identifiable {
    case theme
    case cover
    case dark
    case paper

    var id: String { rawValue }

    var label: String {
        switch self {
        case .theme: return "Theme"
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

    static func cardTokens(theme: RectoAppTheme, isDark: Bool, grayscale: Bool) -> NotesCardTokens {
        if grayscale {
            return NotesCardTokens(
                gradientStops: [
                    .init(color: RectoColors.bgElevated, location: 0),
                    .init(color: RectoColors.bgElevated, location: 0.42),
                    .init(color: RectoColors.bgPrimary, location: 1),
                ],
                cardInk: RectoColors.textPrimary,
                cardMuted: RectoColors.textSecondary,
                cardBorder: RectoColors.hairline,
                tagBg: RectoColors.bgElevated,
                tagBorder: RectoColors.hairline,
                ctaBg: RectoColors.textPrimary,
                ctaInk: RectoColors.bgPrimary,
                iconBg: RectoColors.bgElevated,
                iconBorder: RectoColors.hairline,
                sheetBg: RectoColors.bgElevated
            )
        }

        switch theme {
        case .terracotta:
            return isDark
                ? NotesCardTokens(
                    gradientStops: [
                        .init(color: Color(hex: "#211E1C"), location: 0),
                        .init(color: Color(hex: "#1C1917"), location: 0.44),
                        .init(color: Color(hex: "#6D2F21"), location: 0.82),
                        .init(color: Color(hex: "#BC432B"), location: 1),
                    ],
                    cardInk: Color(hex: "#F6F1EA"),
                    cardMuted: Color(hex: "#C9B9AD"),
                    cardBorder: Color(hex: "#FFFFFF", alpha: 0.14),
                    tagBg: Color(hex: "#121211", alpha: 0.52),
                    tagBorder: Color(hex: "#FFFFFF", alpha: 0.14),
                    ctaBg: Color(hex: "#FAF6F0"),
                    ctaInk: Color(hex: "#181715"),
                    iconBg: Color(hex: "#121211", alpha: 0.42),
                    iconBorder: Color(hex: "#FFFFFF", alpha: 0.18),
                    sheetBg: Color(hex: "#181716", alpha: 0.94)
                )
                : NotesCardTokens(
                    gradientStops: [
                        .init(color: Color(hex: "#EFE7DA"), location: 0),
                        .init(color: Color(hex: "#EFE7DA"), location: 0.42),
                        .init(color: Color(hex: "#DFAA92"), location: 0.78),
                        .init(color: Color(hex: "#BC432B"), location: 1),
                    ],
                    cardInk: Color(hex: "#221C16"),
                    cardMuted: Color(hex: "#5C4D40"),
                    cardBorder: Color(hex: "#221C16", alpha: 0.12),
                    tagBg: Color(hex: "#FFFFFF", alpha: 0.78),
                    tagBorder: Color(hex: "#221C16", alpha: 0.10),
                    ctaBg: Color(hex: "#1E1915"),
                    ctaInk: Color(hex: "#FAF6F0"),
                    iconBg: Color(hex: "#FFFFFF", alpha: 0.48),
                    iconBorder: Color(hex: "#221C16", alpha: 0.14),
                    sheetBg: Color(hex: "#FCF9F4", alpha: 0.95)
                )
        case .lime:
            return isDark
                ? NotesCardTokens(
                    gradientStops: [
                        .init(color: Color(hex: "#162A2B"), location: 0),
                        .init(color: Color(hex: "#142C29"), location: 0.44),
                        .init(color: Color(hex: "#3B5F3B"), location: 0.80),
                        .init(color: Color(hex: "#9EB838"), location: 1),
                    ],
                    cardInk: Color(hex: "#F3F7EA"),
                    cardMuted: Color(hex: "#C7D3BD"),
                    cardBorder: Color(hex: "#F0F5E4", alpha: 0.16),
                    tagBg: Color(hex: "#0D1B20", alpha: 0.55),
                    tagBorder: Color(hex: "#F0F5E4", alpha: 0.16),
                    ctaBg: Color(hex: "#DDF246"),
                    ctaInk: Color(hex: "#10190F"),
                    iconBg: Color(hex: "#0D1B20", alpha: 0.46),
                    iconBorder: Color(hex: "#F0F5E4", alpha: 0.18),
                    sheetBg: Color(hex: "#102022", alpha: 0.95)
                )
                : NotesCardTokens(
                    gradientStops: [
                        .init(color: Color(hex: "#F0F5D8"), location: 0),
                        .init(color: Color(hex: "#E7F0B2"), location: 0.46),
                        .init(color: Color(hex: "#D7EC5A"), location: 0.80),
                        .init(color: Color(hex: "#B8D946"), location: 1),
                    ],
                    cardInk: Color(hex: "#10212D"),
                    cardMuted: Color(hex: "#3E5158"),
                    cardBorder: Color(hex: "#18221B", alpha: 0.12),
                    tagBg: Color(hex: "#FCFDF7", alpha: 0.80),
                    tagBorder: Color(hex: "#18221B", alpha: 0.10),
                    ctaBg: Color(hex: "#1D467E"),
                    ctaInk: Color(hex: "#FFFFFF"),
                    iconBg: Color(hex: "#FCFDF7", alpha: 0.55),
                    iconBorder: Color(hex: "#18221B", alpha: 0.14),
                    sheetBg: Color(hex: "#FAFCF3", alpha: 0.95)
                )
        case .signal:
            return isDark
                ? NotesCardTokens(
                    gradientStops: [
                        .init(color: Color(hex: "#10206D"), location: 0),
                        .init(color: Color(hex: "#0C1A59"), location: 0.46),
                        .init(color: Color(hex: "#5B3478"), location: 0.78),
                        .init(color: Color(hex: "#E65D3B"), location: 1),
                    ],
                    cardInk: Color(hex: "#F5F7FF"),
                    cardMuted: Color(hex: "#CBD2EF"),
                    cardBorder: Color(hex: "#F4F6FF", alpha: 0.16),
                    tagBg: Color(hex: "#081344", alpha: 0.55),
                    tagBorder: Color(hex: "#F4F6FF", alpha: 0.16),
                    ctaBg: Color(hex: "#FF7750"),
                    ctaInk: Color(hex: "#1A0A03"),
                    iconBg: Color(hex: "#081344", alpha: 0.44),
                    iconBorder: Color(hex: "#F4F6FF", alpha: 0.18),
                    sheetBg: Color(hex: "#0C184E", alpha: 0.95)
                )
                : NotesCardTokens(
                    gradientStops: [
                        .init(color: Color(hex: "#EDF0F7"), location: 0),
                        .init(color: Color(hex: "#DDE4F6"), location: 0.46),
                        .init(color: Color(hex: "#88A0F0"), location: 0.80),
                        .init(color: Color(hex: "#2448DC"), location: 1),
                    ],
                    cardInk: Color(hex: "#0D142B"),
                    cardMuted: Color(hex: "#3E4B70"),
                    cardBorder: Color(hex: "#101528", alpha: 0.12),
                    tagBg: Color(hex: "#FFFFFF", alpha: 0.82),
                    tagBorder: Color(hex: "#101528", alpha: 0.10),
                    ctaBg: Color(hex: "#042ACD"),
                    ctaInk: Color(hex: "#FFFFFF"),
                    iconBg: Color(hex: "#FFFFFF", alpha: 0.56),
                    iconBorder: Color(hex: "#101528", alpha: 0.14),
                    sheetBg: Color(hex: "#F7F9FD", alpha: 0.95)
                )
        case .orbital:
            return isDark
                ? NotesCardTokens(
                    gradientStops: [
                        .init(color: Color(hex: "#212824"), location: 0),
                        .init(color: Color(hex: "#242E28"), location: 0.46),
                        .init(color: Color(hex: "#6B3E2B"), location: 0.82),
                        .init(color: Color(hex: "#D45E35"), location: 1),
                    ],
                    cardInk: Color(hex: "#F1F4EC"),
                    cardMuted: Color(hex: "#C4CEC4"),
                    cardBorder: Color(hex: "#EEF1E8", alpha: 0.15),
                    tagBg: Color(hex: "#171A18", alpha: 0.55),
                    tagBorder: Color(hex: "#EEF1E8", alpha: 0.15),
                    ctaBg: Color(hex: "#FF7A4D"),
                    ctaInk: Color(hex: "#1C0B05"),
                    iconBg: Color(hex: "#171A18", alpha: 0.44),
                    iconBorder: Color(hex: "#EEF1E8", alpha: 0.18),
                    sheetBg: Color(hex: "#1A1E1C", alpha: 0.95)
                )
                : NotesCardTokens(
                    gradientStops: [
                        .init(color: Color(hex: "#E8EFE4"), location: 0),
                        .init(color: Color(hex: "#CBE0C9"), location: 0.46),
                        .init(color: Color(hex: "#E5B49A"), location: 0.80),
                        .init(color: Color(hex: "#D9653B"), location: 1),
                    ],
                    cardInk: Color(hex: "#1E2421"),
                    cardMuted: Color(hex: "#4C5850"),
                    cardBorder: Color(hex: "#242927", alpha: 0.12),
                    tagBg: Color(hex: "#F8FBF5", alpha: 0.80),
                    tagBorder: Color(hex: "#242927", alpha: 0.10),
                    ctaBg: Color(hex: "#242927"),
                    ctaInk: Color(hex: "#F4F7F1"),
                    iconBg: Color(hex: "#F8FBF5", alpha: 0.52),
                    iconBorder: Color(hex: "#242927", alpha: 0.14),
                    sheetBg: Color(hex: "#F4F8F1", alpha: 0.95)
                )
        }
    }

    static func cardQuoteFontSize(for text: String) -> CGFloat {
        let count = text.trimmingCharacters(in: .whitespacesAndNewlines).count
        if count <= 70 { return 29 }
        if count <= 115 { return 25 }
        if count <= 190 { return 21 }
        return 18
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
    let coverURLProvider: (Book) -> URL?
    let hapticsEnabled: Bool
    let grayscale: Bool
    let onOpenBook: (AnnotationWithBook) -> Void
    let onOpenNote: (AnnotationWithBook) -> Void
    let onShareCard: (AnnotationWithBook) -> Void
    let onDelete: (Annotation) -> Void

    @State private var activeID: String?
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
                            coverURL: book.flatMap(coverURLProvider),
                            grayscale: grayscale,
                            onOpenBook: { onOpenBook(item) },
                            onOpenNote: { onOpenNote(item) },
                            onShareCard: { onShareCard(item) },
                            onDelete: { onDelete(item.annotation) }
                        )
                        .padding(.horizontal, 14)
                        .padding(.top, 16)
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
}

// MARK: - Shared cover thumbnail

struct NotesBleedCoverThumbnail: View {
    let book: Book?
    let coverURL: URL?
    let fallbackTitle: String
    let width: CGFloat
    let height: CGFloat
    var shadowRadius: CGFloat = 6
    var shadowY: CGFloat = 3

    private var scale: CGFloat { width / 52 }
    private var initialLetter: String {
        let trimmed = fallbackTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.first.map { String($0).uppercased() } ?? "R"
    }

    var body: some View {
        Group {
            if let book {
                CoverView(book: book, coverURL: coverURL, progress: 0)
                    .frame(width: width, height: height)
            } else {
                fallbackCoverJacket
            }
        }
        .shadow(color: .black.opacity(0.30), radius: shadowRadius, x: 0, y: shadowY)
    }

    private var fallbackCoverJacket: some View {
        let s = scale
        let cornerRadius = CGFloat(RectoRadius.cover) * s
        return ZStack {
            LinearGradient(
                colors: [Color(hex: "#35475D"), Color(hex: "#1E2835")],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
            HStack(spacing: 0) {
                Rectangle()
                    .fill(Color.white.opacity(0.22))
                    .frame(width: 1.5 * s)
                    .padding(.leading, 4.5 * s)
                Spacer(minLength: 0)
            }
            RoundedRectangle(cornerRadius: 2.5 * s, style: .continuous)
                .strokeBorder(Color(hex: "#F5EFE3").opacity(0.28), lineWidth: 0.5)
                .padding(.top, 5.5 * s)
                .padding(.bottom, 5.5 * s)
                .padding(.leading, 9 * s)
                .padding(.trailing, 5.5 * s)
            VStack(spacing: 5 * s) {
                Text(initialLetter)
                    .font(RectoType.serif(22 * s, weight: .semibold))
                    .tracking(-0.3)
                    .foregroundStyle(Color(hex: "#F5EFE3"))
                    .padding(.leading, 3.5 * s)
                Rectangle()
                    .fill(Color(hex: "#F5EFE3").opacity(0.55))
                    .frame(width: 18 * s, height: 1.5 * s)
                    .clipShape(Capsule(style: .continuous))
                    .padding(.leading, 3.5 * s)
            }
        }
        .frame(width: width, height: height)
        .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                .strokeBorder(Color.white.opacity(0.24), lineWidth: 0.5)
        )
        .accessibilityHidden(true)
    }
}

// MARK: - Single Folio Bleed Card

private struct NotesFolioBleedCard: View {
    let item: AnnotationWithBook
    let index: Int
    let totalCount: Int
    let book: Book?
    let coverURL: URL?
    let grayscale: Bool
    let onOpenBook: () -> Void
    let onOpenNote: () -> Void
    let onShareCard: () -> Void
    let onDelete: () -> Void

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var annotation: Annotation { item.annotation }
    private var isDark: Bool { colorScheme == .dark }
    private var tokens: NotesCardTokens {
        NotesBleedPalette.cardTokens(
            theme: RectoThemeRuntime.current,
            isDark: isDark,
            grayscale: grayscale
        )
    }
    private var quoteText: String {
        annotation.quoteExact.trimmingCharacters(in: .whitespacesAndNewlines)
    }
    private var authorText: String {
        item.bookAuthors.trimmingCharacters(in: .whitespacesAndNewlines)
    }
    private var noteText: String {
        annotation.noteBody?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
    }
    private var hasNote: Bool { !noteText.isEmpty }

    var body: some View {
        let palette = tokens
        return ZStack {
            Rectangle()
                .fill(palette.gradient)
            VStack(spacing: 0) {
                topRow(palette: palette)
                quoteSection(palette: palette)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                footerRow(palette: palette)
                    .padding(.top, 14)
            }
            .padding(.top, 22)
            .padding(.horizontal, 24)
            .padding(.bottom, 22)
        }
        .clipShape(RoundedRectangle(cornerRadius: 26, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 26, style: .continuous)
                .strokeBorder(palette.cardBorder, lineWidth: 0.5)
        )
        .contextMenu {
            Button(action: onOpenBook) {
                Label("Open in Book", systemImage: "book")
            }
            Button(action: onOpenNote) {
                Label(hasNote ? "Edit Note" : "Add Note", systemImage: "pencil")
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

    // MARK: Card top row

    private func topRow(palette: NotesCardTokens) -> some View {
        HStack(alignment: .center, spacing: 16) {
            NotesBleedCoverThumbnail(
                book: book,
                coverURL: coverURL,
                fallbackTitle: item.bookTitle,
                width: 52,
                height: 78
            )
            VStack(alignment: .leading, spacing: 4) {
                Text(item.bookTitle)
                    .font(.system(size: 19, weight: .semibold))
                    .tracking(-0.38)
                    .foregroundStyle(palette.cardInk)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
                Text("Quote \(index + 1) of \(totalCount)")
                    .font(.system(size: 13.5, weight: .medium))
                    .monospacedDigit()
                    .foregroundStyle(palette.cardMuted)
                    .lineLimit(1)
            }
            .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)
            Spacer(minLength: 0)
        }
        .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    // MARK: Quote section

    private func quoteSection(palette: NotesCardTokens) -> some View {
        let size = NotesBleedPalette.cardQuoteFontSize(for: quoteText)
        return GeometryReader { proxy in
            ScrollView(.vertical, showsIndicators: false) {
                VStack(alignment: .leading, spacing: 0) {
                    Text(quoteText)
                        .font(RectoType.readingSerif(size, weight: .semibold, relativeTo: .title3))
                        .lineSpacing(size >= 25 ? 4 : 3.5)
                        .tracking(-0.4)
                        .foregroundStyle(palette.cardInk)
                        .multilineTextAlignment(.leading)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    if !authorText.isEmpty {
                        Text(authorText)
                            .font(.system(size: 15, weight: .medium))
                            .tracking(-0.15)
                            .foregroundStyle(palette.cardMuted)
                            .lineLimit(2)
                            .multilineTextAlignment(.leading)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.top, 14)
                    }
                }
                .padding(.vertical, 12)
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

    // MARK: Footer

    private func footerRow(palette: NotesCardTokens) -> some View {
        HStack(spacing: 10) {
            Button(action: onOpenBook) {
                HStack(spacing: 7) {
                    Image(systemName: "book")
                        .font(.system(size: 13, weight: .semibold))
                    Text("View in book")
                        .font(.system(size: 13, weight: .semibold))
                        .tracking(-0.13)
                }
                .foregroundStyle(palette.ctaInk)
                .padding(.horizontal, 18)
                .frame(height: 42)
                .background(palette.ctaBg, in: Capsule(style: .continuous))
                .compositingGroup()
                .shadow(color: .black.opacity(0.16), radius: 8, x: 0, y: 6)
                .frame(minHeight: 44)
                .contentShape(Rectangle())
            }
            .buttonStyle(CardTactileButtonStyle(reduceMotion: reduceMotion, pressedScale: 0.96))
            .accessibilityLabel("View in book")

            Spacer(minLength: 0)

            HStack(spacing: 8) {
                noteButton(palette: palette)
                shareButton(palette: palette)
            }
        }
    }

    private func noteButton(palette: NotesCardTokens) -> some View {
        Button(action: onOpenNote) {
            ZStack {
                Circle()
                    .fill(.ultraThinMaterial)
                Circle()
                    .fill(hasNote ? palette.ctaBg : palette.iconBg)
                Image(systemName: hasNote ? "doc.text" : "pencil")
                    .font(.system(size: 16, weight: .regular))
                    .foregroundStyle(hasNote ? palette.ctaInk : palette.cardInk)
            }
            .frame(width: 42, height: 42)
            .overlay(
                Circle()
                    .strokeBorder(hasNote ? Color.clear : palette.iconBorder, lineWidth: 0.5)
            )
            .overlay(alignment: .topTrailing) {
                if hasNote {
                    Circle()
                        .fill(palette.ctaInk)
                        .frame(width: 6, height: 6)
                        .padding(.top, 8)
                        .padding(.trailing, 8)
                }
            }
            .frame(width: 44, height: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(CardTactileButtonStyle(reduceMotion: reduceMotion, pressedScale: 0.92))
        .accessibilityLabel(hasNote ? "View note" : "Add note")
    }

    private func shareButton(palette: NotesCardTokens) -> some View {
        Button(action: onShareCard) {
            ZStack {
                Circle()
                    .fill(.ultraThinMaterial)
                Circle()
                    .fill(palette.iconBg)
                Image(systemName: "square.and.arrow.up")
                    .font(.system(size: 16, weight: .medium))
                    .foregroundStyle(palette.cardInk)
            }
            .frame(width: 42, height: 42)
            .overlay(
                Circle()
                    .strokeBorder(palette.iconBorder, lineWidth: 0.5)
            )
            .frame(width: 44, height: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(CardTactileButtonStyle(reduceMotion: reduceMotion, pressedScale: 0.92))
        .accessibilityLabel("Share quote")
    }
}

// MARK: - Note Sheet

struct NotesCardNoteSheet: View {
    let item: AnnotationWithBook
    let grayscale: Bool
    let onSave: (String) -> Void

    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var noteText: String
    @FocusState private var editorFocused: Bool

    private let hadExistingNote: Bool

    init(item: AnnotationWithBook, grayscale: Bool, onSave: @escaping (String) -> Void) {
        self.item = item
        self.grayscale = grayscale
        self.onSave = onSave
        let existing = item.annotation.noteBody?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        self.hadExistingNote = !existing.isEmpty
        _noteText = State(initialValue: existing)
    }

    private var tokens: NotesCardTokens {
        NotesBleedPalette.cardTokens(
            theme: RectoThemeRuntime.current,
            isDark: colorScheme == .dark,
            grayscale: grayscale
        )
    }

    private var quoteText: String {
        item.annotation.quoteExact.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var body: some View {
        let palette = tokens
        return VStack(alignment: .leading, spacing: 14) {
            Text(hadExistingNote ? "Your Note" : "Add Note")
                .font(.system(size: 11.5, weight: .semibold))
                .tracking(0.6)
                .textCase(.uppercase)
                .foregroundStyle(palette.cardMuted)
                .accessibilityAddTraits(.isHeader)

            quotePreview(palette: palette)

            TextField("Write a thought about this quote…", text: $noteText, axis: .vertical)
                .font(.system(size: 15))
                .foregroundStyle(palette.cardInk)
                .tint(RectoColors.accent)
                .lineLimit(3...6)
                .focused($editorFocused)
                .padding(12)
                .frame(maxWidth: .infinity, minHeight: 88, alignment: .topLeading)
                .background(palette.tagBg, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .strokeBorder(palette.cardBorder, lineWidth: 0.5)
                )
                .accessibilityLabel("Note")

            Spacer(minLength: 0)

            HStack(spacing: 8) {
                if hadExistingNote && !noteText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    Button("Clear") {
                        noteText = ""
                        editorFocused = true
                    }
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(palette.cardMuted)
                    .frame(minWidth: 44, minHeight: 44)
                    .contentShape(Rectangle())
                    .buttonStyle(.plain)
                    .accessibilityLabel("Clear note")
                }

                Spacer(minLength: 0)

                Button("Cancel") {
                    dismiss()
                }
                .buttonStyle(NoteSheetCapsuleButtonStyle(palette: palette, isPrimary: false, reduceMotion: reduceMotion))

                Button("Save Note") {
                    onSave(noteText)
                    dismiss()
                }
                .buttonStyle(NoteSheetCapsuleButtonStyle(palette: palette, isPrimary: true, reduceMotion: reduceMotion))
            }
        }
        .padding(.horizontal, 20)
        .padding(.top, 22)
        .padding(.bottom, 18)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background {
            ZStack {
                RectoColors.bgPrimary
                palette.sheetBg
            }
            .ignoresSafeArea()
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
        .presentationCornerRadius(26)
        .task {
            try? await Task.sleep(nanoseconds: 250_000_000)
            guard !Task.isCancelled else { return }
            editorFocused = true
        }
    }

    private func quotePreview(palette: NotesCardTokens) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(quoteText)
                .font(RectoType.readingSerif(15, weight: .semibold, relativeTo: .subheadline))
                .tracking(-0.2)
                .foregroundStyle(palette.cardInk)
                .lineLimit(2)
                .multilineTextAlignment(.leading)
            Text(item.bookTitle)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(palette.cardMuted)
                .lineLimit(1)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(palette.tagBg, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(palette.tagBorder, lineWidth: 0.5)
        )
    }
}

private struct CardTactileButtonStyle: ButtonStyle {
    let reduceMotion: Bool
    let pressedScale: CGFloat

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed && !reduceMotion ? pressedScale : 1)
            .animation(
                reduceMotion ? nil : .timingCurve(0.23, 1, 0.32, 1, duration: 0.14),
                value: configuration.isPressed
            )
    }
}

private struct NoteSheetCapsuleButtonStyle: ButtonStyle {
    let palette: NotesCardTokens
    let isPrimary: Bool
    let reduceMotion: Bool

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 13, weight: .semibold))
            .foregroundStyle(isPrimary ? RectoColors.onAccent : palette.cardInk)
            .padding(.horizontal, isPrimary ? 18 : 16)
            .frame(height: 40)
            .background(
                isPrimary ? RectoColors.accent : palette.iconBg,
                in: Capsule(style: .continuous)
            )
            .overlay {
                if !isPrimary {
                    Capsule(style: .continuous)
                        .strokeBorder(palette.iconBorder, lineWidth: 0.5)
                }
            }
            .frame(minHeight: 44)
            .contentShape(Rectangle())
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.96 : 1)
            .opacity(configuration.isPressed ? 0.86 : 1)
            .animation(
                reduceMotion ? nil : .timingCurve(0.23, 1, 0.32, 1, duration: 0.14),
                value: configuration.isPressed
            )
    }
}

// MARK: - 4:5 Quote Card Share Sheet

private struct QuotePosterTokens {
    let ink: Color
    let muted: Color
    let hairline: Color
    let bookmark: Color
}

struct NotesQuoteShareSheet: View {
    let item: AnnotationWithBook
    let book: Book?
    let coverURL: URL?
    let grayscale: Bool

    @State private var finish: QuoteCardFinish = .theme
    @State private var renderedImage: UIImage?
    @State private var showNote = true
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var colorScheme

    private var noteText: String {
        item.annotation.noteBody?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
    }

    private var hasNote: Bool {
        !noteText.isEmpty
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 16) {
                posterView(finish: finish)
                    .aspectRatio(4.0 / 5.0, contentMode: .fit)
                    .frame(maxWidth: 340)
                    .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
                    .shadow(color: Color.black.opacity(0.32), radius: 22, x: 0, y: 12)

                VStack(spacing: 4) {
                    HStack(spacing: 6) {
                        ForEach(QuoteCardFinish.allCases) { option in
                            let selected = finish == option
                            Button {
                                finish = option
                            } label: {
                                Text(option.label)
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(selected ? RectoColors.invertedText : RectoColors.textSecondary)
                                    .padding(.horizontal, 14)
                                    .frame(height: 34)
                                    .background(
                                        selected ? RectoColors.textPrimary : RectoColors.bgSubtle,
                                        in: Capsule(style: .continuous)
                                    )
                                    .frame(minHeight: 44)
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .accessibilityAddTraits(selected ? .isSelected : [])
                        }
                    }

                    if hasNote {
                        Button {
                            showNote.toggle()
                        } label: {
                            HStack(spacing: 5) {
                                Image(systemName: showNote ? "checkmark.circle.fill" : "circle")
                                    .font(.system(size: 12, weight: .semibold))
                                Text("Show note")
                                    .font(.caption.weight(.semibold))
                            }
                            .foregroundStyle(showNote ? RectoColors.invertedText : RectoColors.textSecondary)
                            .padding(.horizontal, 14)
                            .frame(height: 34)
                            .background(
                                showNote ? RectoColors.textPrimary : RectoColors.bgSubtle,
                                in: Capsule(style: .continuous)
                            )
                            .frame(minHeight: 44)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Show note")
                        .accessibilityAddTraits(showNote ? .isSelected : [])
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
            .onChange(of: finish) { _, _ in
                renderImage()
            }
            .onChange(of: showNote) { _, _ in
                renderImage()
            }
            .onChange(of: colorScheme) { _, _ in
                renderImage()
            }
        }
    }

    private func posterTokens(for finish: QuoteCardFinish) -> QuotePosterTokens {
        switch finish {
        case .theme:
            let tokens = NotesBleedPalette.cardTokens(
                theme: RectoThemeRuntime.current,
                isDark: colorScheme == .dark,
                grayscale: grayscale
            )
            return QuotePosterTokens(
                ink: tokens.cardInk,
                muted: tokens.cardMuted,
                hairline: tokens.cardBorder,
                bookmark: tokens.ctaBg
            )
        case .cover:
            return darkPosterTokens
        case .dark:
            return darkPosterTokens
        case .paper:
            return QuotePosterTokens(
                ink: NotesBleedPalette.surfaceInk(isDark: false),
                muted: NotesBleedPalette.surfaceMutedInk(isDark: false),
                hairline: Color.black.opacity(0.12),
                bookmark: NotesBleedPalette.inkColor(for: item.annotation.colorKey, isDark: false)
            )
        }
    }

    private var darkPosterTokens: QuotePosterTokens {
        QuotePosterTokens(
            ink: NotesBleedPalette.surfaceInk(isDark: true),
            muted: NotesBleedPalette.surfaceMutedInk(isDark: true),
            hairline: Color.white.opacity(0.16),
            bookmark: NotesBleedPalette.inkColor(for: item.annotation.colorKey, isDark: true)
        )
    }

    @ViewBuilder
    private func posterBackground(for finish: QuoteCardFinish) -> some View {
        switch finish {
        case .theme:
            NotesBleedPalette.cardTokens(
                theme: RectoThemeRuntime.current,
                isDark: colorScheme == .dark,
                grayscale: grayscale
            ).gradient
        case .cover:
            NotesBleedPalette.gradient(for: book, coverURL: coverURL, isDark: true, grayscale: grayscale)
        case .dark:
            NotesBleedPalette.surface(isDark: true)
        case .paper:
            NotesBleedPalette.surface(isDark: false)
        }
    }

    @ViewBuilder
    private func posterView(finish: QuoteCardFinish) -> some View {
        let tokens = posterTokens(for: finish)
        let quote = item.annotation.quoteExact.trimmingCharacters(in: .whitespacesAndNewlines)
        let authorText = item.bookAuthors.trimmingCharacters(in: .whitespacesAndNewlines)
        let chapterText = NotesBleedPalette.chapterLabel(for: item.annotation)
        let progressText = RectoFormatting.percent(item.annotation.totalProgression)
        let footerMeta = "\(chapterText) · \(progressText)"
        let subtitleText = authorText.isEmpty ? footerMeta : authorText
        let note = noteText
        let showsNoteBlock = hasNote && showNote
        let baseQuoteSize = NotesBleedPalette.cardQuoteFontSize(for: quote)
        let quoteSize = min(
            25,
            max(14, baseQuoteSize - (quote.count > 190 ? 3 : 2) - (showsNoteBlock ? 2 : 0))
        )

        ZStack {
            posterBackground(for: finish)

            VStack(alignment: .leading, spacing: 0) {
                HStack(alignment: .center, spacing: 14) {
                    NotesBleedCoverThumbnail(
                        book: book,
                        coverURL: coverURL,
                        fallbackTitle: item.bookTitle,
                        width: 44,
                        height: 66,
                        shadowRadius: 5,
                        shadowY: 2.5
                    )
                    VStack(alignment: .leading, spacing: 3) {
                        Text(item.bookTitle)
                            .font(.system(size: 16, weight: .semibold))
                            .tracking(-0.32)
                            .foregroundStyle(tokens.ink)
                            .lineLimit(2)
                            .multilineTextAlignment(.leading)
                        if !subtitleText.isEmpty {
                            Text(subtitleText)
                                .font(.system(size: 12.5, weight: .medium))
                                .tracking(-0.1)
                                .monospacedDigit()
                                .foregroundStyle(tokens.muted)
                                .lineLimit(1)
                        }
                    }
                    .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)
                }

                Spacer(minLength: 16)

                Text(quote)
                    .font(RectoType.readingSerif(quoteSize, weight: .semibold, relativeTo: .title3))
                    .lineSpacing(quoteSize >= 22 ? 4 : 3.5)
                    .tracking(-0.35)
                    .foregroundStyle(tokens.ink)
                    .multilineTextAlignment(.leading)
                    .lineLimit(showsNoteBlock ? 7 : 14)
                    .minimumScaleFactor(showsNoteBlock ? 0.72 : 0.8)
                    .frame(maxWidth: .infinity, alignment: .leading)

                if showsNoteBlock {
                    Rectangle()
                        .fill(tokens.hairline)
                        .frame(height: 0.5)
                        .padding(.top, 12)
                        .padding(.bottom, 8)
                    Text("Note")
                        .font(.system(size: 8.5, weight: .semibold))
                        .tracking(0.7)
                        .textCase(.uppercase)
                        .foregroundStyle(tokens.muted)
                        .padding(.bottom, 3)
                    Text(note)
                        .font(.system(size: 11.5))
                        .lineSpacing(2.5)
                        .foregroundStyle(tokens.ink.opacity(0.82))
                        .multilineTextAlignment(.leading)
                        .lineLimit(3)
                        .minimumScaleFactor(0.8)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }

                Spacer(minLength: 16)

                Rectangle()
                    .fill(tokens.hairline)
                    .frame(height: 0.5)
                    .padding(.bottom, 11)

                HStack(spacing: 10) {
                    Text(footerMeta)
                        .font(.system(size: 11, weight: .medium))
                        .monospacedDigit()
                        .foregroundStyle(tokens.muted)
                        .lineLimit(1)
                    Spacer(minLength: 8)
                    HStack(spacing: 4) {
                        Image(systemName: "bookmark.fill")
                            .font(.system(size: 9.5, weight: .semibold))
                            .foregroundStyle(tokens.bookmark)
                        Text("Recto")
                            .font(RectoType.serif(11.5, weight: .semibold))
                            .foregroundStyle(tokens.ink.opacity(0.86))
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
                .environment(\.colorScheme, colorScheme)
        )
        renderer.scale = 3.0
        renderedImage = renderer.uiImage
    }
}
