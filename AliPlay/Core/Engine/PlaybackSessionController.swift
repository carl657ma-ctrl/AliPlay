import Foundation
import Observation
import UIKit

/// Single observable playback session controller driving the shared Player UI,
/// engine lifecycle, resume persistence, HUD auto-hide, background audio, and PiP state.
@MainActor
@Observable
public final class PlaybackSessionController {
    public let settings: AppSettings
    public let persistence: PlaybackPersistenceStore

    public private(set) var activeURL: URL?
    public private(set) var displayTitle: String = ""
    public private(set) var fileSizeBytes: Int64 = 0
    public private(set) var engineKind: EngineKind = .avFoundation
    public private(set) var capabilities: EngineCapabilities = EngineCapabilities(
        supportsPictureInPicture: false,
        supportsAirPlay: false,
        supportsFrameStep: false,
        supportsSubtitleDelay: false,
        supportsSubtitleStyling: false
    )

    public private(set) var state: PlaybackState = .idle
    public private(set) var currentTime: TimeInterval = 0
    public private(set) var duration: TimeInterval = 0
    public private(set) var playbackSpeed: PlaybackSpeed = .normal
    public var aspectMode: AspectMode = .fit {
        didSet { activeEngine?.aspectMode = aspectMode }
    }
    public var loopMode: LoopMode = .off

    public private(set) var audioTracks: [AudioTrack] = []
    public private(set) var selectedAudioTrackID: String?
    public private(set) var subtitleTracks: [SubtitleTrack] = []
    public private(set) var selectedSubtitleTrackID: String?
    public private(set) var chapters: [MediaChapter] = []

    public var subtitleDelay: TimeInterval = 0 {
        didSet {
            activeEngine?.subtitleDelay = subtitleDelay
            persistCurrentState(captureBookmark: false)
        }
    }
    public var subtitleSize: SubtitleSize = .medium {
        didSet {
            activeEngine?.subtitleSize = subtitleSize
            persistCurrentState(captureBookmark: false)
        }
    }
    public var subtitleBackgroundEnabled: Bool = true {
        didSet {
            activeEngine?.subtitleBackgroundEnabled = subtitleBackgroundEnabled
            persistCurrentState(captureBookmark: false)
        }
    }

    public private(set) var verifiedResolution: String?
    public private(set) var verifiedHDR: VerifiedHDRFormat = .sdr
    public private(set) var videoCodecSummary: String?
    public private(set) var isAudioOnly: Bool = false

    public var isHUDVisible: Bool = true
    public var isScrubbing: Bool = false
    public var isTrackSheetPresented: Bool = false {
        didSet {
            if isTrackSheetPresented {
                cancelAutoHide()
            } else {
                scheduleAutoHideIfPlaying()
            }
        }
    }

    public var isPictureInPicturePossible: Bool = false
    public var isPictureInPictureActive: Bool = false
    public var isInBackgroundWithoutPiP: Bool = false
    public var pipToggleRequestID: UUID?

    public private(set) var avFoundationEngine: AVFoundationPlayerEngine?

    private var activeEngine: (any PlayerEngine)?
    private var preparedFile: PreparedMediaFile?
    private let audioCoordinator = AudioSessionCoordinator()
    private var loadTask: Task<Void, Never>?
    private var autoHideTask: Task<Void, Never>?
    private var lifecycleObservers: [NSObjectProtocol] = []
    private var wasPlayingBeforeInterruption = false
    private var lastPersistTimestamp: Date = .distantPast
    private var isClosed = false

    public init(settings: AppSettings, persistence: PlaybackPersistenceStore) {
        self.settings = settings
        self.persistence = persistence
        self.playbackSpeed = settings.defaultPlaybackSpeed
        self.subtitleSize = settings.subtitleSize
        installAppLifecycleObservers()
    }

    public func open(url: URL, startOver: Bool = false) {
        loadTask?.cancel()
        teardownActivePlayback(persistProgress: activeURL != nil)
        isClosed = false

        activeURL = url
        displayTitle = url.deletingPathExtension().lastPathComponent
        state = .loading
        isHUDVisible = true

        loadTask = Task { [weak self] in
            guard let self else { return }
            await self.performLoad(url: url, startOver: startOver)
        }
    }

    public func retry() {
        guard let url = activeURL else { return }
        open(url: url, startOver: false)
    }

    public func startOver() {
        Task { [weak self] in
            guard let self else { return }
            await self.seek(to: 0, accurate: true)
            self.play()
        }
    }

    public func togglePlayPause() {
        switch state {
        case .playing, .buffering:
            pause()
        case .ended:
            startOver()
        default:
            play()
        }
    }

    public func play() {
        activeEngine?.play()
        syncNowPlaying()
        scheduleAutoHideIfPlaying()
    }

    public func pause() {
        activeEngine?.pause()
        persistCurrentState(captureBookmark: false)
        syncNowPlaying()
        cancelAutoHide()
        isHUDVisible = true
    }

    public func skip(by delta: TimeInterval) {
        let target = currentTime + delta
        Task { [weak self] in
            guard let self else { return }
            await self.seek(to: target, accurate: false)
            self.scheduleAutoHideIfPlaying()
        }
    }

    public func seek(to time: TimeInterval, accurate: Bool) async {
        await activeEngine?.seek(to: time, accurate: accurate)
        syncNowPlaying()
        persistCurrentState(captureBookmark: false)
    }

    public func setSpeed(_ speed: PlaybackSpeed) {
        playbackSpeed = speed
        activeEngine?.setRate(speed.rawValue)
        syncNowPlaying()
        persistCurrentState(captureBookmark: false)
    }

    public func cycleAspectMode() {
        let all = AspectMode.allCases
        if let idx = all.firstIndex(of: aspectMode) {
            aspectMode = all[(idx + 1) % all.count]
        }
        scheduleAutoHideIfPlaying()
    }

    public func selectAudioTrack(id: String?) {
        activeEngine?.selectAudioTrack(id: id)
        selectedAudioTrackID = activeEngine?.selectedAudioTrackID
        persistCurrentState(captureBookmark: false)
    }

    public func selectSubtitleTrack(id: String?) {
        activeEngine?.selectSubtitleTrack(id: id)
        selectedSubtitleTrackID = activeEngine?.selectedSubtitleTrackID
        persistCurrentState(captureBookmark: false)
    }

    public func stepFrame(forward: Bool) {
        activeEngine?.stepFrame(forward: forward)
        cancelAutoHide()
    }

    public func togglePictureInPicture() {
        guard capabilities.supportsPictureInPicture else { return }
        pipToggleRequestID = UUID()
    }

    public func toggleHUD() {
        isHUDVisible.toggle()
        if isHUDVisible {
            scheduleAutoHideIfPlaying()
        } else {
            cancelAutoHide()
        }
    }

    public func userInteractedWithHUD() {
        isHUDVisible = true
        scheduleAutoHideIfPlaying()
    }

    public func beginScrubbing() {
        isScrubbing = true
        cancelAutoHide()
    }

    public func endScrubbing(at time: TimeInterval) {
        isScrubbing = false
        Task { [weak self] in
            guard let self else { return }
            await self.seek(to: time, accurate: true)
            self.scheduleAutoHideIfPlaying()
        }
    }

    /// Cleanly tears down engine, timers, Now Playing, remote commands, and security-scoped access.
    public func close() {
        isClosed = true
        loadTask?.cancel()
        loadTask = nil
        cancelAutoHide()
        teardownActivePlayback(persistProgress: true)
        for observer in lifecycleObservers {
            NotificationCenter.default.removeObserver(observer)
        }
        lifecycleObservers.removeAll()
    }

    // MARK: - Internal Load Pipeline

    private func performLoad(url: URL, startOver: Bool) async {
        do {
            let prepared = try await MediaFileCoordinator.prepareForPlayback(url: url) { [weak self] progress in
                Task { @MainActor [weak self] in
                    guard let self, !self.isClosed else { return }
                    self.state = .downloadingFromICloud(progress: progress)
                }
            }
            try Task.checkCancellation()

            self.preparedFile = prepared
            self.displayTitle = prepared.displayTitle
            self.fileSizeBytes = prepared.fileSizeBytes

            let existingRecord = persistence.record(for: prepared.url, fileSizeBytes: prepared.fileSizeBytes)
            let startPos = startOver
                ? 0
                : persistence.resumePosition(
                    for: prepared.url,
                    fileSizeBytes: prepared.fileSizeBytes,
                    resumeEnabled: settings.resumePlayback
                )

            if let existingRecord {
                if let savedSpeed = PlaybackSpeed(rawValue: existingRecord.playbackSpeed) {
                    playbackSpeed = savedSpeed
                } else {
                    playbackSpeed = settings.defaultPlaybackSpeed
                }
                subtitleSize = existingRecord.subtitleSize
                subtitleBackgroundEnabled = existingRecord.subtitleBackgroundEnabled
                subtitleDelay = existingRecord.subtitleDelay
            } else {
                playbackSpeed = settings.defaultPlaybackSpeed
                subtitleSize = settings.subtitleSize
                subtitleBackgroundEnabled = true
                subtitleDelay = 0
            }

            let engine = AVFoundationPlayerEngine()
            engine.delegate = self
            engine.aspectMode = aspectMode
            engine.subtitleSize = subtitleSize
            engine.subtitleBackgroundEnabled = subtitleBackgroundEnabled
            engine.setBackgroundAudioEnabled(settings.backgroundAudio)
            engine.setRate(playbackSpeed.rawValue)

            self.avFoundationEngine = engine
            self.activeEngine = engine
            self.engineKind = engine.kind
            self.capabilities = engine.capabilities

            activateAudioSession()

            try await engine.load(url: prepared.url, startPosition: startPos, autoPlay: true)
            try Task.checkCancellation()

            // Restore preferred tracks when reopening a previously played file.
            if let existingRecord {
                if let savedAudioID = existingRecord.preferredAudioTrackID,
                   engine.audioTracks.contains(where: { $0.id == savedAudioID }) {
                    engine.selectAudioTrack(id: savedAudioID)
                }
                if let savedSubID = existingRecord.preferredSubtitleTrackID,
                   engine.subtitleTracks.contains(where: { $0.id == savedSubID }) {
                    engine.selectSubtitleTrack(id: savedSubID)
                }
            }

            syncEngineSnapshot(engine)
            persistCurrentState(captureBookmark: true)
            syncNowPlaying()
            scheduleAutoHideIfPlaying()
        } catch is CancellationError {
            return
        } catch {
            if !isClosed {
                state = .failed(error.localizedDescription)
                isHUDVisible = true
            }
        }
    }

    private func teardownActivePlayback(persistProgress: Bool) {
        if persistProgress {
            persistCurrentState(captureBookmark: false)
        }
        cancelAutoHide()
        audioCoordinator.deactivate()
        activeEngine?.stop()
        activeEngine = nil
        avFoundationEngine = nil
        preparedFile?.lease.release()
        preparedFile = nil
        isPictureInPictureActive = false
        isPictureInPicturePossible = false
        isInBackgroundWithoutPiP = false
    }

    private func syncEngineSnapshot(_ engine: any PlayerEngine) {
        engineKind = engine.kind
        capabilities = engine.capabilities
        audioTracks = engine.audioTracks
        selectedAudioTrackID = engine.selectedAudioTrackID
        subtitleTracks = engine.subtitleTracks
        selectedSubtitleTrackID = engine.selectedSubtitleTrackID
        chapters = engine.chapters
        verifiedResolution = engine.verifiedResolution
        verifiedHDR = engine.verifiedHDR
        videoCodecSummary = engine.videoCodecSummary
        isAudioOnly = !engine.hasVideoTrack && engine.hasAudioTrack
    }

    private func activateAudioSession() {
        audioCoordinator.activate(
            handlers: RemoteCommandHandlers(
                onPlay: { [weak self] in self?.play() },
                onPause: { [weak self] in self?.pause() },
                onTogglePlayPause: { [weak self] in self?.togglePlayPause() },
                onSkipBackward: { [weak self] interval in self?.skip(by: -interval) },
                onSkipForward: { [weak self] interval in self?.skip(by: interval) },
                onSeek: { [weak self] position in
                    Task { @MainActor [weak self] in
                        await self?.seek(to: position, accurate: true)
                    }
                },
                onAudioInterruptionBegan: { [weak self] in
                    guard let self else { return }
                    self.wasPlayingBeforeInterruption = (self.state == .playing)
                    self.pause()
                },
                onAudioInterruptionEndedShouldResume: { [weak self] in
                    guard let self else { return }
                    if self.wasPlayingBeforeInterruption {
                        self.wasPlayingBeforeInterruption = false
                        self.play()
                    }
                },
                onOutputRouteDisconnected: { [weak self] in
                    self?.pause()
                }
            )
        )
    }

    private func syncNowPlaying() {
        audioCoordinator.updateNowPlaying(
            title: displayTitle,
            currentTime: currentTime,
            duration: duration,
            rate: playbackSpeed.rawValue,
            isPlaying: state == .playing
        )
    }

    private func persistCurrentState(captureBookmark: Bool) {
        guard let url = preparedFile?.url ?? activeURL, duration > 0 || captureBookmark else { return }
        let selectedAudio = audioTracks.first { $0.id == selectedAudioTrackID }
        let selectedSub = subtitleTracks.first { $0.id == selectedSubtitleTrackID }

        persistence.upsertProgress(
            url: url,
            displayTitle: displayTitle,
            fileSizeBytes: fileSizeBytes,
            position: currentTime,
            duration: duration,
            speed: playbackSpeed.rawValue,
            audioTrackID: selectedAudioTrackID,
            audioLanguage: selectedAudio?.languageCode,
            subtitleTrackID: selectedSubtitleTrackID,
            subtitleLanguage: selectedSub?.languageCode,
            subtitleDelay: subtitleDelay,
            subtitleSize: subtitleSize,
            subtitleBackgroundEnabled: subtitleBackgroundEnabled,
            verifiedResolution: verifiedResolution,
            verifiedHDR: verifiedHDR,
            captureBookmark: captureBookmark
        )
        lastPersistTimestamp = Date()
    }

    private func scheduleAutoHideIfPlaying() {
        cancelAutoHide()
        guard state == .playing, !isScrubbing, !isTrackSheetPresented else { return }
        autoHideTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(3))
            guard !Task.isCancelled else { return }
            self?.autoHideIfStillPlaying()
        }
    }

    private func autoHideIfStillPlaying() {
        if state == .playing && !isScrubbing && !isTrackSheetPresented {
            isHUDVisible = false
        }
    }

    private func cancelAutoHide() {
        autoHideTask?.cancel()
        autoHideTask = nil
    }

    private func installAppLifecycleObservers() {
        let nc = NotificationCenter.default
        let bgObs = nc.addObserver(
            forName: UIApplication.didEnterBackgroundNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self, !self.isClosed else { return }
                self.persistCurrentState(captureBookmark: false)
                if self.settings.backgroundAudio {
                    if !self.isPictureInPictureActive {
                        // Detach AVPlayerLayer so AVPlayer continues audio playback cleanly in background.
                        self.isInBackgroundWithoutPiP = true
                    }
                } else if !self.isPictureInPictureActive {
                    self.pause()
                }
            }
        }
        lifecycleObservers.append(bgObs)

        let fgObs = nc.addObserver(
            forName: UIApplication.willEnterForegroundNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self, !self.isClosed else { return }
                self.isInBackgroundWithoutPiP = false
                self.activeEngine?.setBackgroundAudioEnabled(self.settings.backgroundAudio)
            }
        }
        lifecycleObservers.append(fgObs)

        let terminateObs = nc.addObserver(
            forName: UIApplication.willTerminateNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.persistCurrentState(captureBookmark: false)
            }
        }
        lifecycleObservers.append(terminateObs)
    }
}

extension PlaybackSessionController: PlayerEngineDelegate {
    public func playerEngine(_ engine: any PlayerEngine, didChangeState state: PlaybackState) {
        self.state = state
        syncNowPlaying()
        if state == .playing {
            scheduleAutoHideIfPlaying()
        } else if state == .paused || state == .ended {
            cancelAutoHide()
            isHUDVisible = true
            persistCurrentState(captureBookmark: false)
        }
    }

    public func playerEngine(_ engine: any PlayerEngine, didUpdateTime currentTime: TimeInterval, duration: TimeInterval) {
        if !isScrubbing {
            self.currentTime = currentTime
        }
        self.duration = duration
        if Date().timeIntervalSince(lastPersistTimestamp) >= 5.0 {
            persistCurrentState(captureBookmark: false)
            syncNowPlaying()
        }
    }

    public func playerEngineDidUpdateTracks(_ engine: any PlayerEngine) {
        syncEngineSnapshot(engine)
    }

    public func playerEngineDidFinishPlayback(_ engine: any PlayerEngine) {
        persistCurrentState(captureBookmark: false)
        if loopMode == .one {
            startOver()
        } else {
            isHUDVisible = true
        }
    }

    public func playerEngine(_ engine: any PlayerEngine, didEncounterFallbackWorthyFailure reason: String) {
        // Stage 3 attaches automatic AVFoundation -> MPVPlayerEngine fallback right here.
        if case .failed = state { return }
        state = .failed(reason)
        isHUDVisible = true
    }
}
