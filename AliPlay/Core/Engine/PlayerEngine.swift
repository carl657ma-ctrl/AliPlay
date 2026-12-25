import Foundation

/// Unified playback engine abstraction backed by AVFoundation (native Apple formats)
/// and libmpv via MPVKit (MKV, AVI, WebM, DTS, TrueHD, styled ASS/SSA, etc.).
@MainActor
public protocol PlayerEngine: AnyObject {
    var kind: EngineKind { get }
    var capabilities: EngineCapabilities { get }
    var state: PlaybackState { get }
    var currentTime: TimeInterval { get }
    var duration: TimeInterval { get }
    var playbackRate: Double { get }
    var aspectMode: AspectMode { get set }
    var audioTracks: [AudioTrack] { get }
    var selectedAudioTrackID: String? { get }
    var subtitleTracks: [SubtitleTrack] { get }
    var selectedSubtitleTrackID: String? { get }
    var chapters: [MediaChapter] { get }
    var subtitleDelay: TimeInterval { get set }
    var subtitleSize: SubtitleSize { get set }
    var subtitleBackgroundEnabled: Bool { get set }

    func load(url: URL, startPosition: TimeInterval, autoPlay: Bool) async throws
    func play()
    func pause()
    func seek(to time: TimeInterval, accurate: Bool) async
    func setRate(_ rate: Double)
    func selectAudioTrack(id: String?)
    func selectSubtitleTrack(id: String?)
    func addExternalSubtitle(url: URL) throws
    func stepFrame(forward: Bool)
    func stop()
}
