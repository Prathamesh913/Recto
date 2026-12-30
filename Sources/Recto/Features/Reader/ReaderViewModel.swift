@_spi(ExperimentalTargetElement) import ReadiumNavigator
import Foundation
import Observation
import SafariServices
import UIKit
import WebKit
import ReadiumShared
import ReadiumStreamer
import ReadiumNavigator
import RectoCore
import RectoData

@MainActor
@Observable
final class ReaderViewModel {
    let session: ReaderSession
    let appModel: AppModel

    var book: Book?
    var publication: Publication?
    var navigator: EPUBNavigatorViewController?

    var comicPages: [Link] = []
    var comicDetectedIsRTL = false
    var comicSettings = ComicReaderSettings()
    var comicPageIndex = 0

    var isLoading = true
    var loadError: String?

    var isComic: Bool {
        book.map { BookFormat.detect(fromPath: $0.filePath) == .cbz } ?? false
    }

    var comicIsRTL: Bool {
        comicSettings.isRTLOverride ?? comicDetectedIsRTL
    }

    var bookProgression: Double { totalProgression }

    var overrides: BookTypographyOverrides?
    var resolved: ResolvedTypography = .default

    var annotations: [Annotation] = []
    var bookmarks: [Bookmark] = []
    var tocEntries: [TOCEntry] = []
    var chapterMarks: [Double] = []
    var positionsByReadingOrder: [[Locator]] = []
    var allPositions: [Locator] = []
    var readingOrderURLs: [String] = []
    var tocTitleByHref: [String: String] = [:]

    var currentLocation: Locator?
    var isReelModeActive = false
    var chapterTitle: String = ""
    var totalProgression: Double = 0
    var chapterProgression: Double = 0
    var chapterPage: Int = 1
    var chapterPageCount: Int = 1
    var bookPosition: Int = 1
    var bookPositionCount: Int = 1
    var footerMode: FooterMode = .chapterAndBook
    var measuredWordsPerMinute: Double = ReadingPaceCalculator.defaultWordsPerMinute
    var currentChapterWordCount: Int?

    @ObservationIgnored private var chapterWordCountsByHref: [String: Int] = [:]
    @ObservationIgnored private var chapterWordCountTask: Task<Void, Never>?

    var hudVisible = false
    var selectionDraft: SelectionDraft?
    var selectedStyle: AnnotationStyle = .highlight
    var lastUsedColor: HighlightColorKey = .ochre
    var activeHighlightID: String?
    var activeHighlightFrame: CGRect?
    var lightbox: LightboxPayload?
    var activeSheet: ReaderSheet?
    var brightnessFeedback: CGFloat?

    var jumpStack: [JumpPoint] = []
    var backPill: JumpPoint?

    @ObservationIgnored private var didLoad = false
    @ObservationIgnored private var lastKnownLocation: Locator?
    @ObservationIgnored private var programmaticJumpInFlight = false
    @ObservationIgnored private var progressSaveTask: Task<Void, Never>?
    @ObservationIgnored private var pageTurnTask: Task<Void, Never>?
    @ObservationIgnored private var pageCurlController: PageCurlTransitionController?
    @ObservationIgnored private var interactivePageCurlController: InteractivePageCurlController?
    @ObservationIgnored private var pageTurnSwipeController: PageTurnSwipeController?
    @ObservationIgnored private var activitySaveTask: Task<Void, Never>?
    @ObservationIgnored private var activityTracker: ReadingActivityTracker
    @ObservationIgnored private var isForeground = true
    @ObservationIgnored private var pillHideTask: Task<Void, Never>?
    @ObservationIgnored private var brightnessController: EdgeBrightnessController?
    @ObservationIgnored private var cssProvider: ReaderCSSProvider?
    @ObservationIgnored var comicPageTurnHandler: (@MainActor (Bool) -> Bool)?

    private let decorationGroup: DecorationGroup = "annotations"

    init(session: ReaderSession, appModel: AppModel) {
        self.session = session
        self.appModel = appModel
        self.activityTracker = ReadingActivityTracker(deviceId: appModel.container.deviceID)
        self.resolved = appModel.defaults.typography
    }

    private var container: AppContainer { appModel.container }

    var themeSpec: ReadingThemeSpec {
        RectoThemeSpecs.spec(for: resolved.themeId)
    }

    var isCurrentLocationBookmarked: Bool {
        guard let locator = currentLocation else { return false }
        return matchingBookmark(for: locator) != nil
    }

    var activeHighlightAnnotation: Annotation? {
        guard let activeHighlightID else { return nil }
        return annotations.first { $0.id == activeHighlightID }
    }

    // MARK: Load

    func load() async {
        guard !didLoad else { return }
        didLoad = true
        isLoading = true
        defer { isLoading = false }

        do {
            guard let fetched = try await container.bookRepo.book(id: session.bookID) else {
                loadError = "This book is no longer in your library."
                return
            }
            book = fetched
            overrides = try await container.bookRepo.typographyOverrides(forBookID: fetched.id)
            resolved = appModel.defaults.resolved(overrides: overrides)
            annotations = try await container.annotationRepo.annotations(forBookID: fetched.id)
            bookmarks = try await container.annotationRepo.bookmarks(forBookID: fetched.id)

            let fileURL = container.fileStore.bookURL(for: fetched)
            guard FileManager.default.fileExists(atPath: fileURL.path) else {
                loadError = "The book file for this book is missing from local storage."
                return
            }

            let isComicBook = BookFormat.detect(fromPath: fetched.filePath) == .cbz
            let opened: Result<Publication, PublicationOpenError>
            if isComicBook {
                // CBZ archives are bitmap pages; never run them through the
                // HTML CSS injector.
                opened = await container.readium.openPublication(at: fileURL)
            } else {
                let provider = ReaderCSSProvider(mode: resolved.cssMode, resolved: resolved)
                cssProvider = provider
                opened = await container.readium.openPublication(at: fileURL) { _, publicationContainer, _ in
                    publicationContainer = ReaderCSSInjector.transformedContainer(publicationContainer, provider: provider)
                }
            }
            let publication: Publication
            switch opened {
            case let .success(value):
                if value.isRestricted || value.isProtected {
                    loadError = "This book is DRM-protected. Recto only opens DRM-free EPUB and CBZ files."
                    return
                }
                publication = value
            case .failure:
                loadError = "Could not open this book — the archive appears damaged."
                return
            }
            self.publication = publication
            readingOrderURLs = publication.readingOrder.map { $0.url().string }

            if isComicBook {
                await loadComic(fetched: fetched, publication: publication)
                guard loadError == nil else { return }
                if let marked = try? await container.bookRepo.markOpened(bookID: fetched.id) {
                    _ = marked
                }
                if book?.status == .unread {
                    book?.status = .reading
                }
                startActivityTracking()
                return
            }

            if let allBooks = try? await container.bookRepo.allBooks(),
               let allSessions = try? await container.bookRepo.allReadingSessions() {
                measuredWordsPerMinute = ReadingPaceCalculator.measuredWordsPerMinute(
                    books: allBooks,
                    sessions: allSessions
                )
            }

            await loadOutline(publication)

            let progress = try? await container.bookRepo.progress(forBookID: fetched.id)
            var initialLocator: Locator? = progress.flatMap { LocatorCodec.decode($0.locatorJson) }
            if let target = session.target {
                switch target {
                case let .annotation(annotationID):
                    if let annotation = annotations.first(where: { $0.id == annotationID }),
                       let locator = LocatorCodec.decode(annotation.locatorJson) {
                        initialLocator = locator
                    } else if let fetchedAnnotation = try? await container.annotationRepo.annotation(id: annotationID),
                              let locator = LocatorCodec.decode(fetchedAnnotation.locatorJson) {
                        initialLocator = locator
                    }
                case let .progression(progression):
                    if let located = await publication.locate(progression: progression) {
                        initialLocator = located
                    } else if let nearest = nearestPosition(to: progression) {
                        initialLocator = nearest
                    }
                }
            }

            let navigator = try makeNavigator(publication: publication, initialLocation: initialLocator)
            self.navigator = navigator
            setupNavigator(navigator)
            applyDecorations()

            if let initialLocator {
                updatePosition(from: initialLocator)
                lastKnownLocation = initialLocator
            }

            if let marked = try? await container.bookRepo.markOpened(bookID: fetched.id) {
                _ = marked
            }
            if book?.status == .unread {
                book?.status = .reading
            }
            startActivityTracking()
        } catch {
            loadError = "Could not open this book."
        }
    }

    private func makeNavigator(publication: Publication, initialLocation: Locator?) throws -> EPUBNavigatorViewController {
        var config = EPUBNavigatorViewController.Configuration(
            preferences: EPUBPreferencesMapper.preferences(
                for: resolved,
                twoPageSpreadEnabled: appModel.defaults.twoPageSpreadEnabled,
                highContrastText: appModel.defaults.highContrastText,
                imageFilter: appModel.defaults.imageFilter
            ),
            editingActions: [],
            disablePageTurnsWhileScrolling: false,
            contentInset: [
                .compact: (top: 24, bottom: 36),
                .regular: (top: 34, bottom: 46),
            ],
            preloadPreviousPositionCount: 2,
            preloadNextPositionCount: 4,
            decorationTemplates: HTMLDecorationTemplate.defaultTemplates(alpha: 0.28),
            fontFamilyDeclarations: RectoFontDeclarations.make()
        )
        config.debugState = false
        let navigator = try EPUBNavigatorViewController(
            publication: publication,
            initialLocation: initialLocation,
            config: config
        )
        navigator.view.backgroundColor = UIColor(hex: themeSpec.backgroundHex)
        return navigator
    }

    private func setupNavigator(_ navigator: EPUBNavigatorViewController) {
        navigator.delegate = self
        interactivePageCurlController?.teardown()
        interactivePageCurlController = nil
        pageTurnSwipeController?.uninstall()

        // 1. Image taps are consumed before the generic tap observer.
        navigator.addObserver(.activate { [weak self] event in
            guard let self else { return false }
            return self.handleActivate(event)
        })
        // 2. Tap zones / HUD toggle.
        navigator.addObserver(.tap { [weak self] event in
            guard let self else { return false }
            return self.handleTap(at: event.location)
        })

        navigator.observeDecorationInteractions(inGroup: decorationGroup) { [weak self] event in
            self?.handleDecorationActivated(event)
        }

        pageCurlController = PageCurlTransitionController(host: navigator)

        let interactive = InteractivePageCurlController(host: navigator)
        interactive.canBeginTurn = { [weak self] forward in
            self?.canCurlTurnPage(forward: forward) ?? false
        }
        interactive.isRTL = { [weak self] in
            self?.navigator?.presentation.readingProgression == ReadingProgression.rtl
        }
        interactive.movePage = { [weak navigator] forward in
            guard let navigator else { return false }
            let options = NavigatorGoOptions(animated: false)
            return forward
                ? await navigator.goForward(options: options)
                : await navigator.goBackward(options: options)
        }
        interactive.backgroundColor = { [weak self] in
            guard let self else { return .systemBackground }
            return UIColor(hex: self.themeSpec.backgroundHex)
        }
        interactive.onTurnFinished = { [weak self] in
            self?.configurePageTurnScrollViews()
        }
        interactivePageCurlController = interactive

        // Reduce Motion skips the interactive curl; keep the simple swipe
        // recognizer as the non-animated fallback.
        let swipeController = PageTurnSwipeController()
        swipeController.shouldBegin = { [weak self] in
            guard let self, UIAccessibility.isReduceMotionEnabled else { return false }
            return self.canSwipeTurnPage()
        }
        swipeController.onSwipe = { [weak self] movedLeft in
            guard let self else { return }
            let isRTL = self.navigator?.presentation.readingProgression == .rtl
            let forward = isRTL ? !movedLeft : movedLeft
            self.requestPageTurn(forward: forward)
        }
        swipeController.install(on: navigator.view)
        pageTurnSwipeController = swipeController
        DispatchQueue.main.async { [weak self] in
            self?.configurePageTurnScrollViews()
        }

        let controller = EdgeBrightnessController(
            view: navigator.view,
            isEnabled: { [weak self] in self?.appModel.defaults.brightnessEdgeEnabled ?? false },
            onIndicator: { [weak self] value in self?.brightnessFeedback = value }
        )
        controller.install()
        brightnessController = controller
    }

    private func rebuildNavigator(preserving locator: Locator?) {
        guard let publication else { return }
        guard let newNavigator = try? makeNavigator(publication: publication, initialLocation: locator) else { return }
        navigator = newNavigator
        setupNavigator(newNavigator)
        applyDecorations()
    }

    private func loadOutline(_ publication: Publication) async {
        readingOrderURLs = publication.readingOrder.map { $0.url().string }

        var rawTOC: [Link] = []
        switch await publication.tableOfContents() {
        case let .success(links):
            rawTOC = links
        case .failure:
            rawTOC = []
        }

        if rawTOC.isEmpty {
            tocEntries = publication.readingOrder.enumerated().map { index, link in
                let title = "Section \(index + 1)"
                tocTitleByHref[link.url().string] = title
                return TOCEntry(title: title, link: link, children: [])
            }
        } else {
            tocEntries = buildTOC(rawTOC)
            fillTitleMap(rawTOC)
        }

        for (index, link) in publication.readingOrder.enumerated() {
            let key = link.url().string
            if tocTitleByHref[key] == nil {
                tocTitleByHref[key] = "Section \(index + 1)"
            }
        }

        switch await publication.positionsByReadingOrder() {
        case let .success(groups):
            positionsByReadingOrder = groups
            allPositions = groups.flatMap { $0 }.sorted {
                ($0.locations.totalProgression ?? 0) < ($1.locations.totalProgression ?? 0)
            }
        case .failure:
            positionsByReadingOrder = []
            allPositions = []
        }
        bookPositionCount = max(allPositions.count, 1)

        var marks: [Double] = []
        for entry in tocEntries {
            guard let link = entry.link, let locator = await publication.locate(link) else { continue }
            if let progression = locator.locations.totalProgression, progression > 0.001, progression < 0.999 {
                marks.append((progression * 10000).rounded() / 10000)
            }
        }
        if marks.isEmpty {
            marks = positionsByReadingOrder.compactMap { $0.first?.locations.totalProgression }
                .filter { $0 > 0.001 && $0 < 0.999 }
                .map { ($0 * 10000).rounded() / 10000 }
        }
        chapterMarks = Array(Set(marks)).sorted()
    }

    private func buildTOC(_ links: [Link]) -> [TOCEntry] {
        links.map { link in
            let trimmed = link.title?.trimmingCharacters(in: .whitespacesAndNewlines)
            let title = (trimmed?.isEmpty == false ? trimmed : nil) ?? "Untitled"
            return TOCEntry(title: title, link: link, children: buildTOC(link.children))
        }
    }

    private func fillTitleMap(_ links: [Link]) {
        for link in links {
            let trimmed = link.title?.trimmingCharacters(in: .whitespacesAndNewlines)
            if let trimmed, !trimmed.isEmpty {
                tocTitleByHref[link.url().string] = trimmed
            }
            fillTitleMap(link.children)
        }
    }

    // MARK: Comic

    private func loadComic(fetched: Book, publication: Publication) async {
        comicPages = publication.readingOrder
        comicDetectedIsRTL = publication.metadata.readingProgression == .rtl
        comicSettings = ComicReaderSettings.load(bookID: fetched.id)
        bookPositionCount = max(comicPages.count, 1)

        guard !comicPages.isEmpty else {
            loadError = "This comic has no readable pages."
            return
        }

        tocEntries = comicPages.enumerated().map { index, link in
            TOCEntry(title: "Page \(index + 1)", link: link, children: [])
        }
        chapterMarks = []

        let progress = try? await container.bookRepo.progress(forBookID: fetched.id)
        var initialLocator: Locator? = progress.flatMap { LocatorCodec.decode($0.locatorJson) }
        if let target = session.target {
            switch target {
            case let .annotation(annotationID):
                if let annotation = annotations.first(where: { $0.id == annotationID }),
                   let locator = LocatorCodec.decode(annotation.locatorJson) {
                    initialLocator = locator
                } else if let fetchedAnnotation = try? await container.annotationRepo.annotation(id: annotationID),
                          let locator = LocatorCodec.decode(fetchedAnnotation.locatorJson) {
                    initialLocator = locator
                }
            case let .progression(progression):
                initialLocator = comicLocator(forPage: pageIndex(forProgression: progression))
            }
        }

        let restored = initialLocator.flatMap { comicPageIndex(from: $0) } ?? 0
        let clamped = min(max(restored, 0), comicPages.count - 1)
        comicPageIndex = clamped
        if let locator = comicLocator(forPage: clamped) {
            applyComicPosition(locator: locator, pageIndex: clamped, scheduleSave: false)
        }
        bookPosition = clamped + 1
        bookPositionCount = max(comicPages.count, 1)
    }

    private func pageIndex(forProgression progression: Double) -> Int {
        let count = max(comicPages.count, 1)
        let clamped = min(max(progression, 0), 1)
        let raw = Int((clamped * Double(count) + 0.000_001).rounded(.down))
        return min(max(raw, 0), count - 1)
    }

    private func comicPageIndex(from locator: Locator) -> Int? {
        let count = comicPages.count
        guard count > 0 else { return 0 }
        let href = locator.href.string
        if let index = comicPages.firstIndex(where: { $0.url().string == href || $0.href == href }) {
            return index
        }
        let baseHref = href.split(separator: "?", maxSplits: 1).first.map(String.init) ?? href
        if let index = comicPages.firstIndex(where: { link in
            let linkHref = link.url().string
            return linkHref == baseHref
                || linkHref.removingPercentEncoding == baseHref.removingPercentEncoding
        }) {
            return index
        }
        if let position = locator.locations.position, position >= 1 {
            return min(max(position - 1, 0), count - 1)
        }
        if let total = locator.locations.totalProgression {
            return pageIndex(forProgression: total)
        }
        if let progression = locator.locations.progression {
            return pageIndex(forProgression: progression)
        }
        return nil
    }

    private func comicLocator(forPage index: Int) -> Locator? {
        guard comicPages.indices.contains(index) else { return nil }
        let link = comicPages[index]
        let count = max(comicPages.count, 1)
        let mediaType = link.mediaType ?? MediaType("image/*")!
        return Locator(
            href: link.url(),
            mediaType: mediaType,
            title: "Page \(index + 1) of \(count)",
            locations: Locator.Locations(
                totalProgression: Double(index) / Double(count),
                position: index + 1
            )
        )
    }

    private func applyComicPosition(locator: Locator, pageIndex: Int, scheduleSave: Bool) {
        let count = max(comicPages.count, 1)
        currentLocation = locator
        lastKnownLocation = locator
        let progression = min(max(locator.locations.totalProgression ?? 0, 0), 1)
        totalProgression = progression
        chapterProgression = progression
        chapterTitle = "Page \(pageIndex + 1) of \(count)"
        chapterPage = pageIndex + 1
        chapterPageCount = count
        bookPosition = pageIndex + 1
        bookPositionCount = count
        activityTracker.activity(progression: progression, at: Date())
        if scheduleSave {
            scheduleProgressSave()
        }
    }

    private func setComicPage(_ index: Int, scheduleSave: Bool) {
        guard isComic, !comicPages.isEmpty else { return }
        let clamped = min(max(index, 0), comicPages.count - 1)
        let changed = clamped != comicPageIndex
        comicPageIndex = clamped
        guard let locator = comicLocator(forPage: clamped) else { return }
        applyComicPosition(locator: locator, pageIndex: clamped, scheduleSave: scheduleSave && changed)
    }

    func updateComicPage(_ index: Int) {
        setComicPage(index, scheduleSave: true)
    }

    func setComicSettings(_ settings: ComicReaderSettings) {
        comicSettings = settings
        ComicReaderSettings.save(settings, bookID: session.bookID)
    }

    func toggleComicHUD() {
        recordReadingTouch()
        hudVisible.toggle()
    }

    func notifyComicInteraction() {
        recordReadingTouch()
    }

    func setBrightnessFeedback(_ value: CGFloat?) {
        brightnessFeedback = value
    }

    // MARK: Position

    private func chapterTitle(for locator: Locator) -> String {
        if let title = locator.title?.trimmingCharacters(in: .whitespacesAndNewlines), !title.isEmpty {
            return title
        }
        let href = locator.href.string
        if let title = tocTitleByHref[href], !title.isEmpty {
            return title
        }
        if let index = readingOrderURLs.firstIndex(of: href) {
            return "Section \(index + 1)"
        }
        return "Section"
    }

    private func updatePosition(from locator: Locator) {
        currentLocation = locator
        lastKnownLocation = locator
        let progression = locator.locations.totalProgression ?? totalProgression
        totalProgression = min(max(progression, 0), 1)
        chapterProgression = locator.locations.progression ?? chapterProgression
        chapterTitle = chapterTitle(for: locator)

        let href = locator.href.string
        if let readingIndex = readingOrderURLs.firstIndex(of: href) {
            let group = readingIndex < positionsByReadingOrder.count ? positionsByReadingOrder[readingIndex] : []
            chapterPageCount = max(group.count, 1)
            if let position = locator.locations.position,
               let index = group.firstIndex(where: { $0.locations.position == position }) {
                chapterPage = index + 1
            } else if !group.isEmpty {
                let target = locator.locations.progression ?? 0
                let index = group.enumerated().min { lhs, rhs in
                    abs((lhs.element.locations.progression ?? 0) - target) < abs((rhs.element.locations.progression ?? 0) - target)
                }?.offset ?? 0
                chapterPage = min(max(index + 1, 1), chapterPageCount)
            } else {
                chapterPage = 1
            }
        } else {
            chapterPage = 1
            chapterPageCount = 1
        }

        bookPositionCount = max(allPositions.count, 1)
        if let position = locator.locations.position {
            bookPosition = min(max(position, 1), bookPositionCount)
        } else if !allPositions.isEmpty {
            let index = allPositions.firstIndex { ($0.locations.totalProgression ?? 0) >= totalProgression } ?? (allPositions.count - 1)
            bookPosition = min(max(index + 1, 1), bookPositionCount)
        } else {
            bookPosition = min(max(Int((totalProgression * Double(bookPositionCount)).rounded()), 1), bookPositionCount)
        }
        activityTracker.activity(progression: totalProgression, at: Date())
        configurePageTurnScrollViews()
        if !isComic {
            refreshChapterWordCountIfNeeded(for: href)
        }
    }

    private func refreshChapterWordCountIfNeeded(for href: String) {
        let baseHref = href.split(separator: "#").first.map(String.init) ?? href
        if let cached = chapterWordCountsByHref[baseHref] {
            if currentChapterWordCount != cached {
                currentChapterWordCount = cached
            }
            return
        }
        currentChapterWordCount = nil
        chapterWordCountTask?.cancel()
        guard let publication,
              let link = publication.readingOrder.first(where: {
                  let candidate = $0.url().string.split(separator: "#").first.map(String.init) ?? $0.url().string
                  return candidate == baseHref || candidate.removingPercentEncoding == baseHref.removingPercentEncoding
              })
        else { return }
        chapterWordCountTask = Task { @MainActor [weak self] in
            guard let resource = publication.get(link),
                  case let .success(html) = await resource.read().asString(),
                  !Task.isCancelled
            else { return }
            let words = ReelBeatExtractor.wordCount(inHTML: html)
            guard let self, !Task.isCancelled else { return }
            self.chapterWordCountsByHref[baseHref] = words
            self.currentChapterWordCount = words
        }
    }

    private func nearestPosition(to progression: Double) -> Locator? {
        let clamped = min(max(progression, 0), 1)
        return allPositions.min {
            abs(($0.locations.totalProgression ?? 0) - clamped) < abs(($1.locations.totalProgression ?? 0) - clamped)
        }
    }

    // MARK: Progress persistence

    private func scheduleProgressSave() {
        progressSaveTask?.cancel()
        progressSaveTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 500_000_000)
            guard !Task.isCancelled else { return }
            await self?.saveCurrentProgress()
        }
    }

    func persistProgressNow() {
        progressSaveTask?.cancel()
        Task { @MainActor [weak self] in
            await self?.saveCurrentProgress()
        }
    }

    func updateReelPosition(
        locator: Locator,
        totalProgression: Double,
        chapterProgression: Double,
        chapterTitle: String
    ) {
        currentLocation = locator
        lastKnownLocation = locator
        self.totalProgression = min(max(totalProgression, 0), 1)
        self.chapterProgression = min(max(chapterProgression, 0), 1)
        if !chapterTitle.isEmpty {
            self.chapterTitle = chapterTitle
        }
        activityTracker.activity(progression: self.totalProgression, at: Date())
        scheduleProgressSave()
    }

    private func saveCurrentProgress() async {
        guard let book else { return }
        let locator = isReelModeActive
            ? (currentLocation ?? navigator?.currentLocation)
            : (navigator?.currentLocation ?? currentLocation)
        guard let locator else { return }
        let progress = ReadingProgress(
            bookId: book.id,
            locatorJson: LocatorCodec.encode(locator),
            totalProgression: locator.locations.totalProgression ?? totalProgression,
            chapterTitle: chapterTitle(for: locator),
            chapterProgression: locator.locations.progression ?? chapterProgression,
            deviceId: container.deviceID,
            updatedAtMs: nowMs()
        )
        try? await container.bookRepo.saveProgress(progress)
    }

    // MARK: Reading activity

    private func startActivityTracking() {
        guard isForeground, let book, loadError == nil, navigator != nil || !comicPages.isEmpty, !activityTracker.isActive else { return }
        activityTracker.start(bookID: book.id, progression: totalProgression, at: Date())
    }

    private func recordReadingTouch() {
        activityTracker.touch(at: Date())
    }

    /// Applies foreground transitions from the presenting view. Persists the
    /// current stretch on leaving the foreground and resumes a new one on
    /// return, including when load finishes while the scene is inactive.
    func updateScenePhase(isActive: Bool) {
        isForeground = isActive
        if isActive {
            resumeActivity()
        } else {
            persistProgressNow()
            pauseActivity()
        }
    }

    /// Pauses tracking when the reader leaves the foreground, persisting the
    /// completed stretch without blocking the transition.
    private func pauseActivity() {
        guard let session = activityTracker.pause(at: Date()) else { return }
        persistActivitySession(session)
    }

    /// Resumes tracking when the reader returns to the foreground.
    private func resumeActivity() {
        guard isForeground, let book, loadError == nil, navigator != nil || !comicPages.isEmpty, !activityTracker.isActive else { return }
        activityTracker.resume(bookID: book.id, progression: totalProgression, at: Date())
    }

    /// Ends the active stretch and waits for all queued session saves. Safe to
    /// call more than once (close and onDisappear both invoke it).
    func finishActivity() async {
        if let session = activityTracker.finish(at: Date()) {
            persistActivitySession(session)
        }
        await activitySaveTask?.value
    }

    private func persistActivitySession(_ session: ReadingSession) {
        let repo = container.bookRepo
        let previous = activitySaveTask
        activitySaveTask = Task {
            _ = await previous?.value
            try? await repo.saveReadingSession(session)
        }
    }

    func close() async {
        progressSaveTask?.cancel()
        comicPageTurnHandler = nil
        await finishActivity()
        await saveCurrentProgress()
        pillHideTask?.cancel()
        chapterWordCountTask?.cancel()
        appModel.closeReader()
    }

    // MARK: Footer / HUD

    func cycleFooterMode() {
        footerMode = footerMode.next
        RectoHaptics.selection(enabled: appModel.defaults.hapticsEnabled)
    }

    var footerRightText: String {
        let percent = RectoFormatting.percent(totalProgression)
        if isComic {
            switch footerMode {
            case .chapterAndBook:
                return percent
            case .bookLocation:
                return "\(bookPosition) / \(bookPositionCount) · \(percent)"
            case .hidden:
                return percent
            }
        }
        switch footerMode {
        case .chapterAndBook:
            if let eta = estimatedChapterTimeRemaining {
                return "Ch. p. \(chapterPage) / \(chapterPageCount) · \(eta) · \(percent)"
            }
            return "Ch. p. \(chapterPage) / \(chapterPageCount) · \(percent)"
        case .bookLocation:
            if let eta = estimatedBookTimeRemaining {
                return "Loc \(bookPosition) / \(bookPositionCount) · \(eta) · \(percent)"
            }
            return "Loc \(bookPosition) / \(bookPositionCount) · \(percent)"
        case .hidden:
            return percent
        }
    }

    var estimatedChapterTimeRemaining: String? {
        guard !isComic,
              let words = currentChapterWordCount,
              words > 0,
              measuredWordsPerMinute > 0
        else { return nil }
        let clampedProg = min(max(chapterProgression, 0), 1)
        guard clampedProg < 1 else { return nil }
        let remainingWords = Double(words) * (1 - clampedProg)
        let minutes = Int((remainingWords / measuredWordsPerMinute).rounded())
        return ReadingPaceCalculator.formatTimeRemaining(minutes: minutes)
    }

    var estimatedBookTimeRemaining: String? {
        guard !isComic,
              let minutes = ReadingPaceCalculator.estimatedBookMinutesRemaining(
                wordCount: book?.wordCount,
                totalProgression: totalProgression,
                wordsPerMinute: measuredWordsPerMinute
              )
        else { return nil }
        return ReadingPaceCalculator.formatTimeRemaining(minutes: minutes)
    }

    // MARK: Tap / input

    private func handleActivate(_ event: PointerEvent) -> Bool {
        guard let target = event.targetElement else { return false }
        if let image = target.content as? ImageContentElement {
            openLightbox(for: image, targetFrame: target.frame)
            return true
        }
        if let svg = target.content as? SVGContentElement {
            lightbox = LightboxPayload(
                imageData: nil,
                svg: svg.svg,
                caption: svg.caption,
                title: svg.caption
            )
            hudVisible = false
            return true
        }
        return false
    }

    private func openLightbox(for image: ImageContentElement, targetFrame: CGRect) {
        guard let publication, let resource = publication.get(image.embeddedLink) else { return }
        let caption = image.text
        let linkURL = image.embeddedLink.url().string.lowercased()
        let isSVGLink = image.embeddedLink.mediaType?.matches(.svg) == true
            || linkURL.hasSuffix(".svg")
        Task { @MainActor [weak self] in
            if case let .success(data) = await resource.read() {
                let looksLikeSVG = isSVGLink
                    || String(data: data.prefix(256), encoding: .utf8)?.lowercased().contains("<svg") == true
                if looksLikeSVG, let svgString = String(data: data, encoding: .utf8) {
                    self?.lightbox = LightboxPayload(
                        imageData: nil,
                        svg: svgString,
                        caption: caption,
                        title: caption
                    )
                } else {
                    self?.lightbox = LightboxPayload(
                        imageData: data,
                        svg: nil,
                        caption: caption,
                        title: caption
                    )
                }
                self?.hudVisible = false
            }
        }
    }

    private func handleTap(at point: CGPoint) -> Bool {
        recordReadingTouch()
        if selectionDraft != nil {
            navigator?.clearSelection()
            selectionDraft = nil
            return true
        }
        if activeHighlightID != nil {
            activeHighlightID = nil
            activeHighlightFrame = nil
            return true
        }
        if hudVisible {
            hudVisible = false
            return true
        }
        guard let navigator else { return false }
        if resolved.flowMode == .scroll {
            hudVisible = true
            return true
        }
        let width = max(navigator.view.bounds.width, 1)
        let x = point.x
        let isRTL = navigator.presentation.readingProgression == .rtl
        switch appModel.defaults.tapZoneMode {
        case .swipeOnly:
            hudVisible = true
        case .standard:
            if x < width * 0.25 {
                if isRTL {
                    goForward()
                } else {
                    goBackward()
                }
            } else if x > width * 0.75 {
                if isRTL {
                    goBackward()
                } else {
                    goForward()
                }
            } else {
                hudVisible = true
            }
        case .oneHandedForward:
            if x < width * 0.25 || x > width * 0.75 {
                goForward()
            } else {
                hudVisible = true
            }
        }
        return true
    }

    func handleVolumePageTurn(forward: Bool) {
        guard selectionDraft == nil, activeHighlightID == nil else { return }
        if forward {
            goForward()
        } else {
            goBackward()
        }
    }

    func goForward() {
        if isComic {
            if comicPageTurnHandler?(true) == true { return }
            guard !comicPages.isEmpty else { return }
            setComicPage(comicPageIndex + 1, scheduleSave: true)
            return
        }
        requestPageTurn(forward: true)
    }

    func goBackward() {
        if isComic {
            if comicPageTurnHandler?(false) == true { return }
            guard !comicPages.isEmpty else { return }
            setComicPage(comicPageIndex - 1, scheduleSave: true)
            return
        }
        requestPageTurn(forward: false)
    }

    private func canSwipeTurnPage() -> Bool {
        resolved.flowMode != .scroll
            && selectionDraft == nil
            && activeHighlightID == nil
            && activeSheet == nil
            && loadError == nil
            && !isLoading
            && navigator?.view.window != nil
            && interactivePageCurlController?.isBusy != true
    }

    private func canCurlTurnPage(forward: Bool) -> Bool {
        guard canSwipeTurnPage(),
              !UIAccessibility.isReduceMotionEnabled,
              pageTurnTask == nil
        else { return false }
        // Do not start a curl past the first or last page; Readium has no
        // destination to show underneath the turning sheet.
        if forward {
            return bookPosition < bookPositionCount
        }
        return bookPosition > 1
    }

    private func configurePageTurnScrollViews() {
        guard let view = navigator?.view else { return }
        pageTurnSwipeController?.configureScrollViews(in: view)
        interactivePageCurlController?.configureScrollViews(in: view)
    }

    private func requestPageTurn(forward: Bool) {
        guard let navigator else { return }
        guard pageTurnTask == nil, interactivePageCurlController?.isBusy != true else { return }
        pageTurnTask = Task { @MainActor [weak self] in
            await self?.performPageTurn(forward: forward, navigator: navigator)
            self?.pageTurnTask = nil
        }
    }

    private func performPageTurn(
        forward: Bool,
        navigator: EPUBNavigatorViewController
    ) async {
        guard resolved.flowMode != .scroll else {
            if forward {
                _ = await navigator.goForward(options: .animated)
            } else {
                _ = await navigator.goBackward(options: .animated)
            }
            return
        }

        guard !UIAccessibility.isReduceMotionEnabled, navigator.view.window != nil else {
            let options = NavigatorGoOptions(animated: false)
            if forward {
                _ = await navigator.goForward(options: options)
            } else {
                _ = await navigator.goBackward(options: options)
            }
            return
        }

        guard let curl = pageCurlController else {
            let options = NavigatorGoOptions(animated: true)
            if forward {
                _ = await navigator.goForward(options: options)
            } else {
                _ = await navigator.goBackward(options: options)
            }
            return
        }
        guard let hostView = navigator.view else { return }
        guard let oldSnapshot = curl.snapshotCurrentPage() else {
            let options = NavigatorGoOptions(animated: true)
            if forward {
                _ = await navigator.goForward(options: options)
            } else {
                _ = await navigator.goBackward(options: options)
            }
            return
        }

        oldSnapshot.frame = hostView.bounds
        oldSnapshot.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        oldSnapshot.isUserInteractionEnabled = false
        hostView.addSubview(oldSnapshot)
        hostView.isUserInteractionEnabled = false
        defer {
            hostView.isUserInteractionEnabled = true
        }

        let options = NavigatorGoOptions(animated: false)
        let moved = forward
            ? await navigator.goForward(options: options)
            : await navigator.goBackward(options: options)
        guard moved else {
            oldSnapshot.removeFromSuperview()
            return
        }

        // Let WebKit commit the destination spread while the old page covers it.
        try? await Task.sleep(nanoseconds: 55_000_000)
        if Task.isCancelled {
            oldSnapshot.removeFromSuperview()
            return
        }
        oldSnapshot.removeFromSuperview()
        guard let newSnapshot = curl.snapshotUpdatedPage() else { return }

        let direction: UIPageViewController.NavigationDirection = forward ? .forward : .reverse
        let background = UIColor(hex: themeSpec.backgroundHex)
        await withCheckedContinuation { continuation in
            curl.animate(
                from: oldSnapshot,
                to: newSnapshot,
                direction: direction,
                background: background
            ) {
                continuation.resume()
            }
        }
        configurePageTurnScrollViews()
    }

    // MARK: Jump stack

    func jump(to target: Locator) async {
        if isComic {
            guard let index = comicPageIndex(from: target), let locator = comicLocator(forPage: index) else { return }
            let previous = currentLocation
            if let previous, previous != locator {
                pushJump(from: previous)
            }
            setComicPage(index, scheduleSave: true)
            hudVisible = false
            RectoHaptics.selection(enabled: appModel.defaults.hapticsEnabled)
            return
        }
        guard let navigator else { return }
        let previous = navigator.currentLocation ?? currentLocation
        if let previous, previous != target {
            pushJump(from: previous)
        }
        programmaticJumpInFlight = true
        _ = await navigator.go(to: target, options: .none)
        programmaticJumpInFlight = false
        hudVisible = false
        RectoHaptics.selection(enabled: appModel.defaults.hapticsEnabled)
    }

    func jump(toLink link: Link) async {
        guard let publication else { return }
        if let locator = await publication.locate(link) {
            await jump(to: locator)
        }
    }

    func jump(toEntry entry: TOCEntry) async {
        guard let link = entry.link else { return }
        await jump(toLink: link)
    }

    func jump(toAnnotation annotation: Annotation) async {
        guard let locator = LocatorCodec.decode(annotation.locatorJson) else { return }
        await jump(to: locator)
    }

    func jump(toBookmark bookmark: Bookmark) async {
        guard let locator = LocatorCodec.decode(bookmark.locatorJson) else { return }
        await jump(to: locator)
    }

    func jumpToProgress(_ progress: Double) async {
        let clamped = min(max(progress, 0), 1)
        if isComic {
            let index = pageIndex(forProgression: clamped)
            if let locator = comicLocator(forPage: index) {
                await jump(to: locator)
            }
            return
        }
        if let locator = await publication?.locate(progression: clamped) {
            await jump(to: locator)
            return
        }
        if let nearest = nearestPosition(to: clamped) {
            await jump(to: nearest)
        }
    }

    func scrub(to progress: Double) async {
        await jumpToProgress(progress)
    }

    func scrub(toFraction fraction: Double) async {
        await jumpToProgress(fraction)
    }

    func seek(toFraction fraction: Double) async {
        await jumpToProgress(fraction)
    }

    private func pushJump(from previous: Locator) {
        let point = JumpPoint(
            locator: previous,
            chapterTitle: chapterTitle(for: previous),
            progression: previous.locations.totalProgression ?? totalProgression
        )
        jumpStack.append(point)
        showPill(point)
    }

    private func showPill(_ point: JumpPoint) {
        backPill = point
        pillHideTask?.cancel()
        pillHideTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 12_000_000_000)
            guard !Task.isCancelled else { return }
            if self?.backPill?.id == point.id {
                self?.backPill = nil
            }
        }
    }

    func dismissBackPill() {
        pillHideTask?.cancel()
        backPill = nil
    }

    func popJump() {
        guard let target = jumpStack.popLast() else { return }
        backPill = nil
        if isComic {
            if let index = comicPageIndex(from: target.locator) {
                setComicPage(index, scheduleSave: true)
            }
            if let next = jumpStack.last {
                showPill(next)
            }
            RectoHaptics.selection(enabled: appModel.defaults.hapticsEnabled)
            return
        }
        guard let navigator else { return }
        programmaticJumpInFlight = true
        Task { @MainActor [weak self] in
            _ = await navigator.go(to: target.locator, options: .none)
            self?.programmaticJumpInFlight = false
            if let next = self?.jumpStack.last {
                self?.showPill(next)
            }
            RectoHaptics.selection(enabled: self?.appModel.defaults.hapticsEnabled ?? false)
        }
    }

    // MARK: Typography

    func previewTypography(scope: TypographyScope, draft: ResolvedTypography) {
        let clamped = draft.clamped()
        let previewResolved: ResolvedTypography
        switch scope {
        case .all:
            var previewDefaults = appModel.defaults
            previewDefaults.typography = clamped
            previewResolved = previewDefaults.resolved(overrides: overrides)
        case .book:
            var previewOverrides = overrides ?? BookTypographyOverrides(bookId: book?.id ?? "")
            previewOverrides.store(clamped, defaults: appModel.defaults)
            previewResolved = appModel.defaults.resolved(overrides: previewOverrides.hasAnyOverride ? previewOverrides : nil)
        }
        applyResolved(previewResolved)
    }

    func commitBookTypography(_ draft: ResolvedTypography) async {
        guard let book else { return }
        var updated = overrides ?? BookTypographyOverrides(bookId: book.id)
        updated.store(draft, defaults: appModel.defaults)
        updated.updatedAtMs = nowMs()
        try? await container.bookRepo.saveTypographyOverrides(updated)
        overrides = updated.hasAnyOverride ? updated : nil
        applyResolved(appModel.defaults.resolved(overrides: overrides))
    }

    func resetBookTypography() async {
        guard let book else { return }
        try? await container.bookRepo.deleteTypographyOverrides(bookID: book.id)
        overrides = nil
        applyResolved(appModel.defaults.typography.clamped())
    }

    func refreshFromGlobalDefaults() {
        let freshOverrides = overrides
        applyResolved(appModel.defaults.resolved(overrides: freshOverrides))
    }

    private func applyResolved(_ newResolved: ResolvedTypography) {
        let clamped = newResolved.clamped()
        let old = resolved
        resolved = clamped
        cssProvider?.update(mode: clamped.cssMode, resolved: clamped)
        guard let navigator else { return }
        let strictCSSChanged = clamped.cssMode == .strict
            && (old.themeId != clamped.themeId || old.fontFamily != clamped.fontFamily)
        let needsCSSReload = old.cssMode != clamped.cssMode || strictCSSChanged
        if needsCSSReload {
            rebuildNavigator(preserving: navigator.currentLocation ?? currentLocation)
        } else {
            navigator.submitPreferences(
                EPUBPreferencesMapper.preferences(
                    for: clamped,
                    twoPageSpreadEnabled: appModel.defaults.twoPageSpreadEnabled,
                    highContrastText: appModel.defaults.highContrastText,
                    imageFilter: appModel.defaults.imageFilter
                )
            )
            navigator.view.backgroundColor = UIColor(hex: themeSpec.backgroundHex)
        }
        if old.themeId != clamped.themeId {
            applyDecorations()
        }
    }

    // MARK: Decorations

    func applyDecorations() {
        guard let navigator else { return }
        let inkTheme = resolved.themeId
        let decorations: [Decoration] = annotations.compactMap { annotation in
            guard let locator = LocatorCodec.decode(annotation.locatorJson) else { return nil }
            let ink = RectoHighlightSpecs.spec(for: annotation.colorKey)
            let tint = ink.baseUIColor(for: inkTheme)
            let style: Decoration.Style = annotation.style == .underline
                ? .underline(tint: tint)
                : .highlight(tint: tint)
            return Decoration(id: annotation.id, locator: locator, style: style)
        }
        navigator.apply(decorations: decorations, in: decorationGroup)
    }

    private func handleDecorationActivated(_ event: OnDecorationActivatedEvent) {
        let id = event.decoration.id
        guard annotations.contains(where: { $0.id == id }) else { return }
        selectionDraft = nil
        activeHighlightID = id
        activeHighlightFrame = event.rect
        hudVisible = false
    }

    func cancelSelection() {
        navigator?.clearSelection()
        selectionDraft = nil
    }

    func dismissHighlightOverlay() {
        activeHighlightID = nil
        activeHighlightFrame = nil
    }

    // MARK: Annotation actions

    @discardableResult
    func commitSelection(color: HighlightColorKey, style: AnnotationStyle) async -> Annotation? {
        guard let draft = selectionDraft, let book else { return nil }
        navigator?.clearSelection()
        selectionDraft = nil
        lastUsedColor = color
        let now = nowMs()
        let annotation = Annotation(
            bookId: book.id,
            locatorJson: LocatorCodec.encode(draft.locator),
            totalProgression: draft.totalProgression,
            chapterTitle: draft.chapterTitle,
            quoteExact: draft.text,
            quotePrefix: draft.prefix,
            quoteSuffix: draft.suffix,
            noteBody: nil,
            colorKey: color,
            style: style,
            deviceId: container.deviceID,
            createdAtMs: now,
            updatedAtMs: now
        )
        do {
            try await container.annotationRepo.save(annotation)
            annotations.append(annotation)
            sortAnnotations()
            applyDecorations()
            RectoHaptics.impact(.light, enabled: appModel.defaults.hapticsEnabled)
            return annotation
        } catch {
            return nil
        }
    }

    func startNoteFromSelection() {
        Task { @MainActor [weak self] in
            guard let self else { return }
            if let annotation = await self.commitSelection(color: self.lastUsedColor, style: self.selectedStyle) {
                self.activeSheet = .note(annotation)
            }
        }
    }

    func copySelection() {
        guard let draft = selectionDraft else { return }
        UIPasteboard.general.string = draft.text
        navigator?.clearSelection()
        selectionDraft = nil
    }

    func defineSelection() {
        guard let draft = selectionDraft else { return }
        let term = draft.text
        navigator?.clearSelection()
        selectionDraft = nil
        DictionaryPresenter.present(term: term)
    }

    func updateAnnotationColor(annotationID: String, color: HighlightColorKey) {
        guard let index = annotations.firstIndex(where: { $0.id == annotationID }) else { return }
        annotations[index].colorKey = color
        annotations[index].updatedAtMs = nowMs()
        let updated = annotations[index]
        applyDecorations()
        RectoHaptics.selection(enabled: appModel.defaults.hapticsEnabled)
        Task { try? await container.annotationRepo.save(updated) }
    }

    func updateNote(annotationID: String, noteBody: String) async {
        guard let index = annotations.firstIndex(where: { $0.id == annotationID }) else { return }
        let trimmed = noteBody.trimmingCharacters(in: .whitespacesAndNewlines)
        annotations[index].noteBody = trimmed.isEmpty ? nil : trimmed
        annotations[index].updatedAtMs = nowMs()
        let updated = annotations[index]
        try? await container.annotationRepo.save(updated)
    }

    func deleteAnnotation(id: String) {
        annotations.removeAll { $0.id == id }
        activeHighlightID = nil
        activeHighlightFrame = nil
        if case let .note(ann)? = activeSheet, ann.id == id {
            activeSheet = nil
        }
        applyDecorations()
        Task { _ = try? await container.annotationRepo.delete(annotationID: id) }
    }

    func editNote(for annotation: Annotation) {
        activeHighlightID = nil
        activeHighlightFrame = nil
        activeSheet = .note(annotation)
    }

    func copyPassage(for annotation: Annotation) {
        UIPasteboard.general.string = annotation.quoteExact
    }

    private func sortAnnotations() {
        annotations.sort {
            if $0.totalProgression != $1.totalProgression { return $0.totalProgression < $1.totalProgression }
            if $0.createdAtMs != $1.createdAtMs { return $0.createdAtMs < $1.createdAtMs }
            return $0.id < $1.id
        }
    }

    // MARK: Bookmarks

    private func matchingBookmark(for locator: Locator) -> Bookmark? {
        let href = locator.href.string
        let progression = locator.locations.totalProgression ?? totalProgression
        return bookmarks.first { bookmark in
            guard let bookmarkLocator = LocatorCodec.decode(bookmark.locatorJson) else {
                return bookmark.totalProgression == progression
            }
            return bookmarkLocator.href.string == href && abs(bookmark.totalProgression - progression) <= 0.002
        }
    }

    func toggleBookmark() async {
        guard let book else { return }
        guard let locator = navigator?.currentLocation ?? currentLocation else { return }
        if let existing = matchingBookmark(for: locator) {
            bookmarks.removeAll { $0.id == existing.id }
            _ = try? await container.annotationRepo.deleteBookmark(id: existing.id)
            RectoHaptics.selection(enabled: appModel.defaults.hapticsEnabled)
            return
        }
        var excerptSource = ""
        if let element = await navigator?.firstVisibleElementLocator() {
            excerptSource = [element.text.highlight, element.text.before, element.text.after]
                .compactMap { $0 }
                .joined(separator: " ")
        }
        if excerptSource.isEmpty {
            excerptSource = [locator.text.highlight, locator.text.before, locator.text.after]
                .compactMap { $0 }
                .joined(separator: " ")
        }
        let cleanedExcerpt = excerptSource
            .replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let bookmark = Bookmark(
            bookId: book.id,
            locatorJson: LocatorCodec.encode(locator),
            totalProgression: locator.locations.totalProgression ?? totalProgression,
            chapterTitle: chapterTitle(for: locator),
            excerpt: cleanedExcerpt.isEmpty ? nil : String(cleanedExcerpt.prefix(180)),
            deviceId: container.deviceID
        )
        do {
            try await container.annotationRepo.saveBookmark(bookmark)
            bookmarks.append(bookmark)
            bookmarks.sort { $0.totalProgression < $1.totalProgression }
            RectoHaptics.impact(.light, enabled: appModel.defaults.hapticsEnabled)
        } catch {
            // Keep UI state unchanged on failure.
        }
    }

    func deleteBookmark(id: String) {
        bookmarks.removeAll { $0.id == id }
        Task { _ = try? await container.annotationRepo.deleteBookmark(id: id) }
    }

    func reloadBookmarks() async {
        if let loaded = try? await container.annotationRepo.bookmarks(forBookID: session.bookID) {
            bookmarks = loaded
        }
    }
}

// MARK: - Readium delegates

extension ReaderViewModel: EPUBNavigatorDelegate {
    func navigatorContentInset(_ navigator: VisualNavigator) -> UIEdgeInsets? {
        guard let window = self.navigator?.view.window else { return nil }
        let safe = window.safeAreaInsets
        // Keep the page clear of the minimal footer (44 pt hit area +
        // 2 pt bottom inset) and give the last line breathing room.
        let footerReserve: CGFloat = 44 + 2 + 12
        return UIEdgeInsets(
            top: max(safe.top, 34),
            left: safe.left,
            bottom: safe.bottom + footerReserve,
            right: safe.right
        )
    }

    func navigator(_ navigator: Navigator, locationDidChange locator: Locator) {
        guard !isReelModeActive else { return }
        updatePosition(from: locator)
        scheduleProgressSave()
    }

    func navigator(_ navigator: Navigator, didJumpTo locator: Locator) {
        if programmaticJumpInFlight {
            programmaticJumpInFlight = false
            return
        }
        if let previous = lastKnownLocation ?? currentLocation, previous != locator {
            pushJump(from: previous)
        }
    }

    func navigator(_ navigator: Navigator, shouldNavigateToNoteAt link: Link, content: String, referrer: String?) -> Bool {
        recordReadingTouch()
        let chapter = currentLocation.map { chapterTitle(for: $0) } ?? chapterTitle
        let payload = FootnotePayload(
            content: content,
            referrer: referrer,
            link: link,
            chapterTitle: chapter
        )
        activeSheet = .footnote(payload)
        return false
    }

    func navigator(_ navigator: Navigator, presentExternalURL url: URL) {
        guard let scheme = url.scheme?.lowercased(), scheme == "http" || scheme == "https" else { return }
        let safari = SFSafariViewController(url: url)
        UIApplication.shared.rectoTopViewController()?.present(safari, animated: true)
    }

    func navigator(_ navigator: Navigator, presentError error: NavigatorError) {
        switch error {
        case .copyForbidden:
            appModel.alert = RectoAlert(
                title: "Copy unavailable",
                message: "This publication does not allow copying selected text."
            )
        }
    }

    func navigator(_ navigator: Navigator, didFailToLoadResourceAt href: RelativeURL, withError error: ReadError) {
        // Pages recover automatically when the WebView reloads; no modal needed.
    }

    func navigator(_ navigator: VisualNavigator, shouldNavigateToLink link: Link) -> Bool {
        true
    }

    func navigator(_ navigator: SelectableNavigator, shouldShowMenuForSelection selection: Selection) -> Bool {
        let text = selection.locator.text.highlight ?? ""
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            selectionDraft = nil
            return false
        }
        recordReadingTouch()
        let prefix = selection.locator.text.before.map { String($0.suffix(32)) }
        let suffix = selection.locator.text.after.map { String($0.prefix(32)) }
        let progression = selection.locator.locations.totalProgression ?? totalProgression
        selectionDraft = SelectionDraft(
            locator: selection.locator,
            frame: selection.frame ?? .zero,
            text: text,
            prefix: prefix,
            suffix: suffix,
            totalProgression: progression,
            chapterTitle: chapterTitle(for: selection.locator)
        )
        activeHighlightID = nil
        activeHighlightFrame = nil
        hudVisible = false
        return false
    }

    func navigator(_ navigator: SelectableNavigator, canPerformAction action: EditingAction, for selection: Selection) -> Bool {
        false
    }
}
