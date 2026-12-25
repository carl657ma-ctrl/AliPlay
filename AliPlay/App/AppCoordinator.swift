import Foundation
import Observation

/// Top-level navigation, cold/warm Files URL intake, and active playback session coordinator.
@MainActor
@Observable
public final class AppCoordinator {
    public let settings: AppSettings
    public let persistence: PlaybackPersistenceStore

    public private(set) var activeSession: PlaybackSessionController?
    public var isPresentingSettings = false
    public var isPresentingDefaultGuide = false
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
            if activeSession != nil {
                // Stage 3 attaches live external subtitle loading on active playback sessions.
                lastErrorMessage = String(localized: "error.externalSubRequiresMPV")
            } else {
                lastErrorMessage = String(localized: "error.subtitleNeedsVideo")
            }
            return
        }

        // Reuse existing session instance when warm-launching a new file to prevent duplicate players.
        if let existing = activeSession {
            existing.open(url: url, startOver: startOver)
        } else {
            let session = PlaybackSessionController(settings: settings, persistence: persistence)
            activeSession = session
            session.open(url: url, startOver: startOver)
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

    public func closePlayer() {
        activeSession?.close()
        activeSession = nil
    }

    public func clearHistoryAndCaches() {
        persistence.clearAll()
        URLCache.shared.removeAllCachedResponses()
    }
}
