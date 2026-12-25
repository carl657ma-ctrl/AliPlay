import AVFoundation
import Foundation
import MediaPlayer

/// Callbacks wired from lock-screen / headphone / AirPods remote commands to the active playback session.
@MainActor
public struct RemoteCommandHandlers {
    public var onPlay: () -> Void
    public var onPause: () -> Void
    public var onTogglePlayPause: () -> Void
    public var onSkipBackward: (TimeInterval) -> Void
    public var onSkipForward: (TimeInterval) -> Void
    public var onSeek: (TimeInterval) -> Void
    public var onNextTrack: (() -> Void)?
    public var onPreviousTrack: (() -> Void)?
    public var onAudioInterruptionBegan: () -> Void
    public var onAudioInterruptionEndedShouldResume: () -> Void
    public var onOutputRouteDisconnected: () -> Void

    public init(
        onPlay: @escaping () -> Void,
        onPause: @escaping () -> Void,
        onTogglePlayPause: @escaping () -> Void,
        onSkipBackward: @escaping (TimeInterval) -> Void,
        onSkipForward: @escaping (TimeInterval) -> Void,
        onSeek: @escaping (TimeInterval) -> Void,
        onNextTrack: (() -> Void)? = nil,
        onPreviousTrack: (() -> Void)? = nil,
        onAudioInterruptionBegan: @escaping () -> Void,
        onAudioInterruptionEndedShouldResume: @escaping () -> Void,
        onOutputRouteDisconnected: @escaping () -> Void
    ) {
        self.onPlay = onPlay
        self.onPause = onPause
        self.onTogglePlayPause = onTogglePlayPause
        self.onSkipBackward = onSkipBackward
        self.onSkipForward = onSkipForward
        self.onSeek = onSeek
        self.onNextTrack = onNextTrack
        self.onPreviousTrack = onPreviousTrack
        self.onAudioInterruptionBegan = onAudioInterruptionBegan
        self.onAudioInterruptionEndedShouldResume = onAudioInterruptionEndedShouldResume
        self.onOutputRouteDisconnected = onOutputRouteDisconnected
    }
}

/// Manages AVAudioSession playback category, interruptions, route changes,
/// MPNowPlayingInfoCenter metadata, and MPRemoteCommandCenter targets with guaranteed cleanup.
@MainActor
public final class AudioSessionCoordinator {
    private var handlers: RemoteCommandHandlers?
    private var commandTokens: [(MPRemoteCommand, Any)] = []
    private var notificationObservers: [NSObjectProtocol] = []
    private var isActive = false

    public init() {}

    public func activate(handlers: RemoteCommandHandlers) {
        removeCommandsAndObserversOnly()
        self.handlers = handlers

        if !isActive {
            let session = AVAudioSession.sharedInstance()
            do {
                try session.setCategory(.playback, mode: .moviePlayback, options: [.allowAirPlay])
                try session.setActive(true)
                isActive = true
            } catch {
                // Audio session activation failure is non-fatal on simulator; playback continues best-effort.
                isActive = false
            }
        }

        installRemoteCommands()
        installNotifications()
    }

    public func updateNowPlaying(
        title: String,
        currentTime: TimeInterval,
        duration: TimeInterval,
        rate: Double,
        isPlaying: Bool
    ) {
        var info: [String: Any] = [
            MPMediaItemPropertyTitle: title,
            MPNowPlayingInfoPropertyElapsedPlaybackTime: max(0, currentTime),
            MPNowPlayingInfoPropertyPlaybackRate: isPlaying ? rate : 0.0,
            MPNowPlayingInfoPropertyDefaultPlaybackRate: 1.0,
            MPNowPlayingInfoPropertyMediaType: MPNowPlayingInfoMediaType.video.rawValue,
        ]
        if duration > 0, duration.isFinite {
            info[MPMediaItemPropertyPlaybackDuration] = duration
        }
        MPNowPlayingInfoCenter.default().nowPlayingInfo = info
    }

    public func updateTrackNavigationAvailability(hasPrevious: Bool, hasNext: Bool) {
        let center = MPRemoteCommandCenter.shared()
        center.previousTrackCommand.isEnabled = hasPrevious
        center.nextTrackCommand.isEnabled = hasNext
    }

    public func deactivate() {
        removeCommandsAndObserversOnly()
        MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
        handlers = nil

        if isActive {
            try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
            isActive = false
        }
    }

    private func removeCommandsAndObserversOnly() {
        for (command, token) in commandTokens {
            command.removeTarget(token)
        }
        commandTokens.removeAll()

        for observer in notificationObservers {
            NotificationCenter.default.removeObserver(observer)
        }
        notificationObservers.removeAll()
    }

    private nonisolated static func registerTarget(
        on command: MPRemoteCommand,
        handler: @escaping @Sendable (MPRemoteCommandEvent) -> MPRemoteCommandHandlerStatus
    ) -> Any {
        command.addTarget(handler: handler)
    }

    private func installRemoteCommands() {
        let center = MPRemoteCommandCenter.shared()

        center.playCommand.isEnabled = true
        let playToken = Self.registerTarget(on: center.playCommand) { [weak self] _ in
            Task { @MainActor in self?.handlers?.onPlay() }
            return .success
        }
        commandTokens.append((center.playCommand, playToken))

        center.pauseCommand.isEnabled = true
        let pauseToken = Self.registerTarget(on: center.pauseCommand) { [weak self] _ in
            Task { @MainActor in self?.handlers?.onPause() }
            return .success
        }
        commandTokens.append((center.pauseCommand, pauseToken))

        center.togglePlayPauseCommand.isEnabled = true
        let toggleToken = Self.registerTarget(on: center.togglePlayPauseCommand) { [weak self] _ in
            Task { @MainActor in self?.handlers?.onTogglePlayPause() }
            return .success
        }
        commandTokens.append((center.togglePlayPauseCommand, toggleToken))

        center.skipBackwardCommand.isEnabled = true
        center.skipBackwardCommand.preferredIntervals = [10]
        let backToken = Self.registerTarget(on: center.skipBackwardCommand) { [weak self] event in
            let interval = (event as? MPSkipIntervalCommandEvent)?.interval ?? 10
            Task { @MainActor in self?.handlers?.onSkipBackward(interval) }
            return .success
        }
        commandTokens.append((center.skipBackwardCommand, backToken))

        center.skipForwardCommand.isEnabled = true
        center.skipForwardCommand.preferredIntervals = [10]
        let forwardToken = Self.registerTarget(on: center.skipForwardCommand) { [weak self] event in
            let interval = (event as? MPSkipIntervalCommandEvent)?.interval ?? 10
            Task { @MainActor in self?.handlers?.onSkipForward(interval) }
            return .success
        }
        commandTokens.append((center.skipForwardCommand, forwardToken))

        center.changePlaybackPositionCommand.isEnabled = true
        let seekToken = Self.registerTarget(on: center.changePlaybackPositionCommand) { [weak self] event in
            guard let positionEvent = event as? MPChangePlaybackPositionCommandEvent else {
                return .commandFailed
            }
            let target = positionEvent.positionTime
            Task { @MainActor in self?.handlers?.onSeek(target) }
            return .success
        }
        commandTokens.append((center.changePlaybackPositionCommand, seekToken))

        let hasPrev = handlers?.onPreviousTrack != nil
        let hasNext = handlers?.onNextTrack != nil
        center.previousTrackCommand.isEnabled = hasPrev
        let prevToken = Self.registerTarget(on: center.previousTrackCommand) { [weak self] _ in
            Task { @MainActor in self?.handlers?.onPreviousTrack?() }
            return .success
        }
        commandTokens.append((center.previousTrackCommand, prevToken))

        center.nextTrackCommand.isEnabled = hasNext
        let nextToken = Self.registerTarget(on: center.nextTrackCommand) { [weak self] _ in
            Task { @MainActor in self?.handlers?.onNextTrack?() }
            return .success
        }
        commandTokens.append((center.nextTrackCommand, nextToken))
    }

    private func installNotifications() {
        let nc = NotificationCenter.default

        let interruptionObserver = nc.addObserver(
            forName: AVAudioSession.interruptionNotification,
            object: AVAudioSession.sharedInstance(),
            queue: .main
        ) { [weak self] notification in
            guard let userInfo = notification.userInfo,
                  let typeValue = userInfo[AVAudioSessionInterruptionTypeKey] as? UInt,
                  let type = AVAudioSession.InterruptionType(rawValue: typeValue) else {
                return
            }
            let optionsValue = userInfo[AVAudioSessionInterruptionOptionKey] as? UInt ?? 0
            let options = AVAudioSession.InterruptionOptions(rawValue: optionsValue)
            Task { @MainActor in
                switch type {
                case .began:
                    self?.handlers?.onAudioInterruptionBegan()
                case .ended:
                    if options.contains(.shouldResume) {
                        self?.handlers?.onAudioInterruptionEndedShouldResume()
                    }
                @unknown default:
                    break
                }
            }
        }
        notificationObservers.append(interruptionObserver)

        let routeObserver = nc.addObserver(
            forName: AVAudioSession.routeChangeNotification,
            object: AVAudioSession.sharedInstance(),
            queue: .main
        ) { [weak self] notification in
            guard let userInfo = notification.userInfo,
                  let reasonValue = userInfo[AVAudioSessionRouteChangeReasonKey] as? UInt,
                  let reason = AVAudioSession.RouteChangeReason(rawValue: reasonValue) else {
                return
            }
            if reason == .oldDeviceUnavailable {
                Task { @MainActor in
                    self?.handlers?.onOutputRouteDisconnected()
                }
            }
        }
        notificationObservers.append(routeObserver)
    }
}
