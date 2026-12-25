import AVFoundation
import CoreMedia
import Foundation

/// Container type detected by inspecting actual file header bytes rather than file extension alone.
public enum DetectedContainer: String, Sendable, Equatable {
    case isobmff // MP4 / M4V / MOV / 3GP
    case matroska // MKV
    case webm
    case avi
    case mpegTS // TS / M2TS / MTS
    case mpegPS // MPG / MPEG / VOB
    case flv
    case asfWMV // WMV / ASF
    case realMedia // RMVB / RM
    case ogg // OGV
    case mxf
    case wtv
    case iso9660
    case unknown
}

/// Output of probing container bytes, tracks, codecs, and matching external subtitles.
public struct MediaProbeResult: Sendable {
    public let recommendedEngine: EngineKind
    public let container: DetectedContainer
    public let reason: String
    public let discoveredSubtitles: [ExternalSubtitleCandidate]
}

/// Selects AVFoundation vs libmpv by inspecting actual container magic bytes, tracks, and codec decodability,
/// never trusting file extension alone.
public enum MediaProber {
    /// Inspects container magic bytes directly from the file header (handles renamed extensions accurately).
    public static func sniffContainer(at url: URL) -> DetectedContainer {
        guard let handle = try? FileHandle(forReadingFrom: url) else {
            return .unknown
        }
        defer { try? handle.close() }

        guard let header = try? handle.read(upToCount: 4096), !header.isEmpty else {
            return .unknown
        }

        let detected = sniffContainer(headerBytes: header)
        if detected != .unknown {
            return detected
        }

        // ISO 9660 Primary Volume Descriptor magic "CD001" sits at byte offset 0x8001 (32769).
        if (try? handle.seek(toOffset: 0x8001)) != nil,
           let isoMagic = try? handle.read(upToCount: 5),
           isoMagic == Data([0x43, 0x44, 0x30, 0x30, 0x31]) {
            return .iso9660
        }

        return .unknown
    }

    /// Pure byte-level container detector (directly unit-testable).
    public static func sniffContainer(headerBytes data: Data) -> DetectedContainer {
        let bytes = [UInt8](data)
        guard bytes.count >= 4 else { return .unknown }

        // 1. EBML (Matroska MKV / WebM): 1A 45 DF A3
        if bytes[0] == 0x1A && bytes[1] == 0x45 && bytes[2] == 0xDF && bytes[3] == 0xA3 {
            let prefixString = String(bytes: bytes.prefix(128), encoding: .isoLatin1)?.lowercased() ?? ""
            return prefixString.contains("webm") ? .webm : .matroska
        }

        // 2. ISOBMFF (MP4 / M4V / MOV / 3GP): "ftyp" / "moov" / "mdat" / "wide" / "free" at offset 4
        if bytes.count >= 8 {
            let box = String(bytes: bytes[4..<8], encoding: .ascii)
            if box == "ftyp" || box == "moov" || box == "mdat" || box == "wide" || box == "free" {
                return .isobmff
            }
        }

        // 3. AVI / DivX RIFF: "RIFF" + 4 size bytes + "AVI "
        if bytes.count >= 12,
           bytes[0] == 0x52, bytes[1] == 0x49, bytes[2] == 0x46, bytes[3] == 0x46,
           bytes[8] == 0x41, bytes[9] == 0x56, bytes[10] == 0x49, bytes[11] == 0x20 {
            return .avi
        }

        // 4. FLV: "FLV\x01"
        if bytes[0] == 0x46 && bytes[1] == 0x4C && bytes[2] == 0x56 && bytes[3] == 0x01 {
            return .flv
        }

        // 5. ASF / WMV GUID: 30 26 B2 75 8E 66 CF 11
        if bytes.count >= 8,
           bytes[0] == 0x30, bytes[1] == 0x26, bytes[2] == 0xB2, bytes[3] == 0x75,
           bytes[4] == 0x8E, bytes[5] == 0x66, bytes[6] == 0xCF, bytes[7] == 0x11 {
            return .asfWMV
        }

        // 6. RealMedia / RMVB: ".RMF"
        if bytes[0] == 0x2E && bytes[1] == 0x52 && bytes[2] == 0x4D && bytes[3] == 0x46 {
            return .realMedia
        }

        // 7. Ogg / OGV: "OggS"
        if bytes[0] == 0x4F && bytes[1] == 0x67 && bytes[2] == 0x67 && bytes[3] == 0x53 {
            return .ogg
        }

        // 8. MPEG-PS / VOB / MPG: 00 00 01 BA or 00 00 01 B3
        if bytes[0] == 0x00 && bytes[1] == 0x00 && bytes[2] == 0x01 && (bytes[3] == 0xBA || bytes[3] == 0xB3) {
            return .mpegPS
        }

        // 9. SMPTE MXF KLV partition pack key: 06 0E 2B 34
        if bytes[0] == 0x06 && bytes[1] == 0x0E && bytes[2] == 0x2B && bytes[3] == 0x34 {
            return .mxf
        }

        // 10. WTV GUID: B7 D8 00 20 37 49 DA 11
        if bytes.count >= 8,
           bytes[0] == 0xB7, bytes[1] == 0xD8, bytes[2] == 0x00, bytes[3] == 0x20,
           bytes[4] == 0x37, bytes[5] == 0x49, bytes[6] == 0xDA, bytes[7] == 0x11 {
            return .wtv
        }

        // 11. MPEG-TS (188-byte packets starting with 0x47) or M2TS/MTS (192-byte packets with 0x47 at +4)
        if bytes.count >= 377, bytes[0] == 0x47, bytes[188] == 0x47, bytes[376] == 0x47 {
            return .mpegTS
        }
        if bytes.count >= 389, bytes[4] == 0x47, bytes[196] == 0x47, bytes[388] == 0x47 {
            return .mpegTS
        }

        return .unknown
    }

    /// Probes container bytes, external subtitles, and AVFoundation track decodability to pick the optimal engine.
    public static func probe(url: URL, forceExternalSubtitles: Bool = false) async -> MediaProbeResult {
        let container = sniffContainer(at: url)
        let sidecars = SubtitleDiscovery.discoverSidecars(for: url)

        // Non-ISOBMFF containers always use libmpv directly (MKV, WebM, AVI, TS/M2TS/MTS, WMV, FLV, RMVB, OGV, VOB, MPG, MXF, WTV, ISO).
        guard container == .isobmff else {
            return MediaProbeResult(
                recommendedEngine: .mpv,
                container: container,
                reason: "Container \(container.rawValue) routes to libmpv",
                discoveredSubtitles: sidecars
            )
        }

        // If external sidecar subtitles exist alongside an MP4/MOV, route to libmpv so they render with styling, RTL shaping, and delay control.
        if forceExternalSubtitles || !sidecars.isEmpty {
            return MediaProbeResult(
                recommendedEngine: .mpv,
                container: container,
                reason: "External subtitle sidecars present",
                discoveredSubtitles: sidecars
            )
        }

        // Deep track/codec inspection via AVURLAsset to confirm AVFoundation truly decodes every important track.
        let asset = AVURLAsset(url: url)
        do {
            let (isPlayable, tracks) = try await asset.load(.isPlayable, .tracks)
            guard isPlayable else {
                return MediaProbeResult(
                    recommendedEngine: .mpv,
                    container: container,
                    reason: "AVURLAsset reported not playable",
                    discoveredSubtitles: sidecars
                )
            }

            var hasPlayableVideo = false
            var hasPlayableAudio = false

            for track in tracks {
                let (decodable, descriptions) = try await track.load(.isDecodable, .formatDescriptions)
                if track.mediaType == .video {
                    if !decodable {
                        return MediaProbeResult(
                            recommendedEngine: .mpv,
                            container: container,
                            reason: "Video track not natively decodable by AVFoundation",
                            discoveredSubtitles: sidecars
                        )
                    }
                    if let desc = descriptions.first {
                        let subType = CMFormatDescriptionGetMediaSubType(desc)
                        if Self.videoCodecRequiresMPV(subType) {
                            return MediaProbeResult(
                                recommendedEngine: .mpv,
                                container: container,
                                reason: "Video codec prefers libmpv software/hybrid decode",
                                discoveredSubtitles: sidecars
                            )
                        }
                    }
                    hasPlayableVideo = true
                } else if track.mediaType == .audio {
                    if !decodable {
                        return MediaProbeResult(
                            recommendedEngine: .mpv,
                            container: container,
                            reason: "Audio track not natively decodable by AVFoundation",
                            discoveredSubtitles: sidecars
                        )
                    }
                    if let desc = descriptions.first {
                        let subType = CMFormatDescriptionGetMediaSubType(desc)
                        if Self.audioCodecRequiresMPV(subType) {
                            return MediaProbeResult(
                                recommendedEngine: .mpv,
                                container: container,
                                reason: "Audio codec requires libmpv decoding",
                                discoveredSubtitles: sidecars
                            )
                        }
                    }
                    hasPlayableAudio = true
                } else if track.mediaType == .subtitle || track.mediaType == .text {
                    if !decodable {
                        return MediaProbeResult(
                            recommendedEngine: .mpv,
                            container: container,
                            reason: "Embedded subtitle track not natively decodable by AVFoundation",
                            discoveredSubtitles: sidecars
                        )
                    }
                    if let desc = descriptions.first {
                        let subType = CMFormatDescriptionGetMediaSubType(desc)
                        if Self.subtitleCodecRequiresMPV(subType) {
                            return MediaProbeResult(
                                recommendedEngine: .mpv,
                                container: container,
                                reason: "Embedded styled or bitmap subtitle track prefers libmpv",
                                discoveredSubtitles: sidecars
                            )
                        }
                    }
                }
            }

            guard hasPlayableVideo || hasPlayableAudio else {
                return MediaProbeResult(
                    recommendedEngine: .mpv,
                    container: container,
                    reason: "No AVFoundation-decodable streams found",
                    discoveredSubtitles: sidecars
                )
            }

            return MediaProbeResult(
                recommendedEngine: .avFoundation,
                container: container,
                reason: "Native ISOBMFF with AVFoundation-decodable streams",
                discoveredSubtitles: sidecars
            )
        } catch {
            return MediaProbeResult(
                recommendedEngine: .mpv,
                container: container,
                reason: "AVURLAsset probe failed: \(error.localizedDescription)",
                discoveredSubtitles: sidecars
            )
        }
    }

    private static func videoCodecRequiresMPV(_ subType: FourCharCode) -> Bool {
        // Native AVFoundation codecs on iPhone 13 (A15): H.264, HEVC, Dolby Vision (dvh1/dvhe/dva1/dvav), ProRes, MJPEG.
        // VP9/AV1/MPEG-2/DivX/VC-1 route to libmpv (libdav1d / FFmpeg).
        switch subType {
        case kCMVideoCodecType_VP9, kCMVideoCodecType_AV1, kCMVideoCodecType_MPEG2Video:
            return true
        default:
            return false
        }
    }

    private static func audioCodecRequiresMPV(_ subType: FourCharCode) -> Bool {
        let fourCC = MediaMetadataFormatter.fourCCString(subType).lowercased()
        // DTS, DTS-HD, TrueHD, Vorbis, WMA route to libmpv.
        return fourCC.contains("dts") || fourCC == "mlpa" || fourCC == "trhd" || fourCC == "vorb" || fourCC.hasPrefix("wma")
    }

    /// Detects embedded styled/bitmap subtitle tracks (ASS/SSA/PGS/VobSub) inside MP4/MOV that libmpv renders faithfully.
    public static func subtitleCodecRequiresMPV(_ subType: FourCharCode) -> Bool {
        let fourCC = MediaMetadataFormatter.fourCCString(subType).lowercased()
        return fourCC == "ssa"
            || fourCC == "ass"
            || fourCC == "pgs"
            || fourCC == "hdmv"
            || fourCC == "mp4s"
            || fourCC == "subp"
            || fourCC == "vob"
    }
}
