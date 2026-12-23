import AVFoundation
import MediaPlayer
import SwiftUI
import UIKit

/// Observes hardware volume-button presses while the reader is on screen and
/// turns them into page turns. The system volume is temporarily centered at
/// 50% so both directions remain detectable, then restored when the reader
/// closes. This only runs when the opt-in setting is enabled.
struct VolumePageTurnOverlay: UIViewRepresentable {
    let isEnabled: Bool
    let onPageTurn: (Bool) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    func makeUIView(context: Context) -> UIView {
        let host = UIView(frame: CGRect(x: 0, y: 0, width: 1, height: 1))
        host.backgroundColor = .clear
        host.isUserInteractionEnabled = false
        host.isAccessibilityElement = false
        host.accessibilityElementsHidden = true
        context.coordinator.configure(host: host)
        context.coordinator.onPageTurn = onPageTurn
        context.coordinator.setEnabled(isEnabled)
        return host
    }

    func updateUIView(_ uiView: UIView, context: Context) {
        context.coordinator.onPageTurn = onPageTurn
        context.coordinator.setEnabled(isEnabled)
    }

    static func dismantleUIView(_ uiView: UIView, coordinator: Coordinator) {
        coordinator.setEnabled(false)
    }

    final class Coordinator: NSObject {
        var onPageTurn: ((Bool) -> Void)?
        private let volumeView = MPVolumeView(frame: CGRect(x: -100, y: -100, width: 40, height: 40))
        private var observation: NSKeyValueObservation?
        private var savedVolume: Float?
        private var lastVolume: Float = 0.5
        private var ignoreChanges = false
        private var recenterWorkItem: DispatchWorkItem?
        private var startWorkItem: DispatchWorkItem?
        private(set) var isEnabled = false

        func configure(host: UIView) {
            volumeView.alpha = 0.01
            volumeView.isUserInteractionEnabled = false
            volumeView.accessibilityElementsHidden = true
            host.addSubview(volumeView)
        }

        func setEnabled(_ enabled: Bool) {
            guard enabled != isEnabled else { return }
            isEnabled = enabled
            if enabled {
                start()
            } else {
                stop()
            }
        }

        private var slider: UISlider? {
            Self.findSlider(in: volumeView)
        }

        private static func findSlider(in view: UIView) -> UISlider? {
            for subview in view.subviews {
                if let slider = subview as? UISlider {
                    return slider
                }
                if let nested = findSlider(in: subview) {
                    return nested
                }
            }
            return nil
        }

        private func start() {
            let session = AVAudioSession.sharedInstance()
            savedVolume = session.outputVolume
            lastVolume = session.outputVolume
            do {
                try session.setCategory(.ambient, options: [.mixWithOthers])
                try session.setActive(true)
            } catch {
                // Without an active session the system will not deliver
                // outputVolume changes; the setting simply remains inert.
            }
            ignoreChanges = true
            let item = DispatchWorkItem { [weak self] in
                guard let self, self.isEnabled else { return }
                if let slider = self.slider {
                    slider.setValue(0.5, animated: false)
                    self.lastVolume = 0.5
                } else {
                    self.lastVolume = session.outputVolume
                }
                self.observation = session.observe(\.outputVolume, options: [.new]) { [weak self] _, change in
                    guard let value = change.newValue else { return }
                    DispatchQueue.main.async {
                        self?.volumeDidChange(to: value)
                    }
                }
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.16) { [weak self] in
                    self?.ignoreChanges = false
                }
            }
            startWorkItem = item
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.05, execute: item)
        }

        private func volumeDidChange(to value: Float) {
            guard isEnabled, !ignoreChanges else { return }
            let delta = value - lastVolume
            guard abs(delta) > 0.005 else { return }
            let forward = delta > 0
            lastVolume = value
            onPageTurn?(forward)
            // Only re-center near the edges. Resetting the hardware volume
            // after every press produced a delayed programmatic KVO event
            // that could be mistaken for the opposite button press.
            if value <= 0.125 || value >= 0.875 {
                recenterVolume()
            }
        }

        private func recenterVolume() {
            recenterWorkItem?.cancel()
            ignoreChanges = true
            let item = DispatchWorkItem { [weak self] in
                guard let self, self.isEnabled else { return }
                self.slider?.setValue(0.5, animated: false)
                self.lastVolume = 0.5
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { [weak self] in
                    self?.ignoreChanges = false
                }
            }
            recenterWorkItem = item
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.22, execute: item)
        }

        private func stop() {
            startWorkItem?.cancel()
            startWorkItem = nil
            observation?.invalidate()
            observation = nil
            recenterWorkItem?.cancel()
            recenterWorkItem = nil
            ignoreChanges = true
            if let savedVolume {
                DispatchQueue.main.async { [weak self] in
                    self?.slider?.setValue(savedVolume, animated: false)
                }
            }
            savedVolume = nil
            try? AVAudioSession.sharedInstance().setActive(
                false,
                options: [.notifyOthersOnDeactivation]
            )
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) { [weak self] in
                self?.ignoreChanges = false
            }
        }
    }
}
