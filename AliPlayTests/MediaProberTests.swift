import CoreMedia
import Foundation
import XCTest
@testable import AliPlay

final class MediaProberTests: XCTestCase {
    private var tempDir: URL!

    override func setUp() {
        super.setUp()
        tempDir = FileManager.default.temporaryDirectory.appendingPathComponent("AliPlayProber-\(UUID().uuidString)", isDirectory: true)
        try? FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
    }

    override func tearDown() {
        try? FileManager.default.removeItem(at: tempDir)
        super.tearDown()
    }

    func testSniffsAllMajorContainerMagicBytes() {
        // MKV (EBML + matroska)
        var mkv = Data([0x1A, 0x45, 0xDF, 0xA3, 0x9F, 0x42, 0x86, 0x81, 0x01])
        mkv.append(Data("matroska".utf8))
        XCTAssertEqual(MediaProber.sniffContainer(headerBytes: mkv), .matroska)

        // WebM (EBML + webm)
        var webm = Data([0x1A, 0x45, 0xDF, 0xA3, 0x9F, 0x42, 0x82, 0x84])
        webm.append(Data("webm".utf8))
        XCTAssertEqual(MediaProber.sniffContainer(headerBytes: webm), .webm)

        // MP4 / ISOBMFF ("ftyp")
        let mp4 = Data([0x00, 0x00, 0x00, 0x18, 0x66, 0x74, 0x79, 0x70, 0x69, 0x73, 0x6F, 0x6D])
        XCTAssertEqual(MediaProber.sniffContainer(headerBytes: mp4), .isobmff)

        // AVI ("RIFF....AVI ")
        let avi = Data("RIFF\u{00}\u{00}\u{00}\u{00}AVI ".utf8)
        XCTAssertEqual(MediaProber.sniffContainer(headerBytes: avi), .avi)

        // FLV
        let flv = Data([0x46, 0x4C, 0x56, 0x01, 0x05])
        XCTAssertEqual(MediaProber.sniffContainer(headerBytes: flv), .flv)

        // WMV / ASF
        let wmv = Data([0x30, 0x26, 0xB2, 0x75, 0x8E, 0x66, 0xCF, 0x11, 0xA6])
        XCTAssertEqual(MediaProber.sniffContainer(headerBytes: wmv), .asfWMV)

        // Ogg / OGV
        let ogv = Data("OggS\u{00}\u{02}".utf8)
        XCTAssertEqual(MediaProber.sniffContainer(headerBytes: ogv), .ogg)

        // MPEG-PS / VOB
        let vob = Data([0x00, 0x00, 0x01, 0xBA, 0x44])
        XCTAssertEqual(MediaProber.sniffContainer(headerBytes: vob), .mpegPS)

        // MPEG-TS (188-byte sync 0x47)
        var ts = Data(repeating: 0x00, count: 400)
        ts[0] = 0x47
        ts[188] = 0x47
        ts[376] = 0x47
        XCTAssertEqual(MediaProber.sniffContainer(headerBytes: ts), .mpegTS)

        // MXF
        let mxf = Data([0x06, 0x0E, 0x2B, 0x34, 0x02, 0x05])
        XCTAssertEqual(MediaProber.sniffContainer(headerBytes: mxf), .mxf)
    }

    func testRenamedMKVWithMP4ExtensionStillRoutesToMPV() async throws {
        // An MKV file deliberately renamed to .mp4 must be detected by content bytes, not extension!
        let fakeMP4 = tempDir.appendingPathComponent("disguised.mp4")
        var mkvBytes = Data([0x1A, 0x45, 0xDF, 0xA3, 0x9F, 0x42, 0x82, 0x88])
        mkvBytes.append(Data("matroska".utf8))
        try mkvBytes.write(to: fakeMP4)

        let result = await MediaProber.probe(url: fakeMP4)
        XCTAssertEqual(result.container, .matroska)
        XCTAssertEqual(result.recommendedEngine, .mpv)
    }

    func testISOBMFFWithSidecarSubtitleRoutesToMPV() async throws {
        let video = tempDir.appendingPathComponent("Film.mp4")
        let mp4Header = Data([0x00, 0x00, 0x00, 0x18, 0x66, 0x74, 0x79, 0x70, 0x69, 0x73, 0x6F, 0x6D])
        try mp4Header.write(to: video)

        let arabicSub = tempDir.appendingPathComponent("Film.ar.srt")
        try Data("1\n00:00:01,000 --> 00:00:03,000\nمرحباً\n".utf8).write(to: arabicSub)

        let result = await MediaProber.probe(url: video)
        XCTAssertEqual(result.container, .isobmff)
        XCTAssertEqual(result.recommendedEngine, .mpv)
        XCTAssertEqual(result.discoveredSubtitles.count, 1)
        XCTAssertEqual(result.discoveredSubtitles.first?.languageCode, "ar")
    }

    func testEmbeddedStyledOrBitmapSubtitlesRouteToMPV() {
        func fourCC(_ text: String) -> FourCharCode {
            let padded = text.padding(toLength: 4, withPad: " ", startingAt: 0)
            let bytes = Array(padded.utf8)
            return (UInt32(bytes[0]) << 24)
                | (UInt32(bytes[1]) << 16)
                | (UInt32(bytes[2]) << 8)
                | UInt32(bytes[3])
        }

        XCTAssertTrue(MediaProber.subtitleCodecRequiresMPV(fourCC("ass ")))
        XCTAssertTrue(MediaProber.subtitleCodecRequiresMPV(fourCC("ssa ")))
        XCTAssertTrue(MediaProber.subtitleCodecRequiresMPV(fourCC("pgs ")))
        XCTAssertTrue(MediaProber.subtitleCodecRequiresMPV(fourCC("hdmv")))
        XCTAssertTrue(MediaProber.subtitleCodecRequiresMPV(fourCC("subp")))
        XCTAssertFalse(MediaProber.subtitleCodecRequiresMPV(fourCC("tx3g")))
        XCTAssertFalse(MediaProber.subtitleCodecRequiresMPV(fourCC("wvtt")))
    }

    func testMediaMetadataFormatterResolutionAndChannelLabels() {
        XCTAssertEqual(MediaMetadataFormatter.resolutionLabel(width: 3840, height: 2160), "4K")
        XCTAssertEqual(MediaMetadataFormatter.resolutionLabel(width: 1920, height: 1080), "1080p")
        XCTAssertEqual(MediaMetadataFormatter.resolutionLabel(width: 1280, height: 720), "720p")
        XCTAssertEqual(MediaMetadataFormatter.resolutionLabel(width: 360, height: 640), "360p")
        XCTAssertNil(MediaMetadataFormatter.resolutionLabel(width: 0, height: 0))

        XCTAssertEqual(MediaMetadataFormatter.channelLayoutLabel(channels: 6), "5.1")
        XCTAssertEqual(MediaMetadataFormatter.channelLayoutLabel(channels: 8), "7.1")
        XCTAssertNotNil(MediaMetadataFormatter.channelLayoutLabel(channels: 1))
        XCTAssertNotNil(MediaMetadataFormatter.channelLayoutLabel(channels: 2))
        XCTAssertNil(MediaMetadataFormatter.channelLayoutLabel(channels: 0))
    }
}
