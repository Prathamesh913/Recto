import SwiftUI
import RectoCore

enum RootTab: Hashable {
    case library
    case notes
    case settings
}

struct RootTabView: View {
    @Environment(AppModel.self) private var appModel

    var body: some View {
        @Bindable var appModel = appModel
        ZStack(alignment: .bottom) {
            TabView(selection: $appModel.selectedRootTab) {
                LibraryView()
                    .tabItem { Label("Library", systemImage: "books.vertical") }
                    .tag(RootTab.library)
                GlobalNotesView()
                    .tabItem { Label("Notes", systemImage: "square.and.pencil") }
                    .tag(RootTab.notes)
                SettingsView()
                    .tabItem { Label("Settings", systemImage: "gearshape") }
                    .tag(RootTab.settings)
            }
            .tint(RectoColors.accent)

            if let toast = appModel.toast {
                RectoToastView(text: toast)
                    .padding(.bottom, 76)
                    .transition(.opacity.combined(with: .move(edge: .bottom)))
                    .allowsHitTesting(false)
            }
        }
        .animation(.easeOut(duration: 0.2), value: appModel.toast)
        .fullScreenCover(item: $appModel.activeReader) { session in
            ReaderView(session: session)
                .id(session.id)
                .environment(appModel)
                .rectoAppGrayscale()
                .interactiveDismissDisabled(true)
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
}
