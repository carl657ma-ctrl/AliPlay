import Foundation
import Observation

/// Persisted per-file playback state, security-scoped bookmark, and verified media badges.
public struct PlaybackRecord: Codable, Identifiable, Equatable, Sendable {
    public var id: String
    public var displayTitle: String
    public var fileName: String
    public var fileExtension: String
    public var standardizedPath: String
    public var fileSizeBytes: Int64
    public var securityBookmarkData: Data?
    public var lastPosition: TimeInterval
    public var duration: TimeInterval
    public var isWatched: Bool
    public var lastPlayedAt: Date
    public var preferredAudioTrackID: String?
    public var preferredAudioLanguage: String?
    public var preferredSubtitleTrackID: String?
    public var preferredSubtitleLanguage: String?
    public var playbackSpeed: Double
    public var subtitleDelay: TimeInterval
    public var subtitleSize: SubtitleSize
    public var subtitleBackgroundEnabled: Bool
    public var verifiedResolution: String?
    public var verifiedHDR: VerifiedHDRFormat

    public var progressFraction: Double {
        guard duration > 1 else { return 0 }
        return min(1.0, max(0.0, lastPosition / duration))
    }

    public init(
        id: String,
        displayTitle: String,
        fileName: String,
        fileExtension: String,
        standardizedPath: String,
        fileSizeBytes: Int64,
        securityBookmarkData: Data? = nil,
        lastPosition: TimeInterval = 0,
        duration: TimeInterval = 0,
        isWatched: Bool = false,
        lastPlayedAt: Date = Date(),
        preferredAudioTrackID: String? = nil,
        preferredAudioLanguage: String? = nil,
        preferredSubtitleTrackID: String? = nil,
        preferredSubtitleLanguage: String? = nil,
        playbackSpeed: Double = 1.0,
        subtitleDelay: TimeInterval = 0,
        subtitleSize: SubtitleSize = .medium,
        subtitleBackgroundEnabled: Bool = true,
        verifiedResolution: String? = nil,
        verifiedHDR: VerifiedHDRFormat = .sdr
    ) {
        self.id = id
        self.displayTitle = displayTitle
        self.fileName = fileName
        self.fileExtension = fileExtension
        self.standardizedPath = standardizedPath
        self.fileSizeBytes = fileSizeBytes
        self.securityBookmarkData = securityBookmarkData
        self.lastPosition = lastPosition
        self.duration = duration
        self.isWatched = isWatched
        self.lastPlayedAt = lastPlayedAt
        self.preferredAudioTrackID = preferredAudioTrackID
        self.preferredAudioLanguage = preferredAudioLanguage
        self.preferredSubtitleTrackID = preferredSubtitleTrackID
        self.preferredSubtitleLanguage = preferredSubtitleLanguage
        self.playbackSpeed = playbackSpeed
        self.subtitleDelay = subtitleDelay
        self.subtitleSize = subtitleSize
        self.subtitleBackgroundEnabled = subtitleBackgroundEnabled
        self.verifiedResolution = verifiedResolution
        self.verifiedHDR = verifiedHDR
    }
}

/// Durable on-device store for per-file resume positions, watched status, preferences, and security-scoped bookmarks.
@MainActor
@Observable
public final class PlaybackPersistenceStore {
    public private(set) var records: [PlaybackRecord] = []

    private let storageURL: URL
    private let encoder: JSONEncoder
    private let decoder: JSONDecoder

    public init(storageURL: URL? = nil) {
        if let storageURL {
            self.storageURL = storageURL
        } else {
            let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
                ?? FileManager.default.temporaryDirectory
            let dir = appSupport.appendingPathComponent("AliPlay", isDirectory: true)
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            self.storageURL = dir.appendingPathComponent("playback-records.json")
        }

        self.encoder = JSONEncoder()
        self.encoder.dateEncodingStrategy = .iso8601
        self.encoder.outputFormatting = [.prettyPrinted, .sortedKeys]

        self.decoder = JSONDecoder()
        self.decoder.dateDecodingStrategy = .iso8601

        loadFromDisk()
    }

    /// Generates a stable key from file name and size so resume survives mount path changes.
    public static func stableRecordID(for url: URL, fileSizeBytes: Int64) -> String {
        let name = url.lastPathComponent.lowercased()
        if fileSizeBytes > 0 {
            return "\(name)::\(fileSizeBytes)"
        }
        return url.standardizedFileURL.path
    }

    public func record(for url: URL, fileSizeBytes: Int64) -> PlaybackRecord? {
        let key = Self.stableRecordID(for: url, fileSizeBytes: fileSizeBytes)
        if let exact = records.first(where: { $0.id == key }) {
            return exact
        }
        let path = url.standardizedFileURL.path
        return records.first(where: { $0.standardizedPath == path })
    }

    /// Computes whether playback should resume from a saved timestamp or start at 0.
    public func resumePosition(for url: URL, fileSizeBytes: Int64, resumeEnabled: Bool) -> TimeInterval {
        guard resumeEnabled, let existing = record(for: url, fileSizeBytes: fileSizeBytes) else {
            return 0
        }
        if existing.isWatched {
            return 0
        }
        if existing.duration > 0 && existing.lastPosition >= existing.duration - 10 {
            return 0
        }
        return existing.lastPosition >= 3 ? existing.lastPosition : 0
    }

    /// Creates or updates a playback record, preserving an iOS security-scoped bookmark when possible.
    @discardableResult
    public func upsertProgress(
        url: URL,
        displayTitle: String,
        fileSizeBytes: Int64,
        position: TimeInterval,
        duration: TimeInterval,
        speed: Double,
        audioTrackID: String?,
        audioLanguage: String?,
        subtitleTrackID: String?,
        subtitleLanguage: String?,
        subtitleDelay: TimeInterval,
        subtitleSize: SubtitleSize,
        subtitleBackgroundEnabled: Bool,
        verifiedResolution: String?,
        verifiedHDR: VerifiedHDRFormat,
        captureBookmark: Bool
    ) -> PlaybackRecord {
        let id = Self.stableRecordID(for: url, fileSizeBytes: fileSizeBytes)
        let bookmarkData: Data? = captureBookmark ? Self.createBookmark(for: url) : nil

        let watched = Self.shouldMarkWatched(position: position, duration: duration)
        let storedPosition = watched ? 0 : max(0, position)

        if let idx = records.firstIndex(where: { $0.id == id || $0.standardizedPath == url.standardizedFileURL.path }) {
            var updated = records[idx]
            updated.id = id
            updated.displayTitle = displayTitle
            updated.fileName = url.lastPathComponent
            updated.fileExtension = url.pathExtension.lowercased()
            updated.standardizedPath = url.standardizedFileURL.path
            if fileSizeBytes > 0 { updated.fileSizeBytes = fileSizeBytes }
            if let bookmarkData { updated.securityBookmarkData = bookmarkData }
            updated.lastPosition = storedPosition
            if duration > 0 { updated.duration = duration }
            updated.isWatched = watched
            updated.lastPlayedAt = Date()
            updated.preferredAudioTrackID = audioTrackID
            updated.preferredAudioLanguage = audioLanguage
            updated.preferredSubtitleTrackID = subtitleTrackID
            updated.preferredSubtitleLanguage = subtitleLanguage
            updated.playbackSpeed = speed
            updated.subtitleDelay = subtitleDelay
            updated.subtitleSize = subtitleSize
            updated.subtitleBackgroundEnabled = subtitleBackgroundEnabled
            if let verifiedResolution { updated.verifiedResolution = verifiedResolution }
            if verifiedHDR != .sdr || updated.verifiedHDR == .sdr { updated.verifiedHDR = verifiedHDR }
            records[idx] = updated
            sortByMostRecent()
            saveToDisk()
            return updated
        } else {
            let created = PlaybackRecord(
                id: id,
                displayTitle: displayTitle,
                fileName: url.lastPathComponent,
                fileExtension: url.pathExtension.lowercased(),
                standardizedPath: url.standardizedFileURL.path,
                fileSizeBytes: fileSizeBytes,
                securityBookmarkData: bookmarkData,
                lastPosition: storedPosition,
                duration: max(0, duration),
                isWatched: watched,
                lastPlayedAt: Date(),
                preferredAudioTrackID: audioTrackID,
                preferredAudioLanguage: audioLanguage,
                preferredSubtitleTrackID: subtitleTrackID,
                preferredSubtitleLanguage: subtitleLanguage,
                playbackSpeed: speed,
                subtitleDelay: subtitleDelay,
                subtitleSize: subtitleSize,
                subtitleBackgroundEnabled: subtitleBackgroundEnabled,
                verifiedResolution: verifiedResolution,
                verifiedHDR: verifiedHDR
            )
            records.insert(created, at: 0)
            saveToDisk()
            return created
        }
    }

    public func setWatched(_ watched: Bool, for id: String) {
        guard let idx = records.firstIndex(where: { $0.id == id }) else { return }
        records[idx].isWatched = watched
        if watched {
            records[idx].lastPosition = 0
        }
        saveToDisk()
    }

    public func removeRecord(id: String) {
        records.removeAll { $0.id == id }
        saveToDisk()
    }

    public func clearAll() {
        records.removeAll()
        try? FileManager.default.removeItem(at: storageURL)
    }

    /// Resolves a stored security-scoped bookmark and refreshes it automatically if stale.
    public func resolveBookmark(for record: PlaybackRecord) -> URL? {
        guard let data = record.securityBookmarkData else {
            let fallback = URL(fileURLWithPath: record.standardizedPath)
            return FileManager.default.fileExists(atPath: fallback.path) ? fallback : nil
        }

        var isStale = false
        do {
            let url = try URL(
                resolvingBookmarkData: data,
                options: [],
                relativeTo: nil,
                bookmarkDataIsStale: &isStale
            )
            if isStale, let idx = records.firstIndex(where: { $0.id == record.id }) {
                let lease = SecurityScopedResourceLease(url: url)
                defer { lease.release() }
                if let refreshed = Self.createBookmark(for: url) {
                    records[idx].securityBookmarkData = refreshed
                    records[idx].standardizedPath = url.standardizedFileURL.path
                    saveToDisk()
                }
            }
            return url
        } catch {
            let fallback = URL(fileURLWithPath: record.standardizedPath)
            return FileManager.default.fileExists(atPath: fallback.path) ? fallback : nil
        }
    }

    public static func shouldMarkWatched(position: TimeInterval, duration: TimeInterval) -> Bool {
        guard duration >= 30 else { return false }
        let remaining = duration - position
        return (position / duration) >= 0.92 || remaining <= 15
    }

    private static func createBookmark(for url: URL) -> Data? {
        try? url.bookmarkData(options: .minimalBookmark, includingResourceValuesForKeys: nil, relativeTo: nil)
    }

    private func sortByMostRecent() {
        records.sort { $0.lastPlayedAt > $1.lastPlayedAt }
    }

    private func loadFromDisk() {
        guard let data = try? Data(contentsOf: storageURL),
              let decoded = try? decoder.decode([PlaybackRecord].self, from: data) else {
            records = []
            return
        }
        records = decoded.sorted { $0.lastPlayedAt > $1.lastPlayedAt }
    }

    private func saveToDisk() {
        let dir = storageURL.deletingLastPathComponent()
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        if let data = try? encoder.encode(records) {
            try? data.write(to: storageURL, options: .atomic)
        }
    }
}
