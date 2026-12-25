import Foundation
import Observation
import UIKit

/// Visual gauge surfaced briefly during vertical left (brightness) or right (volume) swipe gestures.
public enum GestureGaugeState: Equatable, Sendable {
    case brightness(Float)
    case volume(Float)
}

/// Single observable playback session controller driving the shared Player UI,
/// dual-engine probing & automatic AVFoundation -> libmpv fallback, playlists,
/// gestures, HUD lock, resume persistence, background audio, external subtitles, and PiP state.
@MainActor
@Observable
public final class PlaybackSessionController {
    public let settings: AppSettings
    public let persistence: PlaybackPersistenceStore

    public private(set) var activeURL: URL?
    public private(set) var displayTitle: String = ""
    public private(set) var fileSizeBytes: Int64 = 0
    public var activeFileName: String {
        (preparedFile?.url ?? activeURL)?.lastPathComponent ?? ""
    }
    public var activeFileExtension: String {
        (preparedFile?.url ?? activeURL)?.pathExtension ?? ""
    }
    public var isInPlaceAccess: Bool {
        guard let url = preparedFile?.url ?? activeURL else { return true }
        return !url.path.contains("/Documents/Inbox/")
    }
    public private(set) var engineKind: EngineKind = .avFoundation
    public private(set) var capabilities: EngineCapabilities = EngineCapabilities(
        supportsPictureInPicture: false,
        supportsAirPlay: false,
        supportsFrameStep: false,
        supportsSubtitleDelay: false,
        supportsSubtitleStyling: false
    )

    // Playlist state
    public private(set) var playlist: [URL] = []
    public private(set) var currentPlaylistIndex: Int = 0
    public var hasPlaylist: Bool { playlist.count > 1 }
    public var hasPreviousTrack: Bool {
        guard playlist.count > 1 else { return false }
        return loopMode == .all || currentPlaylistIndex > 0
    }
    public var hasNextTrack: Bool {
        guard playlist.count > 1 else { return false }
        return loopMode == .all || currentPlaylistIndex + 1 < playlist.count
    }
    public var playlistBadgeText: String? {
        guard playlist.count > 1 else { return nil }
        return "\(currentPlaylistIndex + 1) / \(playlist.count)"
    }

    public private(set) var state: PlaybackState = .idle
    public private(set) var currentTime: TimeInterval = 0
    public private(set) var duration: TimeInterval = 0
    public private(set) var playbackSpeed: PlaybackSpeed = .normal
    public var aspectMode: AspectMode = .fit {
        didSet {
            videoZoomScale = 1.0
            videoPanOffset = .zero
            activeEngine?.aspectMode = aspectMode
        }
    }
    public var loopMode: LoopMode = .off {
        didSet {
            audioCoordinator.updateTrackNavigationAvailability(
                hasPrevious: hasPreviousTrack,
                hasNext: hasNextTrack
            )
        }
    }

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

    // HUD & Lock state
    public var isHUDVisible: Bool = true
    public var isControlsLocked: Bool = false
    public var isUnlockPillVisible: Bool = false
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
    public var isInspectorSheetPresented: Bool = false {
        didSet {
            if isInspectorSheetPresented {
                cancelAutoHide()
            } else {
                scheduleAutoHideIfPlaying()
            }
        }
    }

    // Gesture visual feedback & zoom/pan state
    public private(set) var cumulativeSkipDelta: Int = 0
    public private(set) var gestureScrubTargetTime: TimeInterval?
    public private(set) var gestureScrubDelta: TimeInterval = 0
    public private(set) var activeGestureGauge: GestureGaugeState?
    public private(set) var isTemporaryDoubleSpeedActive: Bool = false
    public private(set) var videoZoomScale: CGFloat = 1.0
    public private(set) var videoPanOffset: CGSize = .zero

    public var isPictureInPicturePossible: Bool = false
    public var isPictureInPictureActive: Bool = false
    public var isInBackgroundWithoutPiP: Bool = false
    public var pipToggleRequestID: UUID?
    public var subtitleErrorMessage: String?

    public private(set) var avFoundationEngine: AVFoundationPlayerEngine?
    public private(set) var mpvEngine: MPVPlayerEngine?

    private var activeEngine: (any PlayerEngine)?
    private var preparedFile: PreparedMediaFile?
    private var playlistContainerLeases: [SecurityScopedResourceLease] = []
    private var externalSubtitleLeases: [SecurityScopedResourceLease] = []
    private let audioCoordinator = AudioSessionCoordinator()
    private var loadTask: Task<Void, Never>?
    private var fallbackTask: Task<Void, Never>?
    private var autoHideTask: Task<Void, Never>?
    private var unlockPillHideTask: Task<Void, Never>?
    private var skipFeedbackResetTask: Task<Void, Never>?
    private var skipSeekTask: Task<Void, Never>?
    private var gaugeDismissTask: Task<Void, Never>?
    private var thumbnailCaptureTask: Task<Void, Never>?
    private var lifecycleObservers: [NSObjectProtocol] = []
    private var wasPlayingBeforeInterruption = false
    private var lastPersistTimestamp: Date = .distantPast
    private var hasAttemptedMPVFallback = false
    private var isAppBackgrounded = false
    private var isClosed = false
    private var gestureScrubAnchorTime: TimeInterval = 0
    private var pendingSkipTargetTime: TimeInterval?

    public init(settings: AppSettings, persistence: PlaybackPersistenceStore) {
        self.settings = settings
        self.persistence = persistence
        self.playbackSpeed = settings.defaultPlaybackSpeed
        self.subtitleSize = settings.subtitleSize
        installAppLifecycleObservers()
    }

    /// Opens a single video file in place, replacing any prior playlist cleanly.
    public func open(url: URL, startOver: Bool = false) {
        let built = BuiltPlaylist(items: [url], containerLeases: [])
        openPlaylist(built, startIndex: 0, startOver: startOver)
    }

    /// Opens a naturally sorted multi-file or folder playlist in place without copying any files.
    public func openPlaylist(_ built: BuiltPlaylist, startIndex: Int = 0, startOver: Bool = false) {
        guard !built.items.isEmpty else {
            built.releaseLeases()
            return
        }

        loadTask?.cancel()
        fallbackTask?.cancel()
        thumbnailCaptureTask?.cancel()
        teardownActivePlayback(persistProgress: activeURL != nil)
        releasePlaylistLeases()

        playlist = built.items
        playlistContainerLeases = built.containerLeases
        currentPlaylistIndex = min(max(0, startIndex), built.items.count - 1)
        isClosed = false
        isControlsLocked = false
        isUnlockPillVisible = false

        beginLoadingCurrentPlaylistItem(startOver: startOver)
    }

    public func playNextTrack() {
        guard playlist.count > 1 else { return }
        if currentPlaylistIndex + 1 < playlist.count {
            HapticFeedback.selection()
            currentPlaylistIndex += 1
            beginLoadingCurrentPlaylistItem(startOver: false)
        } else if loopMode == .all {
            HapticFeedback.selection()
            currentPlaylistIndex = 0
            beginLoadingCurrentPlaylistItem(startOver: false)
        }
    }

    public func playPreviousTrack() {
        guard playlist.count > 1 else { return }
        // Standard player convention: if more than 5 seconds in, restart current item; otherwise go previous.
        if currentTime > 5.0 {
            HapticFeedback.selection()
            startOver()
            return
        }
        if currentPlaylistIndex > 0 {
            HapticFeedback.selection()
            currentPlaylistIndex -= 1
            beginLoadingCurrentPlaylistItem(startOver: false)
        } else if loopMode == .all {
            HapticFeedback.selection()
            currentPlaylistIndex = playlist.count - 1
            beginLoadingCurrentPlaylistItem(startOver: false)
        }
    }

    public func retry() {
        guard activeURL != nil else { return }
        beginLoadingCurrentPlaylistItem(startOver: false)
    }

    public func startOver() {
        HapticFeedback.light()
        cancelPendingSkip()
        Task { [weak self] in
            guard let self else { return }
            await self.seek(to: 0, accurate: true)
            self.play()
        }
    }

    public func togglePlayPause() {
        HapticFeedback.light()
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
        if !isControlsLocked {
            isHUDVisible = true
        }
    }

    public func skip(by delta: TimeInterval) {
        HapticFeedback.light()
        enqueueRelativeSkip(by: delta)
    }

    public func seek(to time: TimeInterval, accurate: Bool) async {
        await activeEngine?.seek(to: time, accurate: accurate)
        syncNowPlaying()
        persistCurrentState(captureBookmark: false)
    }

    public func setSpeed(_ speed: PlaybackSpeed) {
        HapticFeedback.selection()
        playbackSpeed = speed
        if !isTemporaryDoubleSpeedActive {
            activeEngine?.setRate(speed.rawValue)
        }
        syncNowPlaying()
        persistCurrentState(captureBookmark: false)
    }

    public func cycleAspectMode() {
        HapticFeedback.selection()
        let all = AspectMode.allCases
        if let idx = all.firstIndex(of: aspectMode) {
            aspectMode = all[(idx + 1) % all.count]
        }
        scheduleAutoHideIfPlaying()
    }

    public func selectAudioTrack(id: String?) {
        HapticFeedback.selection()
        activeEngine?.selectAudioTrack(id: id)
        selectedAudioTrackID = activeEngine?.selectedAudioTrackID
        persistCurrentState(captureBookmark: false)
    }

    public func selectSubtitleTrack(id: String?) {
        HapticFeedback.selection()
        activeEngine?.selectSubtitleTrack(id: id)
        selectedSubtitleTrackID = activeEngine?.selectedSubtitleTrackID
        persistCurrentState(captureBookmark: false)
    }

    /// Attaches a manually selected external subtitle file.
    /// If AVFoundation is active, transitions seamlessly to libmpv at the exact current timestamp with the subtitle attached.
    public func attachExternalSubtitle(url: URL) {
        let lease = SecurityScopedResourceLease(url: url)
        externalSubtitleLeases.append(lease)

        if let mpv = mpvEngine {
            do {
                try mpv.addExternalSubtitle(url: url)
                subtitleErrorMessage = nil
            } catch {
                subtitleErrorMessage = error.localizedDescription
            }
            return
        }

        let candidate = ExternalSubtitleCandidate(
            url: url,
            languageCode: SubtitleDiscovery.inferLanguageCode(from: url.deletingPathExtension().lastPathComponent),
            displayTitle: url.deletingPathExtension().lastPathComponent,
            isArabic: false,
            priorityScore: 100
        )
        let wasPlaying = (state == .playing)
        let savedPos = currentTime
        let savedAudioLang = audioTracks.first(where: { $0.id == selectedAudioTrackID })?.languageCode

        fallbackTask?.cancel()
        fallbackTask = Task { [weak self] in
            guard let self else { return }
            await self.switchToMPVEngine(
                startPosition: savedPos,
                autoPlay: wasPlaying,
                preferredAudioLanguage: savedAudioLang,
                preferredSubtitleLanguage: nil,
                initialExternalSubtitles: [candidate]
            )
        }
    }

    public func stepFrame(forward: Bool) {
        HapticFeedback.selection()
        activeEngine?.stepFrame(forward: forward)
        cancelAutoHide()
    }

    public func togglePictureInPicture() {
        guard capabilities.supportsPictureInPicture else { return }
        HapticFeedback.light()
        pipToggleRequestID = UUID()
    }

    // MARK: - HUD Lock & Orientation

    public func toggleControlsLock() {
        HapticFeedback.light()
        isControlsLocked.toggle()
        if isControlsLocked {
            cancelAutoHide()
            isHUDVisible = false
            revealUnlockPillTemporarily()
        } else {
            unlockPillHideTask?.cancel()
            isUnlockPillVisible = false
            isHUDVisible = true
            scheduleAutoHideIfPlaying()
        }
    }

    public func toggleHUD() {
        if isControlsLocked {
            if isUnlockPillVisible {
                unlockPillHideTask?.cancel()
                isUnlockPillVisible = false
            } else {
                revealUnlockPillTemporarily()
            }
            return
        }

        isHUDVisible.toggle()
        if isHUDVisible {
            scheduleAutoHideIfPlaying()
        } else {
            cancelAutoHide()
        }
    }

    public func userInteractedWithHUD() {
        guard !isControlsLocked else { return }
        isHUDVisible = true
        scheduleAutoHideIfPlaying()
    }

    public func rotateOrientation() {
        HapticFeedback.light()
        OrientationController.toggleOrientation()
        scheduleAutoHideIfPlaying()
    }

    // MARK: - Gestures (Double-Tap, Horizontal Scrub, Brightness/Volume, Pinch Zoom/Pan, Temporary 2x)

    public func handleDoubleTapSkip(delta: Int) {
        guard !isControlsLocked else { return }
        HapticFeedback.light()

        // Reset accumulator if user switched direction (e.g. -10s then +10s).
        if (cumulativeSkipDelta < 0 && delta > 0) || (cumulativeSkipDelta > 0 && delta < 0) {
            cumulativeSkipDelta = delta
        } else {
            cumulativeSkipDelta += delta
        }

        skipFeedbackResetTask?.cancel()
        skipFeedbackResetTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(850))
            guard !Task.isCancelled else { return }
            self?.cumulativeSkipDelta = 0
        }

        enqueueRelativeSkip(by: TimeInterval(delta))
    }

    private func enqueueRelativeSkip(by delta: TimeInterval) {
        let base = pendingSkipTargetTime ?? currentTime
        let unclamped = base + delta
        let target: TimeInterval
        if duration > 0 {
            target = min(max(0, unclamped), max(0, duration - 0.1))
        } else {
            target = max(0, unclamped)
        }
        pendingSkipTargetTime = target
        currentTime = target

        skipSeekTask?.cancel()
        skipSeekTask = Task { [weak self] in
            guard let self else { return }
            await self.seek(to: target, accurate: false)
            if !Task.isCancelled, self.pendingSkipTargetTime == target {
                self.pendingSkipTargetTime = nil
            }
            self.scheduleAutoHideIfPlaying()
        }
    }

    private func cancelPendingSkip() {
        skipSeekTask?.cancel()
        skipSeekTask = nil
        pendingSkipTargetTime = nil
    }

    public func beginGestureScrub() {
        guard !isControlsLocked, duration > 0 else { return }
        cancelPendingSkip()
        isScrubbing = true
        cancelAutoHide()
        gestureScrubAnchorTime = currentTime
        gestureScrubTargetTime = currentTime
        gestureScrubDelta = 0
    }

    public func updateGestureScrub(deltaSeconds: TimeInterval) {
        guard isScrubbing, duration > 0 else { return }
        let target = min(max(0, gestureScrubAnchorTime + deltaSeconds), duration)
        gestureScrubTargetTime = target
        gestureScrubDelta = target - gestureScrubAnchorTime
    }

    public func endGestureScrub(commit: Bool) {
        guard isScrubbing else { return }
        let target = gestureScrubTargetTime
        isScrubbing = false
        gestureScrubTargetTime = nil
        gestureScrubDelta = 0
        if commit, let target {
            Task { [weak self] in
                guard let self else { return }
                await self.seek(to: target, accurate: true)
                self.scheduleAutoHideIfPlaying()
            }
        } else {
            scheduleAutoHideIfPlaying()
        }
    }

    public func showGestureGauge(_ gauge: GestureGaugeState) {
        guard !isControlsLocked else { return }
        gaugeDismissTask?.cancel()
        activeGestureGauge = gauge
    }

    public func dismissGestureGaugeAfterDelay() {
        gaugeDismissTask?.cancel()
        gaugeDismissTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(900))
            guard !Task.isCancelled else { return }
            self?.activeGestureGauge = nil
        }
    }

    public func beginTemporaryDoubleSpeed() {
        guard !isControlsLocked, !isTemporaryDoubleSpeedActive, state == .playing else { return }
        HapticFeedback.light()
        isTemporaryDoubleSpeedActive = true
        activeEngine?.setRate(PlaybackSpeed.double.rawValue)
    }

    public func endTemporaryDoubleSpeed() {
        guard isTemporaryDoubleSpeedActive else { return }
        isTemporaryDoubleSpeedActive = false
        activeEngine?.setRate(playbackSpeed.rawValue)
    }

    public func updateZoomAndPan(scale: CGFloat, offset: CGSize, viewportSize: CGSize) {
        guard !isControlsLocked else { return }
        let clampedScale = PlayerGestureMath.clampedZoomScale(scale)
        let clampedOffset = PlayerGestureMath.clampedPanOffset(
            offset,
            zoomScale: clampedScale,
            viewportSize: viewportSize
        )
        videoZoomScale = clampedScale
        videoPanOffset = clampedOffset

        if let mpv = mpvEngine {
            let norm = PlayerGestureMath.normalizedMPVPan(
                offset: clampedOffset,
                zoomScale: clampedScale,
                viewportSize: viewportSize
            )
            mpv.setZoomAndPan(scale: Double(clampedScale), panX: norm.x, panY: norm.y)
        }
    }

    public func resetZoomAndPan() {
        HapticFeedback.selection()
        videoZoomScale = 1.0
        videoPanOffset = .zero
        mpvEngine?.setZoomAndPan(scale: 1.0, panX: 0.0, panY: 0.0)
    }

    public func beginScrubbing() {
        cancelPendingSkip()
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

    /// Cleanly tears down engine, timers, Now Playing, remote commands, orientation lock, and all security-scoped access.
    public func close() {
        isClosed = true
        loadTask?.cancel()
        loadTask = nil
        fallbackTask?.cancel()
        fallbackTask = nil
        thumbnailCaptureTask?.cancel()
        thumbnailCaptureTask = nil
        cancelAutoHide()
        cancelPendingSkip()
        unlockPillHideTask?.cancel()
        unlockPillHideTask = nil
        skipFeedbackResetTask?.cancel()
        skipFeedbackResetTask = nil
        gaugeDismissTask?.cancel()
        gaugeDismissTask = nil

        if isTemporaryDoubleSpeedActive {
            isTemporaryDoubleSpeedActive = false
        }

        teardownActivePlayback(persistProgress: true, keepAudioSessionActive: false)
        releasePlaylistLeases()
        playlist = []
        currentPlaylistIndex = 0
        OrientationController.resetToDefault()

        for observer in lifecycleObservers {
            NotificationCenter.default.removeObserver(observer)
        }
        lifecycleObservers.removeAll()
    }

    // MARK: - Probing & Dual-Engine Load Pipeline

    private func beginLoadingCurrentPlaylistItem(startOver: Bool) {
        guard playlist.indices.contains(currentPlaylistIndex) else { return }
        let url = playlist[currentPlaylistIndex]

        loadTask?.cancel()
        fallbackTask?.cancel()
        thumbnailCaptureTask?.cancel()
        cancelPendingSkip()
        let keepSessionActive = activeURL != nil && settings.backgroundAudio
        teardownActivePlayback(
            persistProgress: activeURL != nil,
            keepAudioSessionActive: keepSessionActive
        )
        hasAttemptedMPVFallback = false
        videoZoomScale = 1.0
        videoPanOffset = .zero
        isTemporaryDoubleSpeedActive = false

        activeURL = url
        displayTitle = url.deletingPathExtension().lastPathComponent
        state = .loading
        if !isControlsLocked {
            isHUDVisible = true
        }

        loadTask = Task { [weak self] in
            guard let self else { return }
            await self.performLoad(url: url, startOver: startOver)
        }
    }

    private func performLoad(url: URL, startOver: Bool) async {
        do {
            let prepared = try await MediaFileCoordinator.prepareForPlayback(url: url) { [weak self] progress in
                Task { @MainActor [weak self] in
                    guard let self, !self.isClosed else { return }
                    self.state = .downloadingFromICloud(progress: progress)
                }
            }
            if Task.isCancelled || isClosed {
                prepared.lease.release()
                return
            }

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

            applyInitialPreferences(from: existingRecord)

            let probe = await MediaProber.probe(url: prepared.url)
            try Task.checkCancellation()

            activateAudioSession()

            switch probe.recommendedEngine {
            case .avFoundation:
                do {
                    try await startAVFoundation(
                        url: prepared.url,
                        startPosition: startPos,
                        autoPlay: true,
                        existingRecord: existingRecord
                    )
                } catch is CancellationError {
                    return
                } catch {
                    guard !hasAttemptedMPVFallback else { return }
                    hasAttemptedMPVFallback = true
                    await switchToMPVEngine(
                        startPosition: startPos,
                        autoPlay: true,
                        preferredAudioLanguage: existingRecord?.preferredAudioLanguage,
                        preferredSubtitleLanguage: existingRecord?.preferredSubtitleLanguage,
                        initialExternalSubtitles: probe.discoveredSubtitles
                    )
                }
            case .mpv:
                hasAttemptedMPVFallback = true
                await switchToMPVEngine(
                    startPosition: startPos,
                    autoPlay: true,
                    preferredAudioLanguage: existingRecord?.preferredAudioLanguage,
                    preferredSubtitleLanguage: existingRecord?.preferredSubtitleLanguage,
                    initialExternalSubtitles: probe.discoveredSubtitles
                )
            }
        } catch is CancellationError {
            return
        } catch {
            if !isClosed {
                state = .failed(error.localizedDescription)
                isHUDVisible = true
            }
        }
    }

    private func startAVFoundation(
        url: URL,
        startPosition: TimeInterval,
        autoPlay: Bool,
        existingRecord: PlaybackRecord?
    ) async throws {
        stopCurrentEngineOnly(preserveBackgroundDetach: isAppBackgrounded && settings.backgroundAudio)

        let engine = AVFoundationPlayerEngine()
        engine.delegate = self
        engine.aspectMode = aspectMode
        engine.subtitleSize = subtitleSize
        engine.subtitleBackgroundEnabled = subtitleBackgroundEnabled
        engine.setBackgroundAudioEnabled(settings.backgroundAudio)
        engine.setRate(playbackSpeed.rawValue)

        avFoundationEngine = engine
        mpvEngine = nil
        activeEngine = engine
        engineKind = engine.kind
        capabilities = engine.capabilities
        if isAppBackgrounded && settings.backgroundAudio && !isPictureInPictureActive {
            isInBackgroundWithoutPiP = true
        }

        try await engine.load(url: url, startPosition: startPosition, autoPlay: autoPlay)
        try Task.checkCancellation()

        restoreTrackPreferences(
            on: engine,
            record: existingRecord,
            audioLang: existingRecord?.preferredAudioLanguage,
            subLang: existingRecord?.preferredSubtitleLanguage
        )
        syncEngineSnapshot(engine)
        persistCurrentState(captureBookmark: true)
        syncNowPlaying()
        scheduleAutoHideIfPlaying()
        scheduleThumbnailCaptureIfNeeded(url: url)
    }

    private func switchToMPVEngine(
        startPosition: TimeInterval,
        autoPlay: Bool,
        preferredAudioLanguage: String?,
        preferredSubtitleLanguage: String?,
        initialExternalSubtitles: [ExternalSubtitleCandidate]
    ) async {
        guard !isClosed, let url = preparedFile?.url ?? activeURL else { return }

        stopCurrentEngineOnly(preserveBackgroundDetach: false)
        state = .loading

        let engine = MPVPlayerEngine()
        engine.delegate = self
        engine.aspectMode = aspectMode
        engine.subtitleSize = subtitleSize
        engine.subtitleBackgroundEnabled = subtitleBackgroundEnabled
        engine.subtitleDelay = subtitleDelay
        engine.setBackgroundAudioEnabled(settings.backgroundAudio)
        engine.setInitiallyBackgrounded(isAppBackgrounded)
        engine.setRate(playbackSpeed.rawValue)
        engine.queueInitialExternalSubtitles(initialExternalSubtitles)

        mpvEngine = engine
        avFoundationEngine = nil
        activeEngine = engine
        engineKind = engine.kind
        capabilities = engine.capabilities

        do {
            try await engine.load(url: url, startPosition: startPosition, autoPlay: autoPlay)
            guard !isClosed else { return }
            let existing = persistence.record(for: url, fileSizeBytes: fileSizeBytes)
            restoreTrackPreferences(
                on: engine,
                record: existing,
                audioLang: preferredAudioLanguage,
                subLang: initialExternalSubtitles.isEmpty ? preferredSubtitleLanguage : nil
            )
            syncEngineSnapshot(engine)
            persistCurrentState(captureBookmark: true)
            syncNowPlaying()
            scheduleAutoHideIfPlaying()
            scheduleThumbnailCaptureIfNeeded(url: url)
        } catch is CancellationError {
            return
        } catch {
            if !isClosed {
                state = .failed(error.localizedDescription)
                isHUDVisible = true
            }
        }
    }

    private func scheduleThumbnailCaptureIfNeeded(url: URL) {
        thumbnailCaptureTask?.cancel()
        let recordID = PlaybackPersistenceStore.stableRecordID(for: url, fileSizeBytes: fileSizeBytes)
        let preferredTime = max(currentTime, 2.0)

        thumbnailCaptureTask = Task { [weak self] in
            if await ThumbnailCache.shared.cachedData(for: recordID) != nil {
                return
            }
            // Allow first decoded frame to settle for libmpv before snapping a lightweight preview frame.
            try? await Task.sleep(for: .milliseconds(900))
            guard !Task.isCancelled, let self, !self.isClosed else { return }

            if let mpv = self.mpvEngine {
                if let jpeg = await mpv.captureThumbnailData() {
                    await ThumbnailCache.shared.store(imageData: jpeg, for: recordID)
                }
            } else {
                _ = await ThumbnailCache.shared.thumbnailData(
                    for: recordID,
                    url: url,
                    preferredTime: preferredTime
                )
            }
        }
    }

    private func applyInitialPreferences(from existingRecord: PlaybackRecord?) {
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
    }

    private func restoreTrackPreferences(
        on engine: any PlayerEngine,
        record: PlaybackRecord?,
        audioLang: String?,
        subLang: String?
    ) {
        if let savedAudioID = record?.preferredAudioTrackID,
           engine.audioTracks.contains(where: { $0.id == savedAudioID }) {
            engine.selectAudioTrack(id: savedAudioID)
        } else if let audioLang,
                  let match = engine.audioTracks.first(where: { $0.languageCode?.caseInsensitiveCompare(audioLang) == .orderedSame }) {
            engine.selectAudioTrack(id: match.id)
        }

        if let savedSubID = record?.preferredSubtitleTrackID,
           engine.subtitleTracks.contains(where: { $0.id == savedSubID }) {
            engine.selectSubtitleTrack(id: savedSubID)
        } else if let subLang,
                  let match = engine.subtitleTracks.first(where: { $0.languageCode?.caseInsensitiveCompare(subLang) == .orderedSame }) {
            engine.selectSubtitleTrack(id: match.id)
        }
    }

    private func stopCurrentEngineOnly(preserveBackgroundDetach: Bool = false) {
        activeEngine?.delegate = nil
        activeEngine?.stop()
        activeEngine = nil
        avFoundationEngine = nil
        mpvEngine = nil
        isPictureInPictureActive = false
        isPictureInPicturePossible = false
        if !preserveBackgroundDetach {
            isInBackgroundWithoutPiP = false
        }
    }

    private func teardownActivePlayback(persistProgress: Bool, keepAudioSessionActive: Bool = false) {
        if persistProgress {
            persistCurrentState(captureBookmark: false)
        }
        cancelAutoHide()
        cancelPendingSkip()
        if !keepAudioSessionActive {
            audioCoordinator.deactivate()
        }
        stopCurrentEngineOnly(preserveBackgroundDetach: keepAudioSessionActive && isAppBackgrounded)
        preparedFile?.lease.release()
        preparedFile = nil
        for lease in externalSubtitleLeases {
            lease.release()
        }
        externalSubtitleLeases.removeAll()
    }

    private func releasePlaylistLeases() {
        for lease in playlistContainerLeases {
            lease.release()
        }
        playlistContainerLeases.removeAll()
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
                onNextTrack: playlist.count > 1 ? { [weak self] in self?.playNextTrack() } : nil,
                onPreviousTrack: playlist.count > 1 ? { [weak self] in self?.playPreviousTrack() } : nil,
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
        audioCoordinator.updateTrackNavigationAvailability(
            hasPrevious: hasPreviousTrack,
            hasNext: hasNextTrack
        )
    }

    private func syncNowPlaying() {
        audioCoordinator.updateNowPlaying(
            title: displayTitle,
            currentTime: currentTime,
            duration: duration,
            rate: isTemporaryDoubleSpeedActive ? PlaybackSpeed.double.rawValue : playbackSpeed.rawValue,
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

    private func revealUnlockPillTemporarily() {
        unlockPillHideTask?.cancel()
        isUnlockPillVisible = true
        unlockPillHideTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(3))
            guard !Task.isCancelled else { return }
            self?.isUnlockPillVisible = false
        }
    }

    private var hudAutoHideDelay: Duration {
#if DEBUG
        if ProcessInfo.processInfo.arguments.contains("-AliPlayUITestMode") {
            return .seconds(15)
        }
#endif
        return .seconds(3)
    }

    private func scheduleAutoHideIfPlaying() {
        cancelAutoHide()
        guard !isControlsLocked,
              state == .playing,
              !isScrubbing,
              !isTrackSheetPresented,
              !isInspectorSheetPresented else {
            return
        }
        let delay = hudAutoHideDelay
        autoHideTask = Task { [weak self] in
            try? await Task.sleep(for: delay)
            guard !Task.isCancelled else { return }
            self?.autoHideIfStillPlaying()
        }
    }

    private func autoHideIfStillPlaying() {
        if !isControlsLocked
            && state == .playing
            && !isScrubbing
            && !isTrackSheetPresented
            && !isInspectorSheetPresented {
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
            MainActor.assumeIsolated {
                guard let self, !self.isClosed else { return }
                self.isAppBackgrounded = true
                self.persistCurrentState(captureBookmark: false)
                if let mpv = self.mpvEngine {
                    mpv.setBackgroundAudioEnabled(self.settings.backgroundAudio)
                    mpv.handleAppBackgroundStateChanged(isBackgrounded: true)
                } else if self.settings.backgroundAudio {
                    if !self.isPictureInPictureActive {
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
            MainActor.assumeIsolated {
                guard let self, !self.isClosed else { return }
                self.isAppBackgrounded = false
                self.isInBackgroundWithoutPiP = false
                self.activeEngine?.setBackgroundAudioEnabled(self.settings.backgroundAudio)
                self.mpvEngine?.handleAppBackgroundStateChanged(isBackgrounded: false)
            }
        }
        lifecycleObservers.append(fgObs)

        let terminateObs = nc.addObserver(
            forName: UIApplication.willTerminateNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.persistCurrentState(captureBookmark: false)
            }
        }
        lifecycleObservers.append(terminateObs)
    }
}

extension PlaybackSessionController: PlayerEngineDelegate {
    public func playerEngine(_ engine: any PlayerEngine, didChangeState state: PlaybackState) {
        guard engine === activeEngine else { return }
        self.state = state
        syncNowPlaying()
        if state == .playing {
            scheduleAutoHideIfPlaying()
        } else if state == .paused || state == .ended {
            cancelAutoHide()
            if !isControlsLocked {
                isHUDVisible = true
            }
            persistCurrentState(captureBookmark: false)
        }
    }

    public func playerEngine(_ engine: any PlayerEngine, didUpdateTime currentTime: TimeInterval, duration: TimeInterval) {
        guard engine === activeEngine else { return }
        if !isScrubbing && pendingSkipTargetTime == nil {
            self.currentTime = currentTime
        }
        self.duration = duration
        if Date().timeIntervalSince(lastPersistTimestamp) >= 5.0 {
            persistCurrentState(captureBookmark: false)
            syncNowPlaying()
        }
    }

    public func playerEngineDidUpdateTracks(_ engine: any PlayerEngine) {
        guard engine === activeEngine else { return }
        let prevRes = verifiedResolution
        let prevHDR = verifiedHDR
        syncEngineSnapshot(engine)
        if verifiedResolution != prevRes || verifiedHDR != prevHDR {
            persistCurrentState(captureBookmark: false)
        }
    }

    public func playerEngineDidFinishPlayback(_ engine: any PlayerEngine) {
        guard engine === activeEngine else { return }
        persistCurrentState(captureBookmark: false)

        if loopMode == .one {
            startOver()
            return
        }

        if playlist.count > 1 {
            if currentPlaylistIndex + 1 < playlist.count {
                if settings.autoplayNext || loopMode == .all {
                    playNextTrack()
                    return
                }
            } else if loopMode == .all {
                currentPlaylistIndex = 0
                beginLoadingCurrentPlaylistItem(startOver: false)
                return
            }
        } else if loopMode == .all {
            startOver()
            return
        }

        if !isControlsLocked {
            isHUDVisible = true
        }
    }

    public func playerEngine(_ engine: any PlayerEngine, didEncounterFallbackWorthyFailure reason: String) {
        guard engine === activeEngine else { return }
        if engine.kind == .avFoundation && !hasAttemptedMPVFallback {
            hasAttemptedMPVFallback = true
            let savedPos = currentTime
            let audioLang = audioTracks.first(where: { $0.id == selectedAudioTrackID })?.languageCode
            let subLang = subtitleTracks.first(where: { $0.id == selectedSubtitleTrackID })?.languageCode
            fallbackTask?.cancel()
            fallbackTask = Task { [weak self] in
                guard let self else { return }
                await self.switchToMPVEngine(
                    startPosition: savedPos,
                    autoPlay: true,
                    preferredAudioLanguage: audioLang,
                    preferredSubtitleLanguage: subLang,
                    initialExternalSubtitles: []
                )
            }
            return
        }

        if case .failed = state { return }
        state = .failed(reason)
        isHUDVisible = true
    }
}
