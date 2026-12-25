import UIKit

/// Presents UIKit's native page-curl transition over the Readium navigator.
///
/// Taps and volume turns play a programmatic curl from page snapshots. Drags
/// use the same `UIPageViewController` interactively: its pan recognizer is
/// moved onto the navigator so the curl follows the finger, while a snapshot
/// of the current page hides Readium's instant page move and the destination
/// snapshot fills in as soon as the navigator commits the new page.
@MainActor
final class PageCurlTransitionController: NSObject, UIPageViewControllerDataSource,
    UIPageViewControllerDelegate, UIGestureRecognizerDelegate
{
    weak var host: UIViewController?

    var canBeginTurn: (Bool) -> Bool = { _ in false }
    var isRTL: () -> Bool = { false }
    var movePage: (Bool) async -> Bool = { _ in false }
    var backgroundColor: () -> UIColor = { .systemBackground }
    var onTurnFinished: (() -> Void)?

    private let pageController: UIPageViewController
    private var panGesture: UIPanGestureRecognizer?

    private var isProgrammaticAnimating = false
    private var isInteractiveActive = false
    private var isTransitionStarted = false
    private var isTransitionFinished = false
    private var isCleaningUp = false

    private var pendingForward: Bool?
    private var pendingNeighbor: PageSnapshotViewController?
    private var neighborTask: Task<Bool, Never>?

    var isBusy: Bool {
        isProgrammaticAnimating || isInteractiveActive || isCleaningUp
    }

    init(host: UIViewController) {
        self.host = host
        pageController = UIPageViewController(
            transitionStyle: .pageCurl,
            navigationOrientation: .horizontal,
            options: [
                .spineLocation: NSNumber(
                    value: UIPageViewController.SpineLocation.min.rawValue
                ),
            ]
        )
        super.init()

        pageController.isDoubleSided = false
        pageController.dataSource = self
        pageController.delegate = self
        pageController.loadViewIfNeeded()

        // The finger starts on the navigator, so the curl's pan recognizer
        // listens there. Edge taps stay with Readium's own tap handling.
        for recognizer in pageController.gestureRecognizers {
            guard let pan = recognizer as? UIPanGestureRecognizer else {
                recognizer.isEnabled = false
                continue
            }
            pan.delegate = self
            pan.addTarget(self, action: #selector(handlePan(_:)))
            pan.cancelsTouchesInView = true
            pan.maximumNumberOfTouches = 1
            host.view.addGestureRecognizer(pan)
            panGesture = pan
        }
    }

    func teardown() {
        neighborTask?.cancel()
        neighborTask = nil
        dismissOverlay()
        if let panGesture {
            panGesture.view?.removeGestureRecognizer(panGesture)
        }
        panGesture = nil
        resetInteractiveState()
        isProgrammaticAnimating = false
    }

    /// Scroll views must not slide pages while the curl recognizer is deciding
    /// whether to handle a horizontal drag.
    func configureScrollViews(in root: UIView) {
        guard let panGesture else { return }
        for scrollView in scrollViews(in: root) where scrollView.panGestureRecognizer !== panGesture {
            scrollView.panGestureRecognizer.require(toFail: panGesture)
        }
    }

    func snapshotCurrentPage() -> UIView? {
        guard let host, host.isViewLoaded else { return nil }
        return host.view.snapshotView(afterScreenUpdates: false)
    }

    func snapshotUpdatedPage() -> UIView? {
        guard let host, host.isViewLoaded else { return nil }
        return snapshotHostExcludingOverlay(afterScreenUpdates: true)
    }

    /// Animates a programmatic page turn (taps, volume buttons and Reduce
    /// Motion fallback) using the native curl.
    func animate(
        from oldSnapshot: UIView,
        to newSnapshot: UIView,
        direction: UIPageViewController.NavigationDirection,
        background: UIColor,
        completion: @escaping () -> Void
    ) {
        guard !isBusy, let host, host.isViewLoaded else {
            completion()
            return
        }
        isProgrammaticAnimating = true
        presentOverlayIfNeeded()
        pageController.view.backgroundColor = background

        let outgoing = PageSnapshotViewController(snapshot: oldSnapshot, background: background)
        let incoming = PageSnapshotViewController(snapshot: newSnapshot, background: background)
        pageController.setViewControllers([outgoing], direction: direction, animated: false)
        pageController.view.layoutIfNeeded()

        pageController.setViewControllers([incoming], direction: direction, animated: true) { [weak self] _ in
            Task { @MainActor in
                self?.dismissOverlay()
                self?.isProgrammaticAnimating = false
                completion()
            }
        }
    }

    // MARK: Overlay

    private func presentOverlayIfNeeded() {
        guard let host, host.isViewLoaded else { return }
        if pageController.parent == nil {
            host.addChild(pageController)
            host.view.addSubview(pageController.view)
            pageController.didMove(toParent: host)
        } else if pageController.view.superview !== host.view {
            host.view.addSubview(pageController.view)
        }
        host.view.bringSubviewToFront(pageController.view)
        pageController.view.frame = host.view.bounds
        pageController.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        pageController.view.backgroundColor = backgroundColor()
        pageController.view.isUserInteractionEnabled = false
        pageController.view.isHidden = false
    }

    private func dismissOverlay() {
        if pageController.parent != nil {
            pageController.willMove(toParent: nil)
            pageController.view.removeFromSuperview()
            pageController.removeFromParent()
        } else {
            pageController.viewIfLoaded?.removeFromSuperview()
        }
        pageController.viewIfLoaded?.isHidden = false
        pendingNeighbor = nil
        pendingForward = nil
    }

    private func snapshotHostExcludingOverlay(afterScreenUpdates: Bool) -> UIView? {
        guard let host, host.isViewLoaded else { return nil }
        let overlay = pageController.viewIfLoaded
        let wasPresented = overlay?.superview != nil
        if wasPresented {
            overlay?.isHidden = true
        }
        defer {
            if wasPresented {
                overlay?.isHidden = false
            }
        }
        return host.view.snapshotView(afterScreenUpdates: afterScreenUpdates)
    }

    // MARK: Interactive curl

    func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
        guard gestureRecognizer === panGesture, !isBusy, let hostView = host?.view else {
            return false
        }
        let translation = panGesture?.translation(in: hostView) ?? .zero
        let velocity = panGesture?.velocity(in: hostView) ?? .zero
        let isHorizontal = abs(translation.x) > abs(translation.y) * 1.1
            || abs(velocity.x) > abs(velocity.y) * 1.1
        guard isHorizontal else { return false }

        let movedLeft = abs(translation.x) > 1 ? translation.x < 0 : velocity.x < 0
        let forward = isRTL() ? !movedLeft : movedLeft
        guard canBeginTurn(forward) else { return false }
        guard let currentSnapshot = snapshotCurrentPage() else { return false }

        let background = backgroundColor()
        presentOverlayIfNeeded()
        pageController.view.backgroundColor = background

        let current = PageSnapshotViewController(snapshot: currentSnapshot, background: background)
        pageController.setViewControllers([current], direction: .forward, animated: false)
        pageController.view.layoutIfNeeded()

        let neighbor = PageSnapshotViewController(background: background)
        pendingForward = forward
        pendingNeighbor = neighbor
        neighborTask?.cancel()
        neighborTask = nil
        isInteractiveActive = true
        isTransitionStarted = false
        isTransitionFinished = false
        isCleaningUp = false

        startNeighborMove(forward: forward, into: neighbor)
        return true
    }

    private func startNeighborMove(forward: Bool, into neighbor: PageSnapshotViewController) {
        neighborTask = Task { @MainActor [weak self, weak neighbor] in
            guard let self else { return false }
            let moved = await self.movePage(forward)
            guard moved else { return false }
            // Let WebKit commit and draw the new page before photographing it.
            try? await Task.sleep(nanoseconds: 55_000_000)
            if let snapshot = self.snapshotHostExcludingOverlay(afterScreenUpdates: true) {
                neighbor?.install(snapshot)
            }
            return true
        }
    }

    private func resetInteractiveState() {
        isInteractiveActive = false
        isTransitionStarted = false
        isTransitionFinished = false
        isCleaningUp = false
        pendingForward = nil
        pendingNeighbor = nil
    }

    @objc private func handlePan(_ pan: UIPanGestureRecognizer) {
        guard pan.state == .ended || pan.state == .cancelled || pan.state == .failed else { return }
        guard isInteractiveActive, !isTransitionFinished, !isCleaningUp else { return }
        Task { @MainActor [weak self] in
            // Give UIPageViewController's delegate callbacks a chance to arrive
            // when the drag was too short to start a transition.
            await Task.yield()
            guard let self, self.isInteractiveActive, !self.isTransitionStarted,
                  !self.isTransitionFinished, !self.isCleaningUp else { return }
            self.finishInteractiveTurn(completed: false)
        }
    }

    private func finishInteractiveTurn(completed: Bool) {
        guard isInteractiveActive, !isCleaningUp else { return }
        isCleaningUp = true
        let forward = pendingForward
        let task = neighborTask

        Task { @MainActor [weak self] in
            guard let self else { return }
            let moved = await task?.value ?? false
            guard self.isInteractiveActive else { return }
            if !completed, moved, let forward {
                // The user let go before the curl committed: put Readium back
                // on the page that was laid back down.
                _ = await self.movePage(!forward)
                try? await Task.sleep(nanoseconds: 55_000_000)
                guard self.isInteractiveActive else { return }
            }
            self.dismissOverlay()
            self.neighborTask = nil
            self.resetInteractiveState()
            self.onTurnFinished?()
        }
    }

    // MARK: UIPageViewControllerDataSource

    private func neighbor(forPhysicalAfter after: Bool) -> UIViewController? {
        guard isInteractiveActive, let forward = pendingForward, let neighbor = pendingNeighbor else {
            return nil
        }
        // A physical swipe left (after) is reading-forward for LTR and
        // reading-backward for RTL.
        let expectedForward = isRTL() ? !after : after
        guard expectedForward == forward else { return nil }
        return neighbor
    }

    func pageViewController(
        _ pageViewController: UIPageViewController,
        viewControllerBefore viewController: UIViewController
    ) -> UIViewController? {
        neighbor(forPhysicalAfter: false)
    }

    func pageViewController(
        _ pageViewController: UIPageViewController,
        viewControllerAfter viewController: UIViewController
    ) -> UIViewController? {
        neighbor(forPhysicalAfter: true)
    }

    func pageViewController(
        _ pageViewController: UIPageViewController,
        willTransitionTo pendingViewControllers: [UIViewController]
    ) {
        guard isInteractiveActive else { return }
        isTransitionStarted = true
    }

    func pageViewController(
        _ pageViewController: UIPageViewController,
        didFinishAnimating finished: Bool,
        previousViewControllers: [UIViewController],
        transitionCompleted completed: Bool
    ) {
        guard isInteractiveActive else { return }
        isTransitionFinished = true
        isTransitionStarted = false
        finishInteractiveTurn(completed: completed)
    }

    // MARK: UIGestureRecognizerDelegate

    func gestureRecognizer(
        _ gestureRecognizer: UIGestureRecognizer,
        shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer
    ) -> Bool {
        false
    }

    // MARK: Scroll view discovery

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

/// A static page sheet used as a `UIPageViewController` page snapshot. The
/// destination sheet starts on the reader background and receives its
/// snapshot as soon as Readium has committed the new page.
private final class PageSnapshotViewController: UIViewController {
    private var pendingSnapshot: UIView?
    private let background: UIColor

    init(snapshot: UIView? = nil, background: UIColor) {
        self.pendingSnapshot = snapshot
        self.background = background
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = background
        if let snapshot = pendingSnapshot {
            pendingSnapshot = nil
            install(snapshot)
        }
    }

    func install(_ snapshot: UIView) {
        guard isViewLoaded else {
            pendingSnapshot = snapshot
            return
        }
        guard snapshot.superview == nil else { return }
        snapshot.translatesAutoresizingMaskIntoConstraints = false
        snapshot.isUserInteractionEnabled = false
        view.addSubview(snapshot)
        NSLayoutConstraint.activate([
            snapshot.topAnchor.constraint(equalTo: view.topAnchor),
            snapshot.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            snapshot.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            snapshot.bottomAnchor.constraint(equalTo: view.bottomAnchor),
        ])
        view.layoutIfNeeded()
    }
}

/// Fallback swipe recognition for Reduce Motion, where the interactive curl
/// is intentionally skipped and pages advance without a curl animation.
@MainActor
final class PageTurnSwipeController: NSObject, UIGestureRecognizerDelegate {
    var shouldBegin: (() -> Bool)?
    /// Passes `true` when the finger moved left, `false` when it moved right.
    var onSwipe: ((Bool) -> Void)?

    private let panGesture = UIPanGestureRecognizer()
    private weak var hostView: UIView?

    override init() {
        super.init()
        panGesture.delegate = self
        panGesture.addTarget(self, action: #selector(handlePan(_:)))
        panGesture.cancelsTouchesInView = false
        panGesture.delaysTouchesBegan = false
        panGesture.maximumNumberOfTouches = 1
    }

    func install(on view: UIView) {
        hostView = view
        view.addGestureRecognizer(panGesture)
        configureScrollViews(in: view)
    }

    func uninstall() {
        panGesture.view?.removeGestureRecognizer(panGesture)
        hostView = nil
    }

    func configureScrollViews(in root: UIView) {
        for scrollView in scrollViews(in: root) where scrollView.panGestureRecognizer !== panGesture {
            scrollView.panGestureRecognizer.require(toFail: panGesture)
        }
    }

    func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
        guard gestureRecognizer === panGesture, shouldBegin?() ?? false else {
            return false
        }
        let translation = panGesture.translation(in: hostView)
        let velocity = panGesture.velocity(in: hostView)
        guard abs(translation.x) > abs(translation.y) * 1.15 else { return false }
        return abs(translation.x) > 8 || abs(velocity.x) > 180
    }

    @objc private func handlePan(_ gesture: UIPanGestureRecognizer) {
        guard gesture.state == .ended else { return }
        let translation = gesture.translation(in: hostView)
        let velocity = gesture.velocity(in: hostView)
        guard abs(translation.x) > 44 || abs(velocity.x) > 450 else { return }
        onSwipe?(translation.x < 0)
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
