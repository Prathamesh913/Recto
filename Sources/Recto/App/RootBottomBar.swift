import SwiftUI

/// Custom floating root navigation bar: one glass pill for the three root
/// destinations and a separate floating dice button for Pick My Next Read.
struct RootBottomBar: View {
    let selectedTab: RootTab
    let isDiceBusy: Bool
    let onSelectTab: (RootTab) -> Void
    let onDice: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Namespace private var selectionNamespace

    private struct TabItem: Identifiable {
        let tab: RootTab
        let title: String
        let icon: String
        var id: RootTab { tab }
    }

    private let items: [TabItem] = [
        TabItem(tab: .library, title: "Library", icon: "books.vertical"),
        TabItem(tab: .notes, title: "Notes", icon: "square.and.pencil"),
        TabItem(tab: .settings, title: "Settings", icon: "gearshape"),
    ]

    var body: some View {
        HStack(spacing: 10) {
            HStack(spacing: 0) {
                ForEach(items) { item in
                    let isSelected = selectedTab == item.tab
                    Button {
                        onSelectTab(item.tab)
                    } label: {
                        VStack(spacing: 3) {
                            Image(systemName: item.icon)
                                .font(.system(size: 18, weight: .medium))
                                .frame(height: 22)
                            Text(item.title)
                                .font(.caption2.weight(isSelected ? .semibold : .medium))
                                .lineLimit(1)
                                .minimumScaleFactor(0.75)
                        }
                        .foregroundStyle(isSelected ? RectoColors.accent : RectoColors.textSecondary)
                        .frame(maxWidth: .infinity)
                        .frame(height: 48)
                        .background {
                            if isSelected {
                                Capsule(style: .continuous)
                                    .fill(RectoColors.accent.opacity(0.16))
                                    .overlay(
                                        Capsule(style: .continuous)
                                            .strokeBorder(RectoColors.accent.opacity(0.28), lineWidth: 0.75)
                                    )
                                    .matchedGeometryEffect(id: "rootTabSelection", in: selectionNamespace)
                            }
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(RectoTactileButtonStyle(reduceMotion: reduceMotion))
                    .accessibilityLabel(item.title)
                    .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
                }
            }
            .padding(4)
            .frame(maxWidth: .infinity)
            .rectoGlassCapsule()
            .animation(reduceMotion ? nil : .easeOut(duration: 0.18), value: selectedTab)

            diceButton
        }
        .frame(height: 56)
    }

    private var diceButton: some View {
        Button(action: onDice) {
            Image(systemName: "die.face.5.fill")
                .font(.system(size: 20, weight: .semibold))
                .foregroundStyle(RectoColors.onAccent)
                .frame(width: 50, height: 50)
                .background(RectoColors.accent, in: Circle())
                .shadow(color: Color.black.opacity(0.12), radius: 10, x: 0, y: 6)
                .frame(width: 56, height: 56)
                .contentShape(Rectangle())
        }
        .buttonStyle(RectoTactileButtonStyle(reduceMotion: reduceMotion))
        .disabled(isDiceBusy)
        .opacity(isDiceBusy ? 0.6 : 1)
        .accessibilityLabel(isDiceBusy ? "Rolling through books" : "Pick a random unread book")
        .accessibilityHint("Rolls through your library and lands on an Up next book.")
    }
}
