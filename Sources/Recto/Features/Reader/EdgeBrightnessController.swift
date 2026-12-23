import UIKit

/// Optional vertical drag along the leftmost 24 pt edge of the reading canvas
/// that adjusts screen brightness. The gesture is attached directly to the
/// Readium navigator view so it never intercepts taps or text selection.
@MainActor
final class EdgeBrightnessController: NSObject, UIGestureRecognizerDelegate {
    private weak var view: UIView?
    private let isEnabled: @MainActor () -> Bool
    private let onIndicator: @MainActor (CGFloat?) -> Void
    private var startBrightness: CGFloat = 0.5
    private var hideTask: Task<Void, Never>?

    init(
        view: UIView,
        isEnabled: @escaping @MainActor () -> Bool,
        onIndicator: @escaping @MainActor (CGFloat?) -> Void
    ) {
        self.view = view
        self.isEnabled = isEnabled
        self.onIndicator = onIndicator
        super.init()
    }

    func install() {
        guard let view else { return }
        let pan = UIPanGestureRecognizer(target: self, action: #selector(handlePan(_:)))
        pan.delegate = self
        pan.maximumNumberOfTouches = 1
        pan.cancelsTouchesInView = true
        pan.delaysTouchesBegan = false
        view.addGestureRecognizer(pan)
    }

    func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
        guard isEnabled(), let pan = gestureRecognizer as? UIPanGestureRecognizer, let view = pan.view else {
            return false
        }
        let location = pan.location(in: view)
        let translation = pan.translation(in: view)
        let startX = location.x - translation.x
        guard startX >= -4, startX <= 24 else { return false }
        return abs(translation.y) >= abs(translation.x) * 0.75
    }

    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer) -> Bool {
        false
    }

    @objc private func handlePan(_ gesture: UIPanGestureRecognizer) {
        guard let view = gesture.view, let screen = view.window?.windowScene?.screen else { return }
        switch gesture.state {
        case .began:
            startBrightness = screen.brightness
            hideTask?.cancel()
            onIndicator(screen.brightness)
        case .changed:
            let translation = gesture.translation(in: view)
            let proposed = startBrightness - translation.y / 420.0
            let clamped = min(max(proposed, 0.0), 1.0)
            screen.brightness = clamped
            onIndicator(clamped)
        case .ended, .cancelled, .failed:
            let value = screen.brightness
            onIndicator(value)
            hideTask?.cancel()
            hideTask = Task { [weak self] in
                try? await Task.sleep(nanoseconds: 650_000_000)
                guard !Task.isCancelled else { return }
                self?.onIndicator(nil)
            }
        default:
            break
        }
    }
}
