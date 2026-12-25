import Foundation
import Observation

/// Persistent user preferences backing the 6-item Settings screen and first-run tip.
@MainActor
@Observable
public final class AppSettings {
    private enum Keys {
        static let resumePlayback = "aliplay.settings.resumePlayback"
        static let autoplayNext = "aliplay.settings.autoplayNext"
        static let backgroundAudio = "aliplay.settings.backgroundAudio"
        static let defaultSpeed = "aliplay.settings.defaultSpeed"
        static let subtitleSize = "aliplay.settings.subtitleSize"
        static let dismissedDefaultPlayerTip = "aliplay.ui.dismissedDefaultPlayerTip"
    }

    private let defaults: UserDefaults

    public var resumePlayback: Bool {
        didSet { defaults.set(resumePlayback, forKey: Keys.resumePlayback) }
    }

    public var autoplayNext: Bool {
        didSet { defaults.set(autoplayNext, forKey: Keys.autoplayNext) }
    }

    public var backgroundAudio: Bool {
        didSet { defaults.set(backgroundAudio, forKey: Keys.backgroundAudio) }
    }

    public var defaultPlaybackSpeed: PlaybackSpeed {
        didSet { defaults.set(defaultPlaybackSpeed.rawValue, forKey: Keys.defaultSpeed) }
    }

    public var subtitleSize: SubtitleSize {
        didSet { defaults.set(subtitleSize.rawValue, forKey: Keys.subtitleSize) }
    }

    public var hasDismissedDefaultPlayerTip: Bool {
        didSet { defaults.set(hasDismissedDefaultPlayerTip, forKey: Keys.dismissedDefaultPlayerTip) }
    }

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        self.resumePlayback = defaults.object(forKey: Keys.resumePlayback) as? Bool ?? true
        self.autoplayNext = defaults.object(forKey: Keys.autoplayNext) as? Bool ?? true
        self.backgroundAudio = defaults.object(forKey: Keys.backgroundAudio) as? Bool ?? true
        if let rawSpeed = defaults.object(forKey: Keys.defaultSpeed) as? Double,
           let speed = PlaybackSpeed(rawValue: rawSpeed) {
            self.defaultPlaybackSpeed = speed
        } else {
            self.defaultPlaybackSpeed = .normal
        }
        if let rawSize = defaults.string(forKey: Keys.subtitleSize),
           let size = SubtitleSize(rawValue: rawSize) {
            self.subtitleSize = size
        } else {
            self.subtitleSize = .medium
        }
        self.hasDismissedDefaultPlayerTip = defaults.bool(forKey: Keys.dismissedDefaultPlayerTip)
    }

    public func dismissDefaultPlayerTip() {
        hasDismissedDefaultPlayerTip = true
    }
}
