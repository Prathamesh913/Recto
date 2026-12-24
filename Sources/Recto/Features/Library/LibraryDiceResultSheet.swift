import SwiftUI
import RectoCore

/// Result card shown after the Library dice roll lands on an unread book.
struct LibraryDiceResultSheet: View {
    @Environment(AppModel.self) private var appModel
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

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
            parts.append("EPUB")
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
                                .lineLimit(4)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        actions
                    }
                    .padding(.horizontal, RectoSpacing.lg)
                    .padding(.top, RectoSpacing.md)
                    .padding(.bottom, RectoSpacing.xl)
                }
                .scrollIndicators(.hidden)
            }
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
    }

    private var actions: some View {
        VStack(spacing: 10) {
            Button(action: onStart) {
                Label("Start Reading", systemImage: "book")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(RectoPrimaryButtonStyle())
            .accessibilityHint("Opens this book in the reader.")

            Button(action: onPickAnother) {
                Label("Pick Another", systemImage: "die.face.5")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(RectoSecondaryButtonStyle())
            .accessibilityHint("Rolls through your library again.")
        }
    }
}
