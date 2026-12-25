import Foundation

/// Deterministic tabular time formatter for elapsed, duration, and remaining playback labels.
public enum PlaybackTimeFormatter: Sendable {
    /// Formats a non-negative time interval as `M:SS` or `H:MM:SS`.
    public static func format(_ seconds: TimeInterval) -> String {
        guard seconds.isFinite else { return "0:00" }
        let clamped = max(0, Int(seconds.rounded(.down)))
        let hours = clamped / 3600
        let minutes = (clamped % 3600) / 60
        let secs = clamped % 60
        if hours > 0 {
            return String(format: "%d:%02d:%02d", hours, minutes, secs)
        }
        return String(format: "%d:%02d", minutes, secs)
    }

    /// Formats remaining time as `-M:SS` or `-H:MM:SS`.
    public static func formatRemaining(current: TimeInterval, duration: TimeInterval) -> String {
        guard current.isFinite, duration.isFinite, duration > 0 else { return "-0:00" }
        let remaining = max(0, duration - max(0, current))
        return "-\(format(remaining))"
    }

    /// Formats subtitle delay offset (e.g. `0.0s`, `+0.5s`, `-1.25s`).
    public static func formatSubtitleDelay(_ seconds: TimeInterval) -> String {
        if abs(seconds) < 0.005 {
            return "0.0s"
        }
        let sign = seconds > 0 ? "+" : "-"
        let magnitude = abs(seconds)
        if abs((magnitude * 10).rounded() - magnitude * 10) < 0.01 {
            return String(format: "%@%.1fs", sign, magnitude)
        }
        return String(format: "%@%.2fs", sign, magnitude)
    }
}
