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

enum NotesDisplayMode: String {
    case bleed
    case list
}

enum NotesOrderMode: String {
    case newest
    case shuffle
    case daily
}

@MainActor
@Observable
final class GlobalNotesViewModel {
    var notes: [AnnotationWithBook] = []
    var displayedNotes: [AnnotationWithBook] = []
    var books: [Book] = []
    var booksByID: [String: Book] = [:]
    var searchText: String = ""
    var colorFilter: HighlightColorKey? = nil
    var bookFilterID: String? = nil
    var dateFilter: NotesDateFilter = .any
    var orderMode: NotesOrderMode = .newest
    var hasLoaded: Bool = false
    var isLoading: Bool = false
    private var shuffledOrder: [String] = []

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

    func toggleOrderMode() {
        setOrderMode(orderMode == .newest ? .shuffle : .newest)
    }

    func setOrderMode(_ mode: NotesOrderMode) {
        orderMode = mode
        if mode == .shuffle {
            shuffledOrder = notes.map(\.id).shuffled()
        } else {
            shuffledOrder = []
        }
        applyOrder()
    }

    static func dailyQuoteID(
        from notes: [AnnotationWithBook],
        date: Date = Date(),
        calendar: Calendar = .current
    ) -> String? {
        let sortedIDs = notes.map(\.id).sorted()
        guard !sortedIDs.isEmpty else { return nil }
        let components = calendar.dateComponents([.year, .month, .day], from: date)
        let dayKey = String(
            format: "%04d-%02d-%02d",
            components.year ?? 0,
            components.month ?? 0,
            components.day ?? 0
        )
        var hash: UInt64 = 0xcbf29ce484222325
        for byte in dayKey.utf8 {
            hash ^= UInt64(byte)
            hash = hash &* 0x100000001b3
        }
        return sortedIDs[Int(hash % UInt64(sortedIDs.count))]
    }

    private func applyOrder() {
        switch orderMode {
        case .newest:
            displayedNotes = notes
        case .shuffle:
            let lookup = Dictionary(uniqueKeysWithValues: notes.map { ($0.id, $0) })
            var ordered = shuffledOrder.compactMap { lookup[$0] }
            let included = Set(ordered.map(\.id))
            let extras = notes.filter { !included.contains($0.id) }
            ordered.append(contentsOf: extras)
            displayedNotes = ordered
        case .daily:
            guard let dailyID = Self.dailyQuoteID(from: notes),
                  let index = notes.firstIndex(where: { $0.id == dailyID }) else {
                displayedNotes = notes
                return
            }
            var ordered = notes
            let picked = ordered.remove(at: index)
            ordered.insert(picked, at: 0)
            displayedNotes = ordered
        }
    }

    func reload(container: AppContainer) async {
        isLoading = true
        defer { isLoading = false }
        do {
            let repo = container.annotationRepo
            let bookRepo = container.bookRepo
            async let notesTask = repo.globalAnnotations(
                search: searchText,
                colorKey: colorFilter,
                bookID: bookFilterID,
                dateFilter: dateFilter
            )
            async let booksTask = bookRepo.allBooks()
            let (loadedNotes, loadedBooks) = try await (notesTask, booksTask)
            guard !Task.isCancelled else { return }

            notes = loadedNotes
            books = loadedBooks.sorted { $0.sortTitle.localizedCaseInsensitiveCompare($1.sortTitle) == .orderedAscending }
            booksByID = Dictionary(uniqueKeysWithValues: loadedBooks.map { ($0.id, $0) })

            if orderMode == .shuffle && shuffledOrder.isEmpty {
                shuffledOrder = loadedNotes.map(\.id).shuffled()
            }
            applyOrder()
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
    @State private var displayMode: NotesDisplayMode = .bleed
    @State private var showSearchBar = false
    @State private var showExportLibrary = false
    @State private var shareItem: AnnotationWithBook?
    @State private var noteSheetItem: AnnotationWithBook?
    @State private var isSelectingList = false
    @State private var selectedNoteIDs: Set<String> = []
    @State private var showDeleteSelectedNotesConfirm = false
    @State private var kindlePicker = KindleNotebookPicker()
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        @Bindable var viewModel = viewModel
        ZStack {
            RectoColors.bgPrimary.ignoresSafeArea()
            VStack(spacing: 0) {
                notesHeader(viewModel: viewModel)
                if displayMode == .list || showSearchBar || !viewModel.searchText.isEmpty {
                    searchBar(viewModel: viewModel)
                        .transition(reduceMotion ? .identity : .opacity.combined(with: .move(edge: .top)))
                }
                if displayMode == .list {
                    filterBar(viewModel: viewModel)
                    HairlineDivider()
                } else if viewModel.hasActiveFilters {
                    activeFilterChip(viewModel: viewModel)
                }
                content(viewModel: viewModel)
                if isSelectingList && displayMode == .list {
                    listSelectionBar(viewModel: viewModel)
                }
            }
        }
        .tint(RectoColors.accent)
        .sheet(isPresented: $showExportLibrary) {
            ExportSheet(request: .library)
                .rectoAppGrayscale()
        }
        .sheet(item: $shareItem) { item in
            let book = viewModel.booksByID[item.annotation.bookId]
            NotesQuoteShareSheet(
                item: item,
                book: book,
                coverURL: book.flatMap { appModel.container.fileStore.coverURL(for: $0) },
                grayscale: appModel.defaults.einkGrayscaleEnabled
            )
            .rectoAppGrayscale()
        }
        .sheet(item: $noteSheetItem) { item in
            NotesCardNoteSheet(
                item: item,
                grayscale: appModel.defaults.einkGrayscaleEnabled
            ) { text in
                saveNoteBody(item.annotation, text: text)
            }
            .rectoAppGrayscale()
        }
        .onAppear {
            consumeNotesBookRequest(viewModel: viewModel)
        }
        .onChange(of: appModel.notesBookRequest) { _, _ in
            consumeNotesBookRequest(viewModel: viewModel)
        }
        .onChange(of: displayMode) { _, newMode in
            if newMode == .bleed {
                resetListSelection()
            }
        }
        .onChange(of: viewModel.displayedNotes.map(\.id)) { _, ids in
            guard isSelectingList || !selectedNoteIDs.isEmpty else { return }
            if ids.isEmpty {
                resetListSelection()
            } else {
                selectedNoteIDs.formIntersection(Set(ids))
            }
        }
        .confirmationDialog(
            "Delete \(selectedNoteIDs.count) \(selectedNoteIDs.count == 1 ? "note" : "notes")?",
            isPresented: $showDeleteSelectedNotesConfirm,
            titleVisibility: .visible
        ) {
            Button("Delete Selected", role: .destructive) {
                deleteSelectedNotes()
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Removes the selected highlights and notes from Recto.")
        }
        .task(id: viewModel.queryKey(revision: appModel.dataRevision)) {
            await viewModel.reload(container: appModel.container)
        }
    }

    // MARK: Header

    private func notesHeader(viewModel: GlobalNotesViewModel) -> some View {
        HStack(alignment: .center, spacing: 8) {
            Text("Notes")
                .font(.system(size: 20, weight: .semibold))
                .tracking(-0.4)
                .foregroundStyle(RectoColors.textPrimary)
                .lineLimit(1)

            if viewModel.notes.count > 1 {
                Menu {
                    Button {
                        selectOrderMode(.newest, viewModel: viewModel)
                    } label: {
                        orderMenuRow("Newest", isSelected: viewModel.orderMode == .newest)
                    }
                    Button {
                        selectOrderMode(.shuffle, viewModel: viewModel)
                    } label: {
                        orderMenuRow("Shuffle", isSelected: viewModel.orderMode == .shuffle)
                    }
                    Button {
                        selectOrderMode(.daily, viewModel: viewModel)
                    } label: {
                        orderMenuRow("Daily", isSelected: viewModel.orderMode == .daily)
                    }
                } label: {
                    HStack(spacing: 4) {
                        Text(orderModeTitle(viewModel.orderMode))
                            .font(.caption.weight(.semibold))
                            .lineLimit(1)
                        Image(systemName: "chevron.down")
                            .font(.system(size: 9, weight: .semibold))
                    }
                    .foregroundStyle(viewModel.orderMode == .newest ? RectoColors.textSecondary : RectoColors.accent)
                    .padding(.horizontal, 10)
                    .frame(height: 28)
                    .background(
                        viewModel.orderMode == .newest ? RectoColors.bgSubtle : RectoColors.accent.opacity(0.14),
                        in: Capsule(style: .continuous)
                    )
                    .overlay(
                        Capsule(style: .continuous)
                            .strokeBorder(
                                viewModel.orderMode == .newest ? RectoColors.hairline : RectoColors.accent.opacity(0.4),
                                lineWidth: 0.5
                            )
                    )
                    .padding(.vertical, 8)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Sort order: \(orderModeTitle(viewModel.orderMode))")
                .accessibilityHint("Choose how notes are ordered.")
            }

            Spacer(minLength: 8)

            HStack(spacing: 0) {
                if displayMode == .list && !viewModel.displayedNotes.isEmpty {
                    Button {
                        withAnimation(reduceMotion ? nil : .easeOut(duration: 0.16)) {
                            isSelectingList.toggle()
                            if !isSelectingList {
                                selectedNoteIDs.removeAll()
                            }
                        }
                    } label: {
                        Image(systemName: isSelectingList ? "checkmark" : "checklist")
                            .font(.system(size: 16, weight: isSelectingList ? .semibold : .regular))
                            .foregroundStyle(isSelectingList ? RectoColors.accent : RectoColors.textPrimary)
                            .frame(width: 44, height: 44)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(isSelectingList ? "Done selecting notes" : "Select notes")
                }

                if displayMode == .bleed {
                    Button {
                        withAnimation(reduceMotion ? nil : .easeOut(duration: 0.18)) {
                            showSearchBar.toggle()
                        }
                    } label: {
                        Image(systemName: "magnifyingglass")
                            .font(.system(size: 16, weight: .regular))
                            .foregroundStyle(showSearchBar || !viewModel.searchText.isEmpty ? RectoColors.accent : RectoColors.textPrimary)
                            .frame(width: 44, height: 44)
                            .contentShape(Rectangle())
                    }
                    .accessibilityLabel("Search notes")

                    Menu {
                        bleedFilterMenu(viewModel: viewModel)
                    } label: {
                        Image(systemName: "line.3.horizontal.decrease")
                            .font(.system(size: 16, weight: .regular))
                            .foregroundStyle(RectoColors.textPrimary)
                            .frame(width: 44, height: 44)
                            .contentShape(Rectangle())
                            .overlay(alignment: .topTrailing) {
                                if hasActiveMenuFilter(viewModel: viewModel) {
                                    Circle()
                                        .fill(RectoColors.accent)
                                        .frame(width: 5, height: 5)
                                        .padding(.top, 9)
                                        .padding(.trailing, 10)
                                }
                            }
                    }
                    .accessibilityLabel(
                        hasActiveMenuFilter(viewModel: viewModel)
                            ? "Filter notes, filters active"
                            : "Filter notes"
                    )
                }

                Button {
                    withAnimation(reduceMotion ? nil : .easeOut(duration: 0.18)) {
                        displayMode = displayMode == .bleed ? .list : .bleed
                    }
                } label: {
                    Image(systemName: displayMode == .bleed ? "list.bullet" : "rectangle.stack")
                        .font(.system(size: 16, weight: .regular))
                        .foregroundStyle(RectoColors.textPrimary)
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .accessibilityLabel(displayMode == .bleed ? "Switch to list view" : "Switch to card feed")

                Menu {
                    Button {
                        presentKindleImporter()
                    } label: {
                        Label("Import Kindle Highlights", systemImage: "square.and.arrow.down")
                    }
                    .disabled(appModel.importing)

                    Button {
                        showExportLibrary = true
                    } label: {
                        Label("Export All Annotations", systemImage: "square.and.arrow.up")
                    }
                } label: {
                    Image(systemName: "ellipsis")
                        .font(.system(size: 16, weight: .medium))
                        .foregroundStyle(RectoColors.textPrimary)
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .accessibilityLabel("Import and export notes")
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

    @ViewBuilder
    private func orderMenuRow(_ title: String, isSelected: Bool) -> some View {
        if isSelected {
            Label(title, systemImage: "checkmark")
        } else {
            Text(title)
        }
    }

    private func orderModeTitle(_ mode: NotesOrderMode) -> String {
        switch mode {
        case .newest: return "Newest"
        case .shuffle: return "Shuffle"
        case .daily: return "Daily"
        }
    }

    private func orderModeToast(_ mode: NotesOrderMode) -> String {
        switch mode {
        case .newest: return "Newest first"
        case .shuffle: return "Shuffle order"
        case .daily: return "Daily quote"
        }
    }

    private func selectOrderMode(_ mode: NotesOrderMode, viewModel: GlobalNotesViewModel) {
        withAnimation(reduceMotion ? nil : .easeOut(duration: 0.16)) {
            viewModel.setOrderMode(mode)
        }
        appModel.showToast(orderModeToast(mode))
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
        .padding(.bottom, 8)
    }

    private func consumeNotesBookRequest(viewModel: GlobalNotesViewModel) {
        guard let request = appModel.notesBookRequest else { return }
        resetListSelection()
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

    private func hasActiveMenuFilter(viewModel: GlobalNotesViewModel) -> Bool {
        viewModel.colorFilter != nil || viewModel.bookFilterID != nil || viewModel.dateFilter != .any
    }

    @ViewBuilder
    private func bleedFilterMenu(viewModel: GlobalNotesViewModel) -> some View {
        let sortedBooks = viewModel.books.sorted {
            $0.sortTitle.localizedCaseInsensitiveCompare($1.sortTitle) == .orderedAscending
        }

        Menu("Book") {
            Button {
                viewModel.bookFilterID = nil
            } label: {
                if viewModel.bookFilterID == nil {
                    Label("All Books", systemImage: "checkmark")
                } else {
                    Text("All Books")
                }
            }
            ForEach(sortedBooks) { book in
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
        }

        Menu("Color") {
            Button {
                viewModel.colorFilter = nil
            } label: {
                if viewModel.colorFilter == nil {
                    Label("All Colors", systemImage: "checkmark")
                } else {
                    Text("All Colors")
                }
            }
            ForEach(HighlightColorKey.allCases) { key in
                let spec = RectoHighlightSpecs.spec(for: key)
                Button {
                    viewModel.colorFilter = key
                } label: {
                    if viewModel.colorFilter == key {
                        Label(spec.label, systemImage: "checkmark")
                    } else {
                        Text(spec.label)
                    }
                }
            }
        }

        Menu("Date") {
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
        }

        if viewModel.hasActiveFilters {
            Divider()
            Button(role: .destructive) {
                withAnimation(reduceMotion ? nil : .easeOut(duration: 0.16)) {
                    resetListSelection()
                    viewModel.clearFilters()
                    showSearchBar = false
                }
            } label: {
                Label("Clear Filters", systemImage: "xmark.circle")
            }
        }
    }

    @ViewBuilder
    private func activeFilterChip(viewModel: GlobalNotesViewModel) -> some View {
        if displayMode == .bleed && viewModel.hasActiveFilters {
            HStack {
                Button {
                    withAnimation(reduceMotion ? nil : .easeOut(duration: 0.16)) {
                        resetListSelection()
                        viewModel.clearFilters()
                        showSearchBar = false
                    }
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: activeFilterSymbol(viewModel: viewModel))
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(RectoColors.accent)
                            .accessibilityHidden(true)
                        Text(activeFilterSummary(viewModel: viewModel))
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(RectoColors.textPrimary)
                            .lineLimit(1)
                        Text("·")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(RectoColors.textSecondary)
                        Text("Clear")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(RectoColors.accent)
                    }
                    .padding(.horizontal, 12)
                    .frame(height: 32)
                    .rectoGlassPill(selected: true)
                    .padding(.vertical, 6)
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
                }
                .buttonStyle(RectoTactileButtonStyle(reduceMotion: reduceMotion))
                .accessibilityLabel("Clear active filter: \(activeFilterSummary(viewModel: viewModel))")

                Spacer(minLength: 0)
            }
            .padding(.horizontal, RectoSpacing.md)
            .padding(.bottom, 4)
        }
    }

    private func activeFilterSymbol(viewModel: GlobalNotesViewModel) -> String {
        if viewModel.bookFilterID != nil { return "book" }
        if !viewModel.searchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return "magnifyingglass" }
        if viewModel.colorFilter != nil { return "tag" }
        return "calendar"
    }

    private func activeFilterSummary(viewModel: GlobalNotesViewModel) -> String {
        var parts: [String] = []
        if viewModel.bookFilterID != nil {
            parts.append(viewModel.selectedBookTitle)
        }
        let query = viewModel.searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        if !query.isEmpty {
            parts.append(query)
        }
        if let key = viewModel.colorFilter {
            parts.append(RectoHighlightSpecs.spec(for: key).label)
        }
        if viewModel.dateFilter != .any {
            parts.append(viewModel.dateFilter.label)
        }
        return parts.joined(separator: " · ")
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
        } else if viewModel.displayedNotes.isEmpty {
            VStack {
                if viewModel.hasActiveFilters {
                    EmptyStateMessage(
                        headline: "No notes match.",
                        message: "Try a different search, color, book, or date.",
                        actionTitle: "Clear Filters",
                        action: {
                            resetListSelection()
                            viewModel.clearFilters()
                        }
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
        } else if displayMode == .bleed {
            NotesFolioBleedFeed(
                notes: viewModel.displayedNotes,
                booksByID: viewModel.booksByID,
                coverURLProvider: { appModel.container.fileStore.coverURL(for: $0) },
                hapticsEnabled: appModel.defaults.hapticsEnabled,
                grayscale: appModel.defaults.einkGrayscaleEnabled,
                onOpenBook: { item in
                    appModel.openReader(bookID: item.annotation.bookId, target: .annotation(item.annotation.id))
                },
                onOpenNote: { item in
                    noteSheetItem = item
                },
                onShareCard: { item in
                    shareItem = item
                },
                onDelete: { annotation in
                    delete(annotation)
                }
            )
        } else {
            List {
                ForEach(viewModel.displayedNotes) { item in
                    notesListRow(item)
                }
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
            .background(RectoColors.bgPrimary)
            .scrollDismissesKeyboard(.immediately)
        }
    }

    @ViewBuilder
    private func notesListRow(_ item: AnnotationWithBook) -> some View {
        let isSelected = selectedNoteIDs.contains(item.annotation.id)
        let rowContent = HStack(alignment: .top, spacing: 10) {
            if isSelectingList {
                Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: 20, weight: .regular))
                    .foregroundStyle(isSelected ? RectoColors.accent : RectoColors.textSecondary)
                    .frame(width: 22)
                    .padding(.top, 11)
                    .accessibilityHidden(true)
            }
            AnnotationFeedRow(item: item)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())

        if isSelectingList {
            Button {
                toggleListSelection(item.annotation.id)
            } label: {
                rowContent
            }
            .buttonStyle(.plain)
            .accessibilityValue(isSelected ? "Selected" : "Not selected")
            .accessibilityAddTraits(isSelected ? .isSelected : [])
            .listRowInsets(EdgeInsets(top: 0, leading: 16, bottom: 0, trailing: 16))
            .listRowBackground(RectoColors.bgPrimary)
            .listRowSeparatorTint(RectoColors.hairline)
        } else {
            Button {
                appModel.openReader(bookID: item.annotation.bookId, target: .annotation(item.annotation.id))
            } label: {
                rowContent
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
                    shareItem = item
                } label: {
                    Label("Share Quote Card", systemImage: "square.and.arrow.up")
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

    private func listSelectionBar(viewModel: GlobalNotesViewModel) -> some View {
        let selectedCount = selectedNoteIDs.count
        let allSelected = !viewModel.displayedNotes.isEmpty
            && viewModel.displayedNotes.allSatisfy { selectedNoteIDs.contains($0.id) }
        return VStack(spacing: 0) {
            HairlineDivider()
            HStack(spacing: 8) {
                Button {
                    if allSelected {
                        selectedNoteIDs.removeAll()
                    } else {
                        selectedNoteIDs = Set(viewModel.displayedNotes.map(\.id))
                    }
                } label: {
                    selectionBarLabel(
                        allSelected ? "None" : "All",
                        icon: allSelected ? "circle" : "checkmark.circle"
                    )
                }
                .buttonStyle(.plain)
                .accessibilityLabel(allSelected ? "Deselect all notes" : "Select all notes")

                Button {
                    copySelectedNotes(viewModel: viewModel)
                } label: {
                    selectionBarLabel("Copy", icon: "doc.on.doc")
                }
                .buttonStyle(.plain)
                .disabled(selectedCount == 0)
                .opacity(selectedCount == 0 ? 0.45 : 1)
                .accessibilityLabel("Copy selected notes")

                Button(role: .destructive) {
                    showDeleteSelectedNotesConfirm = true
                } label: {
                    selectionBarLabel("Delete", icon: "trash", destructive: true)
                }
                .buttonStyle(.plain)
                .disabled(selectedCount == 0)
                .opacity(selectedCount == 0 ? 0.45 : 1)
                .accessibilityLabel("Delete selected notes")
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 6)
        }
        .background(RectoColors.bgElevated)
        .transition(reduceMotion ? .identity : .move(edge: .bottom).combined(with: .opacity))
    }

    private func selectionBarLabel(_ title: String, icon: String, destructive: Bool = false) -> some View {
        Label(title, systemImage: icon)
            .font(.footnote.weight(.semibold))
            .foregroundStyle(destructive ? RectoColors.destructive : RectoColors.textPrimary)
            .lineLimit(1)
            .minimumScaleFactor(0.85)
            .frame(maxWidth: .infinity)
            .frame(height: 36)
            .background(RectoColors.bgSubtle, in: Capsule(style: .continuous))
            .overlay(
                Capsule(style: .continuous)
                    .strokeBorder(RectoColors.hairline, lineWidth: 0.5)
            )
            .padding(.vertical, 4)
            .frame(minHeight: 44)
            .contentShape(Rectangle())
    }

    private func toggleListSelection(_ id: String) {
        if selectedNoteIDs.contains(id) {
            selectedNoteIDs.remove(id)
        } else {
            selectedNoteIDs.insert(id)
        }
    }

    private func resetListSelection() {
        isSelectingList = false
        selectedNoteIDs.removeAll()
    }

    private func copySelectedNotes(viewModel: GlobalNotesViewModel) {
        let selectedItems = viewModel.displayedNotes.filter { selectedNoteIDs.contains($0.id) }
        guard !selectedItems.isEmpty else { return }
        let blocks = selectedItems.map { item -> String in
            let quote = item.annotation.quoteExact.trimmingCharacters(in: .whitespacesAndNewlines)
            let note = item.annotation.noteBody?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            return note.isEmpty ? quote : "\(quote)\n\(note)"
        }
        UIPasteboard.general.string = blocks.joined(separator: "\n\n")
        let count = selectedItems.count
        appModel.showToast("Copied \(count) \(count == 1 ? "note" : "notes").")
    }

    private func deleteSelectedNotes() {
        let ids = selectedNoteIDs
        guard !ids.isEmpty else { return }
        Task { @MainActor in
            let repo = appModel.container.annotationRepo
            for id in ids {
                _ = try? await repo.delete(annotationID: id)
            }
            appModel.bumpDataRevision()
            resetListSelection()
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

    private func saveNoteBody(_ annotation: Annotation, text: String) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        var updated = annotation
        updated.noteBody = trimmed.isEmpty ? nil : trimmed
        updated.updatedAtMs = nowMs()
        Task { @MainActor in
            do {
                try await appModel.container.annotationRepo.save(updated)
                appModel.bumpDataRevision()
                appModel.showToast(trimmed.isEmpty ? "Note cleared" : "Note saved")
            } catch {
                appModel.showToast("Could not save note.")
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
