import SwiftUI
import UIKit
import RectoCore
import RectoData

struct NotesQueryKey: Hashable {
    let search: String
    let color: HighlightColorKey?
    let bookID: String?
    let date: NotesDateFilter
    let revision: Int
}

@MainActor
@Observable
final class GlobalNotesViewModel {
    var notes: [AnnotationWithBook] = []
    var books: [Book] = []
    var searchText: String = ""
    var colorFilter: HighlightColorKey? = nil
    var bookFilterID: String? = nil
    var dateFilter: NotesDateFilter = .any
    var hasLoaded: Bool = false
    var isLoading: Bool = false

    func queryKey(revision: Int) -> NotesQueryKey {
        NotesQueryKey(
            search: searchText,
            color: colorFilter,
            bookID: bookFilterID,
            date: dateFilter,
            revision: revision
        )
    }

    var hasActiveFilters: Bool {
        !searchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            || colorFilter != nil || bookFilterID != nil || dateFilter != .any
    }

    var selectedBookTitle: String {
        guard let bookFilterID, let book = books.first(where: { $0.id == bookFilterID }) else {
            return "All Books"
        }
        return book.title
    }

    func clearFilters() {
        searchText = ""
        colorFilter = nil
        bookFilterID = nil
        dateFilter = .any
    }

    func reload(container: AppContainer) async {
        isLoading = true
        defer { isLoading = false }
        do {
            let repo = container.annotationRepo
            async let notesTask = repo.globalAnnotations(
                search: searchText,
                colorKey: colorFilter,
                bookID: bookFilterID,
                dateFilter: dateFilter
            )
            async let booksTask = container.bookRepo.allBooks()
            let (loadedNotes, loadedBooks) = try await (notesTask, booksTask)
            guard !Task.isCancelled else { return }
            notes = loadedNotes
            books = loadedBooks.sorted { $0.sortTitle.localizedCaseInsensitiveCompare($1.sortTitle) == .orderedAscending }
            hasLoaded = true
        } catch {
            if Task.isCancelled { return }
            hasLoaded = true
        }
    }
}

struct GlobalNotesView: View {
    @Environment(AppModel.self) private var appModel
    @State private var viewModel = GlobalNotesViewModel()
    @State private var showExportLibrary = false
    @State private var kindlePicker = KindleNotebookPicker()

    var body: some View {
        @Bindable var viewModel = viewModel
        ZStack {
            RectoColors.bgPrimary.ignoresSafeArea()
            VStack(spacing: 0) {
                notesHeader
                searchBar(viewModel: viewModel)
                filterBar(viewModel: viewModel)
                HairlineDivider()
                content(viewModel: viewModel)
            }
        }
        .tint(RectoColors.accent)
        .sheet(isPresented: $showExportLibrary) {
            ExportSheet(request: .library)
                .rectoAppGrayscale()
        }
        .onAppear {
            consumeNotesBookRequest(viewModel: viewModel)
        }
        .onChange(of: appModel.notesBookRequest) { _, _ in
            consumeNotesBookRequest(viewModel: viewModel)
        }
        .task(id: viewModel.queryKey(revision: appModel.dataRevision)) {
            await viewModel.reload(container: appModel.container)
        }
    }

    // MARK: Header

    private var notesHeader: some View {
        HStack(alignment: .center, spacing: 8) {
            Text("Notes")
                .font(.system(size: 20, weight: .semibold))
                .tracking(-0.4)
                .foregroundStyle(RectoColors.textPrimary)
                .lineLimit(1)

            Spacer(minLength: 8)

            HStack(spacing: 0) {
                Button {
                    presentKindleImporter()
                } label: {
                    Image(systemName: "square.and.arrow.down")
                        .font(.system(size: 16, weight: .regular))
                        .foregroundStyle(RectoColors.textPrimary)
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .disabled(appModel.importing)
                .accessibilityLabel("Import Kindle highlights")

                Button {
                    showExportLibrary = true
                } label: {
                    Image(systemName: "square.and.arrow.up")
                        .font(.system(size: 16, weight: .regular))
                        .foregroundStyle(RectoColors.textPrimary)
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .accessibilityLabel("Export all annotations")
            }
            .padding(.horizontal, 1)
            .frame(height: 44)
            .rectoGlassCapsule()
        }
        .padding(.leading, 20)
        .padding(.trailing, 14)
        .padding(.top, 4)
        .padding(.bottom, 2)
    }

    private func searchBar(viewModel: GlobalNotesViewModel) -> some View {
        @Bindable var viewModel = viewModel
        return HStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 16, weight: .medium))
                .foregroundStyle(RectoColors.textPrimary)
                .accessibilityHidden(true)
            TextField("Quotes, notes, chapters", text: $viewModel.searchText)
                .font(.body)
                .foregroundStyle(RectoColors.textPrimary)
                .tint(RectoColors.accent)
                .autocorrectionDisabled()
                .textInputAutocapitalization(.never)
                .submitLabel(.search)
            if !viewModel.searchText.isEmpty {
                Button {
                    viewModel.searchText = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 15))
                        .foregroundStyle(RectoColors.textSecondary)
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Clear search")
            }
        }
        .padding(.leading, 14)
        .padding(.trailing, viewModel.searchText.isEmpty ? 14 : 4)
        .frame(height: 44)
        .background(RectoColors.bgSubtle, in: Capsule(style: .continuous))
        .overlay(Capsule(style: .continuous).strokeBorder(RectoColors.hairline, lineWidth: 0.5))
        .padding(.horizontal, 20)
        .padding(.top, 6)
        .padding(.bottom, 10)
    }

    private func consumeNotesBookRequest(viewModel: GlobalNotesViewModel) {
        guard let request = appModel.notesBookRequest else { return }
        viewModel.searchText = ""
        viewModel.colorFilter = nil
        viewModel.dateFilter = .any
        viewModel.bookFilterID = request.bookID
        appModel.notesBookRequest = nil
    }

    @ViewBuilder
    private func filterBar(viewModel: GlobalNotesViewModel) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                Menu {
                    Button {
                        viewModel.bookFilterID = nil
                    } label: {
                        if viewModel.bookFilterID == nil {
                            Label("All Books", systemImage: "checkmark")
                        } else {
                            Text("All Books")
                        }
                    }
                    ForEach(viewModel.books) { book in
                        Button {
                            viewModel.bookFilterID = book.id
                        } label: {
                            if viewModel.bookFilterID == book.id {
                                Label(book.title, systemImage: "checkmark")
                            } else {
                                Text(book.title)
                            }
                        }
                    }
                } label: {
                    filterMenuLabel(
                        icon: "book",
                        text: viewModel.selectedBookTitle,
                        active: viewModel.bookFilterID != nil
                    )
                }
                .accessibilityLabel("Filter by book")

                FilterChip(title: "All Colors", isSelected: viewModel.colorFilter == nil) {
                    viewModel.colorFilter = nil
                }
                ForEach(HighlightColorKey.allCases) { key in
                    let spec = RectoHighlightSpecs.spec(for: key)
                    FilterChip(
                        title: spec.label,
                        isSelected: viewModel.colorFilter == key,
                        swatchColor: spec.swatchColor
                    ) {
                        viewModel.colorFilter = viewModel.colorFilter == key ? nil : key
                    }
                }

                Menu {
                    ForEach(NotesDateFilter.allCases) { option in
                        Button {
                            viewModel.dateFilter = option
                        } label: {
                            if viewModel.dateFilter == option {
                                Label(option.label, systemImage: "checkmark")
                            } else {
                                Text(option.label)
                            }
                        }
                    }
                } label: {
                    filterMenuLabel(
                        icon: "calendar",
                        text: viewModel.dateFilter.label,
                        active: viewModel.dateFilter != .any
                    )
                }
                .accessibilityLabel("Filter by date")
            }
            .padding(.horizontal, RectoSpacing.md)
        }
        .background(RectoColors.bgPrimary)
    }

    private func filterMenuLabel(icon: String, text: String, active: Bool) -> some View {
        HStack(spacing: 5) {
            Image(systemName: icon)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(active ? RectoColors.accent : RectoColors.textSecondary)
            Text(text)
                .font(.subheadline.weight(active ? .semibold : .regular))
                .foregroundStyle(active ? RectoColors.textPrimary : RectoColors.textSecondary)
                .lineLimit(1)
            Image(systemName: "chevron.down")
                .font(.caption2.weight(.semibold))
                .foregroundStyle(active ? RectoColors.accent : RectoColors.textSecondary)
        }
        .padding(.horizontal, 12)
        .frame(minHeight: 36)
        .frame(maxWidth: 190)
        .rectoGlassPill(selected: active)
        .padding(.vertical, 4)
        .frame(minHeight: 44)
        .contentShape(Rectangle())
    }

    @ViewBuilder
    private func content(viewModel: GlobalNotesViewModel) -> some View {
        if !viewModel.hasLoaded {
            Spacer()
        } else if viewModel.notes.isEmpty {
            VStack {
                if viewModel.hasActiveFilters {
                    EmptyStateMessage(
                        headline: "No notes match.",
                        message: "Try a different search, color, book, or date.",
                        actionTitle: "Clear Filters",
                        action: { viewModel.clearFilters() }
                    )
                } else {
                    EmptyStateMessage(
                        headline: "No highlights yet.",
                        message: "Select text while reading to add a highlight or note.",
                        actionTitle: "Import Kindle Highlights",
                        action: { presentKindleImporter() }
                    )
                }
                Spacer()
            }
            .padding(.top, 48)
        } else {
            List {
                ForEach(viewModel.notes) { item in
                    Button {
                        appModel.openReader(bookID: item.annotation.bookId, target: .annotation(item.annotation.id))
                    } label: {
                        AnnotationFeedRow(item: item)
                    }
                    .buttonStyle(.plain)
                    .listRowInsets(EdgeInsets(top: 0, leading: 16, bottom: 0, trailing: 16))
                    .listRowBackground(RectoColors.bgPrimary)
                    .listRowSeparatorTint(RectoColors.hairline)
                    .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                        Button(role: .destructive) {
                            delete(item.annotation)
                        } label: {
                            Label("Delete", systemImage: "trash")
                        }
                    }
                    .contextMenu {
                        Button {
                            appModel.openReader(bookID: item.annotation.bookId, target: .annotation(item.annotation.id))
                        } label: {
                            Label("Open in Book", systemImage: "book")
                        }
                        Button {
                            UIPasteboard.general.string = item.annotation.quoteExact
                        } label: {
                            Label("Copy Passage", systemImage: "doc.on.doc")
                        }
                        Divider()
                        Button(role: .destructive) {
                            delete(item.annotation)
                        } label: {
                            Label("Delete", systemImage: "trash")
                        }
                    }
                }
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
            .background(RectoColors.bgPrimary)
            .scrollDismissesKeyboard(.immediately)
        }
    }

    private func presentKindleImporter() {
        guard !appModel.importing else { return }
        kindlePicker.present { urls in
            Task { @MainActor in
                for url in urls {
                    await appModel.importKindleNotebook(from: url)
                }
            }
        }
    }

    private func delete(_ annotation: Annotation) {
        Task { @MainActor in
            _ = try? await appModel.container.annotationRepo.delete(annotationID: annotation.id)
            appModel.bumpDataRevision()
        }
    }
}

struct AnnotationFeedRow: View {
    let item: AnnotationWithBook

    private var ink: HighlightInkSpec {
        RectoHighlightSpecs.spec(for: item.annotation.colorKey)
    }

    var body: some View {
        HStack(alignment: .top, spacing: RectoSpacing.sm) {
            RoundedRectangle(cornerRadius: 2, style: .continuous)
                .fill(ink.swatchColor)
                .frame(width: 3)
                .padding(.vertical, 12)
            VStack(alignment: .leading, spacing: 6) {
                Text(item.annotation.quoteExact)
                    .font(.subheadline)
                    .foregroundStyle(RectoColors.textPrimary)
                    .lineLimit(4)
                    .multilineTextAlignment(.leading)
                if let note = item.annotation.noteBody?.trimmingCharacters(in: .whitespacesAndNewlines), !note.isEmpty {
                    Text(note)
                        .font(.footnote)
                        .foregroundStyle(RectoColors.textSecondary)
                        .lineLimit(4)
                        .multilineTextAlignment(.leading)
                }
                HStack(spacing: 6) {
                    Text(item.bookTitle)
                        .font(.caption.weight(.medium))
                        .foregroundStyle(RectoColors.textSecondary)
                        .lineLimit(1)
                    Text("·")
                        .font(.caption)
                        .foregroundStyle(RectoColors.textSecondary)
                    Text(chapterLabel)
                        .font(.caption)
                        .foregroundStyle(RectoColors.textSecondary)
                        .lineLimit(1)
                    Spacer(minLength: 4)
                    Text(RectoFormatting.percent(item.annotation.totalProgression))
                        .font(.caption)
                        .monospacedDigit()
                        .foregroundStyle(RectoColors.textSecondary)
                }
                Text(Date(timeIntervalSince1970: Double(item.annotation.createdAtMs) / 1000), format: .dateTime.month(.abbreviated).day().year())
                    .font(.caption2)
                    .monospacedDigit()
                    .foregroundStyle(RectoColors.textSecondary.opacity(0.85))
            }
            .padding(.vertical, 10)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }

    private var chapterLabel: String {
        guard let chapter = item.annotation.chapterTitle?.trimmingCharacters(in: .whitespacesAndNewlines), !chapter.isEmpty else {
            return "No chapter"
        }
        return chapter
    }
}
