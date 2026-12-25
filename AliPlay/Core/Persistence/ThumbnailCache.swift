import AVFoundation
import CryptoKit
import Foundation
import ImageIO
import UIKit

/// Asynchronous, cancellable, bounded on-disk and in-memory thumbnail cache for Recents cards.
/// Never loads an entire video into memory; extracts a single scaled frame or stores a frame captured during playback.
public actor ThumbnailCache {
    public static let shared = ThumbnailCache()

    public let cacheDirectory: URL
    public let maxDiskBytes: Int

    private let memoryCache = NSCache<NSString, NSData>()
    private var inFlightTasks: [String: Task<Data?, Never>] = [:]

    public init(directory: URL? = nil, maxDiskBytes: Int = 50 * 1024 * 1024) {
        if let directory {
            self.cacheDirectory = directory
        } else {
            let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first
                ?? FileManager.default.temporaryDirectory
            self.cacheDirectory = caches.appendingPathComponent("AliPlayThumbnails", isDirectory: true)
        }
        self.maxDiskBytes = max(16 * 1024, maxDiskBytes)
        self.memoryCache.countLimit = 80
        self.memoryCache.totalCostLimit = 24 * 1024 * 1024
        try? FileManager.default.createDirectory(at: self.cacheDirectory, withIntermediateDirectories: true)
    }

    /// Returns cached JPEG thumbnail bytes if present, or extracts a 16:9-scaled frame asynchronously (cancellable).
    public func thumbnailData(
        for recordID: String,
        url: URL?,
        preferredTime: TimeInterval
    ) async -> Data? {
        let key = cacheKey(for: recordID)
        if let mem = memoryCache.object(forKey: key as NSString) {
            return Data(referencing: mem)
        }

        let fileURL = diskURL(forKey: key)
        if let diskData = readFromDiskAndTouch(at: fileURL) {
            memoryCache.setObject(diskData as NSData, forKey: key as NSString, cost: diskData.count)
            return diskData
        }

        guard let url else { return nil }

        if let existing = inFlightTasks[key] {
            return await existing.value
        }

        let generatorTask = Task<Data?, Never> {
            await Self.extractAVFoundationThumbnail(url: url, preferredTime: preferredTime)
        }
        inFlightTasks[key] = generatorTask

        let generated = await withTaskCancellationHandler {
            await generatorTask.value
        } onCancel: {
            generatorTask.cancel()
        }

        inFlightTasks[key] = nil

        if let generated {
            writeToDiskAndMemory(data: generated, key: key)
        }
        return generated
    }

    /// Returns cached JPEG bytes without triggering generation.
    public func cachedData(for recordID: String) -> Data? {
        let key = cacheKey(for: recordID)
        if let mem = memoryCache.object(forKey: key as NSString) {
            return Data(referencing: mem)
        }
        let fileURL = diskURL(forKey: key)
        if let diskData = readFromDiskAndTouch(at: fileURL) {
            memoryCache.setObject(diskData as NSData, forKey: key as NSString, cost: diskData.count)
            return diskData
        }
        return nil
    }

    /// Stores and downscales raw image data (e.g., frame captured from libmpv) into the bounded cache.
    public func store(imageData: Data, for recordID: String) {
        guard !imageData.isEmpty else { return }
        let normalized = Self.downscaleToJPEG(imageData: imageData, maxPixelSize: 640) ?? imageData
        let key = cacheKey(for: recordID)
        writeToDiskAndMemory(data: normalized, key: key)
    }

    public func removeThumbnail(for recordID: String) {
        let key = cacheKey(for: recordID)
        inFlightTasks[key]?.cancel()
        inFlightTasks[key] = nil
        memoryCache.removeObject(forKey: key as NSString)
        try? FileManager.default.removeItem(at: diskURL(forKey: key))
    }

    public func clearAll() {
        for task in inFlightTasks.values {
            task.cancel()
        }
        inFlightTasks.removeAll()
        memoryCache.removeAllObjects()
        try? FileManager.default.removeItem(at: cacheDirectory)
        try? FileManager.default.createDirectory(at: cacheDirectory, withIntermediateDirectories: true)
    }

    public func currentDiskUsageBytes() -> Int {
        let keys: [URLResourceKey] = [.fileSizeKey]
        guard let files = try? FileManager.default.contentsOfDirectory(
            at: cacheDirectory,
            includingPropertiesForKeys: keys,
            options: [.skipsHiddenFiles]
        ) else {
            return 0
        }
        return files.reduce(0) { sum, file in
            let size = (try? file.resourceValues(forKeys: Set(keys)).fileSize) ?? 0
            return sum + size
        }
    }

    // MARK: - Helpers

    private func cacheKey(for recordID: String) -> String {
        let digest = SHA256.hash(data: Data(recordID.utf8))
        return digest.map { String(format: "%02x", $0) }.joined()
    }

    private func diskURL(forKey key: String) -> URL {
        cacheDirectory.appendingPathComponent("\(key).jpg", isDirectory: false)
    }

    private func readFromDiskAndTouch(at url: URL) -> Data? {
        guard let data = try? Data(contentsOf: url), !data.isEmpty else { return nil }
        try? FileManager.default.setAttributes([.modificationDate: Date()], ofItemAtPath: url.path)
        return data
    }

    private func writeToDiskAndMemory(data: Data, key: String) {
        try? FileManager.default.createDirectory(at: cacheDirectory, withIntermediateDirectories: true)
        let target = diskURL(forKey: key)
        try? data.write(to: target, options: .atomic)
        memoryCache.setObject(data as NSData, forKey: key as NSString, cost: data.count)
        evictIfNeeded()
    }

    private func evictIfNeeded() {
        let keys: [URLResourceKey] = [.fileSizeKey, .contentModificationDateKey]
        guard let files = try? FileManager.default.contentsOfDirectory(
            at: cacheDirectory,
            includingPropertiesForKeys: keys,
            options: [.skipsHiddenFiles]
        ) else {
            return
        }

        struct CacheEntry {
            let url: URL
            let size: Int
            let modifiedAt: Date
        }

        var entries: [CacheEntry] = files.map { file in
            let values = try? file.resourceValues(forKeys: Set(keys))
            return CacheEntry(
                url: file,
                size: values?.fileSize ?? 0,
                modifiedAt: values?.contentModificationDate ?? .distantPast
            )
        }

        var totalBytes = entries.reduce(0) { $0 + $1.size }
        guard totalBytes > maxDiskBytes else { return }

        // Evict least-recently-used thumbnails first.
        entries.sort { $0.modifiedAt < $1.modifiedAt }
        for entry in entries where totalBytes > maxDiskBytes {
            try? FileManager.default.removeItem(at: entry.url)
            totalBytes -= entry.size
        }
    }

    private static func extractAVFoundationThumbnail(url: URL, preferredTime: TimeInterval) async -> Data? {
        guard !Task.isCancelled else { return nil }
        let lease = SecurityScopedResourceLease(url: url)
        defer { lease.release() }

        let asset = AVURLAsset(url: url)
        let generator = AVAssetImageGenerator(asset: asset)
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: 640, height: 360)
        generator.requestedTimeToleranceBefore = CMTime(seconds: 2.0, preferredTimescale: 600)
        generator.requestedTimeToleranceAfter = CMTime(seconds: 2.0, preferredTimescale: 600)

        let targetSeconds: TimeInterval
        if preferredTime >= 2.0 {
            targetSeconds = preferredTime
        } else if let loadedDuration = try? await asset.load(.duration),
                  loadedDuration.seconds.isFinite, loadedDuration.seconds > 1 {
            targetSeconds = min(max(loadedDuration.seconds * 0.12, 1.0), 30.0)
        } else {
            targetSeconds = 1.0
        }

        guard !Task.isCancelled else { return nil }

        let primaryTime = CMTime(seconds: targetSeconds, preferredTimescale: 600)
        if let cgImage = try? await generator.image(at: primaryTime).image {
            return UIImage(cgImage: cgImage).jpegData(compressionQuality: 0.78)
        }

        guard !Task.isCancelled else { return nil }

        // Fallback to first frame at t = 0 for very short clips.
        if let zeroImage = try? await generator.image(at: .zero).image {
            return UIImage(cgImage: zeroImage).jpegData(compressionQuality: 0.78)
        }
        return nil
    }

    private static func downscaleToJPEG(imageData: Data, maxPixelSize: Int) -> Data? {
        guard let source = CGImageSourceCreateWithData(imageData as CFData, nil) else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixelSize,
        ]
        guard let thumbnail = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else {
            return nil
        }
        return UIImage(cgImage: thumbnail).jpegData(compressionQuality: 0.78)
    }
}
