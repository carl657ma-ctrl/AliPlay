import CoreGraphics
import Foundation

/// Horizontal screen region used for double-tap seek zones.
public enum TapHorizontalZone: Equatable, Sendable {
    case leftSkip
    case center
    case rightSkip
}

/// Locked axis once a single-finger drag exceeds the deadzone threshold.
public enum PanAxisLock: Equatable, Sendable {
    case unlocked
    case horizontalScrub
    case verticalLeftBrightness
    case verticalRightVolume
    case zoomedPan
}

/// Pure, deterministic math helpers for player gestures (tested directly in unit tests).
public enum PlayerGestureMath: Sendable {
    public static let minZoomScale: CGFloat = 1.0
    public static let maxZoomScale: CGFloat = 3.0
    public static let defaultAxisLockThreshold: CGFloat = 12.0

    /// Divides the player width into left 35%, center 30%, and right 35% zones.
    public static func tapZone(x: CGFloat, width: CGFloat) -> TapHorizontalZone {
        guard width > 0 else { return .center }
        let ratio = x / width
        if ratio < 0.35 {
            return .leftSkip
        } else if ratio > 0.65 {
            return .rightSkip
        } else {
            return .center
        }
    }

    /// Determines the gesture axis once finger travel passes the threshold, preventing accidental cross-triggers.
    public static func lockPanAxis(
        translation: CGSize,
        startX: CGFloat,
        width: CGFloat,
        isZoomed: Bool,
        threshold: CGFloat = defaultAxisLockThreshold
    ) -> PanAxisLock {
        let absX = abs(translation.width)
        let absY = abs(translation.height)
        guard max(absX, absY) >= threshold else {
            return .unlocked
        }

        if isZoomed {
            return .zoomedPan
        }

        if absX >= absY {
            return .horizontalScrub
        }

        let isLeftHalf = width > 0 ? (startX < width * 0.5) : true
        return isLeftHalf ? .verticalLeftBrightness : .verticalRightVolume
    }

    /// Maps horizontal drag distance smoothly to scrub delta seconds scaled sensibly to video duration.
    public static func scrubDeltaSeconds(
        horizontalTranslation: CGFloat,
        viewWidth: CGFloat,
        duration: TimeInterval
    ) -> TimeInterval {
        guard viewWidth > 0, duration > 0 else { return 0 }
        let fullWidthSpan = min(max(duration * 0.35, 30.0), 180.0)
        let fraction = Double(horizontalTranslation / viewWidth)
        return fraction * fullWidthSpan
    }

    /// Computes clamped unit level (`0.0...1.0`) for vertical brightness/volume drags (upward = increase).
    public static func clampedUnitValue(
        initial: Float,
        verticalTranslation: CGFloat,
        sensitivityHeight: CGFloat
    ) -> Float {
        let span = max(sensitivityHeight, 120)
        let delta = Float(-verticalTranslation / span)
        return min(1.0, max(0.0, initial + delta))
    }

    /// Clamps pinch scale within `[1.0, 3.0]`.
    public static func clampedZoomScale(_ scale: CGFloat) -> CGFloat {
        min(maxZoomScale, max(minZoomScale, scale))
    }

    /// Keeps pan translation inside the zoomed video boundaries so the picture never leaves the screen.
    public static func clampedPanOffset(
        _ offset: CGSize,
        zoomScale: CGFloat,
        viewportSize: CGSize
    ) -> CGSize {
        let clampedScale = clampedZoomScale(zoomScale)
        guard clampedScale > 1.001, viewportSize.width > 0, viewportSize.height > 0 else {
            return .zero
        }
        let maxX = (viewportSize.width * (clampedScale - 1.0)) * 0.5
        let maxY = (viewportSize.height * (clampedScale - 1.0)) * 0.5
        return CGSize(
            width: min(maxX, max(-maxX, offset.width)),
            height: min(maxY, max(-maxY, offset.height))
        )
    }

    /// Converts pixel pan offset into libmpv's normalized `video-pan-x` / `video-pan-y` (`-0.5...0.5`),
    /// accounting for libmpv expressing pan as a fraction of the scaled video dimensions.
    public static func normalizedMPVPan(
        offset: CGSize,
        zoomScale: CGFloat = 1.0,
        viewportSize: CGSize
    ) -> (x: Double, y: Double) {
        guard viewportSize.width > 0, viewportSize.height > 0 else { return (0, 0) }
        let effectiveScale = max(1.0, clampedZoomScale(zoomScale))
        let nx = Double(offset.width / (viewportSize.width * effectiveScale))
        let ny = Double(offset.height / (viewportSize.height * effectiveScale))
        return (
            x: min(0.5, max(-0.5, nx)),
            y: min(0.5, max(-0.5, ny))
        )
    }
}
