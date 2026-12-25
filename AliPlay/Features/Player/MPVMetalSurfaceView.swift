import SwiftUI
import UIKit

/// UIView hosting an `AliPlayMetalLayer` rendered by libmpv/MoltenVK.
final class MPVMetalHostView: UIView {
    weak var mountedMetalLayer: AliPlayMetalLayer?

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .black
        isOpaque = true
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    func mount(metalLayer: AliPlayMetalLayer) {
        guard mountedMetalLayer !== metalLayer else {
            syncLayerFrame()
            return
        }
        mountedMetalLayer?.removeFromSuperlayer()
        mountedMetalLayer = metalLayer
        metalLayer.frame = bounds
        metalLayer.contentsScale = window?.windowScene?.screen.nativeScale ?? max(traitCollection.displayScale, 2.0)
        layer.addSublayer(metalLayer)
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        syncLayerFrame()
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        syncLayerFrame()
    }

    private func syncLayerFrame() {
        guard let metalLayer = mountedMetalLayer else { return }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        metalLayer.frame = bounds
        let scale = window?.windowScene?.screen.nativeScale ?? max(traitCollection.displayScale, 2.0)
        if scale > 0 {
            metalLayer.contentsScale = scale
        }
        CATransaction.commit()
    }
}

/// SwiftUI view wrapping `MPVMetalHostView` for the libmpv playback surface.
struct MPVMetalSurfaceView: UIViewRepresentable {
    let metalLayer: AliPlayMetalLayer

    func makeUIView(context: Context) -> MPVMetalHostView {
        let view = MPVMetalHostView()
        view.mount(metalLayer: metalLayer)
        return view
    }

    func updateUIView(_ uiView: MPVMetalHostView, context: Context) {
        uiView.mount(metalLayer: metalLayer)
    }

    static func dismantleUIView(_ uiView: MPVMetalHostView, coordinator: ()) {
        uiView.mountedMetalLayer?.removeFromSuperlayer()
        uiView.mountedMetalLayer = nil
    }
}
