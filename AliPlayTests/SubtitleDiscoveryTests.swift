import CoreFoundation
import Foundation
import XCTest
@testable import AliPlay

final class SubtitleDiscoveryTests: XCTestCase {
    private var tempDir: URL!

    override func setUp() {
        super.setUp()
        tempDir = FileManager.default.temporaryDirectory.appendingPathComponent("AliPlaySubs-\(UUID().uuidString)", isDirectory: true)
        try? FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
    }

    override func tearDown() {
        try? FileManager.default.removeItem(at: tempDir)
        super.tearDown()
    }

    func testMatchesBasenameAndLanguageTaggedSidecars() {
        let files = [
            URL(fileURLWithPath: "/Videos/Dune.2021.mkv"),
            URL(fileURLWithPath: "/Videos/Dune.2021.srt"),
            URL(fileURLWithPath: "/Videos/Dune.2021.ar.srt"),
            URL(fileURLWithPath: "/Videos/Dune.2021.ara.srt"),
            URL(fileURLWithPath: "/Videos/Dune.2021.en.srt"),
            URL(fileURLWithPath: "/Videos/Dune.2021.ar.ass"),
            URL(fileURLWithPath: "/Videos/OtherMovie.ar.srt"),
        ]

        let matches = SubtitleDiscovery.matchCandidates(videoBaseName: "Dune.2021", directoryFiles: files)
        XCTAssertEqual(matches.count, 5)
        XCTAssertFalse(matches.contains(where: { $0.url.lastPathComponent == "OtherMovie.ar.srt" }))

        let arMatches = matches.filter(\.isArabic)
        XCTAssertEqual(arMatches.count, 3)
        XCTAssertTrue(matches.contains(where: { $0.languageCode == "en" }))
    }

    func testDecodesUTF8SubtitleFirst() {
        let arabicUTF8 = "1\n00:00:01,000 --> 00:00:04,000\nمرحباً بك في AliPlay\n"
        let data = Data(arabicUTF8.utf8)

        let decoded = SubtitleDiscovery.decodeSubtitleData(data)
        XCTAssertNotNil(decoded)
        XCTAssertEqual(decoded?.wasUTF8, true)
        XCTAssertEqual(decoded?.text, arabicUTF8)
    }

    func testFallsBackToWindows1256ForLegacyArabicSubtitle() throws {
        let arabicString = "1\n00:00:01,000 --> 00:00:04,000\nمرحبا بك في مشغل الفيديو\n"
        let win1256Encoding = String.Encoding(
            rawValue: CFStringConvertEncodingToNSStringEncoding(
                CFStringEncoding(CFStringEncodings.windowsArabic.rawValue)
            )
        )
        guard let legacyBytes = arabicString.data(using: win1256Encoding) else {
            XCTFail("Failed to encode Windows-1256 fixture")
            return
        }

        // Confirm bytes are NOT valid UTF-8
        XCTAssertNil(String(data: legacyBytes, encoding: .utf8))

        let decoded = SubtitleDiscovery.decodeSubtitleData(legacyBytes)
        XCTAssertNotNil(decoded)
        XCTAssertEqual(decoded?.wasUTF8, false)
        XCTAssertEqual(decoded?.text, arabicString)

        // Verify prepareReadableSubtitleURL produces a valid UTF-8 file
        let legacyFile = tempDir.appendingPathComponent("legacy.ar.srt")
        try legacyBytes.write(to: legacyFile)
        let normalizedURL = try SubtitleDiscovery.prepareReadableSubtitleURL(
            from: legacyFile,
            scratchDirectory: tempDir.appendingPathComponent("scratch", isDirectory: true)
        )
        let normalizedText = try String(contentsOf: normalizedURL, encoding: .utf8)
        XCTAssertEqual(normalizedText, arabicString)
    }
}
