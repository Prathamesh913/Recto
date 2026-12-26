import SwiftUI

/// Root destinations selected by the native tab bar. Raw values match the
/// `TabView(selection:)` tags; value 3 is the Add action, not a destination.
enum RootTab: Int, Hashable {
    case library = 0
    case notes = 1
    case settings = 2
}

struct RootTabView: View {
    @Environment(AppModel.self) private var appModel

    /// The native tab bar selection. The trailing Add tab uses value 3 and is
    /// immediately bounced back to `previousTab` so its empty content never
    /// becomes a visible destination.
    @State private var selectedTab = 0
    @State private var previousTab = 0
    @State private var showAdd = false
    @Namespace private var readerZoomNamespace

    private static let addTabValue = 3

    var body: some View {
        @Bindable var appModel = appModel
        ZStack(alignment: .bottom) {
            tabs
                .tint(RectoColors.accent)
                .onAppear {
                    selectedTab = appModel.selectedRootTab.rawValue
                    previousTab = selectedTab
                }
                .onChange(of: selectedTab) { _, newValue in
                    guard newValue != Self.addTabValue else {
                        showAdd = true
                        selectedTab = previousTab
                        return
                    }
                    previousTab = newValue
                    if let tab = RootTab(rawValue: newValue) {
                        appModel.selectedRootTab = tab
                    }
                }
                .onChange(of: appModel.selectedRootTab) { _, newValue in
                    let raw = newValue.rawValue
                    guard selectedTab != raw else { return }
                    selectedTab = raw
                    previousTab = raw
                }
                .sheet(isPresented: $showAdd) {
                    AddFlowSheet()
                        .rectoAppGrayscale()
                }

            if let toast = appModel.toast {
                RectoToastView(text: toast)
                    .padding(.bottom, 76)
                    .transition(.opacity.combined(with: .move(edge: .bottom)))
                    .allowsHitTesting(false)
            }
        }
        .animation(.easeOut(duration: 0.2), value: appModel.toast)
        .fullScreenCover(item: $appModel.activeReader) { session in
            readerDestination(for: session)
        }
        .alert(
            appModel.alert?.title ?? "",
            isPresented: Binding(
                get: { appModel.alert != nil },
                set: { newValue in
                    if !newValue { appModel.alert = nil }
                }
            ),
            presenting: appModel.alert
        ) { alert in
            if alert.primaryAction != nil {
                Button(alert.primaryTitle) {
                    let action = alert.primaryAction
                    appModel.alert = nil
                    Task { @MainActor in
                        // Let the alert finish dismissing before presenting
                        // the reader or another modal surface.
                        try? await Task.sleep(nanoseconds: 150_000_000)
                        action?()
                    }
                }
            }
            if let secondaryTitle = alert.secondaryTitle {
                Button(secondaryTitle) {
                    let action = alert.secondaryAction
                    appModel.alert = nil
                    action?()
                }
            }
            if alert.primaryAction == nil && alert.secondaryTitle == nil {
                Button("OK", role: .cancel) {
                    appModel.alert = nil
                }
            }
        } message: { alert in
            Text(alert.message)
        }
        .overlay(alignment: .top) {
            if appModel.importing, let status = appModel.importStatus {
                HStack(spacing: 8) {
                    ProgressView()
                        .controlSize(.small)
                    Text(status)
                        .font(.footnote.weight(.medium))
                        .monospacedDigit()
                }
                .foregroundStyle(RectoColors.textPrimary)
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
                .background(RectoColors.bgElevated)
                .clipShape(Capsule())
                .overlay(Capsule().strokeBorder(RectoColors.hairline, lineWidth: 0.5))
                .padding(.top, 8)
                .transition(.opacity)
            }
        }
        .task {
            await appModel.startup()
        }
    }

    @ViewBuilder
    private func readerDestination(for session: ReaderSession) -> some View {
        let base = ReaderView(session: session)
            .id(session.id)
            .environment(appModel)
            .rectoAppGrayscale()
            .interactiveDismissDisabled(true)
        if #available(iOS 18.0, *) {
            base.navigationTransition(.zoom(sourceID: session.bookID, in: readerZoomNamespace))
        } else {
            base
        }
    }

    @ViewBuilder
    private var tabs: some View {
        if #available(iOS 18.0, *) {
            modernTabs
        } else {
            legacyTabs
        }
    }

    /// Native system tab bar using the iOS 18 `Tab(value:)` builder. Labels are
    /// icon-only with explicit VoiceOver labels, and the trailing Add action
    /// uses the system detached role where available.
    @available(iOS 18, *)
    private var modernTabs: some View {
        TabView(selection: $selectedTab) {
            Tab(value: 0) {
                LibraryView(readerZoomNamespace: readerZoomNamespace)
            } label: {
                Image(systemName: "books.vertical")
                    .accessibilityLabel("Library")
            }

            Tab(value: 1) {
                GlobalNotesView()
            } label: {
                Image(systemName: "square.and.pencil")
                    .accessibilityLabel("Notes")
            }

            Tab(value: 2) {
                SettingsView()
            } label: {
                Image(systemName: "gearshape")
                    .accessibilityLabel("Settings")
            }

            if #available(iOS 27, *) {
                // The prominent role detaches the action tab to the trailing
                // edge as its own circle on iOS 27.
                Tab(value: Self.addTabValue, role: .prominent) {
                    Color.clear
                } label: {
                    addTabLabel
                }
            } else if #available(iOS 26, *) {
                // The search role is the iOS 26 way to detach a trailing tab.
                Tab(value: Self.addTabValue, role: .search) {
                    Color.clear
                } label: {
                    addTabLabel
                }
            } else {
                Tab(value: Self.addTabValue) {
                    Color.clear
                } label: {
                    addTabLabel
                }
            }
        }
    }

    /// Pre-iOS 18 fallback. The Add action is a normal tab until the system
    /// offers the detached role; no custom floating button mimics it.
    private var legacyTabs: some View {
        TabView(selection: $selectedTab) {
            LibraryView()
                .tabItem {
                    Image(systemName: "books.vertical")
                        .accessibilityLabel("Library")
                }
                .tag(0)

            GlobalNotesView()
                .tabItem {
                    Image(systemName: "square.and.pencil")
                        .accessibilityLabel("Notes")
                }
                .tag(1)

            SettingsView()
                .tabItem {
                    Image(systemName: "gearshape")
                        .accessibilityLabel("Settings")
                }
                .tag(2)

            Color.clear
                .tabItem {
                    Image(systemName: "plus")
                        .accessibilityLabel("Add to library")
                }
                .tag(Self.addTabValue)
        }
    }

    private var addTabLabel: some View {
        Image(systemName: "plus")
            .foregroundStyle(RectoColors.accent)
            .accessibilityLabel("Add to library")
    }
}
