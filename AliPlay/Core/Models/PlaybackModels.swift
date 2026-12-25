import Foundation

/// Active playback backend behind the shared `PlayerEngine` abstraction.
public enum EngineKind: String, Codable, Sendable, CaseIterable {
    case avFoundation
    case mpv

    public var displayName: String {
        switch self {
        case .avFoundation: "AVFoundation"
        case .mpv: "libmpv"
        }
    }
}

/// Verified HDR transfer characteristic reported only when confirmed by the media track and engine.
public enum VerifiedHDRFormat: String, Codable, Sendable, Equatable {
    case sdr
    case hdr10
    case hlg
    case hdr10Plus
    case dolbyVision

    public var badgeText: String? {
        switch self {
        case .sdr: nil
        case .hdr10: "HDR10"
        case .hlg: "HLG"
        case .hdr10Plus: "HDR10+"
        case .dolbyVision: "Dolby Vision"
        }
    }
}

/// Supported video framing modes in the player HUD.
public enum AspectMode: String, Codable, Sendable, CaseIterable, Identifiable {
    case fit
    case fill
    case cropZoom

    public var id: String { rawValue }
}

/// Playlist and single-item repeat behavior.
public enum LoopMode: String, Codable, Sendable, CaseIterable, Identifiable {
    case off
    case one
    case all

    public var id: String { rawValue }
}

/// Discrete subtitle sizes configurable in Settings and the player Track Sheet.
public enum SubtitleSize: String, Codable, Sendable, CaseIterable, Identifiable {
    case small
    case medium
    case large

    public var id: String { rawValue }

    public var scaleFactor: Double {
        switch self {
        case .small: 0.82
        case .medium: 1.0
        case .large: 1.28
        }
    }
}

/// Standard playback rates exposed in Settings and the player HUD / Track Sheet.
public enum PlaybackSpeed: Double, Codable, Sendable, CaseIterable, Identifiable {
    case quarter = 0.25
    case half = 0.5
    case threeQuarters = 0.75
    case normal = 1.0
    case oneAndQuarter = 1.25
    case oneAndHalf = 1.5
    case double = 2.0
    case triple = 3.0

    public var id: Double { rawValue }

    public var formattedLabel: String {
        if rawValue == floor(rawValue) {
            return String(format: "%.1f×", rawValue)
        }
        return String(format: "%g×", rawValue)
    }
}

/// Audio track metadata exposed by either playback engine.
public struct AudioTrack: Identifiable, Hashable, Sendable {
    public let id: String
    public let index: Int
    public let title: String?
    public let languageCode: String?
    public let codec: String?
    public let channelLayout: String?
    public let isDefault: Bool

    public init(
        id: String,
        index: Int,
        title: String? = nil,
        languageCode: String? = nil,
        codec: String? = nil,
        channelLayout: String? = nil,
        isDefault: Bool = false
    ) {
        self.id = id
        self.index = index
        self.title = title
        self.languageCode = languageCode
        self.codec = codec
        self.channelLayout = channelLayout
        self.isDefault = isDefault
    }
}

/// Subtitle track metadata (embedded or external sidecar).
public struct SubtitleTrack: Identifiable, Hashable, Sendable {
    public let id: String
    public let index: Int
    public let title: String?
    public let languageCode: String?
    public let codec: String?
    public let isExternal: Bool
    public let isForced: Bool
    public let isDefault: Bool
    public let externalURL: URL?

    public init(
        id: String,
        index: Int,
        title: String? = nil,
        languageCode: String? = nil,
        codec: String? = nil,
        isExternal: Bool = false,
        isForced: Bool = false,
        isDefault: Bool = false,
        externalURL: URL? = nil
    ) {
        self.id = id
        self.index = index
        self.title = title
        self.languageCode = languageCode
        self.codec = codec
        self.isExternal = isExternal
        self.isForced = isForced
        self.isDefault = isDefault
        self.externalURL = externalURL
    }
}

/// Chapter marker inside a media container.
public struct MediaChapter: Identifiable, Hashable, Sendable {
    public let id: String
    public let title: String
    public let startTime: TimeInterval
    public let endTime: TimeInterval?

    public init(id: String, title: String, startTime: TimeInterval, endTime: TimeInterval? = nil) {
        self.id = id
        self.title = title
        self.startTime = startTime
        self.endTime = endTime
    }
}

/// Playback lifecycle states shared across all engines.
public enum PlaybackState: Equatable, Sendable {
    case idle
    case downloadingFromICloud(progress: Double?)
    case loading
    case ready
    case playing
    case paused
    case buffering
    case ended
    case failed(String)
}

/// Engine capabilities truthfully declared by the active backend so unsupported controls stay hidden.
public struct EngineCapabilities: Equatable, Sendable {
    public let supportsPictureInPicture: Bool
    public let supportsAirPlay: Bool
    public let supportsFrameStep: Bool
    public let supportsSubtitleDelay: Bool
    public let supportsSubtitleStyling: Bool

    public init(
        supportsPictureInPicture: Bool,
        supportsAirPlay: Bool,
        supportsFrameStep: Bool,
        supportsSubtitleDelay: Bool,
        supportsSubtitleStyling: Bool
    ) {
        self.supportsPictureInPicture = supportsPictureInPicture
        self.supportsAirPlay = supportsAirPlay
        self.supportsFrameStep = supportsFrameStep
        self.supportsSubtitleDelay = supportsSubtitleDelay
        self.supportsSubtitleStyling = supportsSubtitleStyling
    }
}
