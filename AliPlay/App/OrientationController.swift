import UIKit

/// Clean iOS 26 window-scene orientation controller backed by `UIWindowScene.requestGeometryUpdate`
/// and `effectiveGeometry.interfaceOrientation` (avoiding deprecated orientation APIs).
@MainActor
public final class OrientationController {
    public static var supportedOrientations: UIInterfaceOrientationMask = defaultMask

    private static var defaultMask: UIInterfaceOrientationMask {
        UIDevice.current.userInterfaceIdiom == .pad ? .all : .allButUpsideDown
    }

    public static func isCurrentlyLandscape() -> Bool {
        guard let scene = activeWindowScene() else { return false }
        return scene.effectiveGeometry.interfaceOrientation.isLandscape
    }

    /// Toggles between portrait and landscape cleanly on iPhone (and requests geometry update on iPad if supported).
    public static func toggleOrientation() {
        guard let scene = activeWindowScene() else { return }
        let currentlyLandscape = scene.effectiveGeometry.interfaceOrientation.isLandscape
        let target: UIInterfaceOrientationMask = currentlyLandscape ? .portrait : .landscapeRight

        // Ensure supported orientations allow the target, notify root VC first (required on iOS 16–26),
        // then request the scene geometry update.
        supportedOrientations = defaultMask
        for window in scene.windows {
            window.rootViewController?.setNeedsUpdateOfSupportedInterfaceOrientations()
        }
        scene.requestGeometryUpdate(.iOS(interfaceOrientations: target)) { _ in
            // iPad multitasking or split-view scenes may legitimately decline geometry updates.
        }
    }

    public static func resetToDefault() {
        supportedOrientations = defaultMask
        guard let scene = activeWindowScene() else { return }
        for window in scene.windows {
            window.rootViewController?.setNeedsUpdateOfSupportedInterfaceOrientations()
        }
    }

    private static func activeWindowScene() -> UIWindowScene? {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        return scenes.first(where: { $0.activationState == .foregroundActive }) ?? scenes.first
    }
}

/// Lightweight UIApplicationDelegate adaptor reporting supported interface orientations cleanly.
@MainActor
public final class AliPlayAppDelegate: NSObject, UIApplicationDelegate {
    public func application(
        _ application: UIApplication,
        supportedInterfaceOrientationsFor window: UIWindow?
    ) -> UIInterfaceOrientationMask {
        OrientationController.supportedOrientations
    }
}
