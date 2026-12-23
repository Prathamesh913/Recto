import SwiftUI

/// Applies the opt-out e-ink grayscale look to a view subtree. SwiftUI
/// presentation containers (sheets, full-screen covers, lightboxes) are
/// separate render trees, so each presented root calls `rectoAppGrayscale()`.
struct RectoGrayscaleModifier: ViewModifier {
    let enabled: Bool

    func body(content: Content) -> some View {
        content.grayscale(enabled ? 1 : 0)
    }
}

private struct RectoAppGrayscaleModifier: ViewModifier {
    @Environment(AppModel.self) private var appModel

    func body(content: Content) -> some View {
        content.modifier(
            RectoGrayscaleModifier(enabled: appModel.defaults.einkGrayscaleEnabled)
        )
    }
}

extension View {
    func rectoGrayscale(_ enabled: Bool) -> some View {
        modifier(RectoGrayscaleModifier(enabled: enabled))
    }

    func rectoAppGrayscale() -> some View {
        modifier(RectoAppGrayscaleModifier())
    }
}
