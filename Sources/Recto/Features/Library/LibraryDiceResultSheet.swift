import SwiftUI
import RectoCore

/// Result card shown after the Library dice roll lands on an unread book.
struct LibraryDiceResultSheet: View {
    @Environment(AppModel.self) private var appModel
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var revealed = false

    let book: Book
    let onStart: () -> Void
    let onPickAnother: () -> Void

    private var coverURL: URL? {
        appModel.container.fileStore.coverURL(for: book)
    }

    private var synopsis: String? {
        BookDescriptionLookup.cleanDescription(book.synopsis)
    }

    private var metaLine: String? {
        var parts: [String] = []
        if let badge = BookSorting.seriesBadge(seriesName: book.seriesName, seriesIndex: book.seriesIndex) {
            parts.append(badge)
        }
        if let wordCount = book.wordCount, wordCount > 0 {
            parts.append("\(LibraryShelf.compactWordCount(wordCount)) words")
        }
        if parts.isEmpty {
            parts.append(book.format.label)
        }
        return parts.joined(separator: " · ")
    }

    var body: some View {
        ZStack {
            RectoColors.bgPrimary.ignoresSafeArea()
            VStack(spacing: 0) {
                SheetHeader(
                    title: "Your Next Read",
                    subtitle: "Picked from your Up next shelf",
                    onClose: { dismiss() }
                )
                HairlineDivider()
                ScrollView {
                    VStack(alignment: .leading, spacing: 20) {
                        hero
                        if let synopsis, !synopsis.isEmpty {
                            Text(synopsis)
                                .font(RectoType.readingSerif(14, relativeTo: .subheadline))
                                .lineSpacing(3)
                                .foregroundStyle(RectoColors.textSecondary)
                                .fixedSize(horizontal: false, vertical: true)
                                .opacity(revealed ? 1 : 0)
                                .offset(y: revealed || reduceMotion ? 0 : 6)
                                .animation(
                                    reduceMotion
                                        ? .easeOut(duration: 0.18)
                                        : .timingCurve(0.23, 1, 0.32, 1, duration: 0.20).delay(0.08),
                                    value: revealed
                                )
                        }
                    }
                    .padding(.horizontal, RectoSpacing.lg)
                    .padding(.top, RectoSpacing.md)
                    .padding(.bottom, RectoSpacing.md)
                }
                .scrollIndicators(.hidden)
                footer
            }
        }
        .onAppear {
            revealed = true
        }
    }

    @ViewBuilder
    private var hero: some View {
        if dynamicTypeSize.isAccessibilitySize {
            VStack(alignment: .leading, spacing: RectoSpacing.md) {
                cover
                details
            }
        } else {
            HStack(alignment: .top, spacing: 18) {
                cover
                details
            }
        }
    }

    private var cover: some View {
        CoverView(book: book, coverURL: coverURL)
            .frame(width: 116, height: 174)
            .compositingGroup()
            .shadow(color: Color.black.opacity(0.16), radius: 16, x: 0, y: 8)
            .scaleEffect(revealed || reduceMotion ? 1 : 0.96)
            .opacity(revealed ? 1 : 0)
            .animation(
                reduceMotion
                    ? .easeOut(duration: 0.18)
                    : .timingCurve(0.23, 1, 0.32, 1, duration: 0.20),
                value: revealed
            )
            .accessibilityHidden(true)
    }

    private var details: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Circle()
                    .fill(LibraryShelf.statusInk(for: .unread))
                    .frame(width: 6, height: 6)
                    .accessibilityHidden(true)
                Text(LibraryShelf.statusName(for: .unread))
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(LibraryShelf.statusInk(for: .unread))
                Text("· Not started")
                    .font(.caption)
                    .foregroundStyle(RectoColors.textSecondary)
            }
            Text(book.title)
                .font(RectoType.editorialTitle(24))
                .tracking(-0.5)
                .foregroundStyle(RectoColors.textPrimary)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
            Text(book.authors)
                .font(.subheadline)
                .foregroundStyle(RectoColors.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
            if let metaLine {
                Text(metaLine)
                    .font(.caption)
                    .foregroundStyle(RectoColors.textSecondary)
                    .lineLimit(2)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .opacity(revealed ? 1 : 0)
        .offset(y: revealed || reduceMotion ? 0 : 6)
        .animation(
            reduceMotion
                ? .easeOut(duration: 0.18)
                : .timingCurve(0.23, 1, 0.32, 1, duration: 0.20).delay(0.04),
            value: revealed
        )
    }

    private var footer: some View {
        VStack(spacing: 0) {
            HairlineDivider()
            HStack(spacing: 10) {
                Button(action: onPickAnother) {
                    Label("Pick Another", systemImage: "die.face.5")
                }
                .buttonStyle(DicePillButtonStyle(kind: .secondary, reduceMotion: reduceMotion))
                .accessibilityHint("Rolls through your library again.")

                Button(action: onStart) {
                    Label("Start Reading", systemImage: "book")
                }
                .buttonStyle(DicePillButtonStyle(kind: .primary, reduceMotion: reduceMotion))
                .accessibilityHint("Opens this book in the reader.")
            }
            .padding(.horizontal, 20)
            .padding(.top, 12)
            .padding(.bottom, 16)
        }
        .background(RectoColors.bgPrimary)
    }
}

private struct DicePillButtonStyle: ButtonStyle {
    enum Kind {
        case primary
        case secondary
    }

    let kind: Kind
    let reduceMotion: Bool

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.subheadline.weight(.semibold))
            .lineLimit(1)
            .minimumScaleFactor(0.75)
            .foregroundStyle(kind == .primary ? RectoColors.onAccent : RectoColors.textPrimary)
            .frame(maxWidth: .infinity)
            .frame(minHeight: 50)
            .padding(.horizontal, 10)
            .background(
                kind == .primary
                    ? RectoColors.accent.opacity(configuration.isPressed ? 0.84 : 1)
                    : RectoColors.bgSubtle.opacity(configuration.isPressed ? 0.7 : 1),
                in: Capsule(style: .continuous)
            )
            .overlay(
                Capsule(style: .continuous)
                    .strokeBorder(kind == .secondary ? RectoColors.hairline : Color.clear, lineWidth: 0.5)
            )
            .contentShape(Capsule(style: .continuous))
            .scaleEffect(!reduceMotion && configuration.isPressed ? 0.97 : 1)
            .animation(reduceMotion ? nil : .easeOut(duration: 0.14), value: configuration.isPressed)
    }
}
