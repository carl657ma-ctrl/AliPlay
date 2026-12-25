import CoreGraphics
import XCTest
@testable import AliPlay

final class PlayerGestureMathTests: XCTestCase {
    func testTapZonesDivideLeftCenterRight() {
        XCTAssertEqual(PlayerGestureMath.tapZone(x: 50, width: 390), .leftSkip)
        XCTAssertEqual(PlayerGestureMath.tapZone(x: 195, width: 390), .center)
        XCTAssertEqual(PlayerGestureMath.tapZone(x: 340, width: 390), .rightSkip)
    }

    func testPanAxisLockRespectsThresholdAndZones() {
        // Below 12pt deadzone stays unlocked
        XCTAssertEqual(
            PlayerGestureMath.lockPanAxis(
                translation: CGSize(width: 8, height: 5),
                startX: 100,
                width: 390,
                isZoomed: false
            ),
            .unlocked
        )

        // Horizontal drag locks to scrub
        XCTAssertEqual(
            PlayerGestureMath.lockPanAxis(
                translation: CGSize(width: 24, height: 6),
                startX: 100,
                width: 390,
                isZoomed: false
            ),
            .horizontalScrub
        )

        // Left vertical drag locks to brightness
        XCTAssertEqual(
            PlayerGestureMath.lockPanAxis(
                translation: CGSize(width: 4, height: -20),
                startX: 90,
                width: 390,
                isZoomed: false
            ),
            .verticalLeftBrightness
        )

        // Right vertical drag locks to volume
        XCTAssertEqual(
            PlayerGestureMath.lockPanAxis(
                translation: CGSize(width: 4, height: 22),
                startX: 300,
                width: 390,
                isZoomed: false
            ),
            .verticalRightVolume
        )

        // When zoomed, drag pans the zoomed frame instead
        XCTAssertEqual(
            PlayerGestureMath.lockPanAxis(
                translation: CGSize(width: 20, height: 18),
                startX: 90,
                width: 390,
                isZoomed: true
            ),
            .zoomedPan
        )
    }

    func testBrightnessVolumeClampingAndDirection() {
        // Dragging UP (negative y) increases value
        let brighter = PlayerGestureMath.clampedUnitValue(
            initial: 0.5,
            verticalTranslation: -120,
            sensitivityHeight: 240
        )
        XCTAssertEqual(brighter, 1.0, accuracy: 0.001)

        // Dragging DOWN clamps at 0.0
        let darker = PlayerGestureMath.clampedUnitValue(
            initial: 0.2,
            verticalTranslation: 300,
            sensitivityHeight: 240
        )
        XCTAssertEqual(darker, 0.0, accuracy: 0.001)
    }

    func testScrubDeltaAndZoomPanClamping() {
        let forwardDelta = PlayerGestureMath.scrubDeltaSeconds(
            horizontalTranslation: 195,
            viewWidth: 390,
            duration: 600
        )
        XCTAssertEqual(forwardDelta, 90.0, accuracy: 0.1)

        XCTAssertEqual(PlayerGestureMath.clampedZoomScale(0.5), 1.0)
        XCTAssertEqual(PlayerGestureMath.clampedZoomScale(5.0), 3.0)

        let clampedPan = PlayerGestureMath.clampedPanOffset(
            CGSize(width: 1000, height: -1000),
            zoomScale: 2.0,
            viewportSize: CGSize(width: 400, height: 200)
        )
        XCTAssertEqual(clampedPan.width, 200, accuracy: 0.01)
        XCTAssertEqual(clampedPan.height, -100, accuracy: 0.01)

        let mpvPanAt1x = PlayerGestureMath.normalizedMPVPan(
            offset: CGSize(width: 400, height: -300),
            zoomScale: 1.0,
            viewportSize: CGSize(width: 400, height: 200)
        )
        XCTAssertEqual(mpvPanAt1x.x, 0.5, accuracy: 0.001)
        XCTAssertEqual(mpvPanAt1x.y, -0.5, accuracy: 0.001)

        // At 2x zoom, a 200pt pan on a 400pt viewport equals 0.25 of the 800pt scaled frame (not 0.50).
        let mpvPanAt2x = PlayerGestureMath.normalizedMPVPan(
            offset: CGSize(width: 200, height: -100),
            zoomScale: 2.0,
            viewportSize: CGSize(width: 400, height: 200)
        )
        XCTAssertEqual(mpvPanAt2x.x, 0.25, accuracy: 0.001)
        XCTAssertEqual(mpvPanAt2x.y, -0.25, accuracy: 0.001)
    }
}
