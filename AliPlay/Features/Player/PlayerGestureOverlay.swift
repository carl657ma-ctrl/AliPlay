import AVFoundation
import MediaPlayer
import SwiftUI
import UIKit

/// Native UIKit gesture recognizer layer placed underneath `PlayerHUDView` so HUD buttons and
/// `PlayerScrubberView` always take priority and never fight playback gestures.
struct PlayerGestureOverlay: UIViewRepresentable {
    let isControlsLocked: Bool
    let duration: TimeInterval
    let currentZoomScale: CGFloat
    let currentPanOffset: CGSize

    let onSingleTap: @MainActor () -> Void
    let onDoubleTapSkip: @MainActor (Int) -> Void
    let onLongPressSpeedChanged: @MainActor (Bool) -> Void
    let onScrubBegan: @MainActor () -> Void
    let onScrubChanged: @MainActor (TimeInterval) -> Void
    let onScrubEnded: @MainActor (Bool) -> Void
    let onBrightnessChanged: @MainActor (Float) -> Void
    let onVolumeChanged: @MainActor (Float) -> Void
    let onGaugeEnded: @MainActor () -> Void
    let onZoomPanChanged: @MainActor (CGFloat, CGSize, CGSize) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(parent: self)
    }

    func makeUIView(context: Context) -> PlayerGestureHostView {
        let host = PlayerGestureHostView()
        context.coordinator.attach(to: host)
        return host
    }

    func updateUIView(_ uiView: PlayerGestureHostView, context: Context) {
        context.coordinator.parent = self
    }

    final class PlayerGestureHostView: UIView {
        let volumeView = MPVolumeView(frame: CGRect(x: -1000, y: -1000, width: 1, height: 1))

        override init(frame: CGRect) {
            super.init(frame: frame)
            backgroundColor = .clear
            isMultipleTouchEnabled = true

            // Keep MPVolumeView mounted off-screen at subtle non-zero alpha so system volume
            // changes cleanly on hardware without touching deprecated route-button properties.
            volumeView.alpha = 0.01
            volumeView.isUserInteractionEnabled = false
            addSubview(volumeView)
        }

        @available(*, unavailable)
        required init?(coder: NSCoder) {
            fatalError("init(coder:) is not supported")
        }

        var systemVolumeSlider: UISlider? {
            volumeView.subviews.compactMap { $0 as? UISlider }.first
        }
    }

    @MainActor
    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        var parent: PlayerGestureOverlay
        private weak var hostView: PlayerGestureHostView?

        private var singleTapRecognizer: UITapGestureRecognizer?
        private var doubleTapRecognizer: UITapGestureRecognizer?
        private var longPressRecognizer: UILongPressGestureRecognizer?
        private var panRecognizer: UIPanGestureRecognizer?
        private var pinchRecognizer: UIPinchGestureRecognizer?

        private var panAxisLock: PanAxisLock = .unlocked
        private var panStartPoint: CGPoint = .zero
        private var initialBrightness: Float = 0.5
        private var initialVolume: Float = 0.5
        private var initialPanOffset: CGSize = .zero
        private var pinchInitialScale: CGFloat = 1.0
        private var isLongPressSpeedActive = false

        init(parent: PlayerGestureOverlay) {
            self.parent = parent
        }

        func attach(to view: PlayerGestureHostView) {
            hostView = view

            let doubleTap = UITapGestureRecognizer(target: self, action: #selector(handleDoubleTap(_:)))
            doubleTap.numberOfTapsRequired = 2
            doubleTap.delegate = self

            let singleTap = UITapGestureRecognizer(target: self, action: #selector(handleSingleTap(_:)))
            singleTap.numberOfTapsRequired = 1
            singleTap.require(toFail: doubleTap)
            singleTap.delegate = self

            let longPress = UILongPressGestureRecognizer(target: self, action: #selector(handleLongPress(_:)))
            longPress.minimumPressDuration = 0.35
            longPress.allowableMovement = 14
            longPress.delegate = self

            let pan = UIPanGestureRecognizer(target: self, action: #selector(handlePan(_:)))
            pan.minimumNumberOfTouches = 1
            pan.maximumNumberOfTouches = 1
            pan.delegate = self

            let pinch = UIPinchGestureRecognizer(target: self, action: #selector(handlePinch(_:)))
            pinch.delegate = self

            view.addGestureRecognizer(doubleTap)
            view.addGestureRecognizer(singleTap)
            view.addGestureRecognizer(longPress)
            view.addGestureRecognizer(pan)
            view.addGestureRecognizer(pinch)

            singleTapRecognizer = singleTap
            doubleTapRecognizer = doubleTap
            longPressRecognizer = longPress
            panRecognizer = pan
            pinchRecognizer = pinch
        }

        // MARK: - UIGestureRecognizerDelegate

        func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
            if parent.isControlsLocked {
                // Only allow single-tap while locked to reveal/hide the floating Unlock pill.
                return gestureRecognizer === singleTapRecognizer
            }

            if gestureRecognizer === doubleTapRecognizer, let view = hostView {
                // Only arm double-tap on the left/right 35% zones so center taps toggle HUD immediately.
                let point = gestureRecognizer.location(in: view)
                let zone = PlayerGestureMath.tapZone(x: point.x, width: view.bounds.width)
                return zone != .center
            }

            return true
        }

        func gestureRecognizer(
            _ gestureRecognizer: UIGestureRecognizer,
            shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer
        ) -> Bool {
            false
        }

        // MARK: - Actions

        @objc private func handleSingleTap(_ recognizer: UITapGestureRecognizer) {
            guard recognizer.state == .ended else { return }
            parent.onSingleTap()
        }

        @objc private func handleDoubleTap(_ recognizer: UITapGestureRecognizer) {
            guard recognizer.state == .ended, let view = hostView else { return }
            let location = recognizer.location(in: view)
            switch PlayerGestureMath.tapZone(x: location.x, width: view.bounds.width) {
            case .leftSkip:
                parent.onDoubleTapSkip(-10)
            case .rightSkip:
                parent.onDoubleTapSkip(10)
            case .center:
                break
            }
        }

        @objc private func handleLongPress(_ recognizer: UILongPressGestureRecognizer) {
            switch recognizer.state {
            case .began:
                isLongPressSpeedActive = true
                parent.onLongPressSpeedChanged(true)
            case .ended, .cancelled, .failed:
                if isLongPressSpeedActive {
                    isLongPressSpeedActive = false
                    parent.onLongPressSpeedChanged(false)
                }
            default:
                break
            }
        }

        @objc private func handlePan(_ recognizer: UIPanGestureRecognizer) {
            guard let view = hostView else { return }
            let translation = recognizer.translation(in: view)

            switch recognizer.state {
            case .began:
                panAxisLock = .unlocked
                panStartPoint = recognizer.location(in: view)
                initialBrightness = Float(view.window?.windowScene?.screen.brightness ?? 0.5)
                initialVolume = AVAudioSession.sharedInstance().outputVolume
                initialPanOffset = parent.currentPanOffset

            case .changed:
                if panAxisLock == .unlocked {
                    let locked = PlayerGestureMath.lockPanAxis(
                        translation: CGSize(width: translation.x, height: translation.y),
                        startX: panStartPoint.x,
                        width: view.bounds.width,
                        isZoomed: parent.currentZoomScale > 1.02
                    )
                    guard locked != .unlocked else { return }
                    panAxisLock = locked
                    if locked == .horizontalScrub {
                        parent.onScrubBegan()
                    }
                }

                switch panAxisLock {
                case .unlocked:
                    break
                case .horizontalScrub:
                    let delta = PlayerGestureMath.scrubDeltaSeconds(
                        horizontalTranslation: translation.x,
                        viewWidth: view.bounds.width,
                        duration: parent.duration
                    )
                    parent.onScrubChanged(delta)

                case .verticalLeftBrightness:
                    let next = PlayerGestureMath.clampedUnitValue(
                        initial: initialBrightness,
                        verticalTranslation: translation.y,
                        sensitivityHeight: view.bounds.height * 0.6
                    )
                    view.window?.windowScene?.screen.brightness = CGFloat(next)
                    parent.onBrightnessChanged(next)

                case .verticalRightVolume:
                    let next = PlayerGestureMath.clampedUnitValue(
                        initial: initialVolume,
                        verticalTranslation: translation.y,
                        sensitivityHeight: view.bounds.height * 0.6
                    )
                    applySystemVolume(next)
                    parent.onVolumeChanged(next)

                case .zoomedPan:
                    let proposed = CGSize(
                        width: initialPanOffset.width + translation.x,
                        height: initialPanOffset.height + translation.y
                    )
                    parent.onZoomPanChanged(parent.currentZoomScale, proposed, view.bounds.size)
                }

            case .ended, .cancelled, .failed:
                let shouldCommit = (recognizer.state == .ended)
                switch panAxisLock {
                case .horizontalScrub:
                    parent.onScrubEnded(shouldCommit)
                case .verticalLeftBrightness, .verticalRightVolume:
                    parent.onGaugeEnded()
                case .unlocked, .zoomedPan:
                    break
                }
                panAxisLock = .unlocked

            default:
                break
            }
        }

        @objc private func handlePinch(_ recognizer: UIPinchGestureRecognizer) {
            guard let view = hostView else { return }
            switch recognizer.state {
            case .began:
                pinchInitialScale = parent.currentZoomScale
            case .changed:
                let proposedScale = PlayerGestureMath.clampedZoomScale(pinchInitialScale * recognizer.scale)
                let nextOffset = proposedScale <= 1.01 ? .zero : parent.currentPanOffset
                parent.onZoomPanChanged(proposedScale, nextOffset, view.bounds.size)
            case .ended, .cancelled:
                if parent.currentZoomScale < 1.04 {
                    parent.onZoomPanChanged(1.0, .zero, view.bounds.size)
                }
            default:
                break
            }
        }

        private func applySystemVolume(_ value: Float) {
            guard let slider = hostView?.systemVolumeSlider else { return }
            slider.setValue(value, animated: false)
            slider.sendActions(for: .valueChanged)
        }
    }
}
