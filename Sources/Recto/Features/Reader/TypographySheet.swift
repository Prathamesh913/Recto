import SwiftUI
import RectoCore
import RectoData

struct TypographySheet: View {
    @Environment(AppModel.self) private var appModel
    @Environment(\.dismiss) private var dismiss

    let bookID: String?
    let readerModel: ReaderViewModel?

    @State private var scope: TypographyScope
    @State private var draft: ResolvedTypography = .default
    @State private var loaded = false
    @State private var hasBookOverrides = false

    init(bookID: String?, readerModel: ReaderViewModel?) {
        self.bookID = bookID
        self.readerModel = readerModel
        _scope = State(initialValue: bookID == nil ? .all : .book)
    }

    private var isReaderContext: Bool { bookID != nil && readerModel != nil }

    var body: some View {
        VStack(spacing: 0) {
            SheetHeader(
                title: bookID == nil ? "Default Typography" : "Typography",
                subtitle: bookID == nil ? "Applies to every book without a per-book override" : "Changes preview live on the page",
                onClose: {
                    commitDraft()
                    dismiss()
                }
            )

            ScrollView {
                VStack(alignment: .leading, spacing: RectoSpacing.xl) {
                    if isReaderContext {
                        scopeSection
                    }

                    themeSection
                    fontSection
                    fontSizeSection
                    lineHeightSection
                    marginsSection
                    alignmentSection
                    flowSection
                    cssSection
                }
                .padding(.horizontal, RectoSpacing.lg)
                .padding(.top, RectoSpacing.xs)
                .padding(.bottom, RectoSpacing.xxl)
            }
        }
        .background(RectoColors.bgElevated.ignoresSafeArea())
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
        .task { loadDraft() }
        .onChange(of: scope) { _, _ in
            loadDraft()
        }
        .onDisappear {
            if loaded {
                commitDraft()
            }
        }
    }

    // MARK: Scope

    private var scopeSection: some View {
        VStack(alignment: .leading, spacing: RectoSpacing.xs) {
            Picker("Scope", selection: $scope) {
                Text("All Books (Default)").tag(TypographyScope.all)
                Text("This Book Only").tag(TypographyScope.book)
            }
            .pickerStyle(.segmented)

            if scope == .book && hasBookOverrides {
                Button {
                    Task { @MainActor in
                        await readerModel?.resetBookTypography()
                        draft = appModel.defaults.typography
                        hasBookOverrides = false
                    }
                } label: {
                    Label("Reset to Default", systemImage: "arrow.counterclockwise")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(RectoSecondaryButtonStyle())
                .padding(.top, RectoSpacing.xxs)
            }
        }
    }

    // MARK: Theme

    private var themeSection: some View {
        VStack(alignment: .leading, spacing: RectoSpacing.xs) {
            SectionLabel(title: "Theme")
            HStack(spacing: RectoSpacing.xs) {
                ForEach(ReadingThemeID.allCases) { themeID in
                    let spec = RectoThemeSpecs.spec(for: themeID)
                    let selected = draft.themeId == themeID
                    Button {
                        var next = draft
                        next.themeId = themeID
                        setDraft(next, commit: true)
                    } label: {
                        VStack(spacing: 6) {
                            RoundedRectangle(cornerRadius: 4, style: .continuous)
                                .fill(spec.backgroundColor)
                                .frame(height: 30)
                                .overlay(
                                    RoundedRectangle(cornerRadius: 4, style: .continuous)
                                        .strokeBorder(Color.primary.opacity(0.15), lineWidth: 0.5)
                                )
                                .overlay(alignment: .leading) {
                                    Capsule()
                                        .fill(spec.bodyInkColor)
                                        .frame(width: 18, height: 3)
                                        .padding(.leading, 7)
                                }
                            Text(themeID.label)
                                .font(.caption.weight(selected ? .semibold : .regular))
                                .foregroundStyle(selected ? RectoColors.accent : RectoColors.textSecondary)
                        }
                        .padding(6)
                        .frame(maxWidth: .infinity, minHeight: 64)
                        .background(RectoColors.bgSubtle)
                        .clipShape(RoundedRectangle(cornerRadius: RectoRadius.chip, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: RectoRadius.chip, style: .continuous)
                                .strokeBorder(selected ? RectoColors.accent : Color.clear, lineWidth: 1.5)
                        )
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("\(themeID.label) theme")
                    .accessibilityAddTraits(selected ? .isSelected : [])
                }
            }
        }
    }

    // MARK: Font family

    private var fontSection: some View {
        VStack(alignment: .leading, spacing: RectoSpacing.xs) {
            SectionLabel(title: "Font family")
            Menu {
                ForEach(FontFamilyKey.allCases) { family in
                    Button {
                        var next = draft
                        next.fontFamily = family
                        setDraft(next, commit: true)
                    } label: {
                        if draft.fontFamily == family {
                            Label(family.label, systemImage: "checkmark")
                        } else {
                            Text(family.label)
                        }
                    }
                }
            } label: {
                HStack {
                    Text(draft.fontFamily.label)
                        .font(.body)
                        .foregroundStyle(RectoColors.textPrimary)
                    Spacer()
                    Image(systemName: "chevron.up.chevron.down")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(RectoColors.textSecondary)
                }
                .padding(.horizontal, 12)
                .frame(minHeight: 44)
                .background(RectoColors.bgSubtle)
                .clipShape(RoundedRectangle(cornerRadius: RectoRadius.chip, style: .continuous))
            }
            .accessibilityLabel("Font family, \(draft.fontFamily.label)")
        }
    }

    // MARK: Font size

    private var fontSizeSection: some View {
        VStack(alignment: .leading, spacing: RectoSpacing.xs) {
            HStack {
                SectionLabel(title: "Font size")
                Spacer()
                Text("\(Int((draft.fontSizeScale * 100).rounded()))%")
                    .font(.footnote.weight(.medium))
                    .monospacedDigit()
                    .foregroundStyle(RectoColors.textSecondary)
            }
            HStack(spacing: RectoSpacing.xs) {
                stepButton("minus", label: "Decrease font size") {
                    var next = draft
                    next.fontSizeScale = ((next.fontSizeScale - 0.05) * 20).rounded() / 20
                    setDraft(next, commit: true)
                }
                Slider(
                    value: Binding(
                        get: { draft.fontSizeScale },
                        set: { newValue in
                            var next = draft
                            next.fontSizeScale = newValue
                            setDraft(next, commit: false)
                        }
                    ),
                    in: 0.75...2.20,
                    step: 0.05,
                    onEditingChanged: { editing in
                        if !editing { commitDraft() }
                    }
                )
                .tint(RectoColors.accent)
                .accessibilityLabel("Font size")
                .accessibilityValue("\(Int((draft.fontSizeScale * 100).rounded())) percent")
                stepButton("plus", label: "Increase font size") {
                    var next = draft
                    next.fontSizeScale = ((next.fontSizeScale + 0.05) * 20).rounded() / 20
                    setDraft(next, commit: true)
                }
            }
        }
    }

    // MARK: Line height

    private var lineHeightSection: some View {
        VStack(alignment: .leading, spacing: RectoSpacing.xs) {
            HStack {
                SectionLabel(title: "Line height")
                Spacer()
                Text(String(format: "%.2f", draft.lineHeight))
                    .font(.footnote.weight(.medium))
                    .monospacedDigit()
                    .foregroundStyle(RectoColors.textSecondary)
            }
            Slider(
                value: Binding(
                    get: { draft.lineHeight },
                    set: { newValue in
                        var next = draft
                        next.lineHeight = newValue
                        setDraft(next, commit: false)
                    }
                ),
                in: 1.1...2.0,
                step: 0.05,
                onEditingChanged: { editing in
                    if !editing { commitDraft() }
                }
            )
            .tint(RectoColors.accent)
            .accessibilityLabel("Line height")
            .accessibilityValue(String(format: "%.2f", draft.lineHeight))
        }
    }

    // MARK: Margins

    private var marginsSection: some View {
        VStack(alignment: .leading, spacing: RectoSpacing.xs) {
            SectionLabel(title: "Page margins")
            Picker("Page margins", selection: Binding(
                get: { draft.marginPreset },
                set: { newValue in
                    var next = draft
                    next.marginPreset = newValue
                    setDraft(next, commit: true)
                }
            )) {
                ForEach(MarginPreset.allCases) { preset in
                    Text(preset.label).tag(preset)
                }
            }
            .pickerStyle(.segmented)
        }
    }

    // MARK: Alignment

    private var alignmentSection: some View {
        VStack(alignment: .leading, spacing: RectoSpacing.xs) {
            SectionLabel(title: "Text alignment")
            Picker("Text alignment", selection: Binding(
                get: { draft.textAlignment },
                set: { newValue in
                    var next = draft
                    next.textAlignment = newValue
                    setDraft(next, commit: true)
                }
            )) {
                ForEach(TextAlignmentKey.allCases) { option in
                    Text(option.label).tag(option)
                }
            }
            .pickerStyle(.segmented)

            if draft.textAlignment == .justified {
                Toggle("Hyphenation", isOn: Binding(
                    get: { draft.hyphenation },
                    set: { newValue in
                        var next = draft
                        next.hyphenation = newValue
                        setDraft(next, commit: true)
                    }
                ))
                .font(.subheadline)
                .foregroundStyle(RectoColors.textPrimary)
                .tint(RectoColors.accent)
                .frame(minHeight: 44)
            }
        }
    }

    // MARK: Flow

    private var flowSection: some View {
        VStack(alignment: .leading, spacing: RectoSpacing.xs) {
            SectionLabel(title: "Flow mode")
            Picker("Flow mode", selection: Binding(
                get: { draft.flowMode },
                set: { newValue in
                    var next = draft
                    next.flowMode = newValue
                    setDraft(next, commit: true)
                }
            )) {
                ForEach(FlowMode.allCases) { mode in
                    Text(mode.label).tag(mode)
                }
            }
            .pickerStyle(.segmented)
        }
    }

    // MARK: Publisher CSS

    private var cssSection: some View {
        VStack(alignment: .leading, spacing: RectoSpacing.xs) {
            SectionLabel(title: "Publisher CSS")
            Picker("Publisher CSS", selection: Binding(
                get: { draft.cssMode },
                set: { newValue in
                    var next = draft
                    next.cssMode = newValue
                    setDraft(next, commit: true)
                }
            )) {
                ForEach(CSSMode.allCases) { mode in
                    Text(mode.label).tag(mode)
                }
            }
            .pickerStyle(.segmented)

            Text(cssExplanation)
                .font(.caption)
                .foregroundStyle(RectoColors.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var cssExplanation: String {
        switch draft.cssMode {
        case .publisher:
            return "Honors the publisher's embedded CSS."
        case .balanced:
            return "Applies your font, size, line height, margins, and theme colors while preserving emphasis and structure."
        case .strict:
            return "Overrides inline colors, backgrounds, and font families so hardcoded publisher styling cannot defeat the active theme."
        }
    }

    private func stepButton(_ systemName: String, label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(RectoColors.textPrimary)
                .frame(width: 44, height: 44)
                .background(RectoColors.bgSubtle)
                .clipShape(RoundedRectangle(cornerRadius: RectoRadius.chip, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }

    // MARK: Draft handling

    private func loadDraft() {
        if let readerModel {
            if scope == .all {
                draft = appModel.defaults.typography
            } else {
                draft = appModel.defaults.resolved(overrides: readerModel.overrides)
            }
            hasBookOverrides = readerModel.overrides?.hasAnyOverride ?? false
        } else {
            draft = appModel.defaults.typography
        }
        loaded = true
    }

    private func setDraft(_ newValue: ResolvedTypography, commit: Bool) {
        let clamped = newValue.clamped()
        draft = clamped
        if let readerModel {
            readerModel.previewTypography(scope: scope, draft: clamped)
            if scope == .book {
                var previewOverrides = readerModel.overrides ?? BookTypographyOverrides(bookId: bookID ?? "")
                previewOverrides.store(clamped, defaults: appModel.defaults)
                hasBookOverrides = previewOverrides.hasAnyOverride
            }
        }
        if commit {
            commitDraft()
        }
    }

    private func commitDraft() {
        let clamped = draft.clamped()
        if let readerModel {
            switch scope {
            case .all:
                appModel.updateDefaults { $0.typography = clamped }
                readerModel.refreshFromGlobalDefaults()
            case .book:
                Task { @MainActor in
                    await readerModel.commitBookTypography(clamped)
                    hasBookOverrides = readerModel.overrides?.hasAnyOverride ?? false
                }
            }
        } else {
            appModel.updateDefaults { $0.typography = clamped }
        }
    }
}
