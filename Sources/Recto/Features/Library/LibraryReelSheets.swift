import SwiftUI
import RectoCore

// MARK: - Search sheet

struct LibrarySearchSheet: View {
    let onSelect: (Book) -> Void

    @Environment(AppModel.self) private var appModel
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""
    @State private var results: [Book] = []
    @State private var progressByBook: [String: Double] = [:]
    @State private var isLoading = true
    @FocusState private var isFocused: Bool

    private var trimmedQuery: String {
        query.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var subtitle: String {
        if trimmedQuery.isEmpty {
            return "\(results.count) \(results.count == 1 ? "book" : "books")"
        }
        if results.isEmpty {
            return "No matches for “\(trimmedQuery)”"
        }
        return "\(results.count) \(results.count == 1 ? "match" : "matches") for “\(trimmedQuery)”"
    }

    var body: some View {
        ZStack {
            RectoColors.bgPrimary.ignoresSafeArea()
            VStack(spacing: 0) {
                HStack(spacing: 8) {
                    HStack(spacing: 8) {
                        Image(systemName: "magnifyingglass")
                            .font(.system(size: 15, weight: .regular))
                            .foregroundStyle(RectoColors.textSecondary)
                            .frame(width: 18, height: 18)
                        TextField("Title, author, series…", text: $query)
                            .font(.body)
                            .foregroundStyle(RectoColors.textPrimary)
                            .tint(RectoColors.accent)
                            .focused($isFocused)
                            .autocorrectionDisabled()
                            .textInputAutocapitalization(.never)
                            .submitLabel(.search)
                            .onSubmit { isFocused = false }
                        if !query.isEmpty {
                            Button {
                                query = ""
                                isFocused = true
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
                    .padding(.leading, 12)
                    .padding(.trailing, query.isEmpty ? 12 : 4)
                    .frame(height: 44)
                    .background(RectoColors.bgSubtle, in: RoundedRectangle(cornerRadius: 14, style: .continuous))

                    Button("Cancel") {
                        dismiss()
                    }
                    .font(.body.weight(.medium))
                    .foregroundStyle(RectoColors.accent)
                    .buttonStyle(.plain)
                    .frame(minHeight: 44)
                }
                .padding(.horizontal, 18)
                .padding(.top, 20)
                .padding(.bottom, 8)

                HStack {
                    Text(subtitle)
                        .font(.custom("Literata", size: 13, relativeTo: .footnote).italic())
                        .foregroundStyle(RectoColors.textSecondary)
                        .lineLimit(1)
                    Spacer()
                }
                .padding(.horizontal, 20)
                .padding(.bottom, 6)

                content
            }
        }
        .task {
            // Let the sheet finish presenting before asking for keyboard focus.
            try? await Task.sleep(nanoseconds: 220_000_000)
            guard !Task.isCancelled else { return }
            isFocused = true
        }
        .task(id: query) {
            await search(query)
        }
    }

    @ViewBuilder
    private var content: some View {
        if isLoading && results.isEmpty {
            ProgressView()
                .padding(.top, 36)
            Spacer()
        } else if results.isEmpty {
            VStack(spacing: 8) {
                Text("No titles match “\(trimmedQuery)”.")
                    .font(.custom("Literata", size: 15, relativeTo: .body))
                    .italic()
                    .foregroundStyle(RectoColors.textSecondary)
                    .multilineTextAlignment(.center)
                Text("Try an author or a shorter title.")
                    .font(.footnote)
                    .foregroundStyle(RectoColors.textSecondary)
            }
            .padding(.horizontal, 32)
            .padding(.top, 32)
            Spacer()
        } else {
            ScrollView {
                LazyVStack(spacing: 0) {
                    ForEach(results) { book in
                        Button {
                            onSelect(book)
                            dismiss()
                        } label: {
                            row(for: book)
                        }
                        .buttonStyle(.plain)
                        HairlineDivider()
                    }
                }
                .padding(.horizontal, 18)
                .padding(.bottom, 32)
            }
            .scrollDismissesKeyboard(.immediately)
        }
    }

    private func row(for book: Book) -> some View {
        HStack(spacing: 12) {
            CoverView(
                book: book,
                coverURL: appModel.container.fileStore.coverURL(for: book),
                progress: 0
            )
            .frame(width: 34, height: 51)

            VStack(alignment: .leading, spacing: 3) {
                Text(book.title)
                    .font(RectoType.editorialTitle(15.5))
                    .tracking(-0.2)
                    .foregroundStyle(RectoColors.textPrimary)
                    .lineLimit(1)
                Text(book.authors)
                    .font(.footnote)
                    .foregroundStyle(RectoColors.textSecondary)
                    .lineLimit(1)
            }

            Spacer(minLength: 8)

            Text(metaText(for: book))
                .font(.caption.weight(.medium))
                .monospacedDigit()
                .foregroundStyle(RectoColors.textSecondary)
                .lineLimit(1)
        }
        .padding(.vertical, 10)
        .contentShape(Rectangle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(book.title), by \(book.authors), \(metaText(for: book))")
        .accessibilityAddTraits(.isButton)
    }

    private func metaText(for book: Book) -> String {
        if book.status == .unread { return "Not started" }
        if book.status == .finished { return "100%" }
        return "\(LibraryShelf.percent(progressByBook[book.id] ?? 0))%"
    }

    private func search(_ raw: String) async {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty {
            try? await Task.sleep(nanoseconds: 140_000_000)
        }
        guard !Task.isCancelled else { return }
        if results.isEmpty { isLoading = true }
        let repo = appModel.container.bookRepo
        async let booksTask = repo.library(
            filter: .all,
            collectionID: nil,
            search: trimmed,
            sort: .title,
            ascending: true
        )
        async let progressTask = repo.progressMap()
        do {
            let (loadedBooks, progress) = try await (booksTask, progressTask)
            guard !Task.isCancelled else { return }
            results = loadedBooks
            progressByBook = progress
        } catch {
            guard !Task.isCancelled else { return }
            results = []
            progressByBook = [:]
        }
        isLoading = false
    }
}

// MARK: - Index sheet

struct LibraryIndexSheet: View {
    let books: [Book]
    let activeBookID: String?
    let progressProvider: (Book) -> Double
    let coverURLProvider: (Book) -> URL?
    let onSelect: (Book) -> Void

    @Environment(AppModel.self) private var appModel
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @AppStorage("recto.index.groupBySeries") private var groupBySeries = false
    @State private var displayedBooks: [Book]
    @State private var query = ""
    @State private var selectedBookIDs: Set<String> = []
    @State private var isSelecting = false
    @State private var collections: [Collection] = []
    @State private var didInitialScroll = false
    @State private var exportRequest: ExportRequest?
    @State private var showDeleteConfirm = false
    @State private var showTagPrompt = false
    @State private var showCollectionPrompt = false
    @State private var promptText = ""
    @State private var isWorking = false
    @State private var expandedSeries: Set<String> = []
    @State private var knownSeriesKeys: Set<String> = []
    @FocusState private var isSearchFocused: Bool
    @AccessibilityFocusState private var accessibleFocusedRowID: String?

    init(
        books: [Book],
        activeBookID: String?,
        progressProvider: @escaping (Book) -> Double,
        coverURLProvider: @escaping (Book) -> URL?,
        onSelect: @escaping (Book) -> Void
    ) {
        self.books = books
        self.activeBookID = activeBookID
        self.progressProvider = progressProvider
        self.coverURLProvider = coverURLProvider
        self.onSelect = onSelect
        _displayedBooks = State(initialValue: books)
        let initialSeriesKeys = Set(books.compactMap { Self.seriesKey(for: $0) })
        _expandedSeries = State(initialValue: initialSeriesKeys)
        _knownSeriesKeys = State(initialValue: initialSeriesKeys)
    }

    private struct IndexGroup: Identifiable {
        let status: BookStatus
        let books: [Book]
        var id: BookStatus { status }
    }

    private struct SeriesGroup: Identifiable {
        let key: String
        let name: String
        let books: [Book]
        var id: String { key }
    }

    private var trimmedQuery: String {
        query.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var isSearching: Bool {
        !trimmedQuery.isEmpty
    }

    private var visibleBooks: [Book] {
        let folded = trimmedQuery
            .folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: Locale(identifier: "en_US_POSIX"))
            .lowercased()
        let tokens = folded
            .split(whereSeparator: { !$0.isLetter && !$0.isNumber })
            .map(String.init)
        guard !tokens.isEmpty else { return displayedBooks }
        return displayedBooks.filter { book in
            let haystack = [book.title, book.authors, book.seriesName ?? ""]
                .joined(separator: " ")
                .folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: Locale(identifier: "en_US_POSIX"))
                .lowercased()
            return tokens.allSatisfy { haystack.contains($0) }
        }
    }

    private var groups: [IndexGroup] {
        [BookStatus.reading, .unread, .finished].compactMap { status in
            let matching = visibleBooks
                .filter { $0.status == status }
                .sorted { $0.sortTitle.localizedCaseInsensitiveCompare($1.sortTitle) == .orderedAscending }
            return matching.isEmpty ? nil : IndexGroup(status: status, books: matching)
        }
    }

    private static func seriesKey(for book: Book) -> String? {
        guard let trimmed = book.seriesName?.trimmingCharacters(in: .whitespacesAndNewlines),
              !trimmed.isEmpty else {
            return nil
        }
        return trimmed.lowercased()
    }

    private var hasAnySeries: Bool {
        displayedBooks.contains { Self.seriesKey(for: $0) != nil }
    }

    private var isSeriesMode: Bool {
        groupBySeries && hasAnySeries
    }

    private var seriesGroups: [SeriesGroup] {
        var buckets: [String: [Book]] = [:]
        for book in visibleBooks {
            guard let key = Self.seriesKey(for: book) else { continue }
            buckets[key, default: []].append(book)
        }
        return buckets.map { key, bucket in
            let sorted = bucket.sorted { lhs, rhs in
                let lhsIndex = lhs.seriesIndex ?? .greatestFiniteMagnitude
                let rhsIndex = rhs.seriesIndex ?? .greatestFiniteMagnitude
                if lhsIndex != rhsIndex {
                    return lhsIndex < rhsIndex
                }
                let titleOrder = lhs.sortTitle.localizedCaseInsensitiveCompare(rhs.sortTitle)
                if titleOrder != .orderedSame {
                    return titleOrder == .orderedAscending
                }
                return lhs.id < rhs.id
            }
            let canonicalName: String
            if let rawName = sorted.first?.seriesName {
                let trimmed = rawName.trimmingCharacters(in: .whitespacesAndNewlines)
                canonicalName = trimmed.isEmpty ? key : trimmed
            } else {
                canonicalName = key
            }
            return SeriesGroup(key: key, name: canonicalName, books: sorted)
        }
        .sorted { lhs, rhs in
            let nameOrder = lhs.name.localizedCaseInsensitiveCompare(rhs.name)
            if nameOrder != .orderedSame {
                return nameOrder == .orderedAscending
            }
            return lhs.key < rhs.key
        }
    }

    private var standaloneBooks: [Book] {
        visibleBooks
            .filter { Self.seriesKey(for: $0) == nil }
            .sorted { lhs, rhs in
                let titleOrder = lhs.sortTitle.localizedCaseInsensitiveCompare(rhs.sortTitle)
                if titleOrder != .orderedSame {
                    return titleOrder == .orderedAscending
                }
                return lhs.id < rhs.id
            }
    }

    private var allSeriesKeys: Set<String> {
        Set(displayedBooks.compactMap { Self.seriesKey(for: $0) })
    }

    private var selectedBooks: [Book] {
        displayedBooks.filter { selectedBookIDs.contains($0.id) }
    }

    private var headerSubtitle: String {
        let total = displayedBooks.count
        let visible = visibleBooks.count
        if isSelecting {
            if isSearching {
                return "\(selectedBookIDs.count) selected · \(visible) of \(total) \(total == 1 ? "book" : "books")"
            }
            return "\(selectedBookIDs.count) of \(total) selected"
        }
        if isSearching {
            return "\(visible) of \(total) \(total == 1 ? "book" : "books")"
        }
        return "\(total) \(total == 1 ? "book" : "books")"
    }

    var body: some View {
        ZStack {
            RectoColors.bgPrimary.ignoresSafeArea()
            VStack(spacing: 0) {
                header
                searchBar
                    .padding(.horizontal, 18)
                    .padding(.bottom, 8)
                if hasAnySeries {
                    groupingPicker
                        .padding(.horizontal, 18)
                        .padding(.bottom, 8)
                }
                if isSelecting {
                    selectionBar
                }
                ScrollViewReader { proxy in
                    Group {
                        if visibleBooks.isEmpty {
                            VStack(spacing: 0) {
                                Spacer(minLength: 48)
                                if isSearching {
                                    EmptyStateMessage(
                                        headline: "No matches.",
                                        message: "Try a different title, author or series.",
                                        actionTitle: "Clear Search",
                                        action: { query = "" }
                                    )
                                } else {
                                    EmptyStateMessage(
                                        headline: "No books.",
                                        message: "Import an EPUB or CBZ to start your library."
                                    )
                                }
                                Spacer(minLength: 0)
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.horizontal, 32)
                        } else {
                            ScrollView {
                                Group {
                                    if isSeriesMode {
                                        LazyVStack(alignment: .leading, spacing: 0) {
                                            ForEach(seriesGroups) { series in
                                                seriesSection(series)
                                            }
                                            standaloneSection
                                        }
                                    } else {
                                        LazyVStack(alignment: .leading, spacing: 0, pinnedViews: [.sectionHeaders]) {
                                            ForEach(groups) { group in
                                                Section {
                                                    ForEach(group.books) { book in
                                                        row(for: book)
                                                            .id(book.id)
                                                        HairlineDivider()
                                                    }
                                                } header: {
                                                    headerView(for: group)
                                                }
                                            }
                                        }
                                    }
                                }
                                .padding(.horizontal, 18)
                                .padding(.bottom, 32)
                            }
                            .scrollDismissesKeyboard(.interactively)
                        }
                    }
                    .task {
                        guard !didInitialScroll, let activeBookID else { return }
                        didInitialScroll = true
                        await Task.yield()
                        proxy.scrollTo(activeBookID, anchor: .center)
                        try? await Task.sleep(nanoseconds: 250_000_000)
                        guard !Task.isCancelled else { return }
                        accessibleFocusedRowID = activeBookID
                    }
                }
                if isSelecting, !selectedBookIDs.isEmpty {
                    bulkBar
                }
            }
        }
        .task {
            await refreshCollections()
            await refreshBooks(endSelecting: false)
        }
        .onChange(of: isSearching) { _, searching in
            if searching {
                expandedSeries.formUnion(allSeriesKeys)
            }
        }
        .sheet(item: $exportRequest) { request in
            ExportSheet(request: request)
                .rectoAppGrayscale()
        }
        .alert("Add Tag", isPresented: $showTagPrompt) {
            TextField("Tag name", text: $promptText)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
            Button("Add") {
                let name = promptText.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !name.isEmpty else { return }
                Task { @MainActor in
                    await addTagToSelected(name: name)
                }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Add this tag to \(selectedBookIDs.count) selected \(selectedBookIDs.count == 1 ? "book" : "books").")
        }
        .alert("New Collection", isPresented: $showCollectionPrompt) {
            TextField("Collection name", text: $promptText)
                .textInputAutocapitalization(.words)
            Button("Create & Add") {
                let name = promptText.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !name.isEmpty else { return }
                Task { @MainActor in
                    await createCollectionAndAdd(name: name)
                }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Create a collection and add \(selectedBookIDs.count) selected \(selectedBookIDs.count == 1 ? "book" : "books").")
        }
        .confirmationDialog(
            "Delete \(selectedBookIDs.count) \(selectedBookIDs.count == 1 ? "book" : "books")?",
            isPresented: $showDeleteConfirm,
            titleVisibility: .visible
        ) {
            Button("Delete Selected Books & Annotations", role: .destructive) {
                let targets = selectedBooks
                Task { @MainActor in
                    await appModel.deleteBooks(targets)
                    await refreshBooks(endSelecting: true)
                }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Removes the selected book files and their highlights from Recto.")
        }
    }

    // MARK: Header and selection bars

    private var header: some View {
        HStack(alignment: .top, spacing: 8) {
            VStack(alignment: .leading, spacing: 6) {
                Text(isSelecting ? "Select Books" : "Index")
                    .font(RectoType.editorialTitle(27))
                    .tracking(-0.7)
                    .foregroundStyle(RectoColors.textPrimary)
                Text(headerSubtitle)
                    .font(.custom("Literata", size: 12.5, relativeTo: .footnote).italic())
                    .foregroundStyle(RectoColors.textSecondary)
                    .contentTransition(.numericText())
            }
            Spacer(minLength: 0)
            if !displayedBooks.isEmpty {
                Button {
                    withAnimation(.easeOut(duration: 0.16)) {
                        isSelecting.toggle()
                        if !isSelecting { selectedBookIDs.removeAll() }
                    }
                } label: {
                    Text(isSelecting ? "Done" : "Select")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(RectoColors.accent)
                        .frame(minWidth: 44, minHeight: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(isSelecting ? "Done selecting books" : "Select books")
            }
            Button {
                dismiss()
            } label: {
                Image(systemName: "xmark")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(RectoColors.textPrimary)
                    .frame(width: 36, height: 36)
                    .background(RectoColors.bgPrimary, in: Circle())
                    .overlay(Circle().strokeBorder(RectoColors.hairline, lineWidth: 0.5))
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Close index")
            .padding(.trailing, -6)
        }
        .padding(.horizontal, 20)
        .padding(.top, 18)
        .padding(.bottom, 8)
    }

    private var searchBar: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 15, weight: .regular))
                .foregroundStyle(RectoColors.textSecondary)
                .frame(width: 18, height: 18)
            TextField("Search title, author or series", text: $query)
                .font(.body)
                .foregroundStyle(RectoColors.textPrimary)
                .tint(RectoColors.accent)
                .focused($isSearchFocused)
                .autocorrectionDisabled()
                .textInputAutocapitalization(.never)
                .submitLabel(.search)
                .onSubmit { isSearchFocused = false }
            if !query.isEmpty {
                Button {
                    query = ""
                    isSearchFocused = true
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
        .padding(.leading, 12)
        .padding(.trailing, query.isEmpty ? 12 : 4)
        .frame(height: 44)
        .background(RectoColors.bgSubtle, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }

    private var groupingPicker: some View {
        Picker("Group books", selection: $groupBySeries) {
            Text("Shelves").tag(false)
            Text("Series").tag(true)
        }
        .pickerStyle(.segmented)
        .labelsHidden()
        .frame(minHeight: 44)
        .contentShape(Rectangle())
    }

    private func seriesSection(_ series: SeriesGroup) -> some View {
        let isExpanded = expandedSeries.contains(series.key)
        return VStack(alignment: .leading, spacing: 0) {
            seriesHeader(for: series, isExpanded: isExpanded)
            if isExpanded {
                ForEach(series.books) { book in
                    row(for: book)
                        .id(book.id)
                    HairlineDivider()
                }
            }
        }
    }

    private func seriesHeader(for series: SeriesGroup, isExpanded: Bool) -> some View {
        let finishedCount = series.books.filter { $0.status == .finished }.count
        let totalCount = series.books.count
        let upNext = nextBook(in: series)
        return VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .center, spacing: RectoSpacing.xs) {
                Button {
                    withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.2)) {
                        toggleSeries(series.key)
                    }
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "chevron.right")
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(RectoColors.textSecondary)
                            .rotationEffect(.degrees(isExpanded ? 90 : 0))
                            .frame(width: 18, height: 18)
                            .accessibilityHidden(true)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(series.name)
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(RectoColors.textPrimary)
                                .lineLimit(2)
                                .multilineTextAlignment(.leading)
                            Text("\(finishedCount) of \(totalCount) finished")
                                .font(.caption.weight(.medium))
                                .monospacedDigit()
                                .foregroundStyle(RectoColors.textSecondary)
                                .lineLimit(1)
                        }
                        Spacer(minLength: 0)
                    }
                    .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("\(series.name), \(finishedCount) of \(totalCount) finished")
                .accessibilityValue(isExpanded ? "Expanded" : "Collapsed")
                .accessibilityHint(isExpanded ? "Double tap to collapse series" : "Double tap to expand series")
                .accessibilityAddTraits(.isButton)

                if let upNext {
                    Button {
                        onSelect(upNext)
                        dismiss()
                    } label: {
                        Text("Next: \(nextCue(for: upNext, in: series))")
                            .font(.caption.weight(.semibold))
                            .monospacedDigit()
                            .foregroundStyle(RectoColors.accent)
                            .lineLimit(1)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                            .background(RectoColors.accent.opacity(0.14), in: Capsule())
                            .overlay(
                                Capsule().strokeBorder(RectoColors.accent.opacity(0.32), lineWidth: 0.75)
                            )
                            .padding(.vertical, 4)
                            .frame(minHeight: 44)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(RectoTactileButtonStyle(reduceMotion: reduceMotion))
                    .accessibilityLabel("Next in \(series.name) series, \(nextCue(for: upNext, in: series))")
                    .accessibilityHint("Opens the next book")
                }
            }
            ProgressHairline(
                progress: totalCount > 0 ? Double(finishedCount) / Double(totalCount) : 0,
                tint: RectoColors.accent,
                height: 2
            )
        }
        .padding(.top, 12)
        .padding(.bottom, 8)
        .padding(.horizontal, 2)
        .background(RectoColors.bgPrimary)
        .overlay(alignment: .bottom) {
            HairlineDivider()
        }
    }

    @ViewBuilder
    private var standaloneSection: some View {
        if !standaloneBooks.isEmpty {
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 7) {
                    Text("Standalone")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(RectoColors.textSecondary)
                    Text("\(standaloneBooks.count)")
                        .font(.subheadline)
                        .monospacedDigit()
                        .foregroundStyle(RectoColors.textSecondary)
                    Spacer()
                }
                .padding(.top, 12)
                .padding(.bottom, 7)
                .padding(.horizontal, 2)
                .background(RectoColors.bgPrimary)
                .overlay(alignment: .bottom) {
                    HairlineDivider()
                }
                .accessibilityElement(children: .combine)
                .accessibilityAddTraits(.isHeader)

                ForEach(standaloneBooks) { book in
                    row(for: book)
                        .id(book.id)
                    HairlineDivider()
                }
            }
        }
    }

    private func toggleSeries(_ key: String) {
        if expandedSeries.contains(key) {
            expandedSeries.remove(key)
        } else {
            expandedSeries.insert(key)
        }
    }

    private func nextBook(in series: SeriesGroup) -> Book? {
        if let reading = series.books.first(where: { $0.status == .reading }) {
            return reading
        }
        return series.books.first(where: { $0.status == .unread })
    }

    private func nextCue(for book: Book, in series: SeriesGroup) -> String {
        if let seriesIndex = book.seriesIndex {
            return "#\(BookSorting.formatSeriesIndex(seriesIndex))"
        }
        if let position = series.books.firstIndex(where: { $0.id == book.id }) {
            return "Vol. \(position + 1)"
        }
        return "Vol. 1"
    }

    private var selectionBar: some View {
        HStack {
            Menu {
                Button(isSearching ? "Select All Results" : "Select All") {
                    selectedBookIDs = Set(visibleBooks.map(\.id))
                }
                Button("Select None") { selectedBookIDs.removeAll() }
                    .disabled(selectedBookIDs.isEmpty)
                Divider()
                Button("Finished") { selectMatching { $0.status == .finished } }
                Button("Reading") { selectMatching { $0.status == .reading } }
                Button("Up Next") { selectMatching { $0.status == .unread } }
                Divider()
                Button("Unrated") { selectMatching { $0.rating == nil } }
                Button("4★ & Up") { selectMatching { ($0.rating ?? 0) >= 4 } }
                Button("Has Review") {
                    selectMatching {
                        !($0.review?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ?? true)
                    }
                }
            } label: {
                Label("Quick Select", systemImage: "checklist")
                    .font(.footnote.weight(.medium))
                    .foregroundStyle(RectoColors.textPrimary)
                    .padding(.horizontal, 12)
                    .frame(minHeight: 36)
                    .rectoGlassPill()
                    .padding(.vertical, 4)
                    .frame(minHeight: 44)
            }
            .disabled(visibleBooks.isEmpty)
            .accessibilityLabel("Quick select books")
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 18)
        .padding(.bottom, 4)
    }

    private var bulkBar: some View {
        VStack(spacing: 0) {
            HairlineDivider()
            HStack(spacing: 8) {
                Menu {
                    Menu("Status") {
                        ForEach(BookStatus.allCases, id: \.self) { status in
                            Button(statusTitle(status)) { applyStatus(status) }
                        }
                    }
                    Menu("Rating") {
                        Button("Clear Rating") { applyRating(nil) }
                        Divider()
                        ForEach(1...5, id: \.self) { star in
                            Button("\(star) \(star == 1 ? "Star" : "Stars")") { applyRating(star) }
                        }
                    }
                    Divider()
                    Menu("Add to Collection") {
                        if collections.isEmpty {
                            Button("New Collection…") {
                                promptText = ""
                                showCollectionPrompt = true
                            }
                        } else {
                            ForEach(collections) { collection in
                                Button(collection.name) {
                                    addSelected(to: collection)
                                }
                            }
                            Divider()
                            Button("New Collection…") {
                                promptText = ""
                                showCollectionPrompt = true
                            }
                        }
                    }
                    Button {
                        promptText = ""
                        showTagPrompt = true
                    } label: {
                        Label("Add Tag…", systemImage: "tag")
                    }
                } label: {
                    bulkActionLabel("Actions", icon: "ellipsis.circle")
                }
                .accessibilityLabel("Bulk actions for selected books")

                Button {
                    exportSelected()
                } label: {
                    bulkActionLabel("Export", icon: "square.and.arrow.up")
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Export annotations for selected books")

                Button(role: .destructive) {
                    showDeleteConfirm = true
                } label: {
                    bulkActionLabel("Delete", icon: "trash", destructive: true)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Delete selected books")
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
            .disabled(isWorking)
            .opacity(isWorking ? 0.55 : 1)
        }
        .background(RectoColors.bgElevated)
    }

    private func bulkActionLabel(_ title: String, icon: String, destructive: Bool = false) -> some View {
        Label(title, systemImage: icon)
            .font(.footnote.weight(.medium))
            .foregroundStyle(destructive ? RectoColors.destructive : RectoColors.textPrimary)
            .lineLimit(1)
            .minimumScaleFactor(0.8)
            .frame(maxWidth: .infinity)
            .frame(minHeight: 36)
            .rectoGlassPill()
            .padding(.vertical, 4)
            .frame(minHeight: 44)
            .contentShape(Rectangle())
    }

    private func statusTitle(_ status: BookStatus) -> String {
        switch status {
        case .reading: return "Reading"
        case .unread: return "Up Next"
        case .finished: return "Finished"
        }
    }

    private func headerView(for group: IndexGroup) -> some View {
        HStack(spacing: 7) {
            Circle()
                .fill(LibraryShelf.color(for: group.status))
                .frame(width: 5, height: 5)
            Text(LibraryShelf.statusName(for: group.status))
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(RectoColors.textSecondary)
            Text("\(group.books.count)")
                .font(.subheadline)
                .monospacedDigit()
                .foregroundStyle(RectoColors.textSecondary)
            Spacer()
        }
        .padding(.top, 12)
        .padding(.bottom, 7)
        .padding(.horizontal, 2)
        .background(RectoColors.bgPrimary)
        .overlay(alignment: .bottom) {
            HairlineDivider()
        }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }

    private func row(for book: Book) -> some View {
        let isSelected = selectedBookIDs.contains(book.id)
        let button = Button {
            if isSelecting {
                toggleSelection(book)
            } else {
                onSelect(book)
                dismiss()
            }
        } label: {
            HStack(spacing: 12) {
                if isSelecting {
                    Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                        .font(.system(size: 20, weight: .regular))
                        .foregroundStyle(isSelected ? RectoColors.accent : RectoColors.textSecondary)
                        .frame(width: 22)
                        .accessibilityHidden(true)
                }
                CoverView(
                    book: book,
                    coverURL: coverURLProvider(book),
                    progress: 0
                )
                .frame(width: 28, height: 42)

                VStack(alignment: .leading, spacing: 3) {
                    Text(book.title)
                        .font(RectoType.editorialTitle(14.5))
                        .tracking(-0.2)
                        .foregroundStyle(RectoColors.textPrimary)
                        .lineLimit(1)
                    Text(book.authors)
                        .font(.footnote)
                        .foregroundStyle(RectoColors.textSecondary)
                        .lineLimit(1)
                }

                Spacer(minLength: 8)

                Text(metaText(for: book))
                    .font(.caption.weight(.medium))
                    .monospacedDigit()
                    .foregroundStyle(book.id == activeBookID ? RectoColors.textPrimary : RectoColors.textSecondary)
                    .lineLimit(1)
            }
            .padding(.vertical, 9)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(rowAccessibilityLabel(for: book, isSelected: isSelected))
        .accessibilityAddTraits(
            isSelecting
                ? (isSelected ? [.isButton, .isSelected] : .isButton)
                : (book.id == activeBookID ? [.isButton, .isSelected] : .isButton)
        )
        .accessibilityFocused($accessibleFocusedRowID, equals: book.id)
        return Group {
            if isSelecting {
                button
            } else {
                button.contextMenu {
                    rowContextMenu(for: book)
                }
            }
        }
    }

    @ViewBuilder
    private func rowContextMenu(for book: Book) -> some View {
        Button {
            onSelect(book)
            dismiss()
        } label: {
            Label("Open", systemImage: "book")
        }

        Button {
            isSelecting = true
            selectedBookIDs = [book.id]
        } label: {
            Label("Select", systemImage: "checkmark.circle")
        }

        Divider()

        ForEach(BookStatus.allCases.filter { $0 != book.status }, id: \.self) { status in
            Button {
                applyStatus(status, to: book)
            } label: {
                Label(markStatusTitle(status), systemImage: markStatusSymbol(status))
            }
        }
    }

    private func markStatusTitle(_ status: BookStatus) -> String {
        switch status {
        case .reading: return "Mark Reading"
        case .unread: return "Mark Up Next"
        case .finished: return "Mark Finished"
        }
    }

    private func markStatusSymbol(_ status: BookStatus) -> String {
        switch status {
        case .reading: return "book"
        case .unread: return "bookmark"
        case .finished: return "checkmark.circle"
        }
    }

    private func rowAccessibilityLabel(for book: Book, isSelected: Bool) -> String {
        if isSelecting {
            return "\(book.title), by \(book.authors), \(metaText(for: book)), \(isSelected ? "selected" : "not selected")"
        }
        return "\(book.title), by \(book.authors), \(metaText(for: book))\(book.id == activeBookID ? ", current book" : "")"
    }

    private func metaText(for book: Book) -> String {
        if book.status == .unread { return "Not started" }
        return "\(LibraryShelf.percent(progressProvider(book)))%"
    }

    // MARK: Selection and bulk actions

    private func toggleSelection(_ book: Book) {
        if selectedBookIDs.contains(book.id) {
            selectedBookIDs.remove(book.id)
        } else {
            selectedBookIDs.insert(book.id)
        }
    }

    private func selectMatching(_ predicate: (Book) -> Bool) {
        selectedBookIDs = Set(visibleBooks.filter(predicate).map(\.id))
    }

    private func refreshCollections() async {
        collections = (try? await appModel.container.bookRepo.collections()) ?? []
    }

    private func syncSeriesExpansion() {
        let keys = allSeriesKeys
        let newKeys = keys.subtracting(knownSeriesKeys)
        knownSeriesKeys = keys
        expandedSeries.formUnion(newKeys)
    }

    private func refreshBooks(endSelecting: Bool) async {
        if let loaded = try? await appModel.container.bookRepo.allBooks() {
            displayedBooks = loaded
        }
        syncSeriesExpansion()
        let validIDs = Set(displayedBooks.map(\.id))
        selectedBookIDs.formIntersection(validIDs)
        if endSelecting {
            selectedBookIDs.removeAll()
            isSelecting = false
        }
        if displayedBooks.isEmpty {
            dismiss()
        }
        await refreshCollections()
    }

    private func applyStatus(_ status: BookStatus) {
        let ids = Array(selectedBookIDs)
        guard !ids.isEmpty else { return }
        Task { @MainActor in
            isWorking = true
            defer { isWorking = false }
            let repo = appModel.container.bookRepo
            for id in ids {
                _ = try? await repo.setStatus(bookID: id, status: status)
            }
            appModel.bumpDataRevision()
            await refreshBooks(endSelecting: true)
            appModel.showToast("Marked \(ids.count) \(ids.count == 1 ? "book" : "books") as \(statusTitle(status)).")
        }
    }

    private func applyStatus(_ status: BookStatus, to book: Book) {
        guard !isWorking else { return }
        Task { @MainActor in
            isWorking = true
            defer { isWorking = false }
            _ = try? await appModel.container.bookRepo.setStatus(bookID: book.id, status: status)
            appModel.bumpDataRevision()
            await refreshBooks(endSelecting: false)
            appModel.showToast("Marked \(book.title) as \(statusTitle(status)).")
        }
    }

    private func applyRating(_ rating: Int?) {
        let ids = Array(selectedBookIDs)
        guard !ids.isEmpty else { return }
        Task { @MainActor in
            isWorking = true
            defer { isWorking = false }
            let repo = appModel.container.bookRepo
            var timestamp = nowMs()
            for id in ids {
                if var book = try? await repo.book(id: id) {
                    book.rating = rating
                    book.updatedAtMs = timestamp
                    timestamp += 1
                    try? await repo.saveBook(book)
                }
            }
            appModel.bumpDataRevision()
            await refreshBooks(endSelecting: true)
            appModel.showToast(rating.map { "Rated \(ids.count) \(ids.count == 1 ? "book" : "books") \($0)★." } ?? "Cleared rating on \(ids.count) \(ids.count == 1 ? "book" : "books").")
        }
    }

    private func addSelected(to collection: Collection) {
        let ids = Array(selectedBookIDs)
        guard !ids.isEmpty else { return }
        Task { @MainActor in
            isWorking = true
            defer { isWorking = false }
            let repo = appModel.container.bookRepo
            for id in ids {
                try? await repo.addBook(id, toCollection: collection.id)
            }
            appModel.bumpDataRevision()
            await refreshBooks(endSelecting: true)
            appModel.showToast("Added \(ids.count) \(ids.count == 1 ? "book" : "books") to \(collection.name).")
        }
    }

    private func createCollectionAndAdd(name: String) async {
        let ids = Array(selectedBookIDs)
        guard !ids.isEmpty, !name.isEmpty else { return }
        isWorking = true
        defer { isWorking = false }
        let repo = appModel.container.bookRepo
        do {
            let collection = try await repo.createCollection(name: name)
            for id in ids {
                try await repo.addBook(id, toCollection: collection.id)
            }
            appModel.bumpDataRevision()
            await refreshBooks(endSelecting: true)
            appModel.showToast("Added \(ids.count) \(ids.count == 1 ? "book" : "books") to \(collection.name).")
        } catch {
            appModel.alert = RectoAlert(
                title: "Could not create collection",
                message: error.localizedDescription
            )
        }
    }

    private func addTagToSelected(name: String) async {
        let ids = Array(selectedBookIDs)
        guard !ids.isEmpty, !name.isEmpty else { return }
        isWorking = true
        defer { isWorking = false }
        let repo = appModel.container.bookRepo
        for id in ids {
            let existing = (try? await repo.tags(forBookID: id).map(\.name)) ?? []
            _ = try? await repo.setTags(bookID: id, names: existing + [name])
        }
        appModel.bumpDataRevision()
        await refreshBooks(endSelecting: true)
        appModel.showToast("Tagged \(ids.count) \(ids.count == 1 ? "book" : "books") · \(name).")
    }

    private func exportSelected() {
        let targets = selectedBooks
        guard !targets.isEmpty else { return }
        exportRequest = ExportRequest.selected(books: targets)
    }
}
