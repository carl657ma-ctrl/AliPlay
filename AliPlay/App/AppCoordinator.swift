import Foundation
import Observation
import UniformTypeIdentifiers

/// Verified metadata snapshot for a file opened in place from iOS Files or the document picker.
public struct OpenedMediaInspection: Identifiable, Sendable {
    public let id = UUID()
    public let url: URL
    public let fileName: String
    public let fileExtension: String
    public let fileSizeBytes: Int64?
    public let contentTypeDescription: String
    public let preferredEngine: EngineKind
    public let openedInPlace: Bool
}

/// Top-level navigation and external URL routing coordinator.
@MainActor
@Observable
public final class AppCoordinator {
    public var activeInspection: OpenedMediaInspection?
    public var activeLease: SecurityScopedResourceLease?
    public var isPresentingSettings = false
    public var isPresentingDefaultGuide = false
    public var lastErrorMessage: String?

    public init() {}

    /// Handles a cold or warm URL delivered from iOS Files ("Open With" / "Always Open With")
    /// or the in-app document picker without copying the media file.
    public func handleIncomingURL(_ url: URL) {
        releaseActiveLease()
        lastErrorMessage = nil

        let lease = SecurityScopedResourceLease(url: url)
        activeLease = lease

        let ext = url.pathExtension.lowercased()
        guard MediaFormatRegistry.isSupportedVideo(url: url) || MediaFormatRegistry.isSupportedSubtitle(url: url) else {
            releaseActiveLease()
            lastErrorMessage = String(localized: "error.unsupportedFileFormat")
            return
        }

        let values = try? url.resourceValues(forKeys: [.fileSizeKey, .contentTypeKey, .localizedNameKey])
        let size = values?.fileSize.map { Int64($0) }
        let contentType = values?.contentType ?? UTType(filenameExtension: ext)
        let typeDescription = contentType?.localizedDescription ?? ext.uppercased()
        let engine: EngineKind = MediaFormatRegistry.avFoundationCandidateExtensions.contains(ext) ? .avFoundation : .mpv
        let insideAppInbox = url.path.contains("/Documents/Inbox/")

        activeInspection = OpenedMediaInspection(
            url: url,
            fileName: url.deletingPathExtension().lastPathComponent,
            fileExtension: ext.uppercased(),
            fileSizeBytes: size,
            contentTypeDescription: typeDescription,
            preferredEngine: engine,
            openedInPlace: !insideAppInbox
        )
    }

    public func dismissInspection() {
        activeInspection = nil
        releaseActiveLease()
    }

    public func clearHistoryAndCaches() {
        // Stage 4 attaches RecentsStore & ThumbnailCache cleanup here; clear any stale URLCache now.
        URLCache.shared.removeAllCachedResponses()
    }

    private func releaseActiveLease() {
        activeLease?.release()
        activeLease = nil
    }
}
