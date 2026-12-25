import CoreImage
import QuartzCore
import UIKit

/// Drives an interactive page curl under the finger using Core Image's page
/// curl renderer over two page stills. The current page stays frozen while
/// Readium moves to the destination underneath; once the destination still is
/// ready, each drag update renders the curl at the finger's progress. Releasing
/// finishes the turn or lays the page back down and restores Readium.
@MainActor
final class InteractivePageCurlController: NSObject, UIGestureRecognizerDelegate {
    weak var host: UIViewController?
    var canBeginTurn: (Bool) -> Bool = { _ in false }
    var isRTL: () -> Bool = { false }
    var movePage: (Bool) async -> Bool = { _ in false }
    var backgroundColor: () -> UIColor = { .systemBackground }
    var onTurnFinished: (() -> Void)?

    private(set) var isBusy = false

    private let pan = UIPanGestureRecognizer()
    private weak var hostView: UIView?
    private var turn: Turn?

    private final class Turn {
        let id = UUID()
        let forward: Bool
        let visualForward: Bool
        let hostView: UIView
        let outgoing: CGImage
        let freezeView: UIImageView
        var frames: PageCurlFrames?
        var curlView: PageCurlView?
        var prepareTask: Task<Void, Never>?
        var moved = false
        var translationX: CGFloat = 0
        var velocityX: CGFloat = 0
        var progress: CGFloat = 0
        var released = false
        var cancelled = false
        var finishing = false
        var animationDone = false
        var restoreDone = false
        var completion: (() -> Void)?

        init(
            forward: Bool,
            visualForward: Bool,
            hostView: UIView,
            outgoing: CGImage,
            freezeView: UIImageView,
            completion: (() -> Void)?
        ) {
            self.forward = forward
            self.visualForward = visualForward
            self.hostView = hostView
            self.outgoing = outgoing
            self.freezeView = freezeView
            self.completion = completion
        }
    }

    init(host: UIViewController) {
        self.host = host
        super.init()
        pan.delegate = self
        pan.addTarget(self, action: #selector(handlePan(_:)))
        pan.cancelsTouchesInView = true
        pan.maximumNumberOfTouches = 1
        host.view.addGestureRecognizer(pan)
        hostView = host.view
    }

    func teardown() {
        if let turn {
            turn.prepareTask?.cancel()
            turn.freezeView.removeFromSuperview()
            turn.curlView?.removeFromSuperview()
        }
        turn = nil
        isBusy = false
        pan.view?.removeGestureRecognizer(pan)
        pan.delegate = nil
    }

    func configureScrollViews(in root: UIView) {
        for scrollView in scrollViews(in: root) where scrollView.panGestureRecognizer !== pan {
            scrollView.panGestureRecognizer.require(toFail: pan)
        }
    }

    func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
        guard gestureRecognizer === pan, !isBusy, let hostView = host?.view else { return false }
        let translation = pan.translation(in: hostView)
        let velocity = pan.velocity(in: hostView)
        let horizontal = abs(translation.x) > abs(translation.y) * 1.15
            || abs(velocity.x) > abs(velocity.y) * 1.15
        guard horizontal else { return false }
        let movedLeft = abs(translation.x) > 1 ? translation.x < 0 : velocity.x < 0
        let forward = isRTL() ? !movedLeft : movedLeft
        return canBeginTurn(forward)
    }

    @objc private func handlePan(_ gesture: UIPanGestureRecognizer) {
        guard let hostView = host?.view else { return }
        switch gesture.state {
        case .began:
            beginDrag(gesture, hostView: hostView)
        case .changed:
            updateDrag(gesture, hostView: hostView)
        case .ended, .cancelled, .failed:
            endDrag(gesture, hostView: hostView)
        default:
            break
        }
    }

    private func beginDrag(_ gesture: UIPanGestureRecognizer, hostView: UIView) {
        guard turn == nil else { return }
        let translation = gesture.translation(in: hostView)
        let velocity = gesture.velocity(in: hostView)
        let movedLeft = abs(translation.x) > 1 ? translation.x < 0 : velocity.x < 0
        let forward = isRTL() ? !movedLeft : movedLeft
        guard canBeginTurn(forward) else { return }
        guard let outgoing = capturePageImage(hostView, afterScreenUpdates: false) else { return }

        let background = backgroundColor()
        let freeze = UIImageView(image: UIImage(cgImage: outgoing))
        freeze.frame = hostView.bounds
        freeze.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        freeze.backgroundColor = background
        freeze.contentMode = .scaleToFill
        freeze.isUserInteractionEnabled = false
        freeze.isAccessibilityElement = false
        hostView.addSubview(freeze)

        let newTurn = Turn(
            forward: forward,
            visualForward: movedLeft,
            hostView: hostView,
            outgoing: outgoing,
            freezeView: freeze,
            completion: onTurnFinished
        )
        newTurn.translationX = translation.x
        newTurn.velocityX = velocity.x
        newTurn.progress = progress(
            translationX: translation.x,
            visualForward: movedLeft,
            width: hostView.bounds.width
        )
        turn = newTurn
        isBusy = true
        startPreparing(newTurn)
    }

    private func startPreparing(_ newTurn: Turn) {
        newTurn.prepareTask = Task { @MainActor [weak self, weak newTurn] in
            guard let self, let newTurn else { return }
            let moved = await self.movePage(newTurn.forward)
            guard self.turn === newTurn else { return }
            guard moved else {
                self.failTurn(newTurn)
                return
            }
            newTurn.moved = true
            // Let Readium draw the committed page underneath the still.
            try? await Task.sleep(nanoseconds: 55_000_000)
            guard self.turn === newTurn else { return }
            newTurn.freezeView.isHidden = true
            let incoming = self.capturePageImage(newTurn.hostView, afterScreenUpdates: true)
            newTurn.freezeView.isHidden = false
            guard let incoming else {
                self.failTurn(newTurn)
                return
            }

            let frames = PageCurlFrames(
                outgoing: newTurn.outgoing,
                incoming: incoming,
                forward: newTurn.visualForward
            )
            let curl = PageCurlView(frame: newTurn.hostView.bounds, frames: frames)
            curl.autoresizingMask = [.flexibleWidth, .flexibleHeight]
            newTurn.hostView.addSubview(curl)
            newTurn.freezeView.removeFromSuperview()
            newTurn.frames = frames
            newTurn.curlView = curl

            if newTurn.released {
                self.finishTurn(newTurn)
            } else {
                curl.show(newTurn.progress)
            }
        }
    }

    private func updateDrag(_ gesture: UIPanGestureRecognizer, hostView: UIView) {
        guard let turn else { return }
        let translation = gesture.translation(in: hostView)
        turn.translationX = translation.x
        turn.velocityX = gesture.velocity(in: hostView).x
        turn.progress = progress(
            translationX: translation.x,
            visualForward: turn.visualForward,
            width: hostView.bounds.width
        )
        turn.curlView?.show(turn.progress)
    }

    private func endDrag(_ gesture: UIPanGestureRecognizer, hostView: UIView) {
        guard let turn else { return }
        turn.released = true
        turn.cancelled = gesture.state == .cancelled || gesture.state == .failed
        if gesture.state == .ended {
            let translation = gesture.translation(in: hostView)
            turn.translationX = translation.x
            turn.velocityX = gesture.velocity(in: hostView).x
            turn.progress = progress(
                translationX: translation.x,
                visualForward: turn.visualForward,
                width: hostView.bounds.width
            )
            turn.curlView?.show(turn.progress)
        }
        if turn.curlView != nil {
            finishTurn(turn)
        }
    }

    private func finishTurn(_ turn: Turn) {
        guard self.turn === turn, !turn.finishing else { return }
        turn.finishing = true
        guard turn.moved, turn.curlView != nil else {
            failTurn(turn)
            return
        }
        let travelVelocity = turn.visualForward ? -turn.velocityX : turn.velocityX
        let turns = !turn.cancelled && (turn.progress > 0.3 || travelVelocity > 450)

        if turns {
            turn.restoreDone = true
            turn.curlView?.finish(toward: 1, duration: 0.25) { [weak self, weak turn] in
                Task { @MainActor in
                    guard let self, let turn else { return }
                    turn.animationDone = true
                    self.cleanupIfReady(turn)
                }
            }
        } else {
            turn.curlView?.finish(toward: 0, duration: 0.22) { [weak self, weak turn] in
                Task { @MainActor in
                    guard let self, let turn else { return }
                    turn.animationDone = true
                    self.cleanupIfReady(turn)
                }
            }
            Task { @MainActor [weak self, weak turn] in
                guard let self, let turn else { return }
                _ = await self.movePage(!turn.forward)
                try? await Task.sleep(nanoseconds: 30_000_000)
                guard self.turn === turn else { return }
                turn.restoreDone = true
                self.cleanupIfReady(turn)
            }
        }
    }

    private func failTurn(_ turn: Turn) {
        guard self.turn === turn, !turn.finishing else { return }
        turn.finishing = true
        turn.animationDone = true
        if turn.moved {
            Task { @MainActor [weak self, weak turn] in
                guard let self, let turn else { return }
                _ = await self.movePage(!turn.forward)
                try? await Task.sleep(nanoseconds: 30_000_000)
                guard self.turn === turn else { return }
                turn.restoreDone = true
                self.cleanupIfReady(turn)
            }
        } else {
            turn.restoreDone = true
            cleanupIfReady(turn)
        }
    }

    private func cleanupIfReady(_ turn: Turn) {
        guard self.turn === turn, turn.finishing, turn.animationDone, turn.restoreDone else { return }
        turn.curlView?.removeFromSuperview()
        turn.freezeView.removeFromSuperview()
        turn.prepareTask?.cancel()
        let completion = turn.completion
        self.turn = nil
        isBusy = false
        completion?()
    }

    private func progress(translationX: CGFloat, visualForward: Bool, width: CGFloat) -> CGFloat {
        let travel = visualForward ? -translationX : translationX
        return min(max(travel / max(width, 1), 0), 1)
    }

    private func capturePageImage(_ view: UIView, afterScreenUpdates: Bool) -> CGImage? {
        if let image = renderPageImage(view, afterScreenUpdates: afterScreenUpdates) {
            return image
        }
        return afterScreenUpdates ? nil : renderPageImage(view, afterScreenUpdates: true)
    }

    private func renderPageImage(_ view: UIView, afterScreenUpdates: Bool) -> CGImage? {
        let bounds = view.bounds
        guard bounds.width > 0, bounds.height > 0 else { return nil }
        let format = UIGraphicsImageRendererFormat()
        format.scale = max(view.window?.screen.scale ?? view.traitCollection.displayScale, 1)
        format.opaque = true
        let renderer = UIGraphicsImageRenderer(bounds: bounds, format: format)
        var drawn = false
        let image = renderer.image { context in
            backgroundColor().setFill()
            context.fill(bounds)
            drawn = view.drawHierarchy(in: bounds, afterScreenUpdates: afterScreenUpdates)
        }
        guard drawn, let cgImage = image.cgImage else { return nil }
        return cgImage
    }

    private func scrollViews(in view: UIView) -> [UIScrollView] {
        var result: [UIScrollView] = []
        if let scrollView = view as? UIScrollView {
            result.append(scrollView)
        }
        for subview in view.subviews {
            result.append(contentsOf: scrollViews(in: subview))
        }
        return result
    }
}

/// Renders one Core Image page-curl frame from the outgoing and incoming
/// page stills. A forward swipe peels the outgoing page off its right edge;
/// a backward swipe lays the previous page back in from the left.
struct PageCurlFrames {
    let outgoing: CGImage
    let incoming: CGImage
    let forward: Bool

    private static let context = CIContext()

    func image(at progress: CGFloat) -> CGImage? {
        let progress = min(max(progress, 0), 1)
        let sheet = CIImage(cgImage: forward ? outgoing : incoming)
        let under = CIImage(cgImage: forward ? incoming : outgoing)
        if progress <= 0 || progress >= 1 {
            return progress <= 0 ? outgoing : incoming
        }
        let extent = sheet.extent
        // The back of the sheet shows the page faded into the paper colour so
        // dark themes never turn over a bright white sheet.
        let paperColor = sheet
            .cropped(to: CGRect(x: extent.minX, y: extent.minY, width: 1, height: 1))
            .clampedToExtent()
            .cropped(to: extent)
        let paper = sheet.applyingFilter("CIDissolveTransition", parameters: [
            kCIInputTargetImageKey: paperColor,
            kCIInputTimeKey: 0.7,
        ]).cropped(to: extent)

        // CIPageCurlWithShadowTransition paints a bright glint on dark pages;
        // dark themes use the plain curl filter instead.
        var pixel = [UInt8](repeating: 0, count: 4)
        Self.context.render(
            paperColor,
            toBitmap: &pixel,
            rowBytes: 4,
            bounds: CGRect(x: extent.minX, y: extent.minY, width: 1, height: 1),
            format: .RGBA8,
            colorSpace: CGColorSpaceCreateDeviceRGB()
        )
        let isDark = Int(pixel[0]) + Int(pixel[1]) + Int(pixel[2]) < 3 * 96

        var parameters: [String: Any] = [
            kCIInputImageKey: sheet,
            kCIInputTargetImageKey: under,
            "inputBacksideImage": paper,
            "inputExtent": CIVector(cgRect: extent),
            kCIInputTimeKey: forward ? progress : 1 - progress,
            kCIInputAngleKey: CGFloat.pi,
            kCIInputRadiusKey: extent.width / 8,
        ]
        if isDark {
            parameters["inputShadingImage"] = CIImage(
                color: CIColor(red: 0, green: 0, blue: 0, alpha: 0)
            ).cropped(to: extent)
        }
        let filterName = isDark ? "CIPageCurlTransition" : "CIPageCurlWithShadowTransition"
        guard let output = CIFilter(name: filterName, parameters: parameters)?.outputImage else {
            return nil
        }
        return Self.context.createCGImage(output, from: extent)
    }
}

/// Draws one page-curl frame and animates the remaining turn on release.
@MainActor
final class PageCurlView: UIView {
    private let frames: PageCurlFrames
    private var timer: Timer?
    private(set) var progress: CGFloat = 0
    private var completion: (() -> Void)?

    init(frame: CGRect, frames: PageCurlFrames) {
        self.frames = frames
        super.init(frame: frame)
        isUserInteractionEnabled = false
        layer.contentsGravity = .resize
        show(0)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func show(_ progress: CGFloat) {
        self.progress = progress
        layer.contents = frames.image(at: progress)
    }

    func finish(toward target: CGFloat = 1, duration: TimeInterval = 0.45, completion: (() -> Void)? = nil) {
        timer?.invalidate()
        self.completion = completion
        let start = CACurrentMediaTime()
        let from = progress
        let timer = Timer(timeInterval: 1.0 / 60, repeats: true) { [weak self] timer in
            MainActor.assumeIsolated {
                guard let self else {
                    timer.invalidate()
                    return
                }
                let time = min(1, (CACurrentMediaTime() - start) / max(duration, 0.01))
                let eased = CGFloat(time * time * (3 - 2 * time))
                self.show(from + (target - from) * eased)
                if time >= 1 {
                    timer.invalidate()
                    self.timer = nil
                    let done = self.completion
                    self.completion = nil
                    done?()
                }
            }
        }
        self.timer = timer
        RunLoop.main.add(timer, forMode: .common)
    }

    override func removeFromSuperview() {
        timer?.invalidate()
        timer = nil
        super.removeFromSuperview()
    }
}
