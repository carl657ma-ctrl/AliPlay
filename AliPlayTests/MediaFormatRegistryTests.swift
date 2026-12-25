import Foundation
import XCTest
@testable import AliPlay

final class MediaFormatRegistryTests: XCTestCase {
    func testSupportedVideoExtensionsRecognized() {
        for ext in MediaFormatRegistry.requiredVideoExtensions {
            let url = URL(fileURLWithPath: "/tmp/sample.\(ext)")
            XCTAssertTrue(MediaFormatRegistry.isSupportedVideo(url: url), "Expected .\(ext) to be recognized as video")
            let upperURL = URL(fileURLWithPath: "/tmp/sample.\(ext.uppercased())")
            XCTAssertTrue(MediaFormatRegistry.isSupportedVideo(url: upperURL), "Expected .\(ext.uppercased()) to be recognized")
        }
    }

    func testSupportedSubtitleExtensionsRecognized() {
        for ext in MediaFormatRegistry.subtitleExtensions {
            let url = URL(fileURLWithPath: "/tmp/movie.\(ext)")
            XCTAssertTrue(MediaFormatRegistry.isSupportedSubtitle(url: url), "Expected .\(ext) to be recognized as subtitle")
        }
    }

    func testNaturalSortOrdersEpisodesCorrectly() {
        let urls = [
            URL(fileURLWithPath: "/tmp/Episode 10.mkv"),
            URL(fileURLWithPath: "/tmp/Episode 2.mkv"),
            URL(fileURLWithPath: "/tmp/Episode 1.mkv"),
            URL(fileURLWithPath: "/tmp/Episode 20.mkv"),
        ]
        let sorted = urls.sorted(by: MediaFormatRegistry.naturalSortComparator).map(\.lastPathComponent)
        XCTAssertEqual(sorted, ["Episode 1.mkv", "Episode 2.mkv", "Episode 10.mkv", "Episode 20.mkv"])
    }
}
