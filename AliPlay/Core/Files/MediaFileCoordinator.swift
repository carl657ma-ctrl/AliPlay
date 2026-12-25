import Foundation

/// Human-readable errors surfaced cleanly in the player error overlay with Retry support.
public enum MediaLoadError: LocalizedError, Equatable, Sendable {
    case fileNotFound
    case emptyFile
    case unsupportedFormat
    case permissionDenied
    case iCloudDownloadFailed(String)
    case corruptOrUnplayable(String)
    case engineUnavailable(String)

    public var errorDescription: String? {
        switch self {
        case .fileNotFound:
            String(localized: "error.fileNotFound")
        case .emptyFile:
            String(localized: "error.emptyFile")
        case .unsupportedFormat:
            String(localized: "error.unsupportedFileFormat")
        case .permissionDenied:
            String(localized: "error.permissionDenied")
        case let .iCloudDownloadFailed(reason):
            String(localized: "error.iCloudDownloadFailed \(reason)")
        case let .corruptOrUnplayable(reason):
            reason.isEmpty ? String(localized: "error.corruptFile") : reason
        case let .engineUnavailable(reason):
            reason
        }
    }
}

/// Verified local file handle ready for in-place playback without copying.
public struct PreparedMediaFile: Sendable {
    public let url: URL
    public let lease: SecurityScopedResourceLease
    public let displayTitle: String
    public let fileSizeBytes: Int64
    public let modificationDate: Date?
    public let isSecurityScoped: Bool
}

/// Coordinates in-place access to local and iCloud Drive files via NSFileCoordinator
/// and SecurityScopedResourceLease. Never copies video files into the app container.
public enum MediaFileCoordinator {
    /// Prepares a file URL for direct in-place playback, initiating iCloud download if evicted.
    public static func prepareForPlayback(
        url: URL,
        onICloudProgress: @escaping @Sendable (Double?) -> Void
    ) async throws -> PreparedMediaFile {
        let lease = SecurityScopedResourceLease(url: url)

        do {
            // Handle iCloud Drive items that are not yet downloaded locally.
            try await ensureDownloadedIfUbiquitous(url: url, onProgress: onICloudProgress)

            // Coordinate read access in place without copying the file.
            let metadata = try await readCoordinatedMetadata(url: url)
            guard metadata.exists else {
                lease.release()
                throw MediaLoadError.fileNotFound
            }
            guard metadata.isReadable else {
                lease.release()
                throw MediaLoadError.permissionDenied
            }
            guard metadata.fileSizeBytes > 0 else {
                lease.release()
                throw MediaLoadError.emptyFile
            }

            let rawName = url.deletingPathExtension().lastPathComponent
            let title = rawName.isEmpty ? url.lastPathComponent : rawName

            return PreparedMediaFile(
                url: url,
                lease: lease,
                displayTitle: title,
                fileSizeBytes: metadata.fileSizeBytes,
                modificationDate: metadata.modificationDate,
                isSecurityScoped: lease.hasSecurityScope
            )
        } catch {
            lease.release()
            throw error
        }
    }

    private struct FileMetadata: Sendable {
        let exists: Bool
        let isReadable: Bool
        let fileSizeBytes: Int64
        let modificationDate: Date?
    }

    private static func readCoordinatedMetadata(url: URL) async throws -> FileMetadata {
        try await Task.detached(priority: .userInitiated) {
            var coordinatorError: NSError?
            var result = FileMetadata(exists: false, isReadable: false, fileSizeBytes: 0, modificationDate: nil)
            let coordinator = NSFileCoordinator(filePresenter: nil)
            coordinator.coordinate(readingItemAt: url, options: .withoutChanges, error: &coordinatorError) { coordinatedURL in
                let fm = FileManager.default
                let exists = fm.fileExists(atPath: coordinatedURL.path)
                let readable = fm.isReadableFile(atPath: coordinatedURL.path)
                let values = try? coordinatedURL.resourceValues(forKeys: [.fileSizeKey, .contentModificationDateKey])
                let size = Int64(values?.fileSize ?? 0)
                result = FileMetadata(
                    exists: exists,
                    isReadable: readable,
                    fileSizeBytes: size,
                    modificationDate: values?.contentModificationDate
                )
            }
            if let coordinatorError {
                throw MediaLoadError.iCloudDownloadFailed(coordinatorError.localizedDescription)
            }
            return result
        }.value
    }

    private static func ensureDownloadedIfUbiquitous(
        url: URL,
        onProgress: @escaping @Sendable (Double?) -> Void
    ) async throws {
        let keys: Set<URLResourceKey> = [
            .isUbiquitousItemKey,
            .ubiquitousItemDownloadingStatusKey,
            .ubiquitousItemIsDownloadingKey,
            .ubiquitousItemDownloadingErrorKey,
        ]
        guard let values = try? url.resourceValues(forKeys: keys),
              values.isUbiquitousItem == true else {
            return
        }

        if values.ubiquitousItemDownloadingStatus == .current || values.ubiquitousItemDownloadingStatus == .downloaded {
            return
        }

        onProgress(nil)
        do {
            try FileManager.default.startDownloadingUbiquitousItem(at: url)
        } catch {
            throw MediaLoadError.iCloudDownloadFailed(error.localizedDescription)
        }

        // Poll status cleanly with cancellation support until iCloud delivers the file or reports an error.
        let maxAttempts = 240 // up to 120 seconds before timing out gracefully
        for _ in 0..<maxAttempts {
            try Task.checkCancellation()
            try await Task.sleep(for: .milliseconds(500))
            let current = try? url.resourceValues(forKeys: keys)
            if let downloadError = current?.ubiquitousItemDownloadingError {
                throw MediaLoadError.iCloudDownloadFailed(downloadError.localizedDescription)
            }
            if current?.ubiquitousItemDownloadingStatus == .current
                || current?.ubiquitousItemDownloadingStatus == .downloaded {
                onProgress(1.0)
                return
            }
            onProgress(nil)
        }

        throw MediaLoadError.iCloudDownloadFailed(String(localized: "error.iCloudTimeout"))
    }
}
