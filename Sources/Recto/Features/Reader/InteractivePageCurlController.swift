import CoreImage
import QuartzCore
import UIKit

/// Drives an interactive page curl under the finger using Core Image's page
/// curl renderer over two page stills.
///
/// The outgoing still and its overlay live in a sibling of the Readium view,
/// so the navigator can move to the destination page underneath without ever
/// being exposed. As soon as the pagination scroll view adopts the new page,
/// the destination still is captured and every drag update renders a curl
/// frame directly from the finger's travel. Releasing either finishes the
/// turn or lays the page back down and restores Readium.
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
    /// Maximum capture scale. Two times keeps the turning page crisp while
    /// halving the pixel work of capturing and rendering compared with a 3x
    /// display.
    private static let maxCaptureScale: CGFloat = 2.0

    private final class Turn {
        let id = UUID()
        let forward: Bool
        let visualForward: Bool
        let hostView: UIView
        let overlay: UIView
        let outgoing: CGImage
        let freezeView: UIImageView
        var frames: PageCurlFrames?
        var curlView: PageCurlView?
        var moveTask: Task<Bool, Never>?
        var prepareTask: Task<Void, Never>?
        var moved = false
        var moveSettled = false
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
            overlay: UIView,
            outgoing: CGImage,
            freezeView: UIImageView,
            completion: (() -> Void)?
        ) {
            self.forward = forward
            self.visualForward = visualForward
            self.hostView = hostView
            self.overlay = overlay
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
            turn.moveTask?.cancel()
            turn.overlay.removeFromSuperview()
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
        let horizontal = abs(translation.x) > abs(translation.y) * 1.1
            || abs(velocity.x) > abs(velocity.y) * 1.1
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
        configureScrollViews(in: hostView)

        let translation = gesture.translation(in: hostView)
        let velocity = gesture.velocity(in: hostView)
        let movedLeft = abs(translation.x) > 1 ? translation.x < 0 : velocity.x < 0
        let forward = isRTL() ? !movedLeft : movedLeft
        guard canBeginTurn(forward) else { return }
        guard let outgoing = capturePageImage(hostView, afterScreenUpdates: false) else { return }

        let background = backgroundColor()
        let overlay = makeOverlay(for: hostView)
        let freeze = UIImageView(image: UIImage(cgImage: outgoing))
        freeze.frame = overlay.bounds
        freeze.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        freeze.backgroundColor = background
        freeze.contentMode = .scaleToFill
        freeze.isUserInteractionEnabled = false
        freeze.isAccessibilityElement = false
        overlay.addSubview(freeze)

        let newTurn = Turn(
            forward: forward,
            visualForward: movedLeft,
            hostView: hostView,
            overlay: overlay,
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

    /// Places the curl overlay beside the Readium view, never inside it, so
    /// capturing the navigator can never capture the curl itself and the
    /// overlay never has to be hidden during a capture.
    private func makeOverlay(for hostView: UIView) -> UIView {
        let overlay = UIView()
        overlay.backgroundColor = .clear
        overlay.isUserInteractionEnabled = false
        overlay.isAccessibilityElement = false
        if let superview = hostView.superview {
            overlay.frame = hostView.convert(hostView.bounds, to: superview)
            overlay.autoresizingMask = [.flexibleWidth, .flexibleHeight]
            superview.insertSubview(overlay, aboveSubview: hostView)
        } else {
            overlay.frame = hostView.bounds
            overlay.autoresizingMask = [.flexibleWidth, .flexibleHeight]
            hostView.addSubview(overlay)
        }
        return overlay
    }

    private func startPreparing(_ newTurn: Turn) {
        let hostView = newTurn.hostView
        let paginationScrollView = paginationScrollView(in: hostView)

        newTurn.prepareTask = Task { @MainActor [weak self, weak newTurn] in
            guard let self, let newTurn else { return }

            let offsetBeforeMove = paginationScrollView?.contentOffset
            let moveTask = Task { @MainActor [weak self] in
                guard let self else { return false }
                return await self.movePage(newTurn.forward)
            }
            newTurn.moveTask = moveTask

            // Readium's non-animated page move updates its paging scroll view
            // immediately, then sleeps 100 ms before returning. Watch the
            // offset so the destination still can be captured a frame later
            // instead of waiting out that delay.
            var destinationShown = false
            if let scrollView = paginationScrollView, let offsetBeforeMove {
                for _ in 0..<30 {
                    await Task.yield()
                    if scrollView.contentOffset != offsetBeforeMove {
                        destinationShown = true
                        break
                    }
                    try? await Task.sleep(nanoseconds: 2_000_000)
                    if self.turn !== newTurn { return }
                }
            }

            if destinationShown {
                // Let the destination page draw before capturing it.
                try? await Task.sleep(nanoseconds: 8_000_000)
            } else {
                let moved = await moveTask.value
                guard self.turn === newTurn else { return }
                if !moved {
                    self.failTurn(newTurn)
                    return
                }
            }
            guard self.turn === newTurn else { return }
            newTurn.moved = true

            guard let incoming = self.capturePageImage(hostView, afterScreenUpdates: true) else {
                // Ensure the move has fully settled before restoring.
                let moved = await moveTask.value
                guard self.turn === newTurn else { return }
                if moved {
                    newTurn.moved = true
                    self.failTurn(newTurn)
                } else {
                    self.failTurn(newTurn)
                }
                return
            }

            let frames = PageCurlFrames(
                outgoing: newTurn.outgoing,
                incoming: incoming,
                forward: newTurn.visualForward
            )
            let curl = PageCurlView(frame: newTurn.overlay.bounds, frames: frames)
            curl.autoresizingMask = [.flexibleWidth, .flexibleHeight]
            newTurn.overlay.addSubview(curl)
            newTurn.frames = frames
            newTurn.curlView = curl
            curl.show(newTurn.progress)
            newTurn.freezeView.removeFromSuperview()

            Task { @MainActor [weak self, weak newTurn] in
                guard let self, let newTurn else { return }
                let moved = await moveTask.value
                guard self.turn === newTurn else { return }
                newTurn.moved = newTurn.moved || moved
                newTurn.moveSettled = true
                if newTurn.released {
                    self.finishTurn(newTurn)
                } else if newTurn.finishing {
                    self.cleanupIfReady(newTurn)
                }
            }

            if newTurn.released {
                self.finishTurn(newTurn)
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
        let turns = !turn.cancelled && (turn.progress > 0.25 || travelVelocity > 350)

        if turns {
            turn.restoreDone = true
            turn.curlView?.finish(toward: 1, duration: 0.18) { [weak self, weak turn] in
                Task { @MainActor in
                    guard let self, let turn else { return }
                    turn.animationDone = true
                    self.cleanupIfReady(turn)
                }
            }
        } else {
            turn.curlView?.finish(toward: 0, duration: 0.14) { [weak self, weak turn] in
                Task { @MainActor in
                    guard let self, let turn else { return }
                    turn.animationDone = true
                    self.cleanupIfReady(turn)
                }
            }
            Task { @MainActor [weak self, weak turn] in
                guard let self, let turn else { return }
                _ = await turn.moveTask?.value
                guard self.turn === turn else { return }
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
                _ = await turn.moveTask?.value
                guard self.turn === turn else { return }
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
        guard self.turn === turn, turn.finishing, turn.animationDone, turn.restoreDone,
              turn.moveSettled || !turn.moved
        else { return }
        turn.overlay.removeFromSuperview()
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
        let screenScale = view.window?.screen.scale ?? view.traitCollection.displayScale
        format.scale = max(min(screenScale, Self.maxCaptureScale), 1)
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

    /// Finds Readium's paging scroll view (the one that holds one horizontally
    /// paged spread per screen).
    private func paginationScrollView(in view: UIView) -> UIScrollView? {
        if let scrollView = view as? UIScrollView,
           scrollView.isPagingEnabled,
           scrollView.contentSize.width > scrollView.bounds.width {
            return scrollView
        }
        for subview in view.subviews {
            if let found = paginationScrollView(in: subview) {
                return found
            }
        }
        return nil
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

/// Renders Core Image page-curl frames from the outgoing and incoming page
/// stills. Static image inputs and the filter are prepared once per turn; each
/// drag update only changes `inputTime` and renders one frame. A forward swipe
/// peels the outgoing page off its right edge; a backward swipe lays the
/// previous page back in from the left.
@MainActor
final class PageCurlFrames {
    let outgoing: CGImage
    let incoming: CGImage
    let forward: Bool

    private static let context = CIContext(options: [.cacheIntermediates: true])

    private let extent: CGRect
    private let filter: CIFilter?

    init(outgoing: CGImage, incoming: CGImage, forward: Bool) {
        self.outgoing = outgoing
        self.incoming = incoming
        self.forward = forward

        let sheet = CIImage(cgImage: forward ? outgoing : incoming)
        let under = CIImage(cgImage: forward ? incoming : outgoing)
        let sheetExtent = sheet.extent
        extent = sheetExtent

        // The back of the sheet shows the page faded into the paper colour so
        // dark themes never turn over a bright white sheet.
        let paperColor = sheet
            .cropped(to: CGRect(x: sheetExtent.minX, y: sheetExtent.minY, width: 1, height: 1))
            .clampedToExtent()
            .cropped(to: sheetExtent)
        let paper = sheet.applyingFilter("CIDissolveTransition", parameters: [
            kCIInputTargetImageKey: paperColor,
            kCIInputTimeKey: 0.7,
        ]).cropped(to: sheetExtent)

        // CIPageCurlWithShadowTransition paints a bright glint on dark pages;
        // dark themes use the plain curl filter instead.
        var pixel = [UInt8](repeating: 0, count: 4)
        Self.context.render(
            paperColor,
            toBitmap: &pixel,
            rowBytes: 4,
            bounds: CGRect(x: sheetExtent.minX, y: sheetExtent.minY, width: 1, height: 1),
            format: .RGBA8,
            colorSpace: CGColorSpaceCreateDeviceRGB()
        )
        let isDark = Int(pixel[0]) + Int(pixel[1]) + Int(pixel[2]) < 3 * 96

        let filterName = isDark ? "CIPageCurlTransition" : "CIPageCurlWithShadowTransition"
        let filter = CIFilter(name: filterName)
        filter?.setValue(sheet, forKey: kCIInputImageKey)
        filter?.setValue(under, forKey: kCIInputTargetImageKey)
        filter?.setValue(paper, forKey: "inputBacksideImage")
        filter?.setValue(CIVector(cgRect: sheetExtent), forKey: kCIInputExtentKey)
        filter?.setValue(forward ? 0 : 1, forKey: kCIInputTimeKey)
        filter?.setValue(CGFloat.pi, forKey: kCIInputAngleKey)
        filter?.setValue(Float(sheetExtent.width / 8), forKey: kCIInputRadiusKey)
        if isDark {
            let shading = CIImage(
                color: CIColor(red: 0, green: 0, blue: 0, alpha: 0)
            ).cropped(to: sheetExtent)
            filter?.setValue(shading, forKey: "inputShadingImage")
        }
        self.filter = filter
    }

    func image(at progress: CGFloat) -> CGImage? {
        let clamped = min(max(progress, 0), 1)
        if clamped <= 0 { return outgoing }
        if clamped >= 1 { return incoming }
        guard let filter else { return nil }
        let time: Float = forward ? Float(clamped) : Float(1 - clamped)
        filter.setValue(time, forKey: kCIInputTimeKey)
        guard let output = filter.outputImage else { return nil }
        return Self.context.createCGImage(output, from: extent)
    }
}

/// Draws one page-curl frame and animates the remaining turn on release.
/// Release animation uses ease-out so motion starts immediately and settles
/// quickly; drag updates are direct, with no delay or easing.
@MainActor
final class PageCurlView: UIView {
    private let frames: PageCurlFrames
    private var displayLink: CADisplayLink?
    private(set) var progress: CGFloat = 0
    private var completion: (() -> Void)?
    private var animationStart: CFTimeInterval = 0
    private var animationDuration: TimeInterval = 0
    private var animationFrom: CGFloat = 0
    private var animationTarget: CGFloat = 0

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
        displayLink?.invalidate()
        displayLink = nil
        self.completion = completion
        if abs(progress - target) < 0.0001 {
            show(target)
            let done = self.completion
            self.completion = nil
            done?()
            return
        }
        animationFrom = progress
        animationTarget = target
        animationDuration = max(duration, 0.01)
        animationStart = CACurrentMediaTime()
        let link = CADisplayLink(target: self, selector: #selector(tick(_:)))
        link.add(to: .main, forMode: .common)
        displayLink = link
    }

    @objc private func tick(_ link: CADisplayLink) {
        let elapsed = CACurrentMediaTime() - animationStart
        let t = min(max(elapsed / animationDuration, 0), 1)
        // Ease-out cubic: responds immediately to the release, settles softly.
        let eased = 1 - pow(1 - t, 3)
        show(animationFrom + (animationTarget - animationFrom) * CGFloat(eased))
        if t >= 1 {
            link.invalidate()
            displayLink = nil
            let done = completion
            completion = nil
            done?()
        }
    }

    override func removeFromSuperview() {
        displayLink?.invalidate()
        displayLink = nil
        super.removeFromSuperview()
    }
}
