import AVFoundation
import CoreGraphics
import CoreMedia
import CoreVideo
import XCTest
@testable import AliPlay

/// Stress-tests player lifecycle (24 consecutive open/close cycles with zero leaks)
/// and verifies graceful error handling across all required failure cases.
@MainActor
final class FailureAndLifecycleTests: XCTestCase {
    private var tempDir: URL!
    private var settings: AppSettings!
    private var persistence: PlaybackPersistenceStore!
    private var defaultsSuiteName: String!

    override func setUp() async throws {
        try await super.setUp()
        tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("AliPlay-StressTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)

        defaultsSuiteName = "com.ali.aliplay.stresstest.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: defaultsSuiteName)!
        defaults.removePersistentDomain(forName: defaultsSuiteName)
        settings = AppSettings(defaults: defaults)
        persistence = PlaybackPersistenceStore(storageURL: tempDir.appendingPathComponent("records.json"))
    }

    override func tearDown() async throws {
        if let suite = defaultsSuiteName {
            UserDefaults(suiteName: suite)?.removePersistentDomain(forName: suite)
        }
        if let tempDir {
            try? FileManager.default.removeItem(at: tempDir)
        }
        try await super.tearDown()
    }

    /// Opens and closes the player 24 consecutive times, asserting zero retained sessions,
    /// zero leaked security-scoped leases, and clean reset on every cycle.
    func testOpenClosePlayer24CyclesNoLeaksOrRetainedAccess() async throws {
        let sampleVideo = tempDir.appendingPathComponent("cycle_sample.mp4")
        try await Self.generateValidMP4(to: sampleVideo, width: 320, height: 180, frameCount: 15)

        let baselineLeases = SecurityScopedResourceLease.activeLeaseCount

        for cycle in 1...24 {
            weak var weakSession: PlaybackSessionController?
            do {
                let session = PlaybackSessionController(settings: settings, persistence: persistence)
                weakSession = session
                session.open(url: sampleVideo, startOver: true)

                // Wait briefly for load pipeline to engage, then close cleanly.
                let deadline = Date().addingTimeInterval(2.0)
                while session.state == .loading && Date() < deadline {
                    try await Task.sleep(for: .milliseconds(25))
                }
                session.close()
                XCTAssertEqual(session.activeURL != nil, true, "Cycle \(cycle) should track opened URL")
            }

            // Allow cancelled async AVURLAsset / coordinator tasks to unwind on busy CI runners,
            // while still failing deterministically if a true retain cycle or lease leak exists.
            let settleDeadline = Date().addingTimeInterval(1.0)
            while (weakSession != nil || SecurityScopedResourceLease.activeLeaseCount != baselineLeases)
                && Date() < settleDeadline {
                try await Task.sleep(for: .milliseconds(20))
            }
            XCTAssertNil(weakSession, "PlaybackSessionController leaked on cycle \(cycle)")
            XCTAssertEqual(
                SecurityScopedResourceLease.activeLeaseCount,
                baselineLeases,
                "Security-scoped lease leaked on cycle \(cycle)"
            )
        }
    }

    func testCorruptFileSurfacesClearErrorNeverCrashes() async throws {
        let corruptURL = tempDir.appendingPathComponent("corrupt_garbage.mp4")
        try Data((0..<4096).map { UInt8($0 & 0xFF) }).write(to: corruptURL)

        let engine = AVFoundationPlayerEngine()
        defer { engine.stop() }

        do {
            try await engine.load(url: corruptURL, startPosition: 0, autoPlay: false)
            XCTFail("Expected corrupt MP4 to throw an error in AVFoundation")
        } catch {
            XCTAssertFalse(error.localizedDescription.isEmpty)
        }
    }

    func testAudioOnlyFileReportsIsAudioOnlyCleanly() async throws {
        let audioURL = tempDir.appendingPathComponent("audio_only.m4a")
        try await Self.generateValidAudioOnlyM4A(to: audioURL)

        let engine = AVFoundationPlayerEngine()
        defer { engine.stop() }
        try await engine.load(url: audioURL, startPosition: 0, autoPlay: false)

        XCTAssertFalse(engine.hasVideoTrack)
        XCTAssertTrue(engine.hasAudioTrack)
        XCTAssertNil(engine.verifiedResolution)
        XCTAssertEqual(engine.verifiedHDR, .sdr)
    }

    func testVertical9By16VideoLoadsWithAccurateResolution() async throws {
        let verticalURL = tempDir.appendingPathComponent("vertical_clip.mp4")
        try await Self.generateValidMP4(to: verticalURL, width: 360, height: 640, frameCount: 15)

        let engine = AVFoundationPlayerEngine()
        defer { engine.stop() }
        try await engine.load(url: verticalURL, startPosition: 0, autoPlay: false)

        XCTAssertTrue(engine.hasVideoTrack)
        XCTAssertEqual(engine.verifiedResolution, "360p")
    }

    func testDeletedRecentAndStaleBookmarkHandledGracefully() {
        let missingURL = tempDir.appendingPathComponent("deleted_movie.mkv")
        let record = PlaybackRecord(
            id: "deleted_movie.mkv::999",
            displayTitle: "Deleted Movie",
            fileName: "deleted_movie.mkv",
            fileExtension: "mkv",
            standardizedPath: missingURL.path,
            fileSizeBytes: 999,
            securityBookmarkData: Data("corrupt-stale-bookmark-bytes".utf8)
        )

        XCTAssertNil(persistence.resolveBookmark(for: record))

        let coordinator = AppCoordinator(settings: settings, persistence: persistence)
        coordinator.openRecord(record)
        XCTAssertNotNil(coordinator.lastErrorMessage)
        XCTAssertNil(coordinator.activeSession)
    }

    func testZeroByteAndMissingFileThrowExpectedErrors() async throws {
        let emptyURL = tempDir.appendingPathComponent("empty.mkv")
        try Data().write(to: emptyURL)

        do {
            _ = try await MediaFileCoordinator.prepareForPlayback(url: emptyURL) { _ in }
            XCTFail("Expected emptyFile error")
        } catch let error as MediaLoadError {
            XCTAssertEqual(error, .emptyFile)
        }

        let missingURL = tempDir.appendingPathComponent("does_not_exist.mp4")
        do {
            _ = try await MediaFileCoordinator.prepareForPlayback(url: missingURL) { _ in }
            XCTFail("Expected fileNotFound error")
        } catch let error as MediaLoadError {
            XCTAssertEqual(error, .fileNotFound)
        }
    }

    func testMPVEnginePreservesQueuedExternalSubtitlesAndCleansUpWithoutDeadlock() async throws {
        let sampleAudio = tempDir.appendingPathComponent("mpv_sub_test.m4a")
        try await Self.generateValidAudioOnlyM4A(to: sampleAudio)

        let arabicSubURL = tempDir.appendingPathComponent("mpv_sub_test.ar.srt")
        let srtText = "1\n00:00:00,000 --> 00:00:05,000\nمرحباً بالعالم\n"
        try Data(srtText.utf8).write(to: arabicSubURL)

        let candidate = ExternalSubtitleCandidate(
            url: arabicSubURL,
            languageCode: "ar",
            displayTitle: "Arabic",
            isArabic: true,
            priorityScore: 100
        )

        let engine = MPVPlayerEngine()
        // Exercise backgrounded vid=no init cleanly on headless CI simulator while still verifying
        // libmpv initialization, external subtitle queue survival across load(), and race-free stop().
        engine.setInitiallyBackgrounded(true)
        engine.queueInitialExternalSubtitles([candidate])
        try await engine.load(url: sampleAudio, startPosition: 0, autoPlay: false)

        // Allow mpv's sub-add command + track-list update to register cleanly.
        let deadline = Date().addingTimeInterval(3.0)
        while engine.subtitleTracks.isEmpty && Date() < deadline {
            try await Task.sleep(for: .milliseconds(50))
        }

        XCTAssertTrue(
            engine.subtitleTracks.contains(where: { $0.isExternal }),
            "Queued external sidecar subtitle must survive MPVPlayerEngine.load() and attach to mpv"
        )
        engine.stop()
        XCTAssertEqual(engine.state, .idle)
    }

    func testAppCoordinatorIntentRoutingOpensPickerOrResumesRecent() {
        let coordinator = AppCoordinator(settings: settings, persistence: persistence)

        // With empty Recents, Continue Watching falls back cleanly to opening the video picker.
        coordinator.handleIntentAction(.continueWatching)
        XCTAssertTrue(coordinator.shouldPresentVideoPickerFromIntent)
        coordinator.shouldPresentVideoPickerFromIntent = false

        // Open Video intent sets picker flag cleanly.
        coordinator.handleIntentAction(.openVideoPicker)
        XCTAssertTrue(coordinator.shouldPresentVideoPickerFromIntent)
    }

    // MARK: - Synthetic Local Media Generators

    private nonisolated static func generateValidMP4(
        to url: URL,
        width: Int,
        height: Int,
        frameCount: Int
    ) async throws {
        try? FileManager.default.removeItem(at: url)

        let writer = try AVAssetWriter(outputURL: url, fileType: .mp4)
        let settings: [String: Any] = [
            AVVideoCodecKey: AVVideoCodecType.h264,
            AVVideoWidthKey: width,
            AVVideoHeightKey: height,
        ]
        let input = AVAssetWriterInput(mediaType: .video, outputSettings: settings)
        input.expectsMediaDataInRealTime = false
        let pixelAttrs: [String: Any] = [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
            kCVPixelBufferWidthKey as String: width,
            kCVPixelBufferHeightKey as String: height,
        ]
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(
            assetWriterInput: input,
            sourcePixelBufferAttributes: pixelAttrs
        )
        writer.add(input)
        writer.startWriting()
        writer.startSession(atSourceTime: .zero)

        for idx in 0..<frameCount {
            while !input.isReadyForMoreMediaData {
                try? await Task.sleep(for: .milliseconds(5))
            }
            var pb: CVPixelBuffer?
            _ = CVPixelBufferCreate(
                kCFAllocatorDefault,
                width,
                height,
                kCVPixelFormatType_32BGRA,
                pixelAttrs as CFDictionary,
                &pb
            )
            if let pb {
                _ = CVPixelBufferLockBaseAddress(pb, [])
                if let base = CVPixelBufferGetBaseAddress(pb) {
                    memset(base, 0x33, CVPixelBufferGetBytesPerRow(pb) * height)
                }
                _ = CVPixelBufferUnlockBaseAddress(pb, [])
                _ = adaptor.append(pb, withPresentationTime: CMTime(value: CMTimeValue(idx), timescale: 30))
            }
        }
        input.markAsFinished()
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            writer.finishWriting {
                continuation.resume()
            }
        }
    }

    private nonisolated static func generateValidAudioOnlyM4A(to url: URL) async throws {
        try? FileManager.default.removeItem(at: url)

        let writer = try AVAssetWriter(outputURL: url, fileType: .m4a)
        let audioSettings: [String: Any] = [
            AVFormatIDKey: kAudioFormatMPEG4AAC,
            AVNumberOfChannelsKey: 1,
            AVSampleRateKey: 44_100,
            AVEncoderBitRateKey: 64_000,
        ]
        let input = AVAssetWriterInput(mediaType: .audio, outputSettings: audioSettings)
        input.expectsMediaDataInRealTime = false
        writer.add(input)
        writer.startWriting()
        writer.startSession(atSourceTime: .zero)

        var asbd = AudioStreamBasicDescription(
            mSampleRate: 44_100,
            mFormatID: kAudioFormatLinearPCM,
            mFormatFlags: kLinearPCMFormatFlagIsSignedInteger | kLinearPCMFormatFlagIsPacked,
            mBytesPerPacket: 2,
            mFramesPerPacket: 1,
            mBytesPerFrame: 2,
            mChannelsPerFrame: 1,
            mBitsPerChannel: 16,
            mReserved: 0
        )
        var formatDesc: CMAudioFormatDescription?
        _ = CMAudioFormatDescriptionCreate(
            allocator: kCFAllocatorDefault,
            asbd: &asbd,
            layoutSize: 0,
            layout: nil,
            magicCookieSize: 0,
            magicCookie: nil,
            extensions: nil,
            formatDescriptionOut: &formatDesc
        )

        if let formatDesc {
            let sampleCount = 4410 // 0.1s per buffer, 5 buffers = 0.5s
            let byteCount = sampleCount * 2
            for idx in 0..<5 {
                while !input.isReadyForMoreMediaData {
                    try? await Task.sleep(for: .milliseconds(5))
                }
                var blockBuffer: CMBlockBuffer?
                _ = CMBlockBufferCreateWithMemoryBlock(
                    allocator: kCFAllocatorDefault,
                    memoryBlock: nil,
                    blockLength: byteCount,
                    blockAllocator: kCFAllocatorDefault,
                    customBlockSource: nil,
                    offsetToData: 0,
                    dataLength: byteCount,
                    flags: 0,
                    blockBufferOut: &blockBuffer
                )
                if let blockBuffer {
                    _ = CMBlockBufferFillDataBytes(
                        with: 0,
                        blockBuffer: blockBuffer,
                        offsetIntoDestination: 0,
                        dataLength: byteCount
                    )
                    var sampleBuffer: CMSampleBuffer?
                    let pts = CMTime(value: CMTimeValue(idx * sampleCount), timescale: 44_100)
                    var timing = CMSampleTimingInfo(
                        duration: CMTime(value: 1, timescale: 44_100),
                        presentationTimeStamp: pts,
                        decodeTimeStamp: .invalid
                    )
                    _ = CMSampleBufferCreate(
                        allocator: kCFAllocatorDefault,
                        dataBuffer: blockBuffer,
                        dataReady: true,
                        makeDataReadyCallback: nil,
                        refcon: nil,
                        formatDescription: formatDesc,
                        sampleCount: sampleCount,
                        sampleTimingEntryCount: 1,
                        sampleTimingArray: &timing,
                        sampleSizeEntryCount: 0,
                        sampleSizeArray: nil,
                        sampleBufferOut: &sampleBuffer
                    )
                    if let sampleBuffer {
                        _ = input.append(sampleBuffer)
                    }
                }
            }
        }

        input.markAsFinished()
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            writer.finishWriting {
                continuation.resume()
            }
        }
    }
}
