import SwiftUI
import UIKit
import RectoCore
import RectoData

enum LibrarySheet: Identifiable {
    case collections
    case edit(Book)
    case export(ExportRequest)
    case share(URL)
    case search
    case index
    case readingList
    case diceResult(Book)

    var id: String {
        switch self {
        case .collections: return "collections"
        case let .edit(book): return "edit-\(book.id)"
        case let .export(request): return "export-\(request.id.uuidString)"
        case let .share(url): return "share-\(url.path)"
        case .search: return "search"
        case .index: return "index"
        case .readingList: return "reading-list"
        case let .diceResult(book): return "dice-result-\(book.id)"
        }
    }
}

struct LibraryView: View {
    @Environment(AppModel.self) private var appModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var viewModel = LibraryViewModel()
    @State private var documentPicker = BookDocumentPicker()
    @State private var kindlePicker = KindleNotebookPicker()
    @State private var activeSheet: LibrarySheet?
    @State private var pendingDelete: Book?
    @State private var focusedBookID: String?
    @State private var scrollPositionID: String?
    @State private var pendingFocusID: String?
    @State private var jacketTabs: [String: LibraryJacketTab] = [:]
    @State private var descriptionLookups: [String: BookDescriptionLookupState] = [:]
    @State private var goodreadsPicker = CopyDocumentPicker()
    @State private var isImportingGoodreads = false
    @State private var rollingBookID: String?
    @State private var diceRollTask: Task<Void, Never>?
    @State private var handledDiceRequestID = 0
    @State private var pendingDiceOpenBook: Book?
    @State private var pendingDiceRollAfterDismiss = false
    private let descriptionLookupMemory = BookDescriptionLookupMemory()
    private enum TopBarControl: Hashable {
        case search
        case filter
        case add
    }

    @State private var restoreFocusAfterSheetID: String?
    @State private var sheetOpenerControl: TopBarControl?
    @AccessibilityFocusState private var accessibleFocusedBookID: String?
    @AccessibilityFocusState private var focusedTopBarControl: TopBarControl?

    private var isSheetPresented: Bool {
        if case .none = activeSheet { return false }
        return true
    }

    private var focusedBook: Book? {
        if let focusedBookID, let book = viewModel.books.first(where: { $0.id == focusedBookID }) {
            return book
        }
        return viewModel.books.first
    }

    var body: some View {
        @Bindable var viewModel = viewModel
        ZStack {
            RectoColors.bgPrimary.ignoresSafeArea()
            content(viewModel: viewModel)
        }
        .tint(RectoColors.accent)
        .onChange(of: scrollPositionID) { _, newValue in
            guard let newValue, viewModel.books.contains(where: { $0.id == newValue }) else { return }
            if focusedBookID != newValue {
                focusedBookID = newValue
                RectoHaptics.selection(enabled: appModel.defaults.hapticsEnabled)
            }
        }
        .onChange(of: focusedBookID) { _, newValue in
            guard let newValue, !isSheetPresented, restoreFocusAfterSheetID == newValue else { return }
            restoreFocusAfterSheetID = nil
            accessibleFocusedBookID = newValue
        }
        .onChange(of: appModel.selectedRootTab) { _, tab in
            if tab != .library {
                cancelDiceRollIfNeeded()
            }
        }
        .onChange(of: activeSheet?.id) { _, sheetID in
            if sheetID != nil {
                cancelDiceRollIfNeeded()
            }
        }
        .onChange(of: appModel.diceRollRequestID) { _, _ in
            handlePendingDiceRequest()
        }
        .onAppear {
            handlePendingDiceRequest()
        }
        .onDisappear {
            cancelDiceRollIfNeeded()
        }
        .sheet(item: $activeSheet, onDismiss: handleSheetDismissed) { sheet in
            Group {
                switch sheet {
            case .collections:
                CollectionsSheet(selectedID: viewModel.collectionFilterID) { selectedID in
                    viewModel.collectionFilterID = selectedID
                }
            case let .edit(book):
                MetadataEditorSheet(book: book)
            case let .export(request):
                ExportSheet(request: request)
            case let .share(url):
                ShareSheet(items: [url])
            case .search:
                LibrarySearchSheet { book in
                    restoreFocusAfterSheetID = book.id
                    jump(to: book)
                }
                .presentationDetents([.large])
                .presentationDragIndicator(.visible)
                .presentationCornerRadius(26)
                .presentationBackground(RectoColors.bgPrimary)
            case .index:
                LibraryIndexSheet(
                    books: viewModel.allBooks,
                    activeBookID: focusedBook?.id,
                    progressProvider: { viewModel.progress(for: $0) },
                    coverURLProvider: { appModel.container.fileStore.coverURL(for: $0) },
                    onSelect: { book in
                        restoreFocusAfterSheetID = book.id
                        jump(to: book)
                    }
                )
                .presentationDetents([.large])
                .presentationDragIndicator(.visible)
                .presentationCornerRadius(26)
                .presentationBackground(RectoColors.bgPrimary)
            case .readingList:
                ReadingListSheet()
                    .presentationDetents([.large])
                    .presentationDragIndicator(.visible)
                    .presentationCornerRadius(26)
                    .presentationBackground(RectoColors.bgPrimary)
            case let .diceResult(book):
                LibraryDiceResultSheet(
                    book: book,
                    onStart: {
                        pendingDiceOpenBook = book
                        activeSheet = nil
                    },
                    onPickAnother: {
                        pendingDiceRollAfterDismiss = true
                        activeSheet = nil
                    }
                )
                .presentationDetents([.fraction(0.72), .large])
                .presentationDragIndicator(.visible)
                .presentationCornerRadius(26)
                .presentationBackground(RectoColors.bgPrimary)
                }
            }
            .rectoAppGrayscale()
        }
        .confirmationDialog(
            pendingDelete.map { "Delete \($0.title)?" } ?? "Delete book?",
            isPresented: Binding(
                get: { pendingDelete != nil },
                set: { if !$0 { pendingDelete = nil } }
            ),
            presenting: pendingDelete
        ) { book in
            Button("Export Annotations First…") {
                pendingDelete = nil
                activeSheet = .export(ExportRequest(book: book))
            }
            Button("Delete Book & Annotations", role: .destructive) {
                pendingDelete = nil
                Task { @MainActor in
                    await appModel.deleteBook(book)
                }
            }
            Button("Cancel", role: .cancel) {
                pendingDelete = nil
            }
        } message: { _ in
            Text("Removes the book file and its highlights from Recto.")
        }
        .task(id: viewModel.queryKey(revision: appModel.dataRevision)) {
            await viewModel.reload(container: appModel.container)
            syncFocusAfterReload()
            clearResolvedDescriptionLookups(viewModel: viewModel)
        }
        .task(id: descriptionLookupTrigger) {
            guard let book = focusedBook else { return }
            startAutomaticDescriptionLookupIfNeeded(for: book)
        }
    }

    private struct DescriptionLookupTrigger: Hashable {
        let bookID: String?
        let hasSynopsis: Bool
    }

    private var descriptionLookupTrigger: DescriptionLookupTrigger {
        DescriptionLookupTrigger(
            bookID: focusedBook?.id,
            hasSynopsis: focusedBook.map { !hasMissingSynopsis($0) } ?? false
        )
    }

    private func hasMissingSynopsis(_ book: Book) -> Bool {
        let synopsis = book.synopsis?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return synopsis.isEmpty
    }

    // MARK: Content

    @ViewBuilder
    private func content(viewModel: LibraryViewModel) -> some View {
        if !viewModel.hasLoaded {
            Color.clear
        } else if viewModel.totalBookCount == 0 {
            LibraryEmptyState(
                onImport: { presentImporter() },
                onSample: {
                    Task { @MainActor in await appModel.importSampleBook() }
                }
            )
        } else {
            libraryBody(viewModel: viewModel)
        }
    }

    private func libraryBody(viewModel: LibraryViewModel) -> some View {
        VStack(spacing: 0) {
            topBar()

            if viewModel.books.isEmpty {
                statusTabs(viewModel: viewModel)
                    .padding(.horizontal, 20)
                    .padding(.top, 6)
                Spacer(minLength: 0)
                EmptyStateMessage(
                    headline: "No books match.",
                    message: "Adjust the filter or collection.",
                    actionTitle: "Clear Filters",
                    action: { viewModel.clearFilters() }
                )
                Spacer(minLength: 0)
            } else if let book = focusedBook {
                statusTabs(viewModel: viewModel)
                    .padding(.horizontal, 20)
                    .padding(.top, 6)
                headRow(book: book, viewModel: viewModel)
                    .padding(.horizontal, 22)
                    .padding(.top, 4)
                    .padding(.bottom, 2)
                reelView(book: book, viewModel: viewModel)
                    .frame(maxHeight: 440)
                    .frame(minHeight: 150)
                    .layoutPriority(1)
                jacketCard(for: book, viewModel: viewModel)
                    .padding(.top, 2)
                Spacer(minLength: 0)
                scrubber(viewModel: viewModel)
                    .padding(.horizontal, 20)
                    .padding(.top, 4)
                    .padding(.bottom, 4)
            }
        }
    }

    // MARK: Top chrome

    private func topBar() -> some View {
        HStack(alignment: .center, spacing: 8) {
            HStack(spacing: 6) {
                Image(systemName: "bookmark.fill")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(RectoColors.accent)
                Text("Recto")
                    .font(RectoType.editorialTitle(21))
                    .tracking(-0.5)
                    .foregroundStyle(RectoColors.textPrimary)
            }
            Spacer(minLength: 8)
            HStack(spacing: 0) {
                Button {
                    sheetOpenerControl = .search
                    activeSheet = .search
                } label: {
                    topBarIcon("magnifyingglass", size: 17)
                }
                .accessibilityLabel("Search library")
                .accessibilityFocused($focusedTopBarControl, equals: .search)

                Menu {
                    filterMenu(viewModel: viewModel)
                } label: {
                    topBarIcon("line.3.horizontal.decrease", size: 16)
                        .overlay(alignment: .topTrailing) {
                            if hasActiveFilter(viewModel: viewModel) {
                                Circle()
                                    .fill(RectoColors.accent)
                                    .frame(width: 5, height: 5)
                                    .padding(.top, 9)
                                    .padding(.trailing, 10)
                            }
                        }
                }
                .accessibilityLabel(hasActiveFilter(viewModel: viewModel) ? "Filter and sort books, filters active" : "Filter and sort books")
                .accessibilityFocused($focusedTopBarControl, equals: .filter)

                Menu {
                    addMenu()
                } label: {
                    if appModel.importing {
                        ProgressView()
                            .controlSize(.small)
                            .frame(width: 44, height: 44)
                    } else {
                        topBarIcon("plus", size: 18, weight: .medium)
                    }
                }
                .disabled(appModel.importing)
                .accessibilityLabel("Add")
                .accessibilityFocused($focusedTopBarControl, equals: .add)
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

    private func topBarIcon(_ systemName: String, size: CGFloat, weight: Font.Weight = .regular) -> some View {
        Image(systemName: systemName)
            .font(.system(size: size, weight: weight))
            .foregroundStyle(RectoColors.textPrimary)
            .frame(width: 44, height: 44)
            .contentShape(Rectangle())
    }

    private func hasActiveFilter(viewModel: LibraryViewModel) -> Bool {
        viewModel.filter != .all || viewModel.collectionFilterID != nil
            || viewModel.ratingFilter != .any
            || viewModel.completionFilter != .any
            || viewModel.reviewFilter != .any
    }

    private func statusTabs(viewModel: LibraryViewModel) -> some View {
        LibraryStatusTabs(selected: viewModel.filter) { filter in
            pendingFocusID = nil
            viewModel.filter = filter
        }
    }

    private func headRow(book: Book, viewModel: LibraryViewModel) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            if let collection = viewModel.activeCollection {
                Text(collection.name)
                    .font(.caption)
                    .foregroundStyle(RectoColors.textSecondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 8)
            Text(positionLabel(book: book, viewModel: viewModel))
                .font(.caption.weight(.medium))
                .monospacedDigit()
                .foregroundStyle(RectoColors.textSecondary)
                .lineLimit(1)
        }
    }

    private func positionLabel(book: Book, viewModel: LibraryViewModel) -> String {
        guard let index = viewModel.books.firstIndex(where: { $0.id == book.id }) else {
            return ""
        }
        return "\(index + 1) of \(viewModel.books.count)"
    }

    // MARK: Reel

    private func reelView(book: Book, viewModel: LibraryViewModel) -> some View {
        let motionReduced = reduceMotion
        return GeometryReader { proxy in
            let coverHeight = min(max(proxy.size.height - 20, 150), 420)
            let coverWidth = coverHeight * 2.0 / 3.0
            let sideMargin = max(20, (proxy.size.width - coverWidth) / 2)

            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(spacing: 16) {
                    ForEach(viewModel.books) { item in
                        let isActive = item.id == book.id
                        let itemIndex = viewModel.books.firstIndex(where: { $0.id == item.id })
                        let previousBook = itemIndex.flatMap { $0 > 0 ? viewModel.books[$0 - 1] : nil }
                        let nextBook = itemIndex.flatMap { $0 < viewModel.books.count - 1 ? viewModel.books[$0 + 1] : nil }
                        Button {
                            if isActive {
                                appModel.openBook(item)
                            } else {
                                focus(book: item, animated: true)
                            }
                        } label: {
                            CoverView(
                                book: item,
                                coverURL: appModel.container.fileStore.coverURL(for: item),
                                progress: viewModel.progress(for: item)
                            )
                            .frame(width: coverWidth, height: coverHeight)
                            .scrollTransition(.interactive, axis: .horizontal) { content, phase in
                                content
                                    .scaleEffect(motionReduced || phase.isIdentity ? 1 : 0.8)
                                    .opacity(motionReduced || phase.isIdentity ? 1 : 0.46)
                            }
                        }
                        .buttonStyle(.plain)
                        .id(item.id)
                        .contextMenu {
                            bookContextMenu(item, viewModel: viewModel)
                        }
                        .accessibilityLabel(
                            "\(item.title), by \(item.authors), \(LibraryShelf.percent(viewModel.progress(for: item)))% read"
                        )
                        .accessibilityHint(isActive ? "Opens the book" : "Selects this book")
                        .accessibilityAddTraits(isActive ? [.isButton, .isSelected] : .isButton)
                        .accessibilityFocused($accessibleFocusedBookID, equals: item.id)
                        .modifier(ReelItemAccessibilityActions(
                            hasPrevious: previousBook != nil,
                            hasNext: nextBook != nil,
                            onPrevious: { if let previousBook { focusFromAccessibilityAction(previousBook) } },
                            onNext: { if let nextBook { focusFromAccessibilityAction(nextBook) } }
                        ))
                    }
                }
                .scrollTargetLayout()
            }
            .modifier(ReelScrollTargetBehavior())
            .scrollPosition(id: $scrollPositionID)
            .contentMargins(.horizontal, sideMargin, for: .scrollContent)
            .frame(height: proxy.size.height)
            .onChange(of: proxy.size.width) { _, _ in
                recenterFocusedBook()
            }
            .onChange(of: proxy.size.height) { _, _ in
                recenterFocusedBook()
            }
        }
    }

    // MARK: Jacket card

    private func jacketCard(for book: Book, viewModel: LibraryViewModel) -> some View {
        let model = LibraryJacketModel(
            book: book,
            progress: viewModel.progress(for: book),
            annotation: viewModel.latestAnnotation(for: book),
            synopsis: book.synopsis,
            readingSeconds: viewModel.readingSecondsByBook[book.id] ?? 0
        )
        let selected: LibraryJacketTab = jacketTabs[book.id] ?? .about
        return LibraryJacketCard(
            model: model,
            selectedTab: selected,
            onSelectTab: { tab in
                withAnimation(reduceMotion ? nil : .easeOut(duration: 0.16)) {
                    jacketTabs[book.id] = tab
                }
            },
            onOpenNotes: {
                appModel.openNotes(for: book.id)
            },
            lookupState: descriptionLookups[book.id] ?? .idle,
            onLookupDescription: {
                lookupDescription(for: book, automatic: false)
            }
        )
        .padding(.horizontal, 22)
        .frame(maxWidth: 420)
    }

    /// Automatically fills a missing About description once per focused book.
    /// A local "not found" memory prevents repeat automatic requests for books
    /// Open Library has no description for; manual Try again still works.
    private func startAutomaticDescriptionLookupIfNeeded(for book: Book) {
        guard hasMissingSynopsis(book) else { return }
        let state = descriptionLookups[book.id] ?? .idle
        guard state == .idle else { return }
        if descriptionLookupMemory.wasNotFound(for: book.contentHash) {
            descriptionLookups[book.id] = .notFound
            return
        }
        lookupDescription(for: book, automatic: true)
    }

    /// Looks up a missing description automatically (or from the explicit
    /// Try again button), then saves the cleaned text into the book's local
    /// record so it survives relaunch and never needs another request.
    private func lookupDescription(for book: Book, automatic: Bool) {
        guard descriptionLookups[book.id] != .loading else { return }
        descriptionLookups[book.id] = .loading

        Task { @MainActor in
            let result: BookDescriptionLookupResult
            do {
                result = try await BookDescriptionLookupService().lookup(
                    title: book.title,
                    authors: book.authors
                )
            } catch is CancellationError {
                if descriptionLookups[book.id] == .loading {
                    descriptionLookups[book.id] = .idle
                }
                return
            } catch let error as BookDescriptionLookupError {
                descriptionLookups[book.id] = .failed(error.userMessage)
                return
            } catch {
                descriptionLookups[book.id] = .failed("Couldn’t reach Open Library. Check your connection.")
                return
            }

            switch result {
            case .notFound:
                descriptionLookupMemory.markNotFound(for: book.contentHash)
                descriptionLookups[book.id] = .notFound
            case let .found(description):
                do {
                    guard var updated = try await appModel.container.bookRepo.book(id: book.id) else {
                        descriptionLookups[book.id] = .idle
                        return
                    }
                    updated.synopsis = description
                    updated.updatedAtMs = nowMs()
                    try await appModel.container.bookRepo.saveBook(updated)
                    descriptionLookupMemory.clearNotFound(for: book.contentHash)
                    // Keep the loading row visible until the reload above
                    // surfaces the saved synopsis, avoiding a fallback flash.
                    appModel.bumpDataRevision()
                    if !automatic {
                        appModel.showToast("Description added to About.")
                    }
                } catch {
                    descriptionLookups[book.id] = .failed("Couldn’t save the description. Try again.")
                }
            }
        }
    }

    private func clearResolvedDescriptionLookups(viewModel: LibraryViewModel) {
        for book in viewModel.allBooks {
            guard let synopsis = book.synopsis?.trimmingCharacters(in: .whitespacesAndNewlines),
                  !synopsis.isEmpty,
                  descriptionLookups[book.id] == .loading
            else { continue }
            descriptionLookups[book.id] = .idle
        }
    }

    // MARK: Scrubber

    private func scrubber(viewModel: LibraryViewModel) -> some View {
        LibraryReelScrubber(
            books: viewModel.books,
            focusedBookID: focusedBook?.id,
            rollingBookID: rollingBookID,
            isDiceBusy: appModel.isDiceRolling,
            progressProvider: { viewModel.progress(for: $0) },
            coverURLProvider: { appModel.container.fileStore.coverURL(for: $0) },
            hapticsEnabled: appModel.defaults.hapticsEnabled,
            onSelect: { book in
                focus(book: book, animated: true)
            },
            onIndex: {
                activeSheet = .index
            },
            onDice: {
                appModel.requestDiceRoll()
            }
        )
    }

    // MARK: Focus management

    private func focus(book: Book, animated: Bool) {
        pendingFocusID = nil
        focusedBookID = book.id
        if animated && !reduceMotion {
            withAnimation(.easeOut(duration: 0.22)) {
                scrollPositionID = book.id
            }
        } else {
            scrollPositionID = book.id
        }
    }

    /// Restores VoiceOver focus after a sheet dismisses: the selected Reel
    /// cover after choosing a Search/Index result, otherwise the top-bar
    /// control that opened the sheet when there was one.
    private func handleSheetDismissed() {
        if let book = pendingDiceOpenBook {
            pendingDiceOpenBook = nil
            restoreFocusAfterSheetID = nil
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) {
                appModel.openBook(book)
            }
            return
        }
        if pendingDiceRollAfterDismiss {
            pendingDiceRollAfterDismiss = false
            restoreFocusAfterSheetID = nil
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) {
                startDiceRoll()
            }
            return
        }
        if let pending = restoreFocusAfterSheetID {
            sheetOpenerControl = nil
            guard focusedBookID == pending else { return }
            restoreFocusAfterSheetID = nil
            DispatchQueue.main.async {
                accessibleFocusedBookID = pending
            }
            return
        }
        guard let opener = sheetOpenerControl else { return }
        sheetOpenerControl = nil
        DispatchQueue.main.async {
            focusedTopBarControl = opener
        }
    }

    /// Selects a neighbour from a VoiceOver custom action, then moves
    /// accessibility focus to that cover once the Reel settles.
    private func focusFromAccessibilityAction(_ book: Book) {
        focus(book: book, animated: true)
        let target = book.id
        if reduceMotion {
            accessibleFocusedBookID = target
        } else {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.24) {
                accessibleFocusedBookID = target
            }
        }
    }

    /// Re-anchors the focused cover after rotation, split-view resizing, or a
    /// Jacket height change so the selected book stays centred in the Reel.
    private func recenterFocusedBook() {
        guard let target = focusedBookID else { return }
        if scrollPositionID == target {
            scrollPositionID = nil
        }
        DispatchQueue.main.async {
            if scrollPositionID != target {
                scrollPositionID = target
            }
        }
    }

    private func syncFocusAfterReload() {
        let validIDs = Set(viewModel.books.map(\.id))
        if let pending = pendingFocusID, validIDs.contains(pending) {
            focusedBookID = pending
            pendingFocusID = nil
        } else if let focusedBookID, validIDs.contains(focusedBookID) {
            // Keep the reader's current book focused.
        } else {
            focusedBookID = viewModel.books.first?.id
        }
        let target = focusedBookID
        DispatchQueue.main.async {
            if scrollPositionID != target {
                scrollPositionID = target
            }
        }
    }

    private func jump(to book: Book) {
        pendingFocusID = book.id
        var needsReload = false
        if viewModel.collectionFilterID != nil {
            viewModel.collectionFilterID = nil
            needsReload = true
        }
        if viewModel.filter != .all {
            let targetFilter = LibraryShelf.filter(for: book.status)
            if viewModel.filter != targetFilter {
                viewModel.filter = targetFilter
                needsReload = true
            }
        }
        if viewModel.ratingFilter != .any || viewModel.completionFilter != .any || viewModel.reviewFilter != .any {
            viewModel.ratingFilter = .any
            viewModel.completionFilter = .any
            viewModel.reviewFilter = .any
            needsReload = true
        }
        if !needsReload {
            if viewModel.books.contains(where: { $0.id == book.id }) {
                pendingFocusID = nil
                focus(book: book, animated: true)
            } else {
                Task { @MainActor in
                    await viewModel.reload(container: appModel.container)
                    syncFocusAfterReload()
                }
            }
        }
    }

    // MARK: Dice roll

    @MainActor
    private func handlePendingDiceRequest() {
        let request = appModel.diceRollRequestID
        guard request != handledDiceRequestID else { return }
        handledDiceRequestID = request
        startDiceRoll()
    }

    @MainActor
    private func startDiceRoll() {
        guard diceRollTask == nil else { return }
        diceRollTask = Task { @MainActor in
            let haptics = DiceRollHaptics()
            await performDiceRoll(haptics: haptics)
            withAnimation(reduceMotion ? nil : .easeOut(duration: 0.16)) {
                rollingBookID = nil
            }
            appModel.isDiceRolling = false
            diceRollTask = nil
        }
    }

    private func cancelDiceRollIfNeeded() {
        diceRollTask?.cancel()
    }

    @MainActor
    private func performDiceRoll(haptics: DiceRollHaptics) async {
        let libraryBooks = viewModel.allBooks
        guard libraryBooks.contains(where: { $0.status == .unread && !$0.isPlaceholderEntry }) else {
            appModel.showToast("No unread books to pick.")
            return
        }
        appModel.isDiceRolling = true
        if viewModel.hasActiveFilters {
            viewModel.clearFilters()
            await viewModel.reload(container: appModel.container)
            syncFocusAfterReload()
        }
        if Task.isCancelled { return }

        let books = viewModel.books
        var generator = SystemRandomNumberGenerator()
        guard let plan = BookDiceRollPlanner.plan(books: books, using: &generator) else {
            appModel.showToast("No unread books to pick.")
            return
        }
        let booksByID = Dictionary(uniqueKeysWithValues: books.map { ($0.id, $0) })
        guard let target = booksByID[plan.targetID] else { return }

        let coverURLs = plan.steps.compactMap { id in
            booksByID[id].flatMap { appModel.container.fileStore.coverURL(for: $0) }
        }
        await CoverImageCache.shared.prewarm(urls: coverURLs)
        if Task.isCancelled { return }

        if reduceMotion || plan.steps.count <= 1 {
            focus(book: target, animated: false)
            presentDiceResult(target)
            return
        }

        let hapticsEnabled = appModel.defaults.hapticsEnabled
        haptics.begin(enabled: hapticsEnabled)
        let previewSteps = Array(plan.steps.dropLast())
        for (index, id) in previewSteps.enumerated() {
            if Task.isCancelled { return }
            withAnimation(.easeOut(duration: 0.14)) {
                rollingBookID = id
            }
            haptics.tick(enabled: hapticsEnabled)
            let delay = BookDiceRollTiming.stepDelay(
                afterStep: index,
                totalSteps: previewSteps.count
            )
            try? await Task.sleep(nanoseconds: UInt64(delay * 1_000_000_000))
        }
        if Task.isCancelled { return }

        withAnimation(.easeOut(duration: 0.16)) {
            rollingBookID = target.id
        }
        haptics.tick(enabled: hapticsEnabled)
        try? await Task.sleep(nanoseconds: 180_000_000)
        if Task.isCancelled { return }

        withAnimation(.easeOut(duration: 0.18)) {
            rollingBookID = nil
        }
        focus(book: target, animated: true)
        haptics.land(enabled: hapticsEnabled)
        try? await Task.sleep(nanoseconds: 300_000_000)
        if Task.isCancelled { return }
        presentDiceResult(target)
    }

    @MainActor
    private func presentDiceResult(_ book: Book) {
        restoreFocusAfterSheetID = book.id
        activeSheet = .diceResult(book)
    }

    // MARK: Menus

    @ViewBuilder
    private func filterMenu(viewModel: LibraryViewModel) -> some View {
        Section("Show") {
            ForEach(LibraryFilter.allCases) { option in
                Button {
                    pendingFocusID = nil
                    viewModel.filter = option
                } label: {
                    if viewModel.filter == option {
                        Label(filterDisplayLabel(option), systemImage: "checkmark")
                    } else {
                        Text(filterDisplayLabel(option))
                    }
                }
            }
            if let collection = viewModel.activeCollection {
                Button {
                    viewModel.collectionFilterID = nil
                } label: {
                    Label("Clear \(collection.name)", systemImage: "xmark")
                }
            }
        }

        Section("Rating") {
            ForEach(LibraryRatingFilter.allCases) { option in
                Button {
                    viewModel.ratingFilter = option
                } label: {
                    if viewModel.ratingFilter == option {
                        Label(option.label, systemImage: "checkmark")
                    } else {
                        Text(option.label)
                    }
                }
            }
        }

        Section("Completed") {
            ForEach(LibraryCompletionFilter.allCases) { option in
                Button {
                    viewModel.completionFilter = option
                } label: {
                    if viewModel.completionFilter == option {
                        Label(option.label, systemImage: "checkmark")
                    } else {
                        Text(option.label)
                    }
                }
            }
        }

        Section("Review") {
            ForEach(LibraryReviewFilter.allCases) { option in
                Button {
                    viewModel.reviewFilter = option
                } label: {
                    if viewModel.reviewFilter == option {
                        Label(option.label, systemImage: "checkmark")
                    } else {
                        Text(option.label)
                    }
                }
            }
        }

        if viewModel.ratingFilter != .any || viewModel.completionFilter != .any || viewModel.reviewFilter != .any || viewModel.collectionFilterID != nil || viewModel.filter != .all {
            Section {
                Button(role: .destructive) {
                    viewModel.clearFilters()
                } label: {
                    Label("Clear All Filters", systemImage: "xmark.circle")
                }
            }
        }

        Section("Collections") {
            if viewModel.collections.isEmpty {
                Button {
                    sheetOpenerControl = .filter
                    activeSheet = .collections
                } label: {
                    Label("Manage Collections…", systemImage: "folder")
                }
            } else {
                ForEach(viewModel.collections) { collection in
                    Button {
                        if viewModel.collectionFilterID == collection.id {
                            viewModel.collectionFilterID = nil
                        } else {
                            viewModel.collectionFilterID = collection.id
                        }
                    } label: {
                        if viewModel.collectionFilterID == collection.id {
                            Label(collection.name, systemImage: "checkmark")
                        } else {
                            Text(collection.name)
                        }
                    }
                }
                Divider()
                Button {
                    sheetOpenerControl = .filter
                    activeSheet = .collections
                } label: {
                    Label("Manage Collections…", systemImage: "folder")
                }
            }
        }

        Section("Sort") {
            ForEach(LibrarySort.allCases) { option in
                Button {
                    if viewModel.sort != option {
                        viewModel.sort = option
                        switch option {
                        case .title, .author, .seriesOrder:
                            viewModel.ascending = true
                        case .recentlyRead, .dateAdded, .progress, .rating, .dateCompleted:
                            viewModel.ascending = false
                        }
                    }
                } label: {
                    if viewModel.sort == option {
                        Label(option.label, systemImage: "checkmark")
                    } else {
                        Text(option.label)
                    }
                }
            }
            Button {
                viewModel.ascending.toggle()
            } label: {
                Label(
                    viewModel.ascending ? "Ascending" : "Descending",
                    systemImage: viewModel.ascending ? "arrow.up" : "arrow.down"
                )
            }
        }
    }

    private func filterDisplayLabel(_ filter: LibraryFilter) -> String {
        switch filter {
        case .all: return "All books"
        case .reading: return "Reading"
        case .unread: return "Up next"
        case .finished: return "Finished"
        case .unassigned: return "Unassigned"
        }
    }

    @ViewBuilder
    private func addMenu() -> some View {
        Button {
            presentImporter()
        } label: {
            Label("Import Book", systemImage: "book")
        }
        Button {
            presentKindleImporter()
        } label: {
            Label("Import Kindle Highlights", systemImage: "square.and.arrow.down")
        }
        Button {
            presentGoodreadsImporter()
        } label: {
            Label("Import Goodreads History", systemImage: "star.circle")
        }
        .disabled(isImportingGoodreads)
        Button {
            sheetOpenerControl = .add
            activeSheet = .readingList
        } label: {
            Label(
                viewModel.placeholderBookCount > 0
                    ? "Reading List (\(viewModel.placeholderBookCount))"
                    : "Reading List",
                systemImage: "bookmark"
            )
        }
        Button {
            sheetOpenerControl = .add
            activeSheet = .collections
        } label: {
            Label("Create Collection", systemImage: "folder.badge.plus")
        }
    }

    // MARK: Context menu

    @ViewBuilder
    private func bookContextMenu(_ book: Book, viewModel: LibraryViewModel) -> some View {
        Button {
            appModel.openBook(book)
        } label: {
            Label("Open", systemImage: "book")
        }
        Button {
            toggleFinished(book)
        } label: {
            Label(
                book.status == .finished ? "Mark as Unread" : "Mark as Finished",
                systemImage: book.status == .finished ? "circle" : "checkmark.circle"
            )
        }
        Menu {
            let memberships = viewModel.collectionIDsByBook[book.id] ?? []
            if viewModel.collections.isEmpty {
                Button("New Collection…") { activeSheet = .collections }
            } else {
                ForEach(viewModel.collections) { collection in
                    Button {
                        toggleCollection(book, collection: collection, viewModel: viewModel)
                    } label: {
                        if memberships.contains(collection.id) {
                            Label(collection.name, systemImage: "checkmark")
                        } else {
                            Text(collection.name)
                        }
                    }
                }
                Divider()
                Button("Manage Collections…") { activeSheet = .collections }
            }
        } label: {
            Label("Add to Collection", systemImage: "folder.badge.plus")
        }
        Button {
            activeSheet = .edit(book)
        } label: {
            Label("Edit Details", systemImage: "slider.horizontal.3")
        }
        Button {
            activeSheet = .export(ExportRequest(book: book))
        } label: {
            Label("Export Annotations", systemImage: "square.and.arrow.up")
        }
        Button {
            let url = appModel.container.fileStore.bookURL(for: book)
            if FileManager.default.fileExists(atPath: url.path) {
                activeSheet = .share(url)
            } else {
                appModel.alert = RectoAlert(
                    title: "Book file missing",
                    message: "The original file for \(book.title) is not on this device."
                )
            }
        } label: {
            Label("Export Original File", systemImage: "doc")
        }
        Divider()
        Button(role: .destructive) {
            pendingDelete = book
        } label: {
            Label("Delete Book", systemImage: "trash")
        }
    }

    // MARK: Actions

    private func presentImporter() {
        guard !appModel.importing else { return }
        documentPicker.present { urls in
            Task { @MainActor in
                await appModel.importURLs(urls)
            }
        }
    }

    private func presentGoodreadsImporter() {
        guard !appModel.importing, !isImportingGoodreads else { return }
        Task { @MainActor in
            // Let the SwiftUI add menu finish dismissing before UIKit presents
            // the Files picker.
            try? await Task.sleep(nanoseconds: 140_000_000)
            guard !appModel.importing, !isImportingGoodreads else { return }
            goodreadsPicker.present(contentTypes: [.data]) { urls in
                guard let url = urls.first else { return }
                Task { @MainActor in
                    isImportingGoodreads = true
                    await appModel.importGoodreadsHistory(from: url)
                    isImportingGoodreads = false
                }
            }
        }
    }

    private func presentKindleImporter() {
        guard !appModel.importing else { return }
        Task { @MainActor in
            // Let the SwiftUI options menu finish dismissing before UIKit
            // presents the Files picker.
            try? await Task.sleep(nanoseconds: 140_000_000)
            guard !appModel.importing else { return }
            kindlePicker.present { urls in
                Task { @MainActor in
                    for url in urls {
                        await appModel.importKindleNotebook(from: url)
                    }
                }
            }
        }
    }

    private func toggleFinished(_ book: Book) {
        let target: BookStatus = book.status == .finished ? .unread : .finished
        Task { @MainActor in
            _ = try? await appModel.container.bookRepo.setStatus(bookID: book.id, status: target)
            appModel.bumpDataRevision()
        }
    }

    private func toggleCollection(_ book: Book, collection: Collection, viewModel: LibraryViewModel) {
        Task { @MainActor in
            let memberships = viewModel.collectionIDsByBook[book.id] ?? []
            if memberships.contains(collection.id) {
                try? await appModel.container.bookRepo.removeBook(book.id, fromCollection: collection.id)
            } else {
                try? await appModel.container.bookRepo.addBook(book.id, toCollection: collection.id)
            }
            appModel.bumpDataRevision()
        }
    }
}

private struct ReelScrollTargetBehavior: ViewModifier {
    @ViewBuilder
    func body(content: Content) -> some View {
        if #available(iOS 18.0, *) {
            content.scrollTargetBehavior(.viewAligned(limitBehavior: .alwaysByOne))
        } else {
            content.scrollTargetBehavior(.viewAligned)
        }
    }
}

private struct ReelItemAccessibilityActions: ViewModifier {
    let hasPrevious: Bool
    let hasNext: Bool
    let onPrevious: () -> Void
    let onNext: () -> Void

    @ViewBuilder
    func body(content: Content) -> some View {
        if hasPrevious && hasNext {
            content
                .accessibilityAction(named: Text("Previous book"), onPrevious)
                .accessibilityAction(named: Text("Next book"), onNext)
        } else if hasPrevious {
            content
                .accessibilityAction(named: Text("Previous book"), onPrevious)
        } else if hasNext {
            content
                .accessibilityAction(named: Text("Next book"), onNext)
        } else {
            content
        }
    }
}
