import XCTest
@testable import AliPlay

final class TimeFormatterTests: XCTestCase {
    func testFormatSecondsMinutesHours() {
        XCTAssertEqual(PlaybackTimeFormatter.format(0), "0:00")
        XCTAssertEqual(PlaybackTimeFormatter.format(5), "0:05")
        XCTAssertEqual(PlaybackTimeFormatter.format(65), "1:05")
        XCTAssertEqual(PlaybackTimeFormatter.format(3661), "1:01:01")
        XCTAssertEqual(PlaybackTimeFormatter.format(-10), "0:00")
        XCTAssertEqual(PlaybackTimeFormatter.format(.nan), "0:00")
        XCTAssertEqual(PlaybackTimeFormatter.format(.infinity), "0:00")
    }

    func testFormatRemaining() {
        XCTAssertEqual(PlaybackTimeFormatter.formatRemaining(current: 15, duration: 90), "-1:15")
        XCTAssertEqual(PlaybackTimeFormatter.formatRemaining(current: 120, duration: 90), "-0:00")
        XCTAssertEqual(PlaybackTimeFormatter.formatRemaining(current: 0, duration: 0), "-0:00")
    }

    func testFormatSubtitleDelay() {
        XCTAssertEqual(PlaybackTimeFormatter.formatSubtitleDelay(0), "0.0s")
        XCTAssertEqual(PlaybackTimeFormatter.formatSubtitleDelay(0.5), "+0.5s")
        XCTAssertEqual(PlaybackTimeFormatter.formatSubtitleDelay(-1.25), "-1.25s")
    }
}
