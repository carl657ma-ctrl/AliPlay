#if DEBUG
import AVFoundation
import CoreGraphics
import CoreVideo
import Foundation
import SwiftUI
import UIKit

/// Isolated launch-argument fixture harness used ONLY during Debug XCUITest runs (`-AliPlayUITestMode`).
/// Synthesizes real local H.264 `.mp4` test videos (dark, bright pure-white, and busy SMPTE bars)
/// so UI & screenshot tests verify genuine decoded frames, Liquid Glass contrast, and every control.
@MainActor
enum UITestSupport {
    static var isUITestMode: Bool {
        ProcessInfo.processInfo.arguments.contains("-AliPlayUITestMode")
    }

    static var forcedColorScheme: ColorScheme? {
        guard isUITestMode else { return nil }
        let args = ProcessInfo.processInfo.arguments
        if let idx = args.firstIndex(of: "-AliPlayAppearance"), idx + 1 < args.count {
            switch args[idx + 1].lowercased() {
            case "dark": return .dark
            case "light": return .light
            default: return nil
            }
        }
        return nil
    }

    static var forcedDynamicTypeSize: DynamicTypeSize? {
        guard isUITestMode else { return nil }
        let args = ProcessInfo.processInfo.arguments
        if let idx = args.firstIndex(of: "-AliPlayDynamicType"), idx + 1 < args.count {
            switch args[idx + 1].lowercased() {
            case "ax5": return .accessibility5
            case "ax3": return .accessibility3
            default: return nil
            }
        }
        return nil
    }

    static var autoOpenVariant: String? {
        guard isUITestMode else { return nil }
        let args = ProcessInfo.processInfo.arguments
        if let idx = args.firstIndex(of: "-AliPlayAutoOpen"), idx + 1 < args.count {
            return args[idx + 1].lowercased()
        }
        return nil
    }

    static var shouldSeedPopulated: Bool {
        isUITestMode && ProcessInfo.processInfo.arguments.contains("-AliPlaySeedPopulated")
    }

    static func makeIsolatedDefaults() -> UserDefaults {
        let suiteName = "com.ali.aliplay.uitest.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName) ?? .standard
        defaults.removePersistentDomain(forName: suiteName)
        return defaults
    }

    static func makeIsolatedStorageURL() -> URL {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("AliPlay-UITest-\(UUID().uuidString)", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("records.json")
    }

    /// Generates tiny real H.264 MP4 fixtures and optional Recents records asynchronously on test launch.
    static func bootstrapIfNeeded(coordinator: AppCoordinator) async {
        guard isUITestMode, shouldSeedPopulated || autoOpenVariant != nil else { return }

        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("AliPlay-UITestFixtures", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)

        let darkURL = dir.appendingPathComponent("Desert Horizon 4K.mp4")
        let brightURL = dir.appendingPathComponent("Arctic Daylight.mp4")
        let busyURL = dir.appendingPathComponent("Studio Color Reference.mp4")

        async let darkReady: Void = ensureSampleVideo(at: darkURL, pattern: .darkCinema)
        async let brightReady: Void = ensureSampleVideo(at: brightURL, pattern: .brightWhite)
        async let busyReady: Void = ensureSampleVideo(at: busyURL, pattern: .busyBars)
        _ = await (darkReady, brightReady, busyReady)

        if shouldSeedPopulated {
            let darkSize = fileSize(darkURL)
            let busySize = fileSize(busyURL)
            let brightSize = fileSize(brightURL)

            // Pre-populate deterministic 16:9 thumbnails BEFORE inserting records so every card paints instantly.
            let darkID = PlaybackPersistenceStore.stableRecordID(for: darkURL, fileSizeBytes: darkSize)
            let busyID = PlaybackPersistenceStore.stableRecordID(for: busyURL, fileSizeBytes: busySize)
            let brightID = PlaybackPersistenceStore.stableRecordID(for: brightURL, fileSizeBytes: brightSize)

            if let d1 = renderThumbnailJPEG(pattern: .darkCinema) {
                await ThumbnailCache.shared.store(imageData: d1, for: darkID)
            }
            if let d2 = renderThumbnailJPEG(pattern: .busyBars) {
                await ThumbnailCache.shared.store(imageData: d2, for: busyID)
            }
            if let d3 = renderThumbnailJPEG(pattern: .brightWhite) {
                await ThumbnailCache.shared.store(imageData: d3, for: brightID)
            }

            _ = coordinator.persistence.upsertProgress(
                url: darkURL,
                displayTitle: "Desert Horizon",
                fileSizeBytes: darkSize,
                position: 142,
                duration: 420,
                speed: 1.0,
                audioTrackID: nil,
                audioLanguage: "en",
                subtitleTrackID: nil,
                subtitleLanguage: "ar",
                subtitleDelay: 0,
                subtitleSize: .medium,
                subtitleBackgroundEnabled: true,
                verifiedResolution: "4K",
                verifiedHDR: .hdr10,
                captureBookmark: false
            )
            _ = coordinator.persistence.upsertProgress(
                url: busyURL,
                displayTitle: "Studio Color Reference",
                fileSizeBytes: busySize,
                position: 65,
                duration: 210,
                speed: 1.25,
                audioTrackID: nil,
                audioLanguage: "ar",
                subtitleTrackID: nil,
                subtitleLanguage: nil,
                subtitleDelay: 0,
                subtitleSize: .medium,
                subtitleBackgroundEnabled: true,
                verifiedResolution: "1080p",
                verifiedHDR: .sdr,
                captureBookmark: false
            )
            let r3 = coordinator.persistence.upsertProgress(
                url: brightURL,
                displayTitle: "Arctic Daylight",
                fileSizeBytes: brightSize,
                position: 175,
                duration: 180,
                speed: 1.0,
                audioTrackID: nil,
                audioLanguage: "en",
                subtitleTrackID: nil,
                subtitleLanguage: nil,
                subtitleDelay: 0,
                subtitleSize: .medium,
                subtitleBackgroundEnabled: true,
                verifiedResolution: "720p",
                verifiedHDR: .hlg,
                captureBookmark: false
            )
            coordinator.persistence.setWatched(true, for: r3.id)
        }

        if let variant = autoOpenVariant {
            switch variant {
            case "dark":
                coordinator.openVideoURL(darkURL, startOver: true)
            case "bright":
                coordinator.openVideoURL(brightURL, startOver: true)
            case "busy":
                coordinator.openVideoURL(busyURL, startOver: true)
            case "playlist":
                coordinator.openSelection(urls: [busyURL, darkURL])
            default:
                coordinator.openVideoURL(darkURL, startOver: true)
            }
        }
    }

    private enum TestFramePattern: Sendable {
        case darkCinema
        case brightWhite
        case busyBars
    }

    private static func fileSize(_ url: URL) -> Int64 {
        let size = (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 1024
        return Int64(max(size, 1024))
    }

    private static func renderThumbnailJPEG(pattern: TestFramePattern) -> Data? {
        let size = CGSize(width: 640, height: 360)
        let renderer = UIGraphicsImageRenderer(size: size)
        let image = renderer.image { ctx in
            drawPattern(pattern, in: ctx.cgContext, width: Int(size.width), height: Int(size.height))
        }
        return image.jpegData(compressionQuality: 0.85)
    }

    private static func ensureSampleVideo(at url: URL, pattern: TestFramePattern) async {
        if FileManager.default.fileExists(atPath: url.path) {
            return
        }
        await Task.detached(priority: .userInitiated) {
            try? await writeSyntheticMP4(to: url, pattern: pattern, width: 640, height: 360, frameCount: 75, fps: 5)
        }.value
    }

    private nonisolated static func writeSyntheticMP4(
        to url: URL,
        pattern: TestFramePattern,
        width: Int,
        height: Int,
        frameCount: Int,
        fps: Int32
    ) async throws {
        // Write to a sibling temp file and atomically move into place only after finishWriting succeeds
        // so terminating the app early can never leave a truncated, corrupt MP4 at the cached path.
        let tmpURL = url.deletingLastPathComponent()
            .appendingPathComponent(".\(UUID().uuidString).mp4")
        try? FileManager.default.removeItem(at: tmpURL)
        defer { try? FileManager.default.removeItem(at: tmpURL) }

        let writer = try AVAssetWriter(outputURL: tmpURL, fileType: .mp4)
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

        for frameIdx in 0..<frameCount {
            while !input.isReadyForMoreMediaData {
                try? await Task.sleep(for: .milliseconds(5))
            }
            var pixelBuffer: CVPixelBuffer?
            let status = CVPixelBufferCreate(
                kCFAllocatorDefault,
                width,
                height,
                kCVPixelFormatType_32BGRA,
                pixelAttrs as CFDictionary,
                &pixelBuffer
            )
            guard status == kCVReturnSuccess, let pb = pixelBuffer else { continue }
            _ = CVPixelBufferLockBaseAddress(pb, [])
            if let base = CVPixelBufferGetBaseAddress(pb) {
                let colorSpace = CGColorSpaceCreateDeviceRGB()
                let bitmapInfo = CGBitmapInfo.byteOrder32Little.rawValue | CGImageAlphaInfo.premultipliedFirst.rawValue
                if let ctx = CGContext(
                    data: base,
                    width: width,
                    height: height,
                    bitsPerComponent: 8,
                    bytesPerRow: CVPixelBufferGetBytesPerRow(pb),
                    space: colorSpace,
                    bitmapInfo: bitmapInfo
                ) {
                    drawPattern(pattern, in: ctx, width: width, height: height)
                }
            }
            _ = CVPixelBufferUnlockBaseAddress(pb, [])
            let pts = CMTime(value: CMTimeValue(frameIdx), timescale: fps)
            _ = adaptor.append(pb, withPresentationTime: pts)
        }

        input.markAsFinished()
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            writer.finishWriting {
                continuation.resume()
            }
        }
        guard writer.status == .completed else { return }
        if !FileManager.default.fileExists(atPath: url.path) {
            try? FileManager.default.moveItem(at: tmpURL, to: url)
        }
    }

    private nonisolated static func drawPattern(_ pattern: TestFramePattern, in ctx: CGContext, width: Int, height: Int) {
        let rect = CGRect(x: 0, y: 0, width: width, height: height)
        switch pattern {
        case .darkCinema:
            ctx.setFillColor(red: 0.06, green: 0.11, blue: 0.20, alpha: 1.0)
            ctx.fill(rect)
            ctx.setFillColor(red: 0.12, green: 0.34, blue: 0.56, alpha: 0.85)
            ctx.fillEllipse(in: CGRect(x: width / 6, y: height / 5, width: width * 2 / 3, height: height * 3 / 5))
        case .brightWhite:
            ctx.setFillColor(red: 0.99, green: 0.99, blue: 0.99, alpha: 1.0)
            ctx.fill(rect)
            ctx.setFillColor(red: 0.92, green: 0.95, blue: 0.99, alpha: 1.0)
            ctx.fill(CGRect(x: 0, y: 0, width: width, height: height / 2))
        case .busyBars:
            let colors: [(CGFloat, CGFloat, CGFloat)] = [
                (0.95, 0.95, 0.95),
                (0.95, 0.85, 0.10),
                (0.10, 0.88, 0.92),
                (0.15, 0.82, 0.25),
                (0.88, 0.18, 0.88),
                (0.90, 0.16, 0.18),
                (0.12, 0.24, 0.92),
            ]
            let barW = CGFloat(width) / CGFloat(colors.count)
            for (i, c) in colors.enumerated() {
                ctx.setFillColor(red: c.0, green: c.1, blue: c.2, alpha: 1.0)
                ctx.fill(CGRect(x: CGFloat(i) * barW, y: 0, width: barW + 1, height: CGFloat(height)))
            }
            // High-frequency horizontal stripes across top & bottom to stress-test HUD contrast
            ctx.setFillColor(red: 0.05, green: 0.05, blue: 0.05, alpha: 0.35)
            for y in stride(from: 0, to: height, by: 24) {
                ctx.fill(CGRect(x: 0, y: y, width: width, height: 8))
            }
        }
    }
}
#endif
