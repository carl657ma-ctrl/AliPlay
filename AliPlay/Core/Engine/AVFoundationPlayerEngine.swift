import AVFoundation
import AVKit
import CoreMedia
import Foundation

/// Native Apple AVFoundation playback engine preserving hardware decoding, HDR10/HLG/Dolby Vision,
/// Picture in Picture, AirPlay, background audio, and lock-screen controls.
@MainActor
public final class AVFoundationPlayerEngine: PlayerEngine {
    public weak var delegate: (any PlayerEngineDelegate)?

    public let kind: EngineKind = .avFoundation
    public let player: AVPlayer = AVPlayer()

    public private(set) var state: PlaybackState = .idle {
        didSet {
            if state != oldValue {
                delegate?.playerEngine(self, didChangeState: state)
            }
        }
    }

    public private(set) var currentTime: TimeInterval = 0
    public private(set) var duration: TimeInterval = 0
    public private(set) var playbackRate: Double = 1.0
    public var aspectMode: AspectMode = .fit

    public private(set) var audioTracks: [AudioTrack] = []
    public private(set) var selectedAudioTrackID: String?
    public private(set) var subtitleTracks: [SubtitleTrack] = []
    public private(set) var selectedSubtitleTrackID: String?
    public private(set) var chapters: [MediaChapter] = []

    public var subtitleDelay: TimeInterval = 0
    public var subtitleSize: SubtitleSize = .medium {
        didSet { applySubtitleStyling() }
    }
    public var subtitleBackgroundEnabled: Bool = true {
        didSet { applySubtitleStyling() }
    }

    public private(set) var verifiedResolution: String?
    public private(set) var verifiedHDR: VerifiedHDRFormat = .sdr
    public private(set) var hasVideoTrack: Bool = false
    public private(set) var hasAudioTrack: Bool = false
    public private(set) var videoCodecSummary: String?

    public var capabilities: EngineCapabilities {
        EngineCapabilities(
            supportsPictureInPicture: AVPictureInPictureController.isPictureInPictureSupported(),
            supportsAirPlay: true,
            supportsFrameStep: true,
            supportsSubtitleDelay: false,
            supportsSubtitleStyling: true
        )
    }

    private var currentItem: AVPlayerItem?
    private var loadingAsset: AVURLAsset?
    private var audibleGroup: AVMediaSelectionGroup?
    private var legibleGroup: AVMediaSelectionGroup?
    private var audibleOptionsByID: [String: AVMediaSelectionOption] = [:]
    private var legibleOptionsByID: [String: AVMediaSelectionOption] = [:]
    private var timeObserverToken: Any?
    private var kvoTokens: [NSKeyValueObservation] = []
    private var notificationObservers: [NSObjectProtocol] = []
    private var activeReadinessWaiter: ItemReadinessWaiter?
    private var isStopped = false

    public init() {
        player.allowsExternalPlayback = true
        player.usesExternalPlaybackWhileExternalScreenIsActive = true
        player.preventsDisplaySleepDuringVideoPlayback = true
        player.automaticallyWaitsToMinimizeStalling = true
        player.actionAtItemEnd = .pause
    }

    public func setBackgroundAudioEnabled(_ enabled: Bool) {
        player.audiovisualBackgroundPlaybackPolicy = enabled ? .continuesIfPossible : .pauses
    }

    public func load(url: URL, startPosition: TimeInterval, autoPlay: Bool) async throws {
        teardownObserversAndItem()
        isStopped = false
        state = .loading

        let asset = AVURLAsset(url: url, options: [AVURLAssetPreferPreciseDurationAndTimingKey: true])
        loadingAsset = asset

        let isPlayable: Bool
        let loadedDuration: CMTime
        let loadedTracks: [AVAssetTrack]
        let characteristics: [AVMediaCharacteristic]
        let chapterLocales: [Locale]

        do {
            (isPlayable, loadedDuration, loadedTracks, characteristics, chapterLocales) = try await asset.load(
                .isPlayable,
                .duration,
                .tracks,
                .availableMediaCharacteristicsWithMediaSelectionOptions,
                .availableChapterLocales
            )
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            if isStopped || Task.isCancelled {
                throw CancellationError()
            }
            let reason = error.localizedDescription
            state = .failed(reason)
            throw MediaLoadError.corruptOrUnplayable(reason)
        }

        try Task.checkCancellation()
        guard !isStopped else { throw CancellationError() }

        guard isPlayable else {
            let reason = String(localized: "error.avFoundationUnsupported")
            state = .failed(reason)
            throw MediaLoadError.corruptOrUnplayable(reason)
        }

        let seconds = loadedDuration.seconds
        duration = (seconds.isFinite && seconds > 0) ? seconds : 0

        await inspectMediaTracks(loadedTracks)
        try Task.checkCancellation()
        guard !isStopped else { throw CancellationError() }

        guard hasVideoTrack || hasAudioTrack else {
            let reason = String(localized: "error.noPlayableTracks")
            state = .failed(reason)
            throw MediaLoadError.corruptOrUnplayable(reason)
        }

        let item = AVPlayerItem(asset: asset)
        item.audioTimePitchAlgorithm = .spectral
        currentItem = item

        await loadSelectionGroups(asset: asset, item: item, characteristics: characteristics)
        await loadChapters(asset: asset, locales: chapterLocales)
        try Task.checkCancellation()
        guard !isStopped else { throw CancellationError() }

        applySubtitleStyling()

        player.replaceCurrentItem(with: item)

        // Wait for item status to become readyToPlay or failed BEFORE installing mid-playback failure observers,
        // ensuring startup errors are thrown cleanly once without spawning duplicate fallback tasks.
        try await waitForItemReadiness(item)
        try Task.checkCancellation()
        guard !isStopped else { throw CancellationError() }

        installObservers(for: item)

        if startPosition > 0.5, duration == 0 || startPosition < duration - 2 {
            await seek(to: startPosition, accurate: true)
            try Task.checkCancellation()
            guard !isStopped else { throw CancellationError() }
        } else {
            currentTime = 0
        }

        delegate?.playerEngineDidUpdateTracks(self)
        delegate?.playerEngine(self, didUpdateTime: currentTime, duration: duration)

        state = .ready
        if autoPlay {
            play()
        } else {
            state = .paused
        }
    }

    public func play() {
        guard !isStopped, currentItem != nil else { return }
        player.playImmediately(atRate: Float(playbackRate))
        state = .playing
    }

    public func pause() {
        guard !isStopped else { return }
        player.pause()
        if case .failed = state { return }
        state = .paused
    }

    public func seek(to time: TimeInterval, accurate: Bool) async {
        guard !isStopped, currentItem != nil else { return }
        let clamped: TimeInterval
        if duration > 0 {
            clamped = min(max(0, time), max(0, duration - 0.1))
        } else {
            clamped = max(0, time)
        }

        // Reflect target timestamp eagerly so rapid cumulative skips & scrubbing never snap backward.
        currentTime = clamped
        delegate?.playerEngine(self, didUpdateTime: currentTime, duration: duration)

        let cmTime = CMTime(seconds: clamped, preferredTimescale: 600)
        let tolerance: CMTime = accurate ? .zero : CMTime(seconds: 0.35, preferredTimescale: 600)
        _ = await player.seek(to: cmTime, toleranceBefore: tolerance, toleranceAfter: tolerance)
        guard !isStopped else { return }
        delegate?.playerEngine(self, didUpdateTime: currentTime, duration: duration)
    }

    public func setRate(_ rate: Double) {
        let clamped = min(max(rate, 0.25), 3.0)
        playbackRate = clamped
        if player.timeControlStatus == .playing || state == .playing {
            player.rate = Float(clamped)
        }
    }

    public func selectAudioTrack(id: String?) {
        guard let item = currentItem, let group = audibleGroup else { return }
        if let id, let option = audibleOptionsByID[id] {
            item.select(option, in: group)
            selectedAudioTrackID = id
        } else {
            item.select(nil, in: group)
            selectedAudioTrackID = nil
        }
        delegate?.playerEngineDidUpdateTracks(self)
    }

    public func selectSubtitleTrack(id: String?) {
        guard let item = currentItem, let group = legibleGroup else { return }
        if let id, let option = legibleOptionsByID[id] {
            item.select(option, in: group)
            selectedSubtitleTrackID = id
        } else {
            item.select(nil, in: group)
            selectedSubtitleTrackID = nil
        }
        applySubtitleStyling()
        delegate?.playerEngineDidUpdateTracks(self)
    }

    public func addExternalSubtitle(url: URL) throws {
        // AVPlayer cannot sideload raw external SRT/ASS files without remuxing/composition.
        // PlaybackSessionController switches seamlessly to MPVPlayerEngine when external subtitles are attached.
        throw MediaLoadError.engineUnavailable(String(localized: "error.externalSubRequiresMPV"))
    }

    public func stepFrame(forward: Bool) {
        guard !isStopped, let item = currentItem else { return }
        player.pause()
        state = .paused
        if forward ? item.canStepForward : item.canStepBackward {
            item.step(byCount: forward ? 1 : -1)
            let stepped = item.currentTime().seconds
            if stepped.isFinite && stepped >= 0 {
                currentTime = stepped
                delegate?.playerEngine(self, didUpdateTime: currentTime, duration: duration)
            }
        }
    }

    public func stop() {
        isStopped = true
        player.pause()
        teardownObserversAndItem()
        player.replaceCurrentItem(with: nil)
        currentTime = 0
        duration = 0
        audioTracks = []
        selectedAudioTrackID = nil
        subtitleTracks = []
        selectedSubtitleTrackID = nil
        chapters = []
        verifiedResolution = nil
        verifiedHDR = .sdr
        hasVideoTrack = false
        hasAudioTrack = false
        videoCodecSummary = nil
        state = .idle
    }

    // MARK: - Track & Metadata Inspection

    private func inspectMediaTracks(_ tracks: [AVAssetTrack]) async {
        hasVideoTrack = false
        hasAudioTrack = false
        verifiedResolution = nil
        verifiedHDR = .sdr
        videoCodecSummary = nil

        var audioCodecByIndex: [Int: (codec: String?, channels: String?)] = [:]
        var audioIndex = 0

        for track in tracks {
            switch track.mediaType {
            case .video:
                hasVideoTrack = true
                if let (naturalSize, transform, descriptions) = try? await track.load(
                    .naturalSize, .preferredTransform, .formatDescriptions
                ) {
                    let transformed = naturalSize.applying(transform)
                    verifiedResolution = MediaMetadataFormatter.resolutionLabel(
                        width: abs(transformed.width),
                        height: abs(transformed.height)
                    )

                    if let firstDesc = descriptions.first {
                        let subType = CMFormatDescriptionGetMediaSubType(firstDesc)
                        videoCodecSummary = Self.videoCodecName(for: subType)
                        verifiedHDR = Self.detectVerifiedHDR(from: firstDesc, subType: subType)
                    }
                }
            case .audio:
                hasAudioTrack = true
                if let descriptions = try? await track.load(.formatDescriptions),
                   let firstDesc = descriptions.first {
                    let subType = CMFormatDescriptionGetMediaSubType(firstDesc)
                    let codec = Self.audioCodecName(for: subType)
                    let asbd = CMAudioFormatDescriptionGetStreamBasicDescription(firstDesc)?.pointee
                    let channels = asbd.flatMap { MediaMetadataFormatter.channelLayoutLabel(channels: Int($0.mChannelsPerFrame)) }
                    audioCodecByIndex[audioIndex] = (codec, channels)
                }
                audioIndex += 1
            default:
                break
            }
        }

        // Preserve audio track codec hints for selection group enrichment.
        cachedAudioCodecHints = audioCodecByIndex
    }

    private var cachedAudioCodecHints: [Int: (codec: String?, channels: String?)] = [:]

    private func loadSelectionGroups(
        asset: AVURLAsset,
        item: AVPlayerItem,
        characteristics: [AVMediaCharacteristic]
    ) async {
        audioTracks = []
        subtitleTracks = []
        audibleOptionsByID = [:]
        legibleOptionsByID = [:]
        audibleGroup = nil
        legibleGroup = nil
        selectedAudioTrackID = nil
        selectedSubtitleTrackID = nil

        if characteristics.contains(.audible),
           let group = try? await asset.loadMediaSelectionGroup(for: .audible) {
            audibleGroup = group
            let currentSelection = item.currentMediaSelection.selectedMediaOption(in: group)

            for (index, option) in group.options.enumerated() {
                let id = "av-audio-\(index)"
                audibleOptionsByID[id] = option
                let hint = cachedAudioCodecHints[index]
                let langCode = option.extendedLanguageTag ?? option.locale?.language.languageCode?.identifier
                let track = AudioTrack(
                    id: id,
                    index: index,
                    title: option.displayName,
                    languageCode: langCode,
                    codec: hint?.codec,
                    channelLayout: hint?.channels,
                    isDefault: option == group.defaultOption
                )
                audioTracks.append(track)
                if option == currentSelection {
                    selectedAudioTrackID = id
                }
            }
        } else if hasAudioTrack {
            // Single audio track without explicit AVMediaSelectionGroup metadata.
            let hint = cachedAudioCodecHints[0]
            let fallbackID = "av-audio-0"
            audioTracks = [
                AudioTrack(
                    id: fallbackID,
                    index: 0,
                    title: String(localized: "tracks.defaultAudio"),
                    languageCode: nil,
                    codec: hint?.codec,
                    channelLayout: hint?.channels,
                    isDefault: true
                ),
            ]
            selectedAudioTrackID = fallbackID
        }

        if characteristics.contains(.legible),
           let group = try? await asset.loadMediaSelectionGroup(for: .legible) {
            legibleGroup = group
            let currentSelection = item.currentMediaSelection.selectedMediaOption(in: group)

            for (index, option) in group.options.enumerated() {
                let id = "av-sub-\(index)"
                legibleOptionsByID[id] = option
                let langCode = option.extendedLanguageTag ?? option.locale?.language.languageCode?.identifier
                let isForced = option.hasMediaCharacteristic(.containsOnlyForcedSubtitles)
                let track = SubtitleTrack(
                    id: id,
                    index: index,
                    title: option.displayName,
                    languageCode: langCode,
                    codec: nil,
                    isExternal: false,
                    isForced: isForced,
                    isDefault: option == group.defaultOption,
                    externalURL: nil
                )
                subtitleTracks.append(track)
                if option == currentSelection {
                    selectedSubtitleTrackID = id
                }
            }
        }
    }

    private func loadChapters(asset: AVURLAsset, locales: [Locale]) async {
        chapters = []
        guard !locales.isEmpty else { return }
        let preferred = Locale.preferredLanguages
        guard let groups = try? await asset.loadChapterMetadataGroups(bestMatchingPreferredLanguages: preferred) else {
            return
        }

        var parsed: [MediaChapter] = []
        for (idx, group) in groups.enumerated() {
            let start = group.timeRange.start.seconds
            let dur = group.timeRange.duration.seconds
            guard start.isFinite, start >= 0 else { continue }
            var title = String(localized: "chapters.fallbackTitle \(idx + 1)")
            for item in group.items where item.commonKey == .commonKeyTitle {
                if let str = try? await item.load(.stringValue), !str.isEmpty {
                    title = str
                    break
                }
            }
            let end = (dur.isFinite && dur > 0) ? start + dur : nil
            parsed.append(MediaChapter(id: "av-ch-\(idx)", title: title, startTime: start, endTime: end))
        }
        chapters = parsed
    }

    private func applySubtitleStyling() {
        guard let item = currentItem else { return }
        let fontPercentage: Int
        switch subtitleSize {
        case .small: fontPercentage = 80
        case .medium: fontPercentage = 100
        case .large: fontPercentage = 135
        }
        let backgroundARGB: [Double] = subtitleBackgroundEnabled ? [0.68, 0.0, 0.0, 0.0] : [0.0, 0.0, 0.0, 0.0]

        let attributes: [String: Any] = [
            kCMTextMarkupAttribute_RelativeFontSize as String: fontPercentage,
            kCMTextMarkupAttribute_ForegroundColorARGB as String: [1.0, 1.0, 1.0, 1.0],
            kCMTextMarkupAttribute_BackgroundColorARGB as String: backgroundARGB,
        ]
        if let rule = AVTextStyleRule(textMarkupAttributes: attributes) {
            item.textStyleRules = [rule]
        }
    }

    // MARK: - Observation & Readiness

    private func waitForItemReadiness(_ item: AVPlayerItem) async throws {
        if item.status == .readyToPlay {
            return
        }
        if item.status == .failed {
            let msg = item.error?.localizedDescription ?? String(localized: "error.corruptFile")
            state = .failed(msg)
            throw MediaLoadError.corruptOrUnplayable(msg)
        }

        defer { activeReadinessWaiter = nil }
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            let waiter = ItemReadinessWaiter(continuation: continuation) { [weak self] failureMessage in
                self?.state = .failed(failureMessage)
            }
            self.activeReadinessWaiter = waiter
            waiter.observe(item: item)
        }
    }
}

@MainActor
private final class ItemReadinessWaiter {
    private var continuation: CheckedContinuation<Void, Error>?
    private var observation: NSKeyValueObservation?
    private let onFailure: @MainActor (String) -> Void

    init(
        continuation: CheckedContinuation<Void, Error>,
        onFailure: @escaping @MainActor (String) -> Void
    ) {
        self.continuation = continuation
        self.onFailure = onFailure
    }

    func observe(item: AVPlayerItem) {
        observation = item.observe(\.status, options: [.new, .initial]) { [weak self] observedItem, _ in
            let status = observedItem.status
            let errMessage = observedItem.error?.localizedDescription
            Task { @MainActor [weak self] in
                self?.handle(status: status, errorMessage: errMessage)
            }
        }
    }

    func cancel() {
        observation?.invalidate()
        observation = nil
        if let cont = continuation {
            continuation = nil
            cont.resume(throwing: CancellationError())
        }
    }

    private func handle(status: AVPlayerItem.Status, errorMessage: String?) {
        guard let cont = continuation else { return }
        switch status {
        case .readyToPlay:
            continuation = nil
            observation?.invalidate()
            observation = nil
            cont.resume()
        case .failed:
            continuation = nil
            observation?.invalidate()
            observation = nil
            let msg = errorMessage ?? String(localized: "error.corruptFile")
            onFailure(msg)
            cont.resume(throwing: MediaLoadError.corruptOrUnplayable(msg))
        case .unknown:
            break
        @unknown default:
            break
        }
    }
}

extension AVFoundationPlayerEngine {

    private func installObservers(for item: AVPlayerItem) {
        let interval = CMTime(seconds: 0.25, preferredTimescale: 600)
        timeObserverToken = player.addPeriodicTimeObserver(forInterval: interval, queue: .main) { [weak self] cmTime in
            let secs = cmTime.seconds
            Task { @MainActor [weak self] in
                guard let self, !self.isStopped else { return }
                if secs.isFinite && secs >= 0 {
                    self.currentTime = secs
                    if let itemDur = self.currentItem?.duration.seconds, itemDur.isFinite, itemDur > 0 {
                        self.duration = itemDur
                    }
                    self.delegate?.playerEngine(self, didUpdateTime: self.currentTime, duration: self.duration)
                }
            }
        }

        let timeControlObs = player.observe(\.timeControlStatus, options: [.new]) { [weak self] player, _ in
            let controlStatus = player.timeControlStatus
            Task { @MainActor [weak self] in
                guard let self, !self.isStopped else { return }
                switch controlStatus {
                case .playing:
                    self.state = .playing
                case .waitingToPlayAtSpecifiedRate:
                    if self.state != .loading {
                        self.state = .buffering
                    }
                case .paused:
                    if self.state != .ended, case .failed = self.state {
                        return
                    } else if self.state != .ended && self.state != .loading && self.state != .idle {
                        self.state = .paused
                    }
                @unknown default:
                    break
                }
            }
        }
        kvoTokens.append(timeControlObs)

        let itemStatusObs = item.observe(\.status, options: [.new]) { [weak self] observed, _ in
            let status = observed.status
            let errMsg = observed.error?.localizedDescription
            Task { @MainActor [weak self] in
                guard let self, !self.isStopped else { return }
                if status == .failed {
                    let msg = errMsg ?? String(localized: "error.playbackFailed")
                    self.state = .failed(msg)
                    self.delegate?.playerEngine(self, didEncounterFallbackWorthyFailure: msg)
                }
            }
        }
        kvoTokens.append(itemStatusObs)

        let endObs = NotificationCenter.default.addObserver(
            forName: .AVPlayerItemDidPlayToEndTime,
            object: item,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self, !self.isStopped else { return }
                if self.duration > 0 {
                    self.currentTime = self.duration
                }
                self.state = .ended
                self.delegate?.playerEngineDidFinishPlayback(self)
            }
        }
        notificationObservers.append(endObs)

        let failToEndObs = NotificationCenter.default.addObserver(
            forName: .AVPlayerItemFailedToPlayToEndTime,
            object: item,
            queue: .main
        ) { [weak self] notification in
            let err = notification.userInfo?[AVPlayerItemFailedToPlayToEndTimeErrorKey] as? NSError
            let msg = err?.localizedDescription ?? String(localized: "error.playbackFailed")
            Task { @MainActor [weak self] in
                guard let self, !self.isStopped else { return }
                self.state = .failed(msg)
                self.delegate?.playerEngine(self, didEncounterFallbackWorthyFailure: msg)
            }
        }
        notificationObservers.append(failToEndObs)
    }

    private func teardownObserversAndItem() {
        activeReadinessWaiter?.cancel()
        activeReadinessWaiter = nil

        loadingAsset?.cancelLoading()
        loadingAsset = nil

        if let token = timeObserverToken {
            player.removeTimeObserver(token)
            timeObserverToken = nil
        }
        for kvo in kvoTokens {
            kvo.invalidate()
        }
        kvoTokens.removeAll()

        for obs in notificationObservers {
            NotificationCenter.default.removeObserver(obs)
        }
        notificationObservers.removeAll()
        currentItem = nil
        cachedAudioCodecHints = [:]
    }

    // MARK: - Verified Codec & HDR Helpers

    private static func detectVerifiedHDR(from desc: CMFormatDescription, subType: FourCharCode) -> VerifiedHDRFormat {
        let fourCC = MediaMetadataFormatter.fourCCString(subType).lowercased()
        if fourCC == "dvh1" || fourCC == "dvhe" || fourCC == "dva1" || fourCC == "dvav" {
            return .dolbyVision
        }
        if let transfer = CMFormatDescriptionGetExtension(
            desc,
            extensionKey: kCMFormatDescriptionExtension_TransferFunction
        ) as? String {
            if transfer == (kCMFormatDescriptionTransferFunction_SMPTE_ST_2084_PQ as String) {
                return .hdr10
            }
            if transfer == (kCMFormatDescriptionTransferFunction_ITU_R_2100_HLG as String) {
                return .hlg
            }
        }
        return .sdr
    }

    private static func videoCodecName(for subType: FourCharCode) -> String {
        switch subType {
        case kCMVideoCodecType_H264: return "H.264"
        case kCMVideoCodecType_HEVC: return "HEVC"
        case kCMVideoCodecType_AV1: return "AV1"
        case kCMVideoCodecType_VP9: return "VP9"
        case kCMVideoCodecType_MPEG2Video: return "MPEG-2"
        case kCMVideoCodecType_MPEG4Video: return "MPEG-4"
        case kCMVideoCodecType_JPEG: return "MJPEG"
        default:
            let cc = MediaMetadataFormatter.fourCCString(subType)
            return cc.isEmpty ? String(localized: "media.genericVideo") : cc.uppercased()
        }
    }

    private static func audioCodecName(for subType: FourCharCode) -> String {
        switch subType {
        case kAudioFormatMPEG4AAC, kAudioFormatMPEG4AAC_HE, kAudioFormatMPEG4AAC_HE_V2: return "AAC"
        case kAudioFormatAC3: return "AC-3"
        case kAudioFormatEnhancedAC3: return "E-AC-3"
        case kAudioFormatAppleLossless: return "ALAC"
        case kAudioFormatFLAC: return "FLAC"
        case kAudioFormatMPEGLayer3: return "MP3"
        case kAudioFormatLinearPCM: return "PCM"
        case kAudioFormatOpus: return "Opus"
        default:
            let cc = MediaMetadataFormatter.fourCCString(subType)
            return cc.isEmpty ? String(localized: "media.genericAudio") : cc.uppercased()
        }
    }
}
