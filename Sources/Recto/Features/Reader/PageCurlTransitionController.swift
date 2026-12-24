import UIKit

/// Presents a real UIKit page-curl transition over the Readium navigator using
/// snapshots of the outgoing and incoming pages. The navigator already shows the
/// destination page underneath, so removing the overlay at completion is
/// seamless.
@MainActor
final class PageCurlTransitionController {
    private weak var host: UIViewController?
    private var activePageController: UIPageViewController?
    private var isAnimating = false

    init(host: UIViewController) {
        self.host = host
    }

    func snapshotCurrentPage() -> UIView? {
        guard let host, host.isViewLoaded else { return nil }
        return host.view.snapshotView(afterScreenUpdates: false)
    }

    func snapshotUpdatedPage() -> UIView? {
        guard let host, host.isViewLoaded else { return nil }
        return host.view.snapshotView(afterScreenUpdates: true)
    }

    func animate(
        from oldSnapshot: UIView,
        to newSnapshot: UIView,
        direction: UIPageViewController.NavigationDirection,
        background: UIColor,
        completion: @escaping () -> Void
    ) {
        guard !isAnimating, let host, host.isViewLoaded else {
            completion()
            return
        }
        isAnimating = true

        let pageController = UIPageViewController(
            transitionStyle: .pageCurl,
            navigationOrientation: .horizontal,
            options: [
                .spineLocation: NSNumber(
                    value: UIPageViewController.SpineLocation.min.rawValue
                ),
            ]
        )
        pageController.isDoubleSided = false
        pageController.view.backgroundColor = background
        pageController.view.isUserInteractionEnabled = false
        pageController.view.frame = host.view.bounds
        pageController.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]

        host.addChild(pageController)
        host.view.addSubview(pageController.view)
        pageController.didMove(toParent: host)
        activePageController = pageController

        let outgoing = PageSnapshotViewController(snapshot: oldSnapshot, background: background)
        let incoming = PageSnapshotViewController(snapshot: newSnapshot, background: background)
        pageController.setViewControllers([outgoing], direction: direction, animated: false)
        pageController.view.layoutIfNeeded()

        pageController.setViewControllers([incoming], direction: direction, animated: true) { [weak self, weak pageController] _ in
            Task { @MainActor in
                pageController?.willMove(toParent: nil)
                pageController?.view.removeFromSuperview()
                pageController?.removeFromParent()
                self?.activePageController = nil
                self?.isAnimating = false
                completion()
            }
        }
    }
}

private final class PageSnapshotViewController: UIViewController {
    private let snapshot: UIView
    private let background: UIColor

    init(snapshot: UIView, background: UIColor) {
        self.snapshot = snapshot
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
        snapshot.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(snapshot)
        NSLayoutConstraint.activate([
            snapshot.topAnchor.constraint(equalTo: view.topAnchor),
            snapshot.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            snapshot.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            snapshot.bottomAnchor.constraint(equalTo: view.bottomAnchor),
        ])
    }
}

/// Recognizes deliberate horizontal page swipes while letting Readium's own
/// scroll views keep vertical scrolling and other gestures. The inner scroll
/// view pans wait for this recognizer to fail, so a horizontal swipe cannot
/// trigger both a native slide and the page-curl transition.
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
