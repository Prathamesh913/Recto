import SwiftUI
import UniformTypeIdentifiers
import UIKit
import RectoCore
import RectoData

struct SettingsView: View {
    @Environment(AppModel.self) private var appModel

    @State private var showTypography = false
    @State private var includeEPUBFiles = false
    @State private var showBackupImporter = false
    @State private var backupPreview: BackupRestorePreview?
    @State private var goodreadsPicker = CopyDocumentPicker()
    @State private var isExportingBackup = false
    @State private var isRestoringBackup = false
    @State private var isImportingHistory = false
    @State private var isExportingHistory = false
    @State private var showReadingStats = false
    @State private var showReadingList = false
    @State private var shareItem: ShareItem?
    @State private var bookCount = 0
    @State private var annotationCount = 0
    @State private var storageBytes: Int64 = 0
    @State private var readingStats: ReadingStats = .empty
    @State private var placeholderCount = 0
    @State private var selectedAppIcon: RectoAppIcon = .current

    var body: some View {
        ZStack {
            RectoColors.bgPrimary.ignoresSafeArea()
            VStack(spacing: 0) {
                settingsHeader
                ScrollViewReader { proxy in
                    ScrollView {
                        VStack(alignment: .leading, spacing: 24) {
                            readingSection
                            comfortSection
                            if UIApplication.shared.supportsAlternateIcons {
                                appIconSection
                            }
                            appThemeSection
                                .id(SettingsScrollAnchor.appTheme.rawValue)
                            readingHistorySection
                            readingStatsSection
                            storageSection
                            backupSection
                            aboutSection
                        }
                        .padding(.horizontal, 16)
                        .padding(.top, 4)
                        .padding(.bottom, 120)
                    }
                    .scrollIndicators(.hidden)
                    .onAppear {
                        selectedAppIcon = .current
                        if let anchor = appModel.consumeSettingsScrollAnchor() {
                            DispatchQueue.main.async {
                                proxy.scrollTo(anchor, anchor: .center)
                            }
                        }
                    }
                }
            }
        }
        .tint(RectoColors.accent)
        .sheet(isPresented: $showTypography) {
            TypographySheet(bookID: nil, readerModel: nil)
                .rectoAppGrayscale()
        }
        .sheet(item: $shareItem) { item in
            ShareSheet(items: [item.url])
                .rectoAppGrayscale()
        }
        .sheet(isPresented: $showReadingStats) {
            ReadingStatsSheet()
                .rectoAppGrayscale()
        }
        .sheet(isPresented: $showReadingList) {
            ReadingListSheet()
                .presentationDetents([.large])
                .presentationDragIndicator(.visible)
                .presentationCornerRadius(26)
                .presentationBackground(RectoColors.bgPrimary)
                .rectoAppGrayscale()
        }
        .sheet(item: $backupPreview) { preview in
            BackupRestorePreviewSheet(preview: preview) {
                Task { @MainActor in
                    isRestoringBackup = true
                    // Let the preview sheet finish dismissing before the restore
                    // result alert is presented.
                    try? await Task.sleep(nanoseconds: 320_000_000)
                    await appModel.restoreBackup(from: preview.archiveURL)
                    isRestoringBackup = false
                }
            }
            .presentationDetents([.medium, .large])
            .presentationDragIndicator(.visible)
            .presentationCornerRadius(26)
            .presentationBackground(RectoColors.bgPrimary)
            .rectoAppGrayscale()
        }
        .fileImporter(
            isPresented: $showBackupImporter,
            allowedContentTypes: [.zip, .data],
            allowsMultipleSelection: false
        ) { result in
            guard case let .success(urls) = result, let url = urls.first else { return }
            Task { @MainActor in
                isRestoringBackup = true
                if let preview = await appModel.previewBackupRestore(from: url) {
                    backupPreview = preview
                }
                isRestoringBackup = false
            }
        }
        .task(id: appModel.dataRevision) {
            await loadStats()
        }
    }

    // MARK: Header

    private var settingsHeader: some View {
        HStack(alignment: .center, spacing: 8) {
            Text("Settings")
                .font(.system(size: 20, weight: .semibold))
                .tracking(-0.4)
                .foregroundStyle(RectoColors.textPrimary)
                .lineLimit(1)

            Spacer(minLength: 8)

            HStack(spacing: 0) {
                Button {
                    showTypography = true
                } label: {
                    Image(systemName: "textformat.size")
                        .font(.system(size: 16, weight: .regular))
                        .foregroundStyle(RectoColors.textPrimary)
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Default typography")
            }
            .padding(.horizontal, 1)
            .frame(height: 44)
            .rectoGlassCapsule()
        }
        .padding(.leading, 16)
        .padding(.trailing, 14)
        .frame(height: 44)
    }

    // MARK: Reading

    private var readingSection: some View {
        settingsSection("Reading") {
            disclosureRow(
                icon: "textformat.size",
                title: "Default Typography",
                subtitle: typographySummary
            ) {
                showTypography = true
            }

            menuRow(
                icon: "hand.tap",
                title: "Tap Zones",
                subtitle: appModel.defaults.tapZoneMode.label
            ) {
                ForEach(TapZoneMode.allCases) { mode in
                    Button {
                        appModel.updateDefaults { $0.tapZoneMode = mode }
                    } label: {
                        if appModel.defaults.tapZoneMode == mode {
                            Label(mode.label, systemImage: "checkmark")
                        } else {
                            Text(mode.label)
                        }
                    }
                }
            }

            menuRow(
                icon: "play.circle",
                title: "Smart Launch",
                subtitle: appModel.defaults.launchDestination.label
            ) {
                ForEach(LaunchDestination.allCases) { destination in
                    Button {
                        appModel.updateDefaults { $0.launchDestination = destination }
                    } label: {
                        if appModel.defaults.launchDestination == destination {
                            Label(destination.label, systemImage: "checkmark")
                        } else {
                            Text(destination.label)
                        }
                    }
                }
            }

            toggleRow(
                icon: "rectangle.split.2x1",
                title: "Two-Page Spread",
                isOn: Binding(
                    get: { appModel.defaults.twoPageSpreadEnabled },
                    set: { value in appModel.updateDefaults { $0.twoPageSpreadEnabled = value } }
                )
            )

            toggleRow(
                icon: "sun.max",
                title: "Left-Edge Brightness Slide",
                isOn: Binding(
                    get: { appModel.defaults.brightnessEdgeEnabled },
                    set: { value in appModel.updateDefaults { $0.brightnessEdgeEnabled = value } }
                )
            )

            toggleRow(
                icon: "iphone",
                title: "Haptics",
                isOn: Binding(
                    get: { appModel.defaults.hapticsEnabled },
                    set: { value in appModel.updateDefaults { $0.hapticsEnabled = value } }
                )
            )

            menuRow(
                icon: "die.face.5",
                title: "Dice Roll Animation",
                subtitle: appModel.defaults.diceRollAnimation.label
            ) {
                ForEach(DiceRollAnimationStyle.allCases) { style in
                    Button {
                        appModel.updateDefaults { $0.diceRollAnimation = style }
                    } label: {
                        if appModel.defaults.diceRollAnimation == style {
                            Label(style.label, systemImage: "checkmark")
                        } else {
                            Text(style.label)
                        }
                    }
                }
            }

            toggleRow(
                icon: "rectangle.stack",
                title: "Reel Reading Mode",
                subtitle: "Swipe EPUB chapters vertically as Editorial Wash cards.",
                isOn: Binding(
                    get: { appModel.defaults.reelReadingEnabled },
                    set: { value in appModel.updateDefaults { $0.reelReadingEnabled = value } }
                )
            )
        }
    }

    private var typographySummary: String {
        let t = appModel.defaults.typography
        return "\(t.fontFamily.label) · \(t.themeId.label) · \(Int((t.fontSizeScale * 100).rounded()))% · \(t.cssMode.label)"
    }

    // MARK: E-Ink & Comfort

    private var comfortSection: some View {
        settingsSection("E-Ink & Comfort") {
            toggleRow(
                icon: "circle.lefthalf.filled",
                title: "E-Ink Grayscale",
                subtitle: "Monochrome across the whole app, including covers and the reader.",
                isOn: Binding(
                    get: { appModel.defaults.einkGrayscaleEnabled },
                    set: { value in appModel.updateDefaults { $0.einkGrayscaleEnabled = value } }
                )
            )

            toggleRow(
                icon: "bold",
                title: "High-Contrast Text",
                subtitle: "Heavier reading text weight for e-ink clarity.",
                isOn: Binding(
                    get: { appModel.defaults.highContrastText },
                    set: { value in appModel.updateDefaults { $0.highContrastText = value } }
                )
            )

            toggleRow(
                icon: "speaker.wave.3",
                title: "Volume Buttons Turn Pages",
                subtitle: "Volume up moves forward, volume down goes back. Restores volume on exit.",
                isOn: Binding(
                    get: { appModel.defaults.volumeButtonsPageTurn },
                    set: { value in appModel.updateDefaults { $0.volumeButtonsPageTurn = value } }
                )
            )

            toggleRow(
                icon: "sun.max",
                title: "Keep Screen Awake",
                subtitle: "Prevents auto-lock while reading.",
                isOn: Binding(
                    get: { appModel.defaults.keepScreenAwake },
                    set: { value in appModel.updateDefaults { $0.keepScreenAwake = value } }
                )
            )

            menuRow(
                icon: "photo",
                title: "Image Rendering",
                subtitle: appModel.defaults.imageFilter.label
            ) {
                ForEach(ReaderImageFilter.allCases) { option in
                    Button {
                        appModel.updateDefaults { $0.imageFilter = option }
                    } label: {
                        if appModel.defaults.imageFilter == option {
                            Label(option.label, systemImage: "checkmark")
                        } else {
                            Text(option.label)
                        }
                    }
                }
            }
        }
    }

    // MARK: App Icon

    private var appIconSection: some View {
        settingsSection("App Icon") {
            HStack(spacing: 12) {
                ForEach(RectoAppIcon.allCases) { option in
                    let isSelected = selectedAppIcon == option
                    Button {
                        selectAppIcon(option)
                    } label: {
                        VStack(spacing: 8) {
                            appIconPreview(option, isSelected: isSelected)
                            HStack(spacing: 4) {
                                if isSelected {
                                    Image(systemName: "checkmark.circle.fill")
                                        .font(.system(size: 12, weight: .semibold))
                                        .foregroundStyle(RectoColors.accent)
                                }
                                Text(option.label)
                                    .font(.system(size: 13, weight: isSelected ? .semibold : .regular))
                                    .foregroundStyle(isSelected ? RectoColors.textPrimary : RectoColors.textSecondary)
                                    .lineLimit(1)
                                    .minimumScaleFactor(0.85)
                            }
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 14)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("\(option.accessibilityName) app icon")
                    .accessibilityAddTraits(isSelected ? .isSelected : [])
                }
            }
        }
    }

    private func appIconPreview(_ option: RectoAppIcon, isSelected: Bool) -> some View {
        let size: CGFloat = 58
        let cornerRadius: CGFloat = size * 0.2237
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        return Group {
            if let image = option.previewImage {
                Image(uiImage: image)
                    .resizable()
                    .interpolation(.high)
                    .scaledToFill()
            } else {
                RectoColors.bgSubtle
            }
        }
        .frame(width: size, height: size)
        .clipShape(shape)
        .overlay(
            shape.strokeBorder(
                isSelected ? RectoColors.accent : RectoColors.hairline,
                lineWidth: isSelected ? 2 : 0.5
            )
        )
    }

    // MARK: App Theme

    private var appThemeSection: some View {
        settingsSection("App Theme") {
            VStack(spacing: 0) {
                HStack(spacing: 12) {
                    ForEach(RectoAppTheme.allCases) { theme in
                        let isSelected = appModel.defaults.appTheme == theme
                        Button {
                            selectAppTheme(theme)
                        } label: {
                            VStack(spacing: 8) {
                                appThemePreview(theme, isSelected: isSelected)
                                HStack(spacing: 4) {
                                    if isSelected {
                                        Image(systemName: "checkmark.circle.fill")
                                            .font(.system(size: 12, weight: .semibold))
                                            .foregroundStyle(RectoColors.accent)
                                    }
                                    Text(theme.label)
                                        .font(.system(size: 13, weight: isSelected ? .semibold : .regular))
                                        .foregroundStyle(isSelected ? RectoColors.textPrimary : RectoColors.textSecondary)
                                        .lineLimit(1)
                                        .minimumScaleFactor(0.8)
                                }
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 14)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("\(theme.label) theme")
                        .accessibilityAddTraits(isSelected ? .isSelected : [])
                    }
                }
                if appModel.defaults.einkGrayscaleEnabled {
                    Text("E-Ink Grayscale is on, so themes appear monochrome.")
                        .font(.caption)
                        .foregroundStyle(RectoColors.textSecondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.bottom, 14)
                }
            }
        }
    }

    private func appThemePreview(_ theme: RectoAppTheme, isSelected: Bool) -> some View {
        let size: CGFloat = 58
        let cornerRadius: CGFloat = size * 0.2237
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        let swatches = RectoAppThemeSpecs.spec(for: theme).previewHexes
        return HStack(spacing: 0) {
            ForEach(Array(swatches.enumerated()), id: \.offset) { _, hex in
                Rectangle()
                    .fill(Color(hex: hex))
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .frame(width: size, height: size)
        .clipShape(shape)
        .overlay(
            shape.strokeBorder(
                isSelected ? RectoColors.accent : RectoColors.hairline,
                lineWidth: isSelected ? 2 : 0.5
            )
        )
        .accessibilityHidden(true)
    }

    @MainActor
    private func selectAppTheme(_ theme: RectoAppTheme) {
        guard appModel.defaults.appTheme != theme else { return }
        RectoHaptics.selection(enabled: appModel.defaults.hapticsEnabled)
        appModel.requestSettingsScroll(to: SettingsScrollAnchor.appTheme.rawValue)
        appModel.updateDefaults { $0.appTheme = theme }
    }

    // MARK: Reading History

    private var readingHistorySection: some View {
        settingsSection("Reading History") {
            Button {
                presentGoodreadsImporter()
            } label: {
                actionRowLabel(
                    icon: "star.circle",
                    title: isImportingHistory ? "Importing Goodreads History…" : "Import Goodreads History",
                    trailing: isImportingHistory ? .progress : .chevron
                )
            }
            .buttonStyle(.plain)
            .disabled(isImportingHistory || isExportingHistory || isExportingBackup || isRestoringBackup)
            .opacity(isImportingHistory || isExportingHistory || isExportingBackup || isRestoringBackup ? 0.55 : 1)

            Button {
                exportReadingHistory()
            } label: {
                actionRowLabel(
                    icon: "square.and.arrow.up",
                    title: isExportingHistory ? "Preparing History CSV…" : "Export Goodreads History (CSV)",
                    trailing: isExportingHistory ? .progress : .chevron
                )
            }
            .buttonStyle(.plain)
            .disabled(isImportingHistory || isExportingHistory || isExportingBackup || isRestoringBackup)
            .opacity(isImportingHistory || isExportingHistory || isExportingBackup || isRestoringBackup ? 0.55 : 1)

            Button {
                showReadingList = true
            } label: {
                actionRowLabel(
                    icon: "bookmark",
                    title: placeholderCount > 0 ? "Reading List (\(placeholderCount))" : "Reading List",
                    trailing: .chevron
                )
            }
            .buttonStyle(.plain)

            Text("Import a Goodreads export CSV to update matching books and save unmatched to-read titles in a separate Reading List — they don’t enter your book library until you attach an EPUB or CBZ. Export writes your status, rating, completed date, review and shelf tags as a Goodreads-compatible CSV for Goodreads or StoryGraph.")
                .font(.footnote)
                .foregroundStyle(RectoColors.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 16)
                .padding(.bottom, 14)
        }
    }

    // MARK: Reading Stats

    private var readingStatsSection: some View {
        settingsSection("Reading Stats") {
            statRow(
                icon: "clock",
                label: "Read this year",
                value: ReadingDurationFormatter.compact(readingStats.readSecondsThisYear)
            )
            statRow(
                icon: "flame",
                label: "Reading streak",
                value: "\(readingStats.currentReadingDayStreak) \(readingStats.currentReadingDayStreak == 1 ? "day" : "days")"
            )
            statRow(icon: "checkmark.circle", label: "Finished books", value: "\(readingStats.finishedBooks)")
            statRow(icon: "calendar", label: "Finished this year", value: "\(readingStats.finishedThisYear)")
            statRow(
                icon: "star",
                label: "Average rating",
                value: readingStats.averageRating.map { String(format: "%.1f / 5", $0) } ?? "—"
            )
            statRow(
                icon: "flag",
                label: "Finish streak",
                value: "\(readingStats.currentStreakMonths) \(readingStats.currentStreakMonths == 1 ? "month" : "months")"
            )
            menuRow(
                icon: "target",
                title: "Daily Reading Goal",
                subtitle: appModel.defaults.dailyReadingGoal.label
            ) {
                ForEach(DailyReadingGoal.allCases) { goal in
                    Button {
                        appModel.updateDefaults { $0.dailyReadingGoal = goal }
                    } label: {
                        if appModel.defaults.dailyReadingGoal == goal {
                            Label(goal.label, systemImage: "checkmark")
                        } else {
                            Text(goal.label)
                        }
                    }
                }
            }
            Button {
                showReadingStats = true
            } label: {
                actionRowLabel(
                    icon: "chart.bar.doc.horizontal",
                    title: "Open Year in Review",
                    trailing: .chevron
                )
            }
            .buttonStyle(.plain)
        }
    }

    // MARK: Library & Storage

    private var storageSection: some View {
        settingsSection("Library & Storage") {
            toggleRow(
                icon: "rectangle.compress.vertical",
                title: "Shrink Comics on Import",
                subtitle: "Re-encodes CBZ pages to fit 15 MB when possible. The original file is never modified.",
                isOn: Binding(
                    get: { appModel.defaults.shrinkComicsOnImport },
                    set: { value in appModel.updateDefaults { $0.shrinkComicsOnImport = value } }
                )
            )
            statRow(icon: "books.vertical", label: "Books in library", value: "\(bookCount)")
            statRow(icon: "highlighter", label: "Highlights & notes", value: "\(annotationCount)")
            statRow(icon: "internaldrive", label: "Book storage used", value: RectoFormatting.byteCount(storageBytes))
        }
    }

    // MARK: Backup

    private var backupSection: some View {
        settingsSection("Backup") {
            backupStatusRow

            toggleRow(
                icon: "doc.zipper",
                title: "Include book files",
                subtitle: "Larger archive with EPUB and CBZ files for full recovery.",
                isOn: $includeEPUBFiles
            )

            Button {
                exportBackup()
            } label: {
                actionRowLabel(
                    icon: "archivebox",
                    title: isExportingBackup ? "Preparing Backup…" : "Export Library Backup",
                    trailing: isExportingBackup ? .progress : .chevron
                )
            }
            .buttonStyle(.plain)
            .disabled(isExportingBackup || isRestoringBackup)
            .opacity(isExportingBackup || isRestoringBackup ? 0.55 : 1)

            Button {
                showBackupImporter = true
            } label: {
                actionRowLabel(
                    icon: "square.and.arrow.down",
                    title: isRestoringBackup ? "Restoring Backup…" : "Import Library Backup",
                    trailing: isRestoringBackup ? .progress : .chevron
                )
            }
            .buttonStyle(.plain)
            .disabled(isExportingBackup || isRestoringBackup)
            .opacity(isExportingBackup || isRestoringBackup ? 0.55 : 1)
        }
    }

    private var backupStatusRow: some View {
        let status = backupStatus
        return HStack(alignment: status.subtitle == nil ? .center : .top, spacing: 12) {
            Circle()
                .fill(status.dot)
                .frame(width: 8, height: 8)
                .frame(width: 24, alignment: .leading)
                .padding(.top, status.subtitle == nil ? 0 : 6)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(status.title)
                    .font(RectoType.tabular(.body, weight: .regular))
                    .foregroundStyle(RectoColors.textPrimary)
                    .multilineTextAlignment(.leading)
                if let subtitle = status.subtitle {
                    Text(subtitle)
                        .font(RectoType.tabular(.footnote, weight: .regular))
                        .foregroundStyle(RectoColors.textSecondary)
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.vertical, 12)
        .frame(minHeight: 52)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(status.subtitle.map { "\(status.title). \($0)" } ?? status.title)
    }

    private var backupStatus: (dot: Color, title: String, subtitle: String?) {
        let calendar = Calendar.current
        guard let lastBackup = appModel.lastBackupDate else {
            if bookCount > 0 || annotationCount > 0 {
                return (
                    RectoColors.statusUnread,
                    "Not backed up yet",
                    "Export a backup to protect your library across app reinstalls."
                )
            }
            return (RectoColors.textSecondary, "No backup yet", nil)
        }
        let startOfLast = calendar.startOfDay(for: lastBackup)
        let startOfNow = calendar.startOfDay(for: Date())
        let days = max(0, calendar.dateComponents([.day], from: startOfLast, to: startOfNow).day ?? 0)
        if days == 0 {
            return (RectoColors.statusFinished, "Last backed up today", nil)
        } else if days < 14 {
            return (
                RectoColors.statusFinished,
                "Last backed up \(days) \(days == 1 ? "day" : "days") ago",
                nil
            )
        } else {
            return (
                RectoColors.statusUnread,
                "Last backed up \(days) days ago",
                "Consider exporting a fresh backup."
            )
        }
    }

    // MARK: About

    private var aboutSection: some View {
        settingsSection("About") {
            Text("Recto")
                .font(RectoType.editorialTitle(24))
                .foregroundStyle(RectoColors.textPrimary)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.top, 14)
                .padding(.bottom, 8)

            statRow(icon: "info.circle", label: "Version", value: Self.versionString)

            Text("No accounts. No storefront. No telemetry. Your library stays on this device. If a title has no description, Recto looks one up by title—Open Library for EPUBs, or AniList, comic wikis and Wikipedia for CBZ comics—and saves it locally.")
                .font(.footnote)
                .foregroundStyle(RectoColors.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.top, 4)
                .padding(.bottom, 14)
        }
    }

    private static var versionString: String {
        let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0.0"
        return version
    }

    // MARK: Grouped card primitives

    private func settingsSection<Content: View>(
        _ title: String,
        @ViewBuilder content: () -> Content
    ) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title)
                .font(.system(size: 15, weight: .medium))
                .foregroundStyle(RectoColors.textSecondary)
                .padding(.leading, 8)
            VStack(spacing: 0) {
                content()
            }
            .padding(.horizontal, 16)
            .background(RectoColors.bgElevated)
            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .strokeBorder(RectoColors.hairline, lineWidth: 0.5)
            )
        }
    }

    private func rowIcon(_ systemName: String) -> some View {
        Image(systemName: systemName)
            .font(.system(size: 18, weight: .regular))
            .foregroundStyle(RectoColors.textPrimary)
            .frame(width: 24, alignment: .leading)
    }

    private func rowTitle(_ title: String, subtitle: String? = nil) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(.system(size: 17))
                .foregroundStyle(RectoColors.textPrimary)
                .multilineTextAlignment(.leading)
            if let subtitle {
                Text(subtitle)
                    .font(.system(size: 13))
                    .foregroundStyle(RectoColors.textSecondary)
                    .multilineTextAlignment(.leading)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func disclosureRow(
        icon: String,
        title: String,
        subtitle: String? = nil,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 12) {
                rowIcon(icon)
                rowTitle(title, subtitle: subtitle)
                Image(systemName: "chevron.right")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(RectoColors.textSecondary)
            }
            .padding(.vertical, 12)
            .frame(minHeight: 52)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func menuRow<MenuContent: View>(
        icon: String,
        title: String,
        subtitle: String? = nil,
        @ViewBuilder menu: @escaping () -> MenuContent
    ) -> some View {
        SettingsOptionMenuRow(
            icon: icon,
            title: title,
            subtitle: subtitle,
            menu: menu
        )
    }

    private func toggleRow(icon: String, title: String, subtitle: String? = nil, isOn: Binding<Bool>) -> some View {
        Toggle(isOn: isOn) {
            HStack(spacing: 12) {
                rowIcon(icon)
                rowTitle(title, subtitle: subtitle)
            }
        }
        .tint(RectoColors.accent)
        .padding(.vertical, 10)
        .frame(minHeight: 52)
    }

    private func statRow(icon: String, label: String, value: String) -> some View {
        HStack(spacing: 12) {
            rowIcon(icon)
            Text(label)
                .font(.system(size: 17))
                .foregroundStyle(RectoColors.textPrimary)
            Spacer(minLength: 12)
            Text(value)
                .font(.system(size: 15))
                .monospacedDigit()
                .foregroundStyle(RectoColors.textSecondary)
        }
        .padding(.vertical, 14)
        .frame(minHeight: 52)
    }

    private enum RowTrailing {
        case chevron
        case progress
    }

    private func actionRowLabel(icon: String, title: String, trailing: RowTrailing) -> some View {
        HStack(spacing: 12) {
            rowIcon(icon)
            rowTitle(title)
            switch trailing {
            case .chevron:
                Image(systemName: "chevron.right")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(RectoColors.textSecondary)
            case .progress:
                ProgressView()
                    .controlSize(.small)
            }
        }
        .padding(.vertical, 12)
        .frame(minHeight: 52)
        .contentShape(Rectangle())
    }

    // MARK: Actions

    @MainActor
    private func loadStats() async {
        let container = appModel.container
        bookCount = (try? await container.bookRepo.countBooks()) ?? 0
        placeholderCount = (try? await container.bookRepo.countPlaceholderBooks()) ?? 0
        annotationCount = (try? await container.annotationRepo.countAnnotations()) ?? 0
        storageBytes = container.fileStore.totalBytesUsed()
        if let books = try? await container.bookRepo.allBooks() {
            let sessions = (try? await container.bookRepo.allReadingSessions()) ?? []
            readingStats = ReadingStatsCalculator.calculate(
                books: books,
                readingSessions: sessions,
                placeholderCount: placeholderCount
            )
        }
    }

    @MainActor
    private func presentGoodreadsImporter() {
        guard !isImportingHistory, !isRestoringBackup else { return }
        goodreadsPicker.present(contentTypes: [.data]) { urls in
            guard let url = urls.first else { return }
            Task { @MainActor in
                isImportingHistory = true
                await appModel.importGoodreadsHistory(from: url)
                isImportingHistory = false
            }
        }
    }

    @MainActor
    private func exportReadingHistory() {
        guard !isExportingHistory else { return }
        isExportingHistory = true
        Task {
            defer { isExportingHistory = false }
            if let url = await appModel.exportGoodreadsHistoryCSV() {
                shareItem = ShareItem(url: url)
            }
        }
    }

    @MainActor
    private func selectAppIcon(_ option: RectoAppIcon) {
        guard UIApplication.shared.supportsAlternateIcons else { return }
        guard UIApplication.shared.alternateIconName != option.alternateIconName else {
            selectedAppIcon = option
            return
        }
        RectoHaptics.selection(enabled: appModel.defaults.hapticsEnabled)
        UIApplication.shared.setAlternateIconName(option.alternateIconName) { error in
            Task { @MainActor in
                if let error {
                    selectedAppIcon = .current
                    appModel.showToast("Could not change app icon: \(error.localizedDescription)")
                } else {
                    selectedAppIcon = option
                }
            }
        }
    }

    @MainActor
    private func exportBackup() {
        guard !isExportingBackup else { return }
        isExportingBackup = true
        Task {
            defer { isExportingBackup = false }
            if let url = await appModel.createBackup(includeEPUBFiles: includeEPUBFiles) {
                shareItem = ShareItem(url: url)
            }
        }
    }
}

private struct BackupRestorePreviewSheet: View {
    let preview: BackupRestorePreview
    let onRestore: () -> Void

    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(spacing: 0) {
            SheetHeader(
                title: "Restore Backup",
                subtitle: "Review before importing",
                onClose: { dismiss() }
            )

            ScrollView {
                VStack(alignment: .leading, spacing: RectoSpacing.md) {
                    VStack(alignment: .leading, spacing: RectoSpacing.xxs) {
                        Text(preview.archiveName)
                            .font(.system(size: 17, weight: .semibold))
                            .foregroundStyle(RectoColors.textPrimary)
                            .lineLimit(2)
                            .truncationMode(.middle)
                        Text("Exported \(formattedExportDate)")
                            .font(.footnote)
                            .foregroundStyle(RectoColors.textSecondary)
                    }

                    VStack(spacing: 0) {
                        summaryRow(
                            title: "Books",
                            detail: "\(preview.newBooks) new · \(preview.existingBooks) matching",
                            value: "\(preview.totalBooks)"
                        )
                        HairlineDivider()
                        summaryRow(title: "Notes & Highlights", value: "\(preview.annotationCount)")
                        HairlineDivider()
                        summaryRow(title: "Bookmarks", value: "\(preview.bookmarkCount)")
                        HairlineDivider()
                        summaryRow(title: "Collections", value: "\(preview.collectionCount)")
                        HairlineDivider()
                        summaryRow(title: "Reading Sessions", value: "\(preview.readingSessionCount)")
                        HairlineDivider()
                        summaryRow(
                            title: "Book Files",
                            value: preview.includesBookFiles
                                ? "Included (\(preview.archivedBookFileCount))"
                                : "Metadata only"
                        )
                    }
                    .padding(.horizontal, RectoSpacing.md)
                    .background(RectoColors.bgElevated)
                    .clipShape(RoundedRectangle(cornerRadius: RectoRadius.sheet, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: RectoRadius.sheet, style: .continuous)
                            .strokeBorder(RectoColors.hairline, lineWidth: 0.5)
                    )

                    if preview.missingBookFileCount > 0 {
                        HStack(alignment: .top, spacing: RectoSpacing.xs) {
                            Image(systemName: "exclamationmark.triangle")
                                .font(.system(size: 14, weight: .medium))
                            Text("\(preview.missingBookFileCount) books have no file in this backup or locally")
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        .font(.footnote)
                        .foregroundStyle(RectoColors.statusInkUnread)
                        .padding(RectoSpacing.sm)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(RectoColors.bgElevated)
                        .clipShape(RoundedRectangle(cornerRadius: RectoRadius.chip, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: RectoRadius.chip, style: .continuous)
                                .strokeBorder(RectoColors.hairline, lineWidth: 0.5)
                        )
                    }

                    Text("Existing newer notes and reading positions are kept.")
                        .font(.footnote)
                        .foregroundStyle(RectoColors.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(.horizontal, RectoSpacing.lg)
                .padding(.top, RectoSpacing.xs)
                .padding(.bottom, RectoSpacing.xl)
            }
            .scrollIndicators(.hidden)

            VStack(spacing: 0) {
                HairlineDivider()
                HStack(spacing: RectoSpacing.sm) {
                    Button {
                        dismiss()
                    } label: {
                        Text("Cancel")
                            .font(.body.weight(.semibold))
                            .foregroundStyle(RectoColors.textPrimary)
                            .frame(maxWidth: .infinity, minHeight: 44)
                            .background(RectoColors.bgSubtle)
                            .clipShape(Capsule())
                            .contentShape(Capsule())
                    }
                    .buttonStyle(.plain)

                    Button {
                        dismiss()
                        onRestore()
                    } label: {
                        Text("Restore Backup")
                            .font(.body.weight(.semibold))
                            .foregroundStyle(RectoColors.onAccent)
                            .frame(maxWidth: .infinity, minHeight: 44)
                            .background(RectoColors.accent)
                            .clipShape(Capsule())
                            .contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                }
                .padding(.horizontal, RectoSpacing.lg)
                .padding(.top, RectoSpacing.sm)
                .padding(.bottom, RectoSpacing.md)
            }
            .background(RectoColors.bgElevated)
        }
        .background(RectoColors.bgPrimary.ignoresSafeArea())
    }

    private func summaryRow(title: String, detail: String? = nil, value: String) -> some View {
        HStack(alignment: detail == nil ? .center : .top, spacing: RectoSpacing.sm) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(size: 16))
                    .foregroundStyle(RectoColors.textPrimary)
                if let detail {
                    Text(detail)
                        .font(.caption)
                        .monospacedDigit()
                        .foregroundStyle(RectoColors.textSecondary)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            Text(value)
                .font(.system(size: 15, weight: .medium))
                .monospacedDigit()
                .foregroundStyle(RectoColors.textSecondary)
                .multilineTextAlignment(.trailing)
                .fixedSize(horizontal: true, vertical: false)
        }
        .padding(.vertical, 12)
        .frame(minHeight: 52)
    }

    private var formattedExportDate: String {
        let parser = ISO8601DateFormatter()
        let date = parser.date(from: preview.exportedAt) ?? {
            parser.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
            return parser.date(from: preview.exportedAt)
        }()
        guard let date else { return preview.exportedAt }
        let formatter = DateFormatter()
        formatter.dateStyle = .medium
        formatter.timeStyle = .short
        return formatter.string(from: date)
    }
}

/// Settings option row with a native SwiftUI dropdown `Menu`.
///
/// On iOS 26 a bare `Menu` label inside a scrolling Settings list can detach
/// and float over neighbouring rows while its selection animation settles.
/// Grouping the menu in a `GlassEffectContainer` and giving the label an
/// identity glass effect keeps the label anchored to its row; iOS 17–25 uses
/// the plain button-style menu unchanged.
private struct SettingsOptionMenuRow<MenuContent: View>: View {
    let icon: String
    let title: String
    let subtitle: String?
    let menu: () -> MenuContent

    var body: some View {
        Group {
            if #available(iOS 26.0, *) {
                GlassEffectContainer(spacing: 0) {
                    Menu {
                        menu()
                    } label: {
                        label
                            .glassEffect(.identity)
                    }
                    .menuStyle(.button)
                    .buttonStyle(.plain)
                    .clipped()
                }
            } else {
                Menu {
                    menu()
                } label: {
                    label
                }
                .menuStyle(.button)
                .buttonStyle(.plain)
            }
        }
        .accessibilityLabel(subtitle.map { "\(title), \($0)" } ?? title)
    }

    private var label: some View {
        HStack(spacing: 12) {
            Image(systemName: icon)
                .font(.system(size: 18, weight: .regular))
                .foregroundStyle(RectoColors.textPrimary)
                .frame(width: 24, alignment: .leading)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(size: 17))
                    .foregroundStyle(RectoColors.textPrimary)
                    .multilineTextAlignment(.leading)
                if let subtitle {
                    Text(subtitle)
                        .font(.system(size: 13))
                        .foregroundStyle(RectoColors.textSecondary)
                        .multilineTextAlignment(.leading)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Image(systemName: "chevron.up.chevron.down")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(RectoColors.textSecondary)
        }
        .padding(.vertical, 12)
        .frame(minHeight: 52)
        .contentShape(Rectangle())
    }
}

private enum SettingsScrollAnchor: String {
    case appTheme = "recto.settings.appTheme"
}

private enum RectoAppIcon: String, CaseIterable, Identifiable {
    case terracottaCloth
    case paperRibbon
    case classic

    var id: String { rawValue }

    /// Matches `CFBundleAlternateIcons` keys in `Info.plist`; `nil` selects the
    /// default primary icon (`AppIconTerracottaCloth`).
    var alternateIconName: String? {
        switch self {
        case .terracottaCloth: return nil
        case .paperRibbon: return "PaperRibbon"
        case .classic: return "Classic"
        }
    }

    var label: String {
        switch self {
        case .terracottaCloth: return "Terracotta"
        case .paperRibbon: return "Paper"
        case .classic: return "Classic"
        }
    }

    var accessibilityName: String {
        switch self {
        case .terracottaCloth: return "Terracotta Cloth"
        case .paperRibbon: return "Paper and Ribbon"
        case .classic: return "Classic"
        }
    }

    var previewResourceName: String {
        switch self {
        case .terracottaCloth: return "AppIconTerracottaCloth@3x"
        case .paperRibbon: return "AppIconPaperRibbon@3x"
        case .classic: return "AppIconClassic@3x"
        }
    }

    var previewImage: UIImage? {
        guard let url = Bundle.main.url(forResource: previewResourceName, withExtension: "png") else {
            return nil
        }
        return UIImage(contentsOfFile: url.path)
    }

    @MainActor
    static var current: RectoAppIcon {
        switch UIApplication.shared.alternateIconName {
        case "PaperRibbon": return .paperRibbon
        case "Classic": return .classic
        default: return .terracottaCloth
        }
    }
}
