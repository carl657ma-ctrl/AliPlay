import AVFoundation
import AVKit
import SwiftUI
import UIKit

/// Inner backing view owning the `AVPlayerLayer` so zoom/pan transforms never disturb SwiftUI's root frame.
private final class AVPlayerLayerHostingView: UIView {
    override class var layerClass: AnyClass {
        AVPlayerLayer.self
    }

    var playerLayer: AVPlayerLayer {
        guard let avLayer = layer as? AVPlayerLayer else {
            fatalError("Expected AVPlayerLayer as backing layer")
        }
        return avLayer
    }

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .black
        playerLayer.backgroundColor = UIColor.black.cgColor
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }
}

/// Native `AVPlayerLayer` container view supporting Picture in Picture,
/// background-audio layer detaching, and lossless aspect framing without mutating root transform.
final class AVPlayerLayerContainerView: UIView {
    private let contentView = AVPlayerLayerHostingView()
    private var currentVideoTransform: CGAffineTransform = .identity

    var playerLayer: AVPlayerLayer {
        contentView.playerLayer
    }

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .black
        clipsToBounds = true
        addSubview(contentView)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        contentView.transform = .identity
        contentView.frame = bounds
        contentView.transform = currentVideoTransform
    }

    func applyVideoTransform(aspectMode: AspectMode, zoomScale: CGFloat, panOffset: CGSize) {
        let effectiveScale: CGFloat
        if zoomScale > 1.001 {
            effectiveScale = zoomScale
        } else if aspectMode == .cropZoom {
            effectiveScale = 1.15
        } else {
            effectiveScale = 1.0
        }

        var transform = CGAffineTransform.identity
        if effectiveScale > 1.001 || panOffset != .zero {
            transform = transform
                .translatedBy(x: panOffset.width, y: panOffset.height)
                .scaledBy(x: effectiveScale, y: effectiveScale)
        }
        if currentVideoTransform != transform {
            currentVideoTransform = transform
            contentView.transform = transform
        }
    }
}

/// SwiftUI bridge hosting `AVPlayerLayer` and an active `AVPictureInPictureController`.
struct AVPlayerSurfaceView: UIViewRepresentable {
    let player: AVPlayer
    let aspectMode: AspectMode
    let zoomScale: CGFloat
    let panOffset: CGSize
    let detachForBackgroundAudio: Bool
    let pipToggleRequestID: UUID?
    let onPiPPossibilityChanged: @MainActor (Bool) -> Void
    let onPiPActiveChanged: @MainActor (Bool) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(
            onPiPPossibilityChanged: onPiPPossibilityChanged,
            onPiPActiveChanged: onPiPActiveChanged
        )
    }

    func makeUIView(context: Context) -> AVPlayerLayerContainerView {
        let view = AVPlayerLayerContainerView()
        view.playerLayer.player = detachForBackgroundAudio ? nil : player
        view.playerLayer.videoGravity = Self.videoGravity(for: aspectMode)
        view.applyVideoTransform(aspectMode: aspectMode, zoomScale: zoomScale, panOffset: panOffset)
        context.coordinator.configurePiP(for: view.playerLayer)
        return view
    }

    func updateUIView(_ uiView: AVPlayerLayerContainerView, context: Context) {
        let desiredPlayer: AVPlayer? = detachForBackgroundAudio ? nil : player
        if uiView.playerLayer.player !== desiredPlayer {
            uiView.playerLayer.player = desiredPlayer
        }

        let gravity = Self.videoGravity(for: aspectMode)
        if uiView.playerLayer.videoGravity != gravity {
            uiView.playerLayer.videoGravity = gravity
        }

        uiView.applyVideoTransform(aspectMode: aspectMode, zoomScale: zoomScale, panOffset: panOffset)
        context.coordinator.handlePiPToggleIfNeeded(requestID: pipToggleRequestID)
    }

    static func dismantleUIView(_ uiView: AVPlayerLayerContainerView, coordinator: Coordinator) {
        coordinator.teardown()
        uiView.playerLayer.player = nil
    }

    private static func videoGravity(for mode: AspectMode) -> AVLayerVideoGravity {
        switch mode {
        case .fit: .resizeAspect
        case .fill, .cropZoom: .resizeAspectFill
        }
    }

    @MainActor
    final class Coordinator: NSObject, AVPictureInPictureControllerDelegate {
        private var pipController: AVPictureInPictureController?
        private var pipPossibleObservation: NSKeyValueObservation?
        private var lastHandledToggleID: UUID?
        private let onPiPPossibilityChanged: @MainActor (Bool) -> Void
        private let onPiPActiveChanged: @MainActor (Bool) -> Void

        init(
            onPiPPossibilityChanged: @escaping @MainActor (Bool) -> Void,
            onPiPActiveChanged: @escaping @MainActor (Bool) -> Void
        ) {
            self.onPiPPossibilityChanged = onPiPPossibilityChanged
            self.onPiPActiveChanged = onPiPActiveChanged
        }

        func configurePiP(for playerLayer: AVPlayerLayer) {
            guard AVPictureInPictureController.isPictureInPictureSupported() else {
                onPiPPossibilityChanged(false)
                return
            }
            guard let controller = AVPictureInPictureController(playerLayer: playerLayer) else {
                onPiPPossibilityChanged(false)
                return
            }
            controller.delegate = self
            controller.canStartPictureInPictureAutomaticallyFromInline = true
            pipController = controller

            pipPossibleObservation = controller.observe(\.isPictureInPicturePossible, options: [.initial, .new]) { [weak self] ctrl, _ in
                let possible = ctrl.isPictureInPicturePossible
                Task { @MainActor [weak self] in
                    self?.onPiPPossibilityChanged(possible)
                }
            }
        }

        func handlePiPToggleIfNeeded(requestID: UUID?) {
            guard let requestID, requestID != lastHandledToggleID else { return }
            lastHandledToggleID = requestID
            guard let pipController else { return }
            if pipController.isPictureInPictureActive {
                pipController.stopPictureInPicture()
            } else if pipController.isPictureInPicturePossible {
                pipController.startPictureInPicture()
            }
        }

        func teardown() {
            pipPossibleObservation?.invalidate()
            pipPossibleObservation = nil
            pipController?.delegate = nil
            pipController = nil
        }

        nonisolated func pictureInPictureControllerWillStartPictureInPicture(
            _ pictureInPictureController: AVPictureInPictureController
        ) {
            Task { @MainActor in
                self.onPiPActiveChanged(true)
            }
        }

        nonisolated func pictureInPictureControllerDidStopPictureInPicture(
            _ pictureInPictureController: AVPictureInPictureController
        ) {
            Task { @MainActor in
                self.onPiPActiveChanged(false)
            }
        }

        nonisolated func pictureInPictureController(
            _ pictureInPictureController: AVPictureInPictureController,
            failedToStartPictureInPictureWithError error: Error
        ) {
            Task { @MainActor in
                self.onPiPActiveChanged(false)
            }
        }

        nonisolated func pictureInPictureController(
            _ pictureInPictureController: AVPictureInPictureController,
            restoreUserInterfaceForPictureInPictureStopWithCompletionHandler completionHandler: @escaping (Bool) -> Void
        ) {
            completionHandler(true)
        }
    }
}

/// Native AirPlay route picker integrated seamlessly into the Liquid Glass player bar.
struct AirPlayRoutePickerView: UIViewRepresentable {
    func makeUIView(context: Context) -> AVRoutePickerView {
        let picker = AVRoutePickerView()
        picker.tintColor = .white
        picker.activeTintColor = UIColor(named: "AccentColor") ?? .systemCyan
        picker.prioritizesVideoDevices = true
        return picker
    }

    func updateUIView(_ uiView: AVRoutePickerView, context: Context) {}
}
