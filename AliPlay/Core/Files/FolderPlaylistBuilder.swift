import Foundation

/// Errors surfaced cleanly when building a playlist from selected files or folders.
public enum FolderPlaylistError: LocalizedError, Equatable, Sendable {
    case noSupportedVideos
    case unreadableFolder

    public var errorDescription: String? {
        switch self {
        case .noSupportedVideos:
            String(localized: "error.emptyFolder")
        case .unreadableFolder:
            String(localized: "error.unreadableFolder")
        }
    }
}

/// Naturally sorted playlist of in-place video URLs along with their parent/selection security-scoped leases.
public struct BuiltPlaylist: Sendable {
    public let items: [URL]
    public let containerLeases: [SecurityScopedResourceLease]

    public init(items: [URL], containerLeases: [SecurityScopedResourceLease] = []) {
        self.items = items
        self.containerLeases = containerLeases
    }

    public func releaseLeases() {
        for lease in containerLeases {
            lease.release()
        }
    }
}

/// Builds naturally sorted playlists from a single video, multi-file picker selection, or an entire folder
/// without copying any media into the app container.
public enum FolderPlaylistBuilder {
    /// Sorts URLs naturally by filename so "Episode 2.mkv" precedes "Episode 10.mkv".
    public static func sortNaturally(_ urls: [URL]) -> [URL] {
        urls.sorted(by: MediaFormatRegistry.naturalSortComparator)
    }

    /// Enumerates direct supported video files inside a folder while keeping a security-scoped lease on the folder.
    public static func buildFromFolder(url folderURL: URL) throws -> BuiltPlaylist {
        let folderLease = SecurityScopedResourceLease(url: folderURL)
        do {
            let resourceKeys: Set<URLResourceKey> = [.isDirectoryKey, .isRegularFileKey, .isHiddenKey]
            let children = try FileManager.default.contentsOfDirectory(
                at: folderURL,
                includingPropertiesForKeys: Array(resourceKeys),
                options: [.skipsHiddenFiles]
            )

            let videos = children.filter { child in
                let values = try? child.resourceValues(forKeys: resourceKeys)
                if values?.isDirectory == true { return false }
                return MediaFormatRegistry.isSupportedVideo(url: child)
            }

            let sorted = sortNaturally(videos)
            guard !sorted.isEmpty else {
                folderLease.release()
                throw FolderPlaylistError.noSupportedVideos
            }

            return BuiltPlaylist(items: sorted, containerLeases: [folderLease])
        } catch let error as FolderPlaylistError {
            folderLease.release()
            throw error
        } catch {
            folderLease.release()
            throw FolderPlaylistError.unreadableFolder
        }
    }

    /// Builds a playlist from one or more user-selected URLs (single video, multiple videos, or a folder).
    public static func buildFromSelection(urls: [URL]) throws -> BuiltPlaylist {
        guard !urls.isEmpty else {
            throw FolderPlaylistError.noSupportedVideos
        }

        if urls.count == 1, let first = urls.first {
            let probeLease = SecurityScopedResourceLease(url: first)
            let isDir = (try? first.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) ?? first.hasDirectoryPath
            probeLease.release()

            if isDir {
                return try buildFromFolder(url: first)
            }
            return BuiltPlaylist(items: [first], containerLeases: [])
        }

        var collectedVideos: [URL] = []
        var leases: [SecurityScopedResourceLease] = []

        for url in urls {
            let lease = SecurityScopedResourceLease(url: url)
            let isDir = (try? url.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) ?? url.hasDirectoryPath
            if isDir {
                lease.release()
                if let nested = try? buildFromFolder(url: url) {
                    collectedVideos.append(contentsOf: nested.items)
                    leases.append(contentsOf: nested.containerLeases)
                }
            } else if MediaFormatRegistry.isSupportedVideo(url: url) {
                collectedVideos.append(url)
                leases.append(lease)
            } else {
                lease.release()
            }
        }

        let sorted = sortNaturally(collectedVideos)
        guard !sorted.isEmpty else {
            for lease in leases { lease.release() }
            throw FolderPlaylistError.noSupportedVideos
        }

        return BuiltPlaylist(items: sorted, containerLeases: leases)
    }
}
