import Foundation
import Observation

/// Top-level navigation, cold/warm Files URL intake, folder/multi-file playlists, and active playback session coordinator.
@MainActor
@Observable
public final class AppCoordinator {
    public let settings: AppSettings
    public let persistence: PlaybackPersistenceStore

    public private(set) var activeSession: PlaybackSessionController?
    public var isPresentingSettings = false
    public var isPresentingDefaultGuide = false
    public var shouldPresentVideoPickerFromIntent = false
    public var lastErrorMessage: String?

    public init(settings: AppSettings, persistence: PlaybackPersistenceStore) {
        self.settings = settings
        self.persistence = persistence
    }

    /// Handles cold or warm launch URLs from iOS Files ("Open With" / "Always Open With"),
    /// Share sheet, or the in-app picker without flashing the home screen, duplicating players, or copying files.
    public func openVideoURL(_ url: URL, startOver: Bool = false) {
        lastErrorMessage = nil

        if MediaFormatRegistry.isSupportedSubtitle(url: url) {
            if let existing = activeSession {
                existing.attachExternalSubtitle(url: url)
            } else {
                lastErrorMessage = String(localized: "error.subtitleNeedsVideo")
            }
            return
        }

        let probeLease = SecurityScopedResourceLease(url: url)
        let isDir = (try? url.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) ?? url.hasDirectoryPath
        probeLease.release()

        if isDir {
            openFolder(url: url)
            return
        }

        openPlaylist(BuiltPlaylist(items: [url], containerLeases: []), startOver: startOver)
    }

    /// Opens one file, multiple files, or a folder selected via the in-app picker, sorting playlists naturally.
    public func openSelection(urls: [URL]) {
        lastErrorMessage = nil
        do {
            let built = try FolderPlaylistBuilder.buildFromSelection(urls: urls)
            openPlaylist(built, startOver: false)
        } catch {
            lastErrorMessage = error.localizedDescription
        }
    }

    /// Opens all supported videos inside a selected folder as a naturally sorted playlist.
    public func openFolder(url: URL) {
        lastErrorMessage = nil
        do {
            let built = try FolderPlaylistBuilder.buildFromFolder(url: url)
            openPlaylist(built, startOver: false)
        } catch {
            lastErrorMessage = error.localizedDescription
        }
    }

    /// Reopens a saved Recent record using its security-scoped bookmark (refreshing stale bookmarks cleanly).
    public func openRecord(_ record: PlaybackRecord, startOver: Bool = false) {
        guard let url = persistence.resolveBookmark(for: record) else {
            lastErrorMessage = String(localized: "error.recentFileMissing")
            return
        }
        openVideoURL(url, startOver: startOver)
    }

    public func removeRecord(_ record: PlaybackRecord) {
        persistence.removeRecord(id: record.id)
        let recordID = record.id
        Task {
            await ThumbnailCache.shared.removeThumbnail(for: recordID)
        }
    }

    public func closePlayer() {
        activeSession?.close()
        activeSession = nil
    }

    public func clearHistoryAndCaches() {
        persistence.clearAll()
        URLCache.shared.removeAllCachedResponses()
        Task {
            await ThumbnailCache.shared.clearAll()
        }
    }

    public func handleIntentAction(_ action: AliPlayIntentAction) {
        switch action {
        case .openVideoPicker:
            if activeSession != nil {
                closePlayer()
            }
            shouldPresentVideoPickerFromIntent = true
        case .continueWatching:
            if let nextRecord = persistence.records.first(where: { !$0.isWatched })
                ?? persistence.records.first {
                openRecord(nextRecord)
            } else {
                if activeSession != nil {
                    closePlayer()
                }
                shouldPresentVideoPickerFromIntent = true
            }
        }
    }

    private func openPlaylist(_ built: BuiltPlaylist, startOver: Bool) {
        // Reuse existing session instance when warm-launching a new file/folder to prevent duplicate players.
        if let existing = activeSession {
            existing.openPlaylist(built, startIndex: 0, startOver: startOver)
        } else {
            let session = PlaybackSessionController(settings: settings, persistence: persistence)
            activeSession = session
            session.openPlaylist(built, startIndex: 0, startOver: startOver)
        }
    }
}
