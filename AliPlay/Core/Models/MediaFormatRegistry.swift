import Foundation
import UniformTypeIdentifiers

/// Authoritative registry of all video and subtitle formats supported by AliPlay.
public enum MediaFormatRegistry: Sendable {
    /// All 21 required video extensions plus companion legacy variants registered for Open With / Always Open With.
    public static let videoExtensions: [String] = [
        "mp4", "m4v", "mov", "3gp", "3g2",
        "mkv", "webm", "avi", "ts", "m2ts", "mts",
        "wmv", "flv", "rmvb", "rm", "ogv", "divx",
        "vob", "mpg", "mpeg", "mxf", "wtv", "iso",
    ]

    /// The core 21 video extensions explicitly required in Files > Get Info > Always Open With.
    public static let requiredVideoExtensions: [String] = [
        "mkv", "webm", "avi", "ts", "m2ts", "mts",
        "wmv", "flv", "rmvb", "ogv", "divx", "vob",
        "mpg", "mpeg", "mxf", "wtv", "iso", "mp4",
        "m4v", "mov", "3gp",
    ]

    /// All supported external subtitle extensions.
    public static let subtitleExtensions: [String] = [
        "srt", "ass", "ssa", "vtt", "sub", "sup", "idx",
    ]

    /// Extensions that AVFoundation can often play natively (final selection still probes container/codecs).
    public static let avFoundationCandidateExtensions: Set<String> = [
        "mp4", "m4v", "mov", "3gp", "3g2",
    ]

    /// Uniform Type Identifiers accepted by the system file picker for videos.
    public static var supportedVideoContentTypes: [UTType] {
        var types: [UTType] = [
            .movie,
            .video,
            .audiovisualContent,
            .mpeg4Movie,
            .appleProtectedMPEG4Video,
            .quickTimeMovie,
            .avi,
            .mpeg,
            .mpeg2TransportStream,
        ]
        let customIdentifiers = [
            "com.apple.m4v-video",
            "public.3gpp",
            "public.3gpp2",
            "public.iso-image",
            "org.matroska.mkv",
            "org.webmproject.webm",
            "org.mpeg.m2ts",
            "org.mpeg.mts",
            "com.microsoft.windows-media-wmv",
            "com.adobe.flash.video",
            "com.real.realmedia-vbr",
            "org.xiph.ogv",
            "com.divx.divx",
            "org.dvdforum.vob",
            "org.smpte.mxf",
            "com.microsoft.wtv",
        ]
        for identifier in customIdentifiers {
            if let utType = UTType(identifier), !types.contains(utType) {
                types.append(utType)
            }
        }
        return types
    }

    /// Uniform Type Identifiers accepted when manually importing external subtitles.
    public static var supportedSubtitleContentTypes: [UTType] {
        var types: [UTType] = [.plainText]
        let identifiers = [
            "public.subrip",
            "org.matroska.ass",
            "org.matroska.ssa",
            "org.w3.webvtt",
            "com.ali.aliplay.sub",
            "com.ali.aliplay.pgs-sup",
            "com.ali.aliplay.vobsub-idx",
        ]
        for identifier in identifiers {
            if let utType = UTType(identifier), !types.contains(utType) {
                types.append(utType)
            }
        }
        return types
    }

    public static func isSupportedVideo(url: URL) -> Bool {
        let ext = url.pathExtension.lowercased()
        if videoExtensions.contains(ext) {
            return true
        }
        if let type = UTType(filenameExtension: ext) {
            return type.conforms(to: .movie) || type.conforms(to: .video)
        }
        return false
    }

    public static func isSupportedSubtitle(url: URL) -> Bool {
        subtitleExtensions.contains(url.pathExtension.lowercased())
    }

    /// Natural filename ordering used for folder playlists (e.g. Ep 2 before Ep 10).
    public static func naturalSortComparator(_ lhs: URL, _ rhs: URL) -> Bool {
        lhs.lastPathComponent.localizedStandardCompare(rhs.lastPathComponent) == .orderedAscending
    }
}
