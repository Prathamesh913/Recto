import SwiftUI
import UIKit
import RectoCore

struct ReaderView: View {
    @Environment(AppModel.self) private var appModel
    @Environment(\.scenePhase) private var scenePhase
    @AppStorage(ReelBackgroundStyle.storageKey) private var reelBackgroundRaw = ReelBackgroundStyle.theme.rawValue
    let session: ReaderSession
    @State private var model: ReaderViewModel?

    var body: some View {
        Group {
            if let model {
                ReaderContentView(model: model)
            } else {
                ZStack {
                    RectoColors.bgPrimary.ignoresSafeArea()
                    ProgressView()
                        .tint(RectoColors.accent)
                }
            }
        }
        .task {
            guard model == nil else { return }
            let created = ReaderViewModel(session: session, appModel: appModel)
            created.updateScenePhase(isActive: scenePhase == .active)
            model = created
            await created.load()
        }
        .onChange(of: scenePhase) { _, phase in
            model?.updateScenePhase(isActive: phase == .active)
        }
        .onDisappear {
            guard let model else { return }
            Task { @MainActor in
                await model.finishActivity()
            }
        }
        .preferredColorScheme(preferredScheme)
    }

    private var preferredScheme: ColorScheme? {
        guard let model else { return nil }
        if model.isComic {
            switch model.comicSettings.background {
            case .black: return .dark
            case .white: return .light
            case .theme: return model.resolved.themeId.isDark ? .dark : .light
            }
        }
        if appModel.defaults.reelReadingEnabled && model.isReelModeActive {
            let style = ReelBackgroundStyle(rawValue: reelBackgroundRaw) ?? .theme
            return style.preferredColorScheme
        }
        return model.resolved.themeId.isDark ? .dark : .light
    }
}

struct ReaderContentView: View {
    @Environment(AppModel.self) private var appModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Bindable var model: ReaderViewModel

    private enum HUDControl: Hashable {
        case back
        case search
        case bookmark
        case typography
        case comicSettings
        case contents
        case reelMode
    }

    @State private var comicThumbnailLoader: ComicThumbnailLoader?
    @AccessibilityFocusState private var focusedHUDControl: HUDControl?
    @AccessibilityFocusState private var readingAreaFocused: Bool
    @State private var sheetOpener: HUDControl?
    @State private var showGoToPage = false
    @State private var goToPageText = ""
    @State private var didInitReelMode = false

    private var isReelActive: Bool {
        appModel.defaults.reelReadingEnabled
            && !model.isComic
            && model.isReelModeActive
            && model.loadError == nil
            && model.publication != nil
            && !model.isLoading
    }

    private var theme: ReadingThemeSpec {
        guard model.isComic else { return model.themeSpec }
        switch model.comicSettings.background {
        case .black: return RectoThemeSpecs.oled
        case .white: return RectoThemeSpecs.eink
        case .theme: return model.themeSpec
        }
    }
    private var overlayStyle: ReaderOverlayStyle { ReaderOverlayStyle(theme: theme) }

    var body: some View {
        Group {
            if isReelActive {
                ReelReaderView(model: model, onExitReel: {
                    let targetLocator = model.currentLocation
                    model.isReelModeActive = false
                    if let targetLocator {
                        Task { @MainActor in
                            await model.navigator?.go(to: targetLocator)
                        }
                    }
                })
            } else {
                ZStack {
                    theme.backgroundColor.ignoresSafeArea()

                    if model.isComic, let publication = model.publication, !model.comicPages.isEmpty {
                        ComicReaderContainer(
                            publication: publication,
                            pages: model.comicPages,
                            settings: model.comicSettings,
                            effectiveRTL: model.comicIsRTL,
                            currentPage: model.comicPageIndex,
                            hudVisible: model.hudVisible,
                            theme: model.themeSpec,
                            tapZoneMode: appModel.defaults.tapZoneMode,
                            brightnessEdgeEnabled: appModel.defaults.brightnessEdgeEnabled,
                            onPageChange: { page in model.updateComicPage(page) },
                            onToggleHUD: { model.toggleComicHUD() },
                            onInteraction: { model.notifyComicInteraction() },
                            onBrightnessFeedback: { value in model.setBrightnessFeedback(value) },
                            onTurnHandlerReady: { handler in model.comicPageTurnHandler = handler }
                        )
                        .ignoresSafeArea()
                        .accessibilityLabel("Reading area for \(model.book?.title ?? "comic")")
                        .accessibilityFocused($readingAreaFocused)
                    } else if let navigator = model.navigator {
                        ReadiumEPUBContainer(navigator: navigator)
                            .ignoresSafeArea()
                            .accessibilityLabel("Reading area for \(model.book?.title ?? "book")")
                            .accessibilityFocused($readingAreaFocused)
                    }

                    if model.isLoading && model.loadError == nil {
                        ProgressView()
                            .tint(theme.bodyInkColor)
                    }

                    if let error = model.loadError {
                        errorView(message: error)
                    }

                    if model.loadError == nil, !model.hudVisible, model.footerMode != .hidden {
                        VStack(spacing: 0) {
                            Spacer()
                            footer
                        }
                        .transition(.opacity)
                    }

                    if model.hudVisible, model.loadError == nil {
                        VStack(spacing: 0) {
                            topBar
                            Spacer()
                            bottomBar
                        }
                        .transition(.opacity)
                    }

                    if let pill = model.backPill, model.loadError == nil {
                        VStack {
                            Spacer()
                            HStack {
                                JumpBackPillView(pill: pill, style: overlayStyle) {
                                    model.popJump()
                                } onDismiss: {
                                    model.dismissBackPill()
                                }
                                Spacer()
                            }
                            .padding(.leading, RectoSpacing.md)
                            .padding(.bottom, model.hudVisible ? (model.isComic && model.comicPages.count > 1 ? 196 : 132) : 64)
                        }
                        .transition(.opacity)
                    }

                    if let value = model.brightnessFeedback {
                        brightnessIndicator(value: value)
                            .transition(.opacity)
                    }

                    if let draft = model.selectionDraft {
                        GeometryReader { geometry in
                            SelectionOverlayView(
                                model: model,
                                draft: draft,
                                containerSize: geometry.size,
                                onReturnToReading: { readingAreaFocused = true }
                            )
                                .frame(width: geometry.size.width, height: geometry.size.height)
                        }
                        .ignoresSafeArea()
                    } else if let annotation = model.activeHighlightAnnotation {
                        GeometryReader { geometry in
                            HighlightEditOverlayView(
                                model: model,
                                annotation: annotation,
                                frame: model.activeHighlightFrame ?? .zero,
                                containerSize: geometry.size,
                                onReturnToReading: { readingAreaFocused = true }
                            )
                            .frame(width: geometry.size.width, height: geometry.size.height)
                        }
                        .ignoresSafeArea()
                    }
                }
            }
        }
        .background(theme.backgroundColor)
        .background(
            VolumePageTurnOverlay(
                isEnabled: appModel.defaults.volumeButtonsPageTurn && !isReelActive
            ) { forward in
                model.handleVolumePageTurn(forward: forward)
            }
            .frame(width: 1, height: 1)
            .allowsHitTesting(false)
        )
        .onAppear {
            syncIdleTimer()
            if !didInitReelMode {
                didInitReelMode = true
                if !model.isComic && appModel.defaults.reelReadingEnabled {
                    model.isReelModeActive = true
                }
            }
        }
        .onDisappear {
            UIApplication.shared.isIdleTimerDisabled = false
            comicThumbnailLoader?.cancelAll()
            comicThumbnailLoader = nil
        }
        .task(id: comicLoaderKey) {
            syncComicThumbnailLoader()
        }
        .onChange(of: appModel.defaults.keepScreenAwake) { _, _ in
            syncIdleTimer()
        }
        .animation(.easeInOut(duration: 0.2), value: model.hudVisible)
        .animation(.easeInOut(duration: 0.2), value: model.backPill?.id)
        .animation(.easeInOut(duration: 0.15), value: model.brightnessFeedback == nil)
        .fullScreenCover(item: $model.lightbox) { payload in
            ImageLightboxView(payload: payload) {
                model.lightbox = nil
            }
            .rectoAppGrayscale()
        }
        .sheet(item: $model.activeSheet, onDismiss: restoreFocusAfterReaderSheet) { sheet in
            sheetView(sheet)
                .rectoAppGrayscale()
        }
        .alert("Go to Page", isPresented: $showGoToPage) {
            TextField("Page number", text: $goToPageText)
                .keyboardType(.numberPad)
            Button("Go") {
                let maxPage = max(model.comicPages.count, 1)
                let parsed = Int(goToPageText.trimmingCharacters(in: .whitespacesAndNewlines)) ?? (model.comicPageIndex + 1)
                let page = min(max(parsed, 1), maxPage)
                Task { @MainActor in
                    await model.seek(
                        toFraction: Double(page - 1) / Double(max(model.comicPages.count - 1, 1))
                    )
                }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Enter a page number from 1 to \(model.comicPages.count).")
        }
    }

    private func syncIdleTimer() {
        UIApplication.shared.isIdleTimerDisabled = appModel.defaults.keepScreenAwake
    }

    // MARK: Top bar

    private var topBar: some View {
        HStack(spacing: 0) {
            hudButton("chevron.left", label: "Back to Library", control: .back) {
                Task { @MainActor in await model.close() }
            }
            Spacer(minLength: 0)
            if !model.isComic {
                hudButton("magnifyingglass", label: "Search in book", control: .search) {
                    sheetOpener = .search
                    model.activeSheet = .search
                }
            }
            hudButton(
                model.isCurrentLocationBookmarked ? "bookmark.fill" : "bookmark",
                label: model.isCurrentLocationBookmarked ? "Remove bookmark" : "Add bookmark",
                control: .bookmark,
                tint: model.isCurrentLocationBookmarked ? Color(hex: theme.linkHex) : theme.bodyInkColor
            ) {
                Task { @MainActor in await model.toggleBookmark() }
            }
            if model.isComic {
                hudButton("book.pages", label: "Comic settings", control: .comicSettings) {
                    sheetOpener = .comicSettings
                    model.activeSheet = .comicSettings
                }
            } else {
                hudButton("textformat.size", label: "Typography", control: .typography) {
                    sheetOpener = .typography
                    model.activeSheet = .typography
                }
            }
            if !model.isComic && appModel.defaults.reelReadingEnabled {
                hudButton("rectangle.stack", label: "Switch to Reel Reading", control: .reelMode) {
                    model.isReelModeActive = true
                }
            }
            if !model.isComic || !model.tocEntries.isEmpty || !model.bookmarks.isEmpty {
                hudButton("list.bullet", label: "Contents and annotations", control: .contents) {
                    sheetOpener = .contents
                    model.activeSheet = .inBook
                }
            }
        }
        .padding(.horizontal, RectoSpacing.xs)
        .frame(height: 48)
        .background(theme.backgroundColor.opacity(0.97))
        .overlay(alignment: .bottom) {
            Rectangle()
                .fill(theme.hairlineColor)
                .frame(height: 0.5)
        }
    }

    private func hudButton(_ systemName: String, label: String, control: HUDControl, tint: Color? = nil, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.system(size: 17, weight: .regular))
                .foregroundStyle(tint ?? theme.bodyInkColor)
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(RectoTactileButtonStyle(reduceMotion: reduceMotion))
        .accessibilityLabel(label)
        .accessibilityFocused($focusedHUDControl, equals: control)
    }

    /// Returns VoiceOver focus to the HUD opener on dismissal, or to the
    /// reading surface when the sheet came from a selection/annotation flow.
    private func openContentsAndAnnotations() {
        sheetOpener = .contents
        model.activeSheet = .inBook
    }

    private func restoreFocusAfterReaderSheet() {
        if let opener = sheetOpener {
            sheetOpener = nil
            DispatchQueue.main.async {
                focusedHUDControl = opener
            }
        } else {
            DispatchQueue.main.async {
                readingAreaFocused = true
            }
        }
    }

    // MARK: Footer

    private var footer: some View {
        HStack(spacing: RectoSpacing.xs) {
            if model.isComic {
                Text(model.chapterTitle.isEmpty ? " " : model.chapterTitle)
                    .font(.system(size: 11, weight: .regular))
                    .foregroundStyle(theme.mutedInkColor)
                    .lineLimit(1)
                    .truncationMode(.tail)
            } else {
                Button(action: openContentsAndAnnotations) {
                    Text(model.chapterTitle.isEmpty ? "Contents" : model.chapterTitle)
                        .font(.system(size: 11, weight: .regular))
                        .foregroundStyle(theme.mutedInkColor)
                        .lineLimit(1)
                        .truncationMode(.tail)
                        .frame(minHeight: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Contents and annotations")
                .accessibilityHint("Opens the table of contents and chapter list")
            }
            Spacer(minLength: RectoSpacing.xs)
            Button {
                model.cycleFooterMode()
            } label: {
                Text(model.footerRightText)
                    .font(.system(size: 11, weight: .regular))
                    .monospacedDigit()
                    .foregroundStyle(theme.mutedInkColor)
                    .lineLimit(1)
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Reading position. Tap to change display.")
        }
        .padding(.horizontal, RectoSpacing.md)
        .padding(.bottom, 2)
    }

    // MARK: Bottom HUD

    private var bottomBar: some View {
        VStack(spacing: 0) {
            if model.isComic, let loader = comicThumbnailLoader, model.comicPages.count > 1 {
                ComicThumbnailStrip(
                    loader: loader,
                    pages: model.comicPages,
                    currentPage: model.comicPageIndex,
                    isRTL: model.comicIsRTL,
                    theme: theme,
                    onSelect: { index in
                        Task { @MainActor in
                            await model.seek(
                                toFraction: Double(index) / Double(max(model.comicPages.count - 1, 1))
                            )
                        }
                    }
                )
            }

            ScrubberView(
                progress: model.totalProgression,
                chapterMarks: model.chapterMarks,
                accent: Color(hex: theme.linkHex),
                track: Color(hex: theme.bodyInkHex).opacity(0.18),
                onSeek: { fraction in
                    Task { @MainActor in await model.seek(toFraction: fraction) }
                },
                onCycleFooter: nil
            )
            .padding(.horizontal, RectoSpacing.xs)

            HStack(spacing: RectoSpacing.xs) {
                if model.isComic {
                    Text(model.chapterTitle.isEmpty ? " " : model.chapterTitle)
                        .font(.footnote.weight(.medium))
                        .foregroundStyle(theme.bodyInkColor)
                        .lineLimit(1)
                } else {
                    Button(action: openContentsAndAnnotations) {
                        Text(model.chapterTitle.isEmpty ? "Contents" : model.chapterTitle)
                            .font(.footnote.weight(.medium))
                            .foregroundStyle(theme.bodyInkColor)
                            .lineLimit(1)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .frame(minHeight: 36)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Contents and annotations")
                    .accessibilityHint("Opens the table of contents and chapter list")
                }
                Spacer(minLength: RectoSpacing.xs)
                if model.isComic, model.comicPages.count > 1 {
                    Button {
                        goToPageText = "\(model.comicPageIndex + 1)"
                        showGoToPage = true
                    } label: {
                        Text(model.footerRightText)
                            .font(.caption)
                            .monospacedDigit()
                            .foregroundStyle(theme.mutedInkColor)
                            .frame(minHeight: 36)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Jump to page")
                } else {
                    Button {
                        model.cycleFooterMode()
                    } label: {
                        Text(model.footerRightText)
                            .font(.caption)
                            .monospacedDigit()
                            .foregroundStyle(theme.mutedInkColor)
                            .frame(minHeight: 36)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Reading position. Tap to change display.")
                }
            }
            .padding(.horizontal, RectoSpacing.md)
            .padding(.bottom, RectoSpacing.xs)
        }
        .background(theme.backgroundColor.opacity(0.97))
        .overlay(alignment: .top) {
            Rectangle()
                .fill(theme.hairlineColor)
                .frame(height: 0.5)
        }
    }

    private var comicLoaderKey: String {
        "\(model.isComic)-\(model.book?.id ?? "")-\(model.comicPages.count)-\(model.publication != nil)"
    }

    private func syncComicThumbnailLoader() {
        guard model.isComic, let publication = model.publication, model.comicPages.count > 1 else {
            comicThumbnailLoader?.cancelAll()
            comicThumbnailLoader = nil
            return
        }
        if let existing = comicThumbnailLoader, existing.matches(publication: publication, pageCount: model.comicPages.count) {
            return
        }
        comicThumbnailLoader?.cancelAll()
        comicThumbnailLoader = ComicThumbnailLoader(publication: publication, pages: model.comicPages)
    }

    // MARK: Brightness indicator

    private func brightnessIndicator(value: CGFloat) -> some View {
        HStack {
            ZStack(alignment: .bottom) {
                Capsule()
                    .fill(theme.bodyInkColor.opacity(0.22))
                Capsule()
                    .fill(theme.bodyInkColor)
                    .frame(height: max(120 * min(max(value, 0), 1), 3))
            }
            .frame(width: 3, height: 120)
            Spacer()
        }
        .padding(.leading, 14)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    // MARK: Error

    private func errorView(message: String) -> some View {
        VStack(spacing: RectoSpacing.md) {
            Text("Could not open this book.")
                .font(.title3.weight(.semibold))
                .foregroundStyle(theme.bodyInkColor)
            Text(message)
                .font(.subheadline)
                .foregroundStyle(theme.mutedInkColor)
                .multilineTextAlignment(.center)
            Button("Back to Library") {
                Task { @MainActor in await model.close() }
            }
            .buttonStyle(RectoPrimaryButtonStyle())
            .padding(.top, RectoSpacing.xs)
        }
        .padding(RectoSpacing.xl)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(theme.backgroundColor)
    }

    // MARK: Sheets

    @ViewBuilder
    private func sheetView(_ sheet: ReaderSheet) -> some View {
        switch sheet {
        case .search:
            if let publication = model.publication {
                SearchSheet(
                    publication: publication,
                    bookTitle: model.book?.title ?? ""
                ) { locator in
                    model.activeSheet = nil
                    Task { @MainActor in await model.jump(to: locator) }
                }
            }
        case .inBook:
            BookAnnotationsSheet(model: model) { locator in
                model.activeSheet = nil
                Task { @MainActor in await model.jump(to: locator) }
            }
        case .typography:
            TypographySheet(bookID: model.book?.id, readerModel: model)
        case .comicSettings:
            ComicSettingsSheet(model: model)
        case let .note(annotation):
            NoteEditorSheet(annotation: annotation) { noteBody in
                Task { @MainActor in
                    await model.updateNote(annotationID: annotation.id, noteBody: noteBody)
                }
            }
        case let .footnote(payload):
            FootnoteSheet(payload: payload) {
                model.activeSheet = nil
                Task { @MainActor in await model.jump(toLink: payload.link) }
            }
        }
    }
}

// MARK: - Jump back pill

struct JumpBackPillView: View {
    let pill: JumpPoint
    let style: ReaderOverlayStyle
    let onTap: () -> Void
    let onDismiss: () -> Void

    var body: some View {
        Button(action: onTap) {
            HStack(spacing: 6) {
                Image(systemName: "arrow.uturn.backward")
                    .font(.system(size: 12, weight: .semibold))
                Text("Back to \(shortChapter) \(RectoFormatting.percent(pill.progression))")
                    .font(.footnote.weight(.medium))
                    .lineLimit(1)
            }
            .foregroundStyle(style.ink)
            .padding(.horizontal, 14)
            .frame(minHeight: 44)
            .background(style.surface)
            .clipShape(Capsule())
            .overlay(Capsule().strokeBorder(style.hairline, lineWidth: 0.5))
            .shadow(color: style.shadow, radius: 10, y: 3)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Back to \(pill.chapterTitle), \(RectoFormatting.percent(pill.progression))")
        .simultaneousGesture(
            DragGesture(minimumDistance: 16)
                .onEnded { value in
                    if abs(value.translation.width) > 24 || abs(value.translation.height) > 24 {
                        onDismiss()
                    }
                }
        )
    }

    private var shortChapter: String {
        let trimmed = pill.chapterTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return "previous page" }
        if trimmed.count <= 22 { return trimmed }
        return String(trimmed.prefix(20)) + "…"
    }
}
