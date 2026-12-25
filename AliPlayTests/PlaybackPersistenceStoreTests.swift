import Foundation
import XCTest
@testable import AliPlay

@MainActor
final class PlaybackPersistenceStoreTests: XCTestCase {
    private var tempDir: URL!
    private var storageURL: URL!

    override func setUp() async throws {
        try await super.setUp()
        tempDir = FileManager.default.temporaryDirectory.appendingPathComponent("AliPlayTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        storageURL = tempDir.appendingPathComponent("records.json")
    }

    override func tearDown() async throws {
        if let tempDir {
            try? FileManager.default.removeItem(at: tempDir)
        }
        try await super.tearDown()
    }

    func testResumePositionPersistsAcrossStoreReload() {
        let videoURL = tempDir.appendingPathComponent("Movie.mp4")
        let store = PlaybackPersistenceStore(storageURL: storageURL)

        store.upsertProgress(
            url: videoURL,
            displayTitle: "Movie",
            fileSizeBytes: 12_345_678,
            position: 425.5,
            duration: 3600,
            speed: 1.25,
            audioTrackID: "av-audio-1",
            audioLanguage: "en",
            subtitleTrackID: "av-sub-0",
            subtitleLanguage: "ar",
            subtitleDelay: -0.5,
            subtitleSize: .large,
            subtitleBackgroundEnabled: false,
            verifiedResolution: "4K",
            verifiedHDR: .hdr10,
            captureBookmark: false
        )

        // Simulate app termination and cold relaunch
        let reloaded = PlaybackPersistenceStore(storageURL: storageURL)
        let resume = reloaded.resumePosition(for: videoURL, fileSizeBytes: 12_345_678, resumeEnabled: true)
        XCTAssertEqual(resume, 425.5, accuracy: 0.01)

        // When resume setting is disabled, always start at 0
        XCTAssertEqual(reloaded.resumePosition(for: videoURL, fileSizeBytes: 12_345_678, resumeEnabled: false), 0)

        let record = reloaded.record(for: videoURL, fileSizeBytes: 12_345_678)
        XCTAssertEqual(record?.playbackSpeed, 1.25)
        XCTAssertEqual(record?.preferredAudioTrackID, "av-audio-1")
        XCTAssertEqual(record?.preferredSubtitleLanguage, "ar")
        XCTAssertEqual(record?.subtitleDelay, -0.5)
        XCTAssertEqual(record?.subtitleSize, .large)
        XCTAssertEqual(record?.subtitleBackgroundEnabled, false)
        XCTAssertEqual(record?.verifiedResolution, "4K")
        XCTAssertEqual(record?.verifiedHDR, .hdr10)
    }

    func testWatchedThresholdResetsResumePosition() {
        let videoURL = tempDir.appendingPathComponent("Episode1.mp4")
        let store = PlaybackPersistenceStore(storageURL: storageURL)

        store.upsertProgress(
            url: videoURL,
            displayTitle: "Episode 1",
            fileSizeBytes: 5_000_000,
            position: 950,
            duration: 1000,
            speed: 1.0,
            audioTrackID: nil,
            audioLanguage: nil,
            subtitleTrackID: nil,
            subtitleLanguage: nil,
            subtitleDelay: 0,
            subtitleSize: .medium,
            subtitleBackgroundEnabled: true,
            verifiedResolution: "1080p",
            verifiedHDR: .sdr,
            captureBookmark: false
        )

        let record = store.record(for: videoURL, fileSizeBytes: 5_000_000)
        XCTAssertEqual(record?.isWatched, true)
        XCTAssertEqual(store.resumePosition(for: videoURL, fileSizeBytes: 5_000_000, resumeEnabled: true), 0)
    }

    func testClearAllRemovesRecordsFromDisk() {
        let videoURL = tempDir.appendingPathComponent("Clip.mov")
        let store = PlaybackPersistenceStore(storageURL: storageURL)
        store.upsertProgress(
            url: videoURL,
            displayTitle: "Clip",
            fileSizeBytes: 1024,
            position: 10,
            duration: 60,
            speed: 1.0,
            audioTrackID: nil,
            audioLanguage: nil,
            subtitleTrackID: nil,
            subtitleLanguage: nil,
            subtitleDelay: 0,
            subtitleSize: .medium,
            subtitleBackgroundEnabled: true,
            verifiedResolution: nil,
            verifiedHDR: .sdr,
            captureBookmark: false
        )
        XCTAssertEqual(store.records.count, 1)

        store.clearAll()
        XCTAssertTrue(store.records.isEmpty)

        let reloaded = PlaybackPersistenceStore(storageURL: storageURL)
        XCTAssertTrue(reloaded.records.isEmpty)
    }
}
