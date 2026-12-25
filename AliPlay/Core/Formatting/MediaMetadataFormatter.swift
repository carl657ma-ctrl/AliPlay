import CoreMedia
import Foundation

/// Shared, localized media metadata formatting helpers used by both AVFoundationPlayerEngine and MPVPlayerEngine.
public enum MediaMetadataFormatter: Sendable {
    /// Maps verified pixel dimensions to standard resolution labels (never faked).
    public static func resolutionLabel(width: Double, height: Double) -> String? {
        guard width > 0, height > 0 else { return nil }
        let maxDim = max(width, height)
        let minDim = min(width, height)
        if maxDim >= 3800 || minDim >= 2100 {
            return "4K"
        } else if maxDim >= 2500 || minDim >= 1400 {
            return "1440p"
        } else if maxDim >= 1880 || minDim >= 1040 {
            return "1080p"
        } else if maxDim >= 1240 || minDim >= 700 {
            return "720p"
        } else {
            return "\(Int(minDim.rounded()))p"
        }
    }

    /// Formats localized audio channel count labels (EN + AR).
    public static func channelLayoutLabel(channels: Int) -> String? {
        guard channels > 0 else { return nil }
        switch channels {
        case 1: return String(localized: "audio.channels.mono")
        case 2: return String(localized: "audio.channels.stereo")
        case 6: return "5.1"
        case 8: return "7.1"
        default: return String(localized: "audio.channels.count \(channels)")
        }
    }

    /// Converts a FourCharCode into trimmed ASCII characters.
    public static func fourCCString(_ code: FourCharCode) -> String {
        let bytes: [UInt8] = [
            UInt8((code >> 24) & 0xFF),
            UInt8((code >> 16) & 0xFF),
            UInt8((code >> 8) & 0xFF),
            UInt8(code & 0xFF),
        ]
        return (String(bytes: bytes, encoding: .ascii) ?? "").trimmingCharacters(in: .whitespaces)
    }

    /// Formats byte count cleanly using locale-aware file size style.
    public static func formattedFileSize(_ bytes: Int64) -> String {
        guard bytes > 0 else { return "—" }
        return ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
    }
}
