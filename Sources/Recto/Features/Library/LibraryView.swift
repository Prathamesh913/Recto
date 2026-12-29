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
    case diceResult(Book)

    var id: String {
        switch self {
        case .collections: return "collections"
        case let .edit(book): return "edit-\(book.id)"
        case let .export(request): return "export-\(request.id.uuidString)"
        case let .share(url): return "share-\(url.path)"
        case .search: return "search"
        case .index: return "index"
        case let .diceResult(book): return "dice-result-\(book.id)"
        }
    }
}

struct LibraryView: View {
    var readerZoomNamespace: Namespace.ID? = nil

    @Environment(AppModel.self) private var appModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var colorScheme
    @State private var viewModel = LibraryViewModel()
    @State private var documentPicker = BookDocumentPicker()
    @State private var activeSheet: LibrarySheet?
    @State private var pendingDelete: Book?
    @State private var focusedBookID: String?
    @State private var scrollPositionID: String?
    @State private var pendingFocusID: String?
    @State private var jacketTabs: [String: LibraryJacketTab] = [:]
    @State private var descriptionLookups: [String: BookDescriptionLookupState] = [:]
    @State private var rollingBookID: String?
    @State private var activeDiceRoll: ActiveDiceRoll?
    @State private var isDiceExiting = false
    @State private var diceLaunchNudge = false
    @State private var topBarDiceFace: Int = 5
    @State private var diceRollTask: Task<Void, Never>?
    @State private var handledDiceRequestID = 0
    @State private var pendingDiceOpenBook: Book?
    @State private var pendingDiceRollAfterDismiss = false
    @State private var showSaveSmartShelfAlert = false
    @State private var smartShelfName = ""
    private let descriptionLookupMemory = BookDescriptionLookupMemory()
    private let comicDescriptionLookupMemory = BookDescriptionLookupMemory(
        storageKey: "recto.descriptionLookup.cbz.notFound.v2"
    )
    private enum TopBarControl: Hashable {
        case search
        case filter
        case index
    }

    @State private var restoreFocusAfterSheetID: String?
    @State private var sheetOpenerControl: TopBarControl?
    @AccessibilityFocusState private var accessibleFocusedBookID: String?
    @AccessibilityFocusState private var focusedTopBarControl: TopBarControl?

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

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
            if let roll = activeDiceRoll {
                LibraryDiceRollOverlay(roll: roll, isExiting: isDiceExiting)
                    .zIndex(20)
            }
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
        .alert("Save Smart Shelf", isPresented: $showSaveSmartShelfAlert) {
            TextField("Name", text: $smartShelfName)
            Button("Cancel", role: .cancel) {
                smartShelfName = ""
            }
            Button("Save") {
                let trimmed = smartShelfName.trimmingCharacters(in: .whitespacesAndNewlines)
                if viewModel.saveCurrentAsSmartShelf(name: trimmed) {
                    appModel.showToast("Saved \(trimmed).")
                }
                smartShelfName = ""
            }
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
                Spacer(minLength: 0)
                EmptyStateMessage(
                    headline: "No books match.",
                    message: "Adjust the filter or collection.",
                    actionTitle: "Clear Filters",
                    action: { viewModel.clearFilters() }
                )
                Spacer(minLength: 0)
            } else if let book = focusedBook {
                if let summary = activeFilterSummary(viewModel: viewModel) {
                    activeFilterRow(summary: summary)
                        .padding(.horizontal, 20)
                        .padding(.top, 2)
                }
                reelView(book: book, viewModel: viewModel)
                    .frame(maxHeight: 440)
                    .frame(minHeight: 150)
                    .layoutPriority(1)
                jacketCard(for: book, viewModel: viewModel)
                    .padding(.top, 8)
                Spacer(minLength: 0)
                scrubber(viewModel: viewModel)
                    .padding(.horizontal, 20)
                    .padding(.top, 6)
                    .padding(.bottom, 26)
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

                Button {
                    sheetOpenerControl = .index
                    activeSheet = .index
                } label: {
                    topBarIcon("list.bullet", size: 17)
                }
                .accessibilityLabel("Open index")
                .accessibilityFocused($focusedTopBarControl, equals: .index)

                Button {
                    if !reduceMotion {
                        withAnimation(.timingCurve(0.23, 1, 0.32, 1, duration: 0.14)) {
                            diceLaunchNudge = true
                        }
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.14) {
                            withAnimation(.timingCurve(0.23, 1, 0.32, 1, duration: 0.18)) {
                                diceLaunchNudge = false
                            }
                        }
                    }
                    appModel.requestDiceRoll()
                } label: {
                    Image(systemName: "die.face.\(topBarDiceFace).fill")
                        .font(.system(size: 17, weight: .medium))
                        .foregroundStyle(appModel.isDiceRolling ? RectoColors.textSecondary : RectoColors.accent)
                        .contentTransition(.symbolEffect(.replace))
                        .offset(y: diceLaunchNudge ? -3 : 0)
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(RectoTactileButtonStyle(reduceMotion: reduceMotion))
                .disabled(appModel.isDiceRolling)
                .opacity(appModel.isDiceRolling ? 0.6 : 1)
                .accessibilityLabel(appModel.isDiceRolling ? "Rolling through books" : "Pick a random unread book")
                .accessibilityHint("Rolls through your library and lands on an Up next book.")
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

    private func activeFilterSummary(viewModel: LibraryViewModel) -> String? {
        var parts: [String] = []
        if viewModel.filter != .all {
            parts.append(LibraryShelf.tabTitle(for: viewModel.filter))
        }
        if let collection = viewModel.activeCollection {
            parts.append(collection.name)
        }
        if viewModel.ratingFilter != .any {
            parts.append(viewModel.ratingFilter.label)
        }
        if viewModel.completionFilter != .any {
            parts.append(viewModel.completionFilter.label)
        }
        if viewModel.reviewFilter != .any {
            parts.append(viewModel.reviewFilter.label)
        }
        guard !parts.isEmpty else { return nil }
        if parts.count == 1 { return parts[0] }
        return "\(parts[0]) +\(parts.count - 1)"
    }

    private func activeFilterRow(summary: String) -> some View {
        HStack(alignment: .center, spacing: 8) {
            Button {
                pendingFocusID = nil
                viewModel.clearFilters()
            } label: {
                HStack(spacing: 4) {
                    Text(summary)
                        .lineLimit(1)
                    Image(systemName: "xmark")
                        .font(.system(size: 9, weight: .bold))
                }
                .font(.caption.weight(.medium))
                .foregroundStyle(RectoColors.accent)
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background(
                    Capsule(style: .continuous)
                        .fill(RectoColors.accent.opacity(0.12))
                )
                .contentShape(Capsule(style: .continuous))
            }
            .buttonStyle(RectoTactileButtonStyle(reduceMotion: reduceMotion))
            .accessibilityLabel("Clear filter: \(summary)")
            .accessibilityHint("Shows all books.")

            Spacer(minLength: 0)
        }
        .frame(height: dynamicTypeSize.isAccessibilitySize ? nil : 28)
    }

    // MARK: Reel

    private func reelAmbientGlowColor(for book: Book) -> Color? {
        guard !appModel.defaults.einkGrayscaleEnabled else { return nil }
        if let coverURL = appModel.container.fileStore.coverURL(for: book),
           let sampled = CoverImageCache.shared.dominantColor(for: coverURL) {
            return sampled
        }
        return CoverView.fallbackGlowColor(for: book)
    }

    private func reelView(book: Book, viewModel: LibraryViewModel) -> some View {
        let motionReduced = reduceMotion
        let glowColor = reelAmbientGlowColor(for: book)
        let isDark = colorScheme == .dark
        return GeometryReader { proxy in
            let coverHeight = min(max(proxy.size.height - 22, 150), 420)
            let coverWidth = coverHeight * 2.0 / 3.0
            let sideMargin = max(20, (proxy.size.width - coverWidth) / 2)

            ZStack {
                if let glowColor {
                    RadialGradient(
                        colors: [
                            glowColor.opacity(isDark ? 0.24 : 0.14),
                            glowColor.opacity(isDark ? 0.08 : 0.04),
                            .clear,
                        ],
                        center: .center,
                        startRadius: coverWidth * 0.15,
                        endRadius: max(proxy.size.width, proxy.size.height) * 0.62
                    )
                    .frame(width: proxy.size.width, height: proxy.size.height + 40)
                    .allowsHitTesting(false)
                    .animation(motionReduced ? nil : .easeOut(duration: 0.35), value: book.id)
                }

                ScrollView(.horizontal, showsIndicators: false) {
                    LazyHStack(spacing: 18) {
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
                                .shadow(
                                    color: Color.black.opacity(isDark ? 0.42 : 0.14),
                                    radius: isActive ? 4 : 2,
                                    x: 0,
                                    y: isActive ? 3 : 2
                                )
                                .shadow(
                                    color: Color.black.opacity(isDark ? 0.48 : 0.18),
                                    radius: isActive ? 20 : 8,
                                    x: 0,
                                    y: isActive ? 12 : 6
                                )
                                .scrollTransition(.interactive, axis: .horizontal) { content, phase in
                                    content
                                        .scaleEffect(motionReduced || phase.isIdentity ? 1 : 0.84)
                                        .opacity(motionReduced || phase.isIdentity ? 1 : 0.44)
                                        .rotation3DEffect(
                                            .degrees(motionReduced || phase.isIdentity ? 0 : phase.value * -9),
                                            axis: (x: 0, y: 1, z: 0),
                                            perspective: 0.45
                                        )
                                        .offset(y: motionReduced || phase.isIdentity ? 0 : abs(phase.value) * 8)
                                }
                            }
                            .buttonStyle(RectoCoverPressStyle(reduceMotion: motionReduced))
                            .modifier(ReaderZoomSourceModifier(id: item.id, namespace: readerZoomNamespace))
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
                .mask {
                    HStack(spacing: 0) {
                        LinearGradient(colors: [.clear, .black], startPoint: .leading, endPoint: .trailing)
                            .frame(width: 20)
                        Color.black
                        LinearGradient(colors: [.black, .clear], startPoint: .leading, endPoint: .trailing)
                            .frame(width: 20)
                    }
                }
                .frame(height: proxy.size.height)
            }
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
        return ZStack {
            LibraryJacketCard(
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
            .id(book.id)
            .transition(reduceMotion ? .identity : .opacity.combined(with: .offset(y: 4)))
        }
        .animation(reduceMotion ? nil : .easeOut(duration: 0.2), value: book.id)
        .padding(.horizontal, 22)
        .frame(maxWidth: 420)
    }

    private func lookupMemory(for book: Book) -> BookDescriptionLookupMemory {
        book.format == .cbz ? comicDescriptionLookupMemory : descriptionLookupMemory
    }

    /// Automatically fills a missing About description once per focused book.
    /// EPUB books query Open Library; CBZ comics/manga/manhwa query AniList,
    /// comic wikis, and Wikipedia. A local "not found" memory prevents repeat
    /// automatic requests; manual Try again still works.
    private func startAutomaticDescriptionLookupIfNeeded(for book: Book) {
        guard hasMissingSynopsis(book) else { return }
        let state = descriptionLookups[book.id] ?? .idle
        guard state == .idle else { return }
        if lookupMemory(for: book).wasNotFound(for: book.contentHash) {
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

        let memory = lookupMemory(for: book)
        let fallbackOffline = book.format == .cbz
            ? "Couldn’t reach comic sources. Check your connection."
            : "Couldn’t reach Open Library. Check your connection."

        Task { @MainActor in
            let result: BookDescriptionLookupResult
            do {
                result = try await BookDescriptionLookupService().lookup(for: book)
            } catch is CancellationError {
                if descriptionLookups[book.id] == .loading {
                    descriptionLookups[book.id] = .idle
                }
                return
            } catch let error as BookDescriptionLookupError {
                descriptionLookups[book.id] = .failed(error.userMessage)
                return
            } catch {
                descriptionLookups[book.id] = .failed(fallbackOffline)
                return
            }

            switch result {
            case .notFound:
                memory.markNotFound(for: book.contentHash)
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
                    memory.clearNotFound(for: book.contentHash)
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
            showRollingPreview: false,
            progressProvider: { viewModel.progress(for: $0) },
            coverURLProvider: { appModel.container.fileStore.coverURL(for: $0) },
            hapticsEnabled: appModel.defaults.hapticsEnabled,
            onSelect: { book in
                focus(book: book, animated: true)
            }
        )
    }

    // MARK: Focus management

    private func focus(book: Book, animated: Bool) {
        pendingFocusID = nil
        focusedBookID = book.id
        if animated && !reduceMotion {
            withAnimation(.timingCurve(0.23, 1, 0.32, 1, duration: 0.20)) {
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
            withAnimation(reduceMotion ? nil : .timingCurve(0.23, 1, 0.32, 1, duration: 0.16)) {
                rollingBookID = nil
                activeDiceRoll = nil
                isDiceExiting = false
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
        // Cap steps at 10–16 so the whole toss + scrubber roll lands together
        // in ~1.4–1.6s instead of freezing the die over a 3s walk.
        let targetSteps = min(max(books.count, 10), 16)
        guard let plan = BookDiceRollPlanner.plan(books: books, stepCount: targetSteps, using: &generator) else {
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

        let style = appModel.defaults.diceRollAnimation
        let hapticsEnabled = appModel.defaults.hapticsEnabled
        let landedFace = Int.random(in: 1...6, using: &generator)

        switch style {
        case .dieDrivesReel:
            // Option A: one clock. Each table impact advances the Reel cover
            // so the die physically drives the selection.
            let fractions = DicePhysics.impactFractions(for: .dieDrivesReel)
            let rollDuration: TimeInterval = 1.75

            let sequence = dieDrivesReelSequence(
                plan: plan,
                target: target,
                books: books,
                booksByID: booksByID
            )

            let bounceHaptics = DiceBounceHaptics()
            bounceHaptics.prepare(enabled: hapticsEnabled)
            haptics.begin(enabled: hapticsEnabled)

            let roll = ActiveDiceRoll(
                landedFace: landedFace,
                startTime: Date(),
                duration: rollDuration,
                style: .dieDrivesReel
            )
            isDiceExiting = false
            withAnimation(.timingCurve(0.23, 1, 0.32, 1, duration: 0.14)) {
                activeDiceRoll = roll
            }

            var lastElapsed: TimeInterval = 0
            for (index, fraction) in fractions.enumerated() {
                if Task.isCancelled { return }
                let targetElapsed = rollDuration * fraction
                let sleepDuration = max(0, targetElapsed - lastElapsed)
                lastElapsed = targetElapsed
                if sleepDuration > 0 {
                    try? await Task.sleep(nanoseconds: UInt64(sleepDuration * 1_000_000_000))
                }
                if Task.isCancelled { return }

                let hopBook = sequence[min(index, sequence.count - 1)]
                rollingBookID = hopBook.id
                focus(book: hopBook, animated: true)

                if index == fractions.count - 1 {
                    topBarDiceFace = landedFace
                    haptics.land(enabled: hapticsEnabled)
                    isDiceExiting = true
                } else {
                    bounceHaptics.impact(bounceIndex: index, enabled: hapticsEnabled)
                }
            }
            if Task.isCancelled { return }

            try? await Task.sleep(nanoseconds: 150_000_000)
            if Task.isCancelled { return }
            rollingBookID = nil
            activeDiceRoll = nil
            isDiceExiting = false
            try? await Task.sleep(nanoseconds: 260_000_000)
            if Task.isCancelled { return }
            presentDiceResult(target)

        case .throwAndReveal:
            // Option B: two clean acts. The die tosses and bounces without
            // moving the Reel, then the winner snaps into focus on landing.
            let fractions = DicePhysics.impactFractions(for: .throwAndReveal)
            let rollDuration: TimeInterval = 0.68

            let bounceHaptics = DiceBounceHaptics()
            bounceHaptics.prepare(enabled: hapticsEnabled)
            haptics.begin(enabled: hapticsEnabled)

            let roll = ActiveDiceRoll(
                landedFace: landedFace,
                startTime: Date(),
                duration: rollDuration,
                style: .throwAndReveal
            )
            isDiceExiting = false
            withAnimation(.timingCurve(0.23, 1, 0.32, 1, duration: 0.14)) {
                activeDiceRoll = roll
            }

            var lastElapsed: TimeInterval = 0
            for (index, fraction) in fractions.enumerated() {
                if Task.isCancelled { return }
                let targetElapsed = rollDuration * fraction
                let sleepDuration = max(0, targetElapsed - lastElapsed)
                lastElapsed = targetElapsed
                if sleepDuration > 0 {
                    try? await Task.sleep(nanoseconds: UInt64(sleepDuration * 1_000_000_000))
                }
                if Task.isCancelled { return }

                if index == fractions.count - 1 {
                    topBarDiceFace = landedFace
                    isDiceExiting = true
                    focus(book: target, animated: true)
                    haptics.land(enabled: hapticsEnabled)
                } else {
                    bounceHaptics.impact(bounceIndex: index, enabled: hapticsEnabled)
                }
            }
            if Task.isCancelled { return }

            try? await Task.sleep(nanoseconds: 150_000_000)
            if Task.isCancelled { return }
            rollingBookID = nil
            activeDiceRoll = nil
            isDiceExiting = false
            try? await Task.sleep(nanoseconds: 160_000_000)
            if Task.isCancelled { return }
            presentDiceResult(target)

        case .reelSpin:
            // Option C: pure editorial Reel spin with no floating 3D die.
            let stepCount = min(max(books.count, 7), 10)
            let stepIDs = Array(plan.steps.suffix(stepCount))
            var steps = stepIDs.compactMap { booksByID[$0] }
            if steps.last?.id != target.id {
                steps.append(target)
            }

            haptics.begin(enabled: hapticsEnabled)
            for (index, stepBook) in steps.enumerated() {
                if Task.isCancelled { return }
                let isFinal = index == steps.count - 1
                rollingBookID = stepBook.id
                focus(book: stepBook, animated: true)
                withAnimation(.easeOut(duration: 0.10)) {
                    topBarDiceFace = isFinal ? landedFace : ((index % 6) + 1)
                }
                if isFinal {
                    haptics.land(enabled: hapticsEnabled)
                } else {
                    haptics.tick(enabled: hapticsEnabled)
                }
                let delay = BookDiceRollTiming.stepDelay(afterStep: index, totalSteps: steps.count)
                try? await Task.sleep(nanoseconds: UInt64(delay * 1_000_000_000))
            }
            if Task.isCancelled { return }

            rollingBookID = nil
            try? await Task.sleep(nanoseconds: 240_000_000)
            if Task.isCancelled { return }
            presentDiceResult(target)
        }
    }

    private func dieDrivesReelSequence(
        plan: BookDiceRollPlan,
        target: Book,
        books: [Book],
        booksByID: [String: Book]
    ) -> [Book] {
        var hopBooks: [Book] = []
        var usedIDs: Set<String> = []

        // Prefer up to 3 distinct non-target books from the planned walk.
        for id in plan.steps.dropLast() where hopBooks.count < 3 {
            guard id != target.id, !usedIDs.contains(id), let book = booksByID[id] else { continue }
            usedIDs.insert(id)
            hopBooks.append(book)
        }
        // Fall back to remaining planned steps so the sequence stays coherent.
        if hopBooks.count < 3 {
            for id in plan.steps.dropLast() where hopBooks.count < 3 {
                guard id != target.id, let book = booksByID[id] else { continue }
                hopBooks.append(book)
            }
        }
        // Finally pad from the library if the plan was shorter than expected.
        if hopBooks.count < 3 {
            for book in books where hopBooks.count < 3 {
                guard book.id != target.id, !book.isPlaceholderEntry else { continue }
                hopBooks.append(book)
            }
        }
        // Always end with 4 entries whose final cover is the winner.
        while hopBooks.count < 3 {
            if let pad = hopBooks.first(where: { $0.id != target.id }) {
                hopBooks.append(pad)
            } else {
                hopBooks.append(target)
            }
        }
        return hopBooks + [target]
    }

    @MainActor
    private func presentDiceResult(_ book: Book) {
        restoreFocusAfterSheetID = book.id
        activeSheet = .diceResult(book)
    }

    // MARK: Menus

    @ViewBuilder
    private func filterMenu(viewModel: LibraryViewModel) -> some View {
        if !viewModel.smartShelves.isEmpty || viewModel.hasActiveFilters || viewModel.sort != .recentlyRead || viewModel.ascending != false {
            Section("Smart Shelves") {
                ForEach(viewModel.smartShelves) { shelf in
                    Button {
                        pendingFocusID = nil
                        viewModel.applySmartShelf(shelf)
                    } label: {
                        if viewModel.activeSmartShelf?.id == shelf.id {
                            Label(shelf.name, systemImage: "checkmark")
                        } else {
                            Text(shelf.name)
                        }
                    }
                }
                if viewModel.hasActiveFilters || viewModel.sort != .recentlyRead || viewModel.ascending != false {
                    Button {
                        smartShelfName = ""
                        showSaveSmartShelfAlert = true
                    } label: {
                        Label("Save Current View…", systemImage: "bookmark")
                    }
                }
                if let active = viewModel.activeSmartShelf {
                    Button(role: .destructive) {
                        viewModel.deleteSmartShelf(id: active.id)
                    } label: {
                        Label("Delete \(active.name)", systemImage: "trash")
                    }
                }
                if !viewModel.smartShelves.isEmpty && viewModel.activeSmartShelf == nil {
                    Menu("Delete Shelf") {
                        ForEach(viewModel.smartShelves) { shelf in
                            Button(role: .destructive) {
                                viewModel.deleteSmartShelf(id: shelf.id)
                            } label: {
                                Label(shelf.name, systemImage: "trash")
                            }
                        }
                    }
                }
            }
        }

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

private struct RectoCoverPressStyle: ButtonStyle {
    let reduceMotion: Bool

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.97 : 1)
            .animation(reduceMotion ? nil : .easeOut(duration: 0.14), value: configuration.isPressed)
    }
}

private struct ReaderZoomSourceModifier: ViewModifier {
    let id: String
    let namespace: Namespace.ID?

    @ViewBuilder
    func body(content: Content) -> some View {
        if #available(iOS 18.0, *), let namespace {
            content.matchedTransitionSource(id: id, in: namespace)
        } else {
            content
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
