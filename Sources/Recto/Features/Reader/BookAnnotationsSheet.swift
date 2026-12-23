import SwiftUI
import ReadiumShared
import RectoCore

struct BookAnnotationsSheet: View {
    enum Tab: String, CaseIterable, Identifiable {
        case contents
        case highlights
        case bookmarks

        var id: String { rawValue }

        var label: String {
            switch self {
            case .contents: return "Contents"
            case .highlights: return "Highlights"
            case .bookmarks: return "Bookmarks"
            }
        }
    }

    @Environment(\.dismiss) private var dismiss
    let model: ReaderViewModel
    let onSelectLocator: (Locator) -> Void

    @State private var tab: Tab = .contents
    @State private var highlightColor: HighlightColorKey?
    @State private var hasNoteOnly = false
    @State private var editingNote: Annotation?

    private var currentHref: String? {
        model.currentLocation?.href.string
    }

    private var filteredAnnotations: [Annotation] {
        model.annotations
            .filter { annotation in
                (highlightColor == nil || annotation.colorKey == highlightColor)
                    && (!hasNoteOnly || annotation.hasNote)
            }
            .sorted {
                if $0.totalProgression != $1.totalProgression { return $0.totalProgression < $1.totalProgression }
                return $0.createdAtMs < $1.createdAtMs
            }
    }

    var body: some View {
        VStack(spacing: 0) {
            SheetHeader(
                title: "Contents & Annotations",
                subtitle: model.book?.title,
                onClose: { dismiss() }
            )
            Picker("Section", selection: $tab) {
                ForEach(Tab.allCases) { tab in
                    Text(tab.label).tag(tab)
                }
            }
            .pickerStyle(.segmented)
            .padding(.horizontal, RectoSpacing.lg)
            .padding(.bottom, RectoSpacing.sm)

            HairlineDivider()

            switch tab {
            case .contents:
                contentsTab
            case .highlights:
                highlightsTab
            case .bookmarks:
                bookmarksTab
            }
        }
        .background(RectoColors.bgElevated.ignoresSafeArea())
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
        .sheet(item: $editingNote) { annotation in
            NoteEditorSheet(annotation: annotation) { noteBody in
                Task { @MainActor in
                    await model.updateNote(annotationID: annotation.id, noteBody: noteBody)
                }
            }
            .rectoAppGrayscale()
        }
    }

    // MARK: Contents

    @ViewBuilder
    private var contentsTab: some View {
        if model.tocEntries.isEmpty {
            VStack {
                EmptyStateMessage(
                    headline: "No table of contents.",
                    message: "This book does not list chapters."
                )
                Spacer()
            }
            .padding(.top, 32)
        } else {
            ScrollView {
                LazyVStack(spacing: 0) {
                    ForEach(model.tocEntries) { entry in
                        TOCEntryRow(
                            entry: entry,
                            depth: 0,
                            currentHref: currentHref
                        ) { selected in
                            navigate(to: selected)
                        }
                    }
                }
                .padding(.bottom, RectoSpacing.xl)
            }
        }
    }

    private func navigate(to entry: TOCEntry) {
        guard let link = entry.link else { return }
        Task { @MainActor in
            if let locator = await model.publication?.locate(link) {
                onSelectLocator(locator)
            }
        }
    }

    // MARK: Highlights

    @ViewBuilder
    private var highlightsTab: some View {
        VStack(spacing: 0) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    FilterChip(title: "All", isSelected: highlightColor == nil) {
                        highlightColor = nil
                    }
                    ForEach(HighlightColorKey.allCases) { key in
                        let spec = RectoHighlightSpecs.spec(for: key)
                        FilterChip(
                            title: spec.label,
                            isSelected: highlightColor == key,
                            swatchColor: spec.swatchColor
                        ) {
                            highlightColor = highlightColor == key ? nil : key
                        }
                    }
                    FilterChip(title: "Has Note", isSelected: hasNoteOnly) {
                        hasNoteOnly.toggle()
                    }
                }
                .padding(.horizontal, RectoSpacing.md)
            }

            if filteredAnnotations.isEmpty {
                Spacer()
                EmptyStateMessage(
                    headline: model.annotations.isEmpty ? "No highlights yet." : "No highlights match.",
                    message: model.annotations.isEmpty
                        ? "Select text in the book to add a highlight or note."
                        : "Change the color or note filter.",
                    actionTitle: model.annotations.isEmpty ? nil : "Clear Filters",
                    action: model.annotations.isEmpty ? nil : {
                        highlightColor = nil
                        hasNoteOnly = false
                    }
                )
                Spacer()
            } else {
                ScrollView {
                    LazyVStack(spacing: 0) {
                        ForEach(filteredAnnotations) { annotation in
                            Button {
                                if let locator = LocatorCodec.decode(annotation.locatorJson) {
                                    onSelectLocator(locator)
                                }
                            } label: {
                                HighlightSheetRow(annotation: annotation)
                            }
                            .buttonStyle(.plain)
                            .contextMenu {
                                Button {
                                    editingNote = annotation
                                } label: {
                                    Label(annotation.hasNote ? "Edit Note" : "Add Note", systemImage: "note.text")
                                }
                                Button {
                                    model.copyPassage(for: annotation)
                                } label: {
                                    Label("Copy Passage", systemImage: "doc.on.doc")
                                }
                                Divider()
                                Button(role: .destructive) {
                                    model.deleteAnnotation(id: annotation.id)
                                } label: {
                                    Label("Delete", systemImage: "trash")
                                }
                            }
                            HairlineDivider()
                                .padding(.leading, RectoSpacing.lg)
                        }
                    }
                    .padding(.bottom, RectoSpacing.xl)
                }
            }
        }
    }

    // MARK: Bookmarks

    @ViewBuilder
    private var bookmarksTab: some View {
        if model.bookmarks.isEmpty {
            VStack {
                EmptyStateMessage(
                    headline: "No bookmarks yet.",
                    message: "Tap the bookmark button in the reader toolbar to mark this page."
                )
                Spacer()
            }
            .padding(.top, 32)
        } else {
            ScrollView {
                LazyVStack(spacing: 0) {
                    ForEach(model.bookmarks.sorted { $0.totalProgression < $1.totalProgression }) { bookmark in
                        HStack(alignment: .top, spacing: 0) {
                            Button {
                                if let locator = LocatorCodec.decode(bookmark.locatorJson) {
                                    onSelectLocator(locator)
                                }
                            } label: {
                                bookmarkRow(bookmark)
                            }
                            .buttonStyle(.plain)

                            Button {
                                model.deleteBookmark(id: bookmark.id)
                            } label: {
                                Image(systemName: "trash")
                                    .font(.system(size: 14, weight: .regular))
                                    .foregroundStyle(RectoColors.destructive)
                                    .frame(width: 44, height: 44)
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("Delete bookmark")
                            .padding(.trailing, RectoSpacing.xs)
                        }
                        HairlineDivider()
                            .padding(.leading, RectoSpacing.lg)
                    }
                }
                .padding(.bottom, RectoSpacing.xl)
            }
        }
    }

    private func bookmarkRow(_ bookmark: Bookmark) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 8) {
                Image(systemName: "bookmark.fill")
                    .font(.system(size: 11, weight: .regular))
                    .foregroundStyle(RectoColors.accent)
                Text(bookmark.chapterTitle ?? "Bookmark")
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(RectoColors.textPrimary)
                    .lineLimit(1)
                Spacer(minLength: 4)
                Text(RectoFormatting.percent(bookmark.totalProgression))
                    .font(.caption)
                    .monospacedDigit()
                    .foregroundStyle(RectoColors.textSecondary)
            }
            if let excerpt = bookmark.excerpt?.trimmingCharacters(in: .whitespacesAndNewlines), !excerpt.isEmpty {
                Text(excerpt)
                    .font(.footnote)
                    .foregroundStyle(RectoColors.textSecondary)
                    .lineLimit(2)
            }
            Text(Date(timeIntervalSince1970: Double(bookmark.createdAtMs) / 1000), format: .dateTime.month(.abbreviated).day().year())
                .font(.caption2)
                .monospacedDigit()
                .foregroundStyle(RectoColors.textSecondary.opacity(0.85))
        }
        .padding(.leading, RectoSpacing.lg)
        .padding(.vertical, RectoSpacing.sm)
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
    }
}

struct TOCEntryRow: View {
    let entry: TOCEntry
    let depth: Int
    let currentHref: String?
    let onSelect: (TOCEntry) -> Void

    @State private var expanded = false

    private var isCurrent: Bool {
        guard let currentHref, let link = entry.link else { return false }
        return link.url().string == currentHref
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 0) {
                if entry.children.isEmpty {
                    Spacer().frame(width: 18)
                } else {
                    Button {
                        expanded.toggle()
                    } label: {
                        Image(systemName: expanded ? "chevron.down" : "chevron.right")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(RectoColors.textSecondary)
                            .frame(width: 44, height: 44)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(expanded ? "Collapse \(entry.title)" : "Expand \(entry.title)")
                }

                Button {
                    onSelect(entry)
                } label: {
                    HStack(spacing: 8) {
                        Text(entry.title)
                            .font(.subheadline.weight(isCurrent ? .semibold : .regular))
                            .foregroundStyle(isCurrent ? RectoColors.accent : RectoColors.textPrimary)
                            .lineLimit(2)
                            .multilineTextAlignment(.leading)
                        Spacer(minLength: 4)
                        if isCurrent {
                            Circle()
                                .fill(RectoColors.accent)
                                .frame(width: 6, height: 6)
                        }
                    }
                    .padding(.trailing, RectoSpacing.md)
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(isCurrent ? .isSelected : [])
            }
            .padding(.leading, CGFloat(depth) * 14 + 8)
            .background(isCurrent ? RectoColors.accent.opacity(0.06) : Color.clear)

            if expanded {
                ForEach(entry.children) { child in
                    TOCEntryRow(entry: child, depth: depth + 1, currentHref: currentHref, onSelect: onSelect)
                }
            }
            HairlineDivider()
                .padding(.leading, 16)
        }
    }
}

struct HighlightSheetRow: View {
    let annotation: Annotation

    private var ink: HighlightInkSpec {
        RectoHighlightSpecs.spec(for: annotation.colorKey)
    }

    var body: some View {
        HStack(alignment: .top, spacing: RectoSpacing.sm) {
            RoundedRectangle(cornerRadius: 2, style: .continuous)
                .fill(ink.swatchColor)
                .frame(width: 3)
                .padding(.vertical, 12)
            VStack(alignment: .leading, spacing: 6) {
                Text(annotation.quoteExact)
                    .font(.subheadline)
                    .foregroundStyle(RectoColors.textPrimary)
                    .lineLimit(4)
                    .multilineTextAlignment(.leading)
                if let note = annotation.noteBody?.trimmingCharacters(in: .whitespacesAndNewlines), !note.isEmpty {
                    Text(note)
                        .font(.footnote)
                        .foregroundStyle(RectoColors.textSecondary)
                        .lineLimit(3)
                        .multilineTextAlignment(.leading)
                }
                HStack(spacing: 6) {
                    Text(annotation.chapterTitle ?? "No chapter")
                        .font(.caption)
                        .foregroundStyle(RectoColors.textSecondary)
                        .lineLimit(1)
                    Spacer(minLength: 4)
                    Text(RectoFormatting.percent(annotation.totalProgression))
                        .font(.caption)
                        .monospacedDigit()
                        .foregroundStyle(RectoColors.textSecondary)
                }
            }
            .padding(.vertical, 10)
        }
        .padding(.leading, RectoSpacing.lg)
        .padding(.trailing, RectoSpacing.md)
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}
