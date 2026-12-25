import Darwin
import Foundation
import Libmpv
import QuartzCore
import UIKit

/// Top-level C wakeup trampoline guaranteed nonisolated in Swift 6 (never inherits @MainActor executor checks).
private func mpvWakeupTrampoline(_ ctx: UnsafeMutableRawPointer?) {
    guard let ctx else { return }
    let bridgeObj = Unmanaged<MPVWakeupBridge>.fromOpaque(ctx).takeUnretainedValue()
    bridgeObj.signal()
}

/// Custom `CAMetalLayer` protecting against MoltenVK's `1x1` drawableSize reset glitch
/// and dispatching EDR activation safely on the main thread (from official MPVKit iOS demo).
public final class AliPlayMetalLayer: CAMetalLayer, @unchecked Sendable {
    public override var drawableSize: CGSize {
        get { super.drawableSize }
        set {
            if Int(newValue.width) > 1 && Int(newValue.height) > 1 {
                super.drawableSize = newValue
            }
        }
    }

    public override var wantsExtendedDynamicRangeContent: Bool {
        get { super.wantsExtendedDynamicRangeContent }
        set {
            if Thread.isMainThread {
                super.wantsExtendedDynamicRangeContent = newValue
            } else {
                // Non-blocking main-thread dispatch prevents deadlocks if MoltenVK toggles EDR during teardown.
                performSelector(
                    onMainThread: #selector(applyExtendedDynamicRangeNumber(_:)),
                    with: NSNumber(value: newValue),
                    waitUntilDone: false
                )
            }
        }
    }

    @objc private func applyExtendedDynamicRangeNumber(_ enabled: NSNumber) {
        super.wantsExtendedDynamicRangeContent = enabled.boolValue
    }
}

/// Thread-safe handle wrapper for libmpv's C context pointer (thread-safe per mpv/client.h).
private struct SendableMPVHandle: @unchecked Sendable {
    let pointer: OpaquePointer
}

/// Thread-safe wrapper for retained opaque C callback context pointer.
private struct SendableRawPointer: @unchecked Sendable {
    let pointer: UnsafeMutableRawPointer
}

/// Lock-guarded storage for libmpv handle and wakeup callback pointer so teardown is race-free across queues.
private final class MPVHandleBox: @unchecked Sendable {
    private let lock = NSLock()
    private var handle: SendableMPVHandle?
    private var wakeupBridgePtr: SendableRawPointer?

    var currentHandle: SendableMPVHandle? {
        lock.withLock { handle }
    }

    func set(handle: SendableMPVHandle?, wakeupBridgePtr: SendableRawPointer?) {
        lock.withLock {
            self.handle = handle
            self.wakeupBridgePtr = wakeupBridgePtr
        }
    }

    func takeAll() -> (handle: SendableMPVHandle?, wakeupBridgePtr: SendableRawPointer?) {
        lock.withLock {
            defer {
                handle = nil
                wakeupBridgePtr = nil
            }
            return (handle, wakeupBridgePtr)
        }
    }
}

/// Thread-safe bridge held by libmpv's C wakeup callback so teardown can never trigger a dangling pointer.
private final class MPVWakeupBridge: @unchecked Sendable {
    private let lock = NSLock()
    private var handler: (@Sendable () -> Void)?

    init(handler: @escaping @Sendable () -> Void) {
        self.handler = handler
    }

    func signal() {
        let callback = lock.withLock { handler }
        callback?()
    }

    func invalidate() {
        lock.withLock { handler = nil }
    }
}

/// Production libmpv playback engine backed by official `MPVKit` (LGPL v1.1.1 / mpv v0.42.0 / FFmpeg n9.1).
/// Handles MKV, AVI, WebM, TS/M2TS, WMV, FLV, RMVB, OGV, DivX, VOB, MPG, MXF, WTV, ISO,
/// DTS/TrueHD/FLAC/Opus/Vorbis/WMA audio, AV1/VP9/VC-1/HEVC 10-bit video, and styled/Arabic RTL subtitles.
@MainActor
public final class MPVPlayerEngine: PlayerEngine {
    public weak var delegate: (any PlayerEngineDelegate)?

    public let kind: EngineKind = .mpv
    nonisolated public let metalLayer: AliPlayMetalLayer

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

    public var aspectMode: AspectMode = .fit {
        didSet { applyAspectMode() }
    }

    public private(set) var audioTracks: [AudioTrack] = []
    public private(set) var selectedAudioTrackID: String?
    public private(set) var subtitleTracks: [SubtitleTrack] = []
    public private(set) var selectedSubtitleTrackID: String?
    public private(set) var chapters: [MediaChapter] = []

    public var subtitleDelay: TimeInterval = 0 {
        didSet { setDoubleProperty("sub-delay", subtitleDelay) }
    }

    public var subtitleSize: SubtitleSize = .medium {
        didSet { setDoubleProperty("sub-scale", subtitleSize.scaleFactor) }
    }

    public var subtitleBackgroundEnabled: Bool = true {
        didSet { applySubtitleBackground() }
    }

    public private(set) var verifiedResolution: String?
    public private(set) var verifiedHDR: VerifiedHDRFormat = .sdr
    public private(set) var hasVideoTrack: Bool = false
    public private(set) var hasAudioTrack: Bool = false
    public private(set) var videoCodecSummary: String?

    /// libmpv renders directly to CAMetalLayer via MoltenVK; native iOS AVPictureInPictureController
    /// and video AirPlay are not supported on this path, so those HUD buttons stay truthfully hidden.
    public var capabilities: EngineCapabilities {
        EngineCapabilities(
            supportsPictureInPicture: false,
            supportsAirPlay: false,
            supportsFrameStep: true,
            supportsSubtitleDelay: true,
            supportsSubtitleStyling: true
        )
    }

    private let mpvQueue = DispatchQueue(label: "com.ali.aliplay.mpv.engine", qos: .userInitiated)
    private let handleBox = MPVHandleBox()
    private var wakeupBridge: MPVWakeupBridge?
    private var pendingStartPosition: TimeInterval = 0
    private var pendingAutoPlay: Bool = true
    private var pendingExternalSubtitles: [ExternalSubtitleCandidate] = []
    private var loadContinuation: CheckedContinuation<Void, Error>?
    private var isStopped = false
    private var isBackgrounded = false
    private var backgroundAudioEnabled = true
    private var savedVideoTrackForBackground: String = "auto"
    private var subtitleScratchDir: URL

    public init() {
        let layer = AliPlayMetalLayer()
        layer.framebufferOnly = true
        layer.backgroundColor = UIColor.black.cgColor
        self.metalLayer = layer
        self.subtitleScratchDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("AliPlay-Subs-\(UUID().uuidString)", isDirectory: true)
    }

    deinit {
        let (handleToDestroy, rawBridgePtr) = handleBox.takeAll()
        if let handle = handleToDestroy {
            destroyHandleAsync(handle: handle, rawBridgePtr: rawBridgePtr, scratchDir: nil)
        } else if let rawBridgePtr {
            Unmanaged<MPVWakeupBridge>.fromOpaque(rawBridgePtr.pointer).release()
        }
    }

    public func setBackgroundAudioEnabled(_ enabled: Bool) {
        backgroundAudioEnabled = enabled
    }

    /// Configures initial background state before `load(...)` so playlist transitions in the background
    /// initialize libmpv with `vid=no` and never submit Metal/MoltenVK GPU work while suspended.
    public func setInitiallyBackgrounded(_ backgrounded: Bool) {
        isBackgrounded = backgrounded
    }

    /// Stops Metal/MoltenVK GPU rendering when backgrounded to avoid iOS background GPU termination,
    /// while seamlessly continuing audio playback when `backgroundAudioEnabled` is true.
    public func handleAppBackgroundStateChanged(isBackgrounded: Bool) {
        self.isBackgrounded = isBackgrounded
        guard !isStopped, handleBox.currentHandle != nil else { return }
        if isBackgrounded {
            if !backgroundAudioEnabled {
                pause()
            }
            savedVideoTrackForBackground = getStringPropertySync("vid") ?? "auto"
            setStringProperty("vid", "no")
        } else {
            let restore = savedVideoTrackForBackground.isEmpty || savedVideoTrackForBackground == "no"
                ? "auto"
                : savedVideoTrackForBackground
            setStringProperty("vid", restore)
        }
    }

    /// Applies pinch-zoom and pan offsets cleanly inside libmpv's GPU renderer.
    public func setZoomAndPan(scale: Double, panX: Double, panY: Double) {
        let clampedScale = min(max(scale, 1.0), 3.0)
        let log2Zoom = log2(clampedScale)
        setDoubleProperty("video-zoom", log2Zoom)
        setDoubleProperty("video-pan-x", min(max(panX, -0.5), 0.5))
        setDoubleProperty("video-pan-y", min(max(panY, -0.5), 0.5))
    }

    /// Captures the currently decoded raw video frame (without subtitles/OSD) as JPEG data for the Recents thumbnail cache.
    public func captureThumbnailData() async -> Data? {
        guard !isStopped, !isBackgrounded, hasVideoTrack, let handle = handleBox.currentHandle else {
            return nil
        }
        let tempURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("aliplay-thumb-\(UUID().uuidString).jpg")
        return await captureThumbnailOnQueue(handle: handle, tempURL: tempURL)
    }

    private nonisolated func captureThumbnailOnQueue(handle: SendableMPVHandle, tempURL: URL) async -> Data? {
        await withCheckedContinuation { continuation in
            mpvQueue.async {
                let args = ["screenshot-to-file", tempURL.path, "video"]
                var cArgs: [UnsafePointer<CChar>?] = args.map { UnsafePointer<CChar>(strdup($0)) }
                cArgs.append(nil)
                defer {
                    for ptr in cArgs where ptr != nil {
                        free(UnsafeMutablePointer(mutating: ptr!))
                    }
                    try? FileManager.default.removeItem(at: tempURL)
                }
                let result = mpv_command(handle.pointer, &cArgs)
                if result >= 0, let data = try? Data(contentsOf: tempURL), !data.isEmpty {
                    continuation.resume(returning: data)
                } else {
                    continuation.resume(returning: nil)
                }
            }
        }
    }

    public func queueInitialExternalSubtitles(_ candidates: [ExternalSubtitleCandidate]) {
        pendingExternalSubtitles = candidates
    }

    public func load(url: URL, startPosition: TimeInterval, autoPlay: Bool) async throws {
        // Preserve any external subtitles queued right before load() across internal reset.
        let queuedSubtitles = pendingExternalSubtitles
        stop()
        isStopped = false
        pendingExternalSubtitles = queuedSubtitles
        subtitleScratchDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("AliPlay-Subs-\(UUID().uuidString)", isDirectory: true)
        state = .loading
        pendingStartPosition = startPosition
        pendingAutoPlay = autoPlay

        try initializeMPVHandle()

        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            self.loadContinuation = continuation
            self.sendCommand("loadfile", args: [url.path, "replace"])
        }
    }

    public func play() {
        guard !isStopped, handleBox.currentHandle != nil else { return }
        setFlagProperty("pause", false)
        state = .playing
    }

    public func pause() {
        guard !isStopped, handleBox.currentHandle != nil else { return }
        setFlagProperty("pause", true)
        if case .failed = state { return }
        state = .paused
    }

    public func seek(to time: TimeInterval, accurate: Bool) async {
        guard !isStopped, handleBox.currentHandle != nil else { return }
        let clamped: TimeInterval
        if duration > 0 {
            clamped = min(max(0, time), max(0, duration - 0.1))
        } else {
            clamped = max(0, time)
        }
        let mode = accurate ? "absolute+exact" : "absolute+keyframes"
        sendCommand("seek", args: [String(format: "%.3f", clamped), mode])
        currentTime = clamped
        delegate?.playerEngine(self, didUpdateTime: currentTime, duration: duration)
    }

    public func setRate(_ rate: Double) {
        let clamped = min(max(rate, 0.25), 3.0)
        playbackRate = clamped
        setDoubleProperty("speed", clamped)
    }

    public func selectAudioTrack(id: String?) {
        guard handleBox.currentHandle != nil else { return }
        if let id, let numericID = Self.extractNumericTrackID(from: id) {
            setStringProperty("aid", "\(numericID)")
            selectedAudioTrackID = id
        } else {
            setStringProperty("aid", "no")
            selectedAudioTrackID = nil
        }
        delegate?.playerEngineDidUpdateTracks(self)
    }

    public func selectSubtitleTrack(id: String?) {
        guard handleBox.currentHandle != nil else { return }
        if let id, let numericID = Self.extractNumericTrackID(from: id) {
            setStringProperty("sid", "\(numericID)")
            selectedSubtitleTrackID = id
        } else {
            setStringProperty("sid", "no")
            selectedSubtitleTrackID = nil
        }
        delegate?.playerEngineDidUpdateTracks(self)
    }

    public func addExternalSubtitle(url: URL) throws {
        guard !isStopped, handleBox.currentHandle != nil else {
            throw MediaLoadError.engineUnavailable(String(localized: "error.playbackFailed"))
        }
        let readableURL = try SubtitleDiscovery.prepareReadableSubtitleURL(
            from: url,
            scratchDirectory: subtitleScratchDir
        )
        sendCommand("sub-add", args: [readableURL.path, "select"])
        // Refresh track list shortly after mpv registers the new subtitle stream.
        Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(150))
            self?.refreshTracksAndChapters()
        }
    }

    public func stepFrame(forward: Bool) {
        guard !isStopped, handleBox.currentHandle != nil else { return }
        pause()
        sendCommand(forward ? "frame-step" : "frame-back-step", args: [])
    }

    public func stop() {
        isStopped = true
        if let cont = loadContinuation {
            loadContinuation = nil
            cont.resume(throwing: CancellationError())
        }

        let (handleToDestroy, rawBridgePtr) = handleBox.takeAll()

        let bridge = wakeupBridge
        wakeupBridge = nil
        bridge?.invalidate()

        let scratchDirToRemove = subtitleScratchDir

        if let handle = handleToDestroy {
            destroyHandleAsync(handle: handle, rawBridgePtr: rawBridgePtr, scratchDir: scratchDirToRemove)
        } else {
            if let rawBridgePtr {
                Unmanaged<MPVWakeupBridge>.fromOpaque(rawBridgePtr.pointer).release()
            }
            try? FileManager.default.removeItem(at: scratchDirToRemove)
        }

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
        pendingExternalSubtitles = []
        state = .idle
    }

    /// Destroys a libmpv handle asynchronously on `mpvQueue` without capturing `self` or inheriting
    /// `@MainActor` isolation, keeping `metalLayer` alive until MoltenVK finishes tearing down.
    private nonisolated func destroyHandleAsync(
        handle: SendableMPVHandle,
        rawBridgePtr: SendableRawPointer?,
        scratchDir: URL?
    ) {
        mpv_set_wakeup_callback(handle.pointer, nil, nil)
        let retainedLayer = metalLayer
        mpvQueue.async {
            withExtendedLifetime(retainedLayer) {
                mpv_terminate_destroy(handle.pointer)
            }
            if let rawBridgePtr {
                Unmanaged<MPVWakeupBridge>.fromOpaque(rawBridgePtr.pointer).release()
            }
            if let scratchDir {
                try? FileManager.default.removeItem(at: scratchDir)
            }
        }
    }

    // MARK: - libmpv Initialization

    private func initializeMPVHandle() throws {
        // libmpv requires C numeric locale so decimal parsing works reliably under Arabic and European locales.
        setlocale(LC_NUMERIC, "C")

        guard let handle = mpv_create() else {
            throw MediaLoadError.engineUnavailable(String(localized: "error.mpvInitFailed"))
        }

        // Bind CAMetalLayer pointer via wid option (MPVKit MoltenVK patch).
        var layerPtr = Int64(bitPattern: UInt64(UInt(bitPattern: Unmanaged.passUnretained(metalLayer).toOpaque())))
        mpv_set_option(handle, "wid", MPV_FORMAT_INT64, &layerPtr)

        mpv_set_option_string(handle, "vo", "gpu-next")
        mpv_set_option_string(handle, "gpu-api", "vulkan")
        mpv_set_option_string(handle, "gpu-context", "moltenvk")

#if targetEnvironment(simulator)
        mpv_set_option_string(handle, "hwdec", "no")
#else
        mpv_set_option_string(handle, "hwdec", "videotoolbox")
#endif

        // Preserve native HDR/EDR where display & MoltenVK support it; accurate libplacebo/libdovi tone mapping otherwise.
        mpv_set_option_string(handle, "target-colorspace-hint", "yes")
        mpv_set_option_string(handle, "tone-mapping", "auto")
        mpv_set_option_string(handle, "hdr-compute-peak", "auto")
        mpv_set_option_string(handle, "video-rotate", "auto")
        mpv_set_option_string(handle, "keep-open", "yes")
        mpv_set_option_string(handle, "audio-pitch-correction", "yes")
        // Prevent mpv's ao_audiounit from setting AVAudioSessionCategoryOptionMixWithOthers,
        // which otherwise disables iOS Lock-Screen Now Playing and Remote Commands (MPVKit #71).
        mpv_set_option_string(handle, "audio-exclusive", "yes")

        // Subtitle configuration: UTF-8 first with Windows-1256 Arabic fallback, full ASS/SSA styling + RTL HarfBuzz/FriBidi.
        mpv_set_option_string(handle, "sub-auto", "no")
        mpv_set_option_string(handle, "subs-match-os-language", "yes")
        mpv_set_option_string(handle, "subs-fallback", "yes")
        mpv_set_option_string(handle, "sub-codepage", "utf8:cp1256")
        mpv_set_option_string(handle, "sub-ass-force-margins", "yes")

        // Respect initial paused/speed/subtitle/background state before opening media.
        mpv_set_option_string(handle, "pause", pendingAutoPlay ? "no" : "yes")
        mpv_set_option_string(handle, "speed", String(format: "%.2f", playbackRate))
        mpv_set_option_string(handle, "sub-scale", String(format: "%.2f", subtitleSize.scaleFactor))
        mpv_set_option_string(handle, "sub-delay", String(format: "%.2f", subtitleDelay))
        mpv_set_option_string(handle, "sub-back-color", subtitleBackgroundEnabled ? "#AA000000" : "#00000000")

        if isBackgrounded {
            savedVideoTrackForBackground = "auto"
            mpv_set_option_string(handle, "vid", "no")
        }

        if pendingStartPosition > 0.5 {
            mpv_set_option_string(handle, "start", String(format: "%.3f", pendingStartPosition))
        }

        let status = mpv_initialize(handle)
        guard status >= 0 else {
            let errText = String(cString: mpv_error_string(status))
            mpv_terminate_destroy(handle)
            throw MediaLoadError.engineUnavailable(errText)
        }

        // Observe live properties for HUD synchronization.
        mpv_observe_property(handle, 0, "time-pos", MPV_FORMAT_DOUBLE)
        mpv_observe_property(handle, 0, "duration", MPV_FORMAT_DOUBLE)
        mpv_observe_property(handle, 0, "pause", MPV_FORMAT_FLAG)
        mpv_observe_property(handle, 0, "paused-for-cache", MPV_FORMAT_FLAG)
        mpv_observe_property(handle, 0, "eof-reached", MPV_FORMAT_FLAG)
        mpv_observe_property(handle, 0, "track-list/count", MPV_FORMAT_INT64)
        mpv_observe_property(handle, 0, "video-params/w", MPV_FORMAT_DOUBLE)
        mpv_observe_property(handle, 0, "video-params/sig-peak", MPV_FORMAT_DOUBLE)
        mpv_observe_property(handle, 0, "video-params/gamma", MPV_FORMAT_STRING)
        mpv_observe_property(handle, 0, "video-params/colormatrix", MPV_FORMAT_STRING)

        let bridge = makeWakeupBridge()
        wakeupBridge = bridge
        let rawPtr = Unmanaged.passRetained(bridge).toOpaque()
        let sendableHandle = SendableMPVHandle(pointer: handle)
        let sendableRawPtr = SendableRawPointer(pointer: rawPtr)
        handleBox.set(handle: sendableHandle, wakeupBridgePtr: sendableRawPtr)
        installWakeupCallback(handle: sendableHandle, rawPtr: sendableRawPtr)

        applyAspectMode()
    }

    private nonisolated func makeWakeupBridge() -> MPVWakeupBridge {
        MPVWakeupBridge { [weak self] in
            self?.scheduleEventDrain()
        }
    }

    private nonisolated func installWakeupCallback(
        handle: SendableMPVHandle,
        rawPtr: SendableRawPointer
    ) {
        mpv_set_wakeup_callback(handle.pointer, mpvWakeupTrampoline, rawPtr.pointer)
    }

    // MARK: - Event Pump

    private nonisolated func scheduleEventDrain() {
        mpvQueue.async { [weak self] in
            self?.drainEventsOnMPVQueue()
        }
    }

    private nonisolated func drainEventsOnMPVQueue() {
        guard let handle = handleBox.currentHandle else { return }
        while true {
            guard handleBox.currentHandle != nil else { break }
            guard let eventPtr = mpv_wait_event(handle.pointer, 0) else { break }
            let event = eventPtr.pointee
            if event.event_id == MPV_EVENT_NONE {
                break
            }

            switch event.event_id {
            case MPV_EVENT_FILE_LOADED:
                Task { @MainActor [weak self] in
                    self?.handleFileLoaded()
                }
            case MPV_EVENT_END_FILE:
                if let endPtr = event.data?.assumingMemoryBound(to: mpv_event_end_file.self) {
                    let reason = endPtr.pointee.reason
                    let errorCode = endPtr.pointee.error
                    let errorStr = errorCode < 0 ? String(cString: mpv_error_string(errorCode)) : nil
                    Task { @MainActor [weak self] in
                        self?.handleEndFile(reason: reason, errorMessage: errorStr)
                    }
                }
            case MPV_EVENT_PROPERTY_CHANGE:
                if let propPtr = event.data?.assumingMemoryBound(to: mpv_event_property.self) {
                    let prop = propPtr.pointee
                    let name = prop.name.map { String(cString: $0) } ?? ""
                    let format = prop.format
                    var doubleVal: Double?
                    var boolVal: Bool?
                    var intVal: Int64?

                    if let data = prop.data {
                        switch format {
                        case MPV_FORMAT_DOUBLE:
                            doubleVal = data.assumingMemoryBound(to: Double.self).pointee
                        case MPV_FORMAT_FLAG:
                            boolVal = data.assumingMemoryBound(to: Int32.self).pointee != 0
                        case MPV_FORMAT_INT64:
                            intVal = data.assumingMemoryBound(to: Int64.self).pointee
                        default:
                            break
                        }
                    }

                    let capturedDouble = doubleVal
                    let capturedBool = boolVal
                    let capturedInt = intVal

                    Task { @MainActor [weak self] in
                        self?.handlePropertyChange(
                            name: name,
                            doubleVal: capturedDouble,
                            boolVal: capturedBool,
                            intVal: capturedInt
                        )
                    }
                }
            case MPV_EVENT_SHUTDOWN:
                return
            default:
                break
            }
        }
    }

    private func handleFileLoaded() {
        guard !isStopped else { return }

        // Attach any auto-discovered sidecar subtitles cleanly (UTF-8 / Windows-1256 normalized).
        let sidecars = pendingExternalSubtitles
        pendingExternalSubtitles = []
        var attachedSidecarCount = 0
        for (index, candidate) in sidecars.enumerated() {
            if let preparedURL = try? SubtitleDiscovery.prepareReadableSubtitleURL(
                from: candidate.url,
                scratchDirectory: subtitleScratchDir
            ) {
                let flag = index == 0 ? "select" : "auto"
                var args = [preparedURL.path, flag, candidate.displayTitle]
                if let lang = candidate.languageCode, !lang.isEmpty {
                    args.append(lang)
                }
                sendCommand("sub-add", args: args)
                attachedSidecarCount += 1
            }
        }

        if let dur = getDoublePropertySync("duration"), dur.isFinite, dur > 0 {
            duration = dur
        }
        if let pos = getDoublePropertySync("time-pos"), pos.isFinite, pos >= 0 {
            currentTime = pos
        }

        refreshVerifiedVideoMetadata(notifyDelegateIfChanged: false)
        refreshTracksAndChapters()

        if attachedSidecarCount > 0 {
            Task { @MainActor [weak self] in
                try? await Task.sleep(for: .milliseconds(150))
                self?.refreshTracksAndChapters()
            }
        }

        if let cont = loadContinuation {
            loadContinuation = nil
            cont.resume()
        }

        delegate?.playerEngine(self, didUpdateTime: currentTime, duration: duration)
        state = pendingAutoPlay ? .playing : .paused
    }

    private func handleEndFile(reason: mpv_end_file_reason, errorMessage: String?) {
        guard !isStopped else { return }
        switch reason {
        case MPV_END_FILE_REASON_ERROR:
            let message = errorMessage ?? String(localized: "error.corruptFile")
            state = .failed(message)
            if let cont = loadContinuation {
                loadContinuation = nil
                cont.resume(throwing: MediaLoadError.corruptOrUnplayable(message))
            }
        case MPV_END_FILE_REASON_EOF:
            state = .ended
            delegate?.playerEngineDidFinishPlayback(self)
        default:
            break
        }
    }

    private func handlePropertyChange(name: String, doubleVal: Double?, boolVal: Bool?, intVal: Int64?) {
        guard !isStopped else { return }
        switch name {
        case "time-pos":
            if let t = doubleVal, t.isFinite, t >= 0 {
                currentTime = t
                delegate?.playerEngine(self, didUpdateTime: currentTime, duration: duration)
            }
        case "duration":
            if let d = doubleVal, d.isFinite, d > 0 {
                duration = d
                delegate?.playerEngine(self, didUpdateTime: currentTime, duration: duration)
            }
        case "pause":
            if let isPaused = boolVal {
                if state != .loading && state != .ended {
                    state = isPaused ? .paused : .playing
                }
            }
        case "paused-for-cache":
            if let buffering = boolVal {
                if buffering {
                    state = .buffering
                } else if state == .buffering {
                    let isPaused = getFlagPropertySync("pause")
                    state = isPaused ? .paused : .playing
                }
            }
        case "eof-reached":
            if boolVal == true && state != .ended {
                if duration > 0 { currentTime = duration }
                state = .ended
                delegate?.playerEngineDidFinishPlayback(self)
            }
        case "track-list/count":
            if (intVal ?? 0) > 0 {
                refreshVerifiedVideoMetadata(notifyDelegateIfChanged: false)
                refreshTracksAndChapters()
            }
        case "video-params/w", "video-params/sig-peak", "video-params/gamma", "video-params/colormatrix":
            refreshVerifiedVideoMetadata(notifyDelegateIfChanged: true)
        default:
            break
        }
    }

    // MARK: - Tracks, Chapters & Verified Metadata

    private struct MPVTrackJSON: Decodable {
        let id: Int
        let type: String
        let title: String?
        let lang: String?
        let codec: String?
        let selected: Bool?
        let isDefault: Bool?
        let forced: Bool?
        let external: Bool?
        let externalFilename: String?
        let demuxChannelCount: Int?
        let demuxChannels: String?

        enum CodingKeys: String, CodingKey {
            case id, type, title, lang, codec, selected, forced, external
            case isDefault = "default"
            case externalFilename = "external-filename"
            case demuxChannelCount = "demux-channel-count"
            case demuxChannels = "demux-channels"
        }
    }

    private struct MPVChapterJSON: Decodable {
        let title: String?
        let time: Double
    }

    private func refreshTracksAndChapters() {
        guard !isStopped, handleBox.currentHandle != nil else { return }

        if let jsonStr = getStringPropertySync("track-list"),
           let data = jsonStr.data(using: .utf8),
           let decoded = try? JSONDecoder().decode([MPVTrackJSON].self, from: data) {
            var parsedAudio: [AudioTrack] = []
            var parsedSubs: [SubtitleTrack] = []
            var activeAudioID: String?
            var activeSubID: String?
            var foundVideo = false

            for item in decoded {
                switch item.type {
                case "video":
                    foundVideo = true
                case "audio":
                    let trackID = "mpv-audio-\(item.id)"
                    let channels = Self.formatChannels(count: item.demuxChannelCount, layout: item.demuxChannels)
                    let codec = item.codec.map(Self.prettyCodecName)
                    parsedAudio.append(
                        AudioTrack(
                            id: trackID,
                            index: item.id,
                            title: item.title,
                            languageCode: item.lang,
                            codec: codec,
                            channelLayout: channels,
                            isDefault: item.isDefault ?? false
                        )
                    )
                    if item.selected == true {
                        activeAudioID = trackID
                    }
                case "sub":
                    let trackID = "mpv-sub-\(item.id)"
                    let codec = item.codec.map(Self.prettyCodecName)
                    parsedSubs.append(
                        SubtitleTrack(
                            id: trackID,
                            index: item.id,
                            title: item.title,
                            languageCode: item.lang,
                            codec: codec,
                            isExternal: item.external ?? false,
                            isForced: item.forced ?? false,
                            isDefault: item.isDefault ?? false,
                            externalURL: item.externalFilename.map { URL(fileURLWithPath: $0) }
                        )
                    )
                    if item.selected == true {
                        activeSubID = trackID
                    }
                default:
                    break
                }
            }

            hasVideoTrack = foundVideo
            hasAudioTrack = !parsedAudio.isEmpty
            audioTracks = parsedAudio
            selectedAudioTrackID = activeAudioID
            subtitleTracks = parsedSubs
            selectedSubtitleTrackID = activeSubID
        }

        if let chapterStr = getStringPropertySync("chapter-list"),
           let data = chapterStr.data(using: .utf8),
           let decoded = try? JSONDecoder().decode([MPVChapterJSON].self, from: data) {
            chapters = decoded.enumerated().map { idx, ch in
                let nextTime = (idx + 1 < decoded.count) ? decoded[idx + 1].time : nil
                let fallbackTitle = String(localized: "chapters.fallbackTitle \(idx + 1)")
                let title = (ch.title?.isEmpty == false) ? (ch.title ?? fallbackTitle) : fallbackTitle
                return MediaChapter(
                    id: "mpv-ch-\(idx)",
                    title: title,
                    startTime: max(0, ch.time),
                    endTime: nextTime
                )
            }
        }

        delegate?.playerEngineDidUpdateTracks(self)
    }

    private func refreshVerifiedVideoMetadata(notifyDelegateIfChanged: Bool) {
        guard !isStopped, handleBox.currentHandle != nil else { return }

        let prevResolution = verifiedResolution
        let prevHDR = verifiedHDR
        let prevCodec = videoCodecSummary

        if let w = getDoublePropertySync("video-params/w"),
           let h = getDoublePropertySync("video-params/h"),
           w > 0, h > 0 {
            verifiedResolution = MediaMetadataFormatter.resolutionLabel(width: w, height: h)
        }

        if let codec = getStringPropertySync("video-codec"), !codec.isEmpty {
            videoCodecSummary = Self.prettyCodecName(codec)
        }

        // Only report HDR badges when genuinely confirmed by mpv video-params.
        let gamma = (getStringPropertySync("video-params/gamma") ?? "").lowercased()
        let colormatrix = (getStringPropertySync("video-params/colormatrix") ?? "").lowercased()
        let sigPeak = getDoublePropertySync("video-params/sig-peak") ?? 1.0

        if colormatrix == "dolbyvision" {
            verifiedHDR = .dolbyVision
        } else if gamma == "pq" && sigPeak > 1.0 {
            verifiedHDR = .hdr10
        } else if gamma == "hlg" {
            verifiedHDR = .hlg
        } else {
            verifiedHDR = .sdr
        }

        if notifyDelegateIfChanged,
           (verifiedResolution != prevResolution || verifiedHDR != prevHDR || videoCodecSummary != prevCodec) {
            delegate?.playerEngineDidUpdateTracks(self)
        }
    }

    // MARK: - Option & Command Helpers

    private func applyAspectMode() {
        guard handleBox.currentHandle != nil else { return }
        // Always reset user pinch/pan offsets when switching aspect modes cleanly.
        setDoubleProperty("video-pan-x", 0.0)
        setDoubleProperty("video-pan-y", 0.0)
        switch aspectMode {
        case .fit:
            setDoubleProperty("panscan", 0.0)
            setDoubleProperty("video-zoom", 0.0)
        case .fill:
            setDoubleProperty("panscan", 1.0)
            setDoubleProperty("video-zoom", 0.0)
        case .cropZoom:
            setDoubleProperty("panscan", 1.0)
            setDoubleProperty("video-zoom", 0.15)
        }
    }

    private func applySubtitleBackground() {
        setStringProperty("sub-back-color", subtitleBackgroundEnabled ? "#AA000000" : "#00000000")
    }

    private nonisolated func sendCommand(_ command: String, args: [String]) {
        guard let handle = handleBox.currentHandle else { return }
        let fullArgs = [command] + args
        mpvQueue.async {
            var cArgs: [UnsafePointer<CChar>?] = fullArgs.map { UnsafePointer<CChar>(strdup($0)) }
            cArgs.append(nil)
            defer {
                for ptr in cArgs where ptr != nil {
                    free(UnsafeMutablePointer(mutating: ptr!))
                }
            }
            _ = mpv_command(handle.pointer, &cArgs)
        }
    }

    private nonisolated func setStringProperty(_ name: String, _ value: String) {
        guard let handle = handleBox.currentHandle else { return }
        mpvQueue.async {
            _ = mpv_set_property_string(handle.pointer, name, value)
        }
    }

    private nonisolated func setDoubleProperty(_ name: String, _ value: Double) {
        guard let handle = handleBox.currentHandle else { return }
        mpvQueue.async {
            var mutableValue = value
            _ = mpv_set_property(handle.pointer, name, MPV_FORMAT_DOUBLE, &mutableValue)
        }
    }

    private nonisolated func setFlagProperty(_ name: String, _ value: Bool) {
        guard let handle = handleBox.currentHandle else { return }
        mpvQueue.async {
            var flag: Int32 = value ? 1 : 0
            _ = mpv_set_property(handle.pointer, name, MPV_FORMAT_FLAG, &flag)
        }
    }

    private func getStringPropertySync(_ name: String) -> String? {
        guard let handle = handleBox.currentHandle else { return nil }
        guard let cStr = mpv_get_property_string(handle.pointer, name) else { return nil }
        defer { mpv_free(cStr) }
        return String(cString: cStr)
    }

    private func getDoublePropertySync(_ name: String) -> Double? {
        guard let handle = handleBox.currentHandle else { return nil }
        var val: Double = 0
        guard mpv_get_property(handle.pointer, name, MPV_FORMAT_DOUBLE, &val) >= 0 else { return nil }
        return val
    }

    private func getFlagPropertySync(_ name: String) -> Bool {
        guard let handle = handleBox.currentHandle else { return false }
        var val: Int32 = 0
        guard mpv_get_property(handle.pointer, name, MPV_FORMAT_FLAG, &val) >= 0 else { return false }
        return val != 0
    }

    private static func extractNumericTrackID(from id: String) -> Int? {
        id.split(separator: "-").last.flatMap { Int($0) }
    }

    private static func formatChannels(count: Int?, layout: String?) -> String? {
        if let layout, !layout.isEmpty {
            switch layout.lowercased() {
            case "mono": return MediaMetadataFormatter.channelLayoutLabel(channels: 1)
            case "stereo": return MediaMetadataFormatter.channelLayoutLabel(channels: 2)
            case "5.1", "5.1(side)": return "5.1"
            case "7.1": return "7.1"
            default: break
            }
        }
        guard let count, count > 0 else { return nil }
        return MediaMetadataFormatter.channelLayoutLabel(channels: count)
    }

    private static func prettyCodecName(_ raw: String) -> String {
        let lower = raw.lowercased()
        if lower.contains("hevc") || lower.contains("h265") { return "HEVC" }
        if lower.contains("h264") || lower.contains("avc") { return "H.264" }
        if lower.contains("av1") || lower.contains("dav1d") { return "AV1" }
        if lower.contains("vp9") { return "VP9" }
        if lower.contains("mpeg2") { return "MPEG-2" }
        if lower.contains("mpeg4") { return "MPEG-4" }
        if lower.contains("vc1") { return "VC-1" }
        if lower.contains("wmv") { return "WMV" }
        if lower.contains("mjpeg") { return "MJPEG" }
        if lower.contains("truehd") { return "TrueHD" }
        if lower.contains("dts") { return "DTS" }
        if lower.contains("eac3") { return "E-AC-3" }
        if lower.contains("ac3") { return "AC-3" }
        if lower.contains("flac") { return "FLAC" }
        if lower.contains("opus") { return "Opus" }
        if lower.contains("vorbis") { return "Vorbis" }
        if lower.contains("aac") { return "AAC" }
        if lower.contains("mp3") { return "MP3" }
        if lower.contains("pcm") { return "PCM" }
        if lower.contains("wma") { return "WMA" }
        if lower.contains("ass") || lower.contains("ssa") { return "ASS" }
        if lower.contains("subrip") || lower == "srt" { return "SRT" }
        if lower.contains("hdmv_pgs") || lower.contains("pgs") { return "PGS" }
        if lower.contains("dvd_subtitle") || lower.contains("vobsub") { return "VobSub" }
        return raw.uppercased()
    }
}
