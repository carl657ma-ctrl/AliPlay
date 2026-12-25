import SwiftUI

/// High-precision, jank-free playback scrubber with generous touch area,
/// live scrub preview timestamp, and VoiceOver adjustable support.
struct PlayerScrubberView: View {
    let currentTime: TimeInterval
    let duration: TimeInterval
    let onBeginScrubbing: () -> Void
    let onScrubChanged: (TimeInterval) -> Void
    let onEndScrubbing: (TimeInterval) -> Void

    @Environment(\.colorSchemeContrast) private var colorSchemeContrast
    @State private var isDragging = false
    @State private var dragFraction: Double = 0

    private var displayedTime: TimeInterval {
        if isDragging {
            return dragFraction * max(duration, 0)
        }
        return currentTime
    }

    private var progressFraction: Double {
        guard duration > 0 else { return 0 }
        if isDragging {
            return dragFraction
        }
        return min(1, max(0, currentTime / duration))
    }

    var body: some View {
        VStack(spacing: AliPlayDesign.Spacing.xSmall) {
            GeometryReader { geometry in
                let width = max(1, geometry.size.width)
                let trackHeight: CGFloat = isDragging ? 7 : (colorSchemeContrast == .increased ? 6 : 4.5)
                let knobSize: CGFloat = isDragging ? 18 : 13
                let fillWidth = width * progressFraction

                ZStack(alignment: .leading) {
                    Capsule()
                        .fill(Color.white.opacity(colorSchemeContrast == .increased ? 0.45 : 0.28))
                        .frame(height: trackHeight)

                    Capsule()
                        .fill(Color.accentColor)
                        .frame(width: max(0, fillWidth), height: trackHeight)

                    Circle()
                        .fill(Color.white)
                        .frame(width: knobSize, height: knobSize)
                        .shadow(color: .black.opacity(0.42), radius: 3, y: 1)
                        .offset(x: min(max(0, fillWidth - knobSize / 2), width - knobSize))
                }
                .frame(height: AliPlayDesign.TouchTarget.minimum)
                .contentShape(Rectangle())
                .gesture(
                    DragGesture(minimumDistance: 0)
                        .onChanged { value in
                            guard duration > 0 else { return }
                            if !isDragging {
                                isDragging = true
                                onBeginScrubbing()
                            }
                            let fraction = min(1, max(0, value.location.x / width))
                            dragFraction = fraction
                            onScrubChanged(fraction * duration)
                        }
                        .onEnded { value in
                            guard duration > 0 else {
                                isDragging = false
                                return
                            }
                            let fraction = min(1, max(0, value.location.x / width))
                            let target = fraction * duration
                            isDragging = false
                            onEndScrubbing(target)
                        }
                )
            }
            .frame(height: AliPlayDesign.TouchTarget.minimum)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text("player.scrubber.label"))
            .accessibilityValue(
                Text("\(PlaybackTimeFormatter.format(displayedTime)) / \(PlaybackTimeFormatter.format(duration))")
            )
            .accessibilityAdjustableAction { direction in
                guard duration > 0 else { return }
                let step: TimeInterval = 10
                switch direction {
                case .increment:
                    onEndScrubbing(min(duration, currentTime + step))
                case .decrement:
                    onEndScrubbing(max(0, currentTime - step))
                @unknown default:
                    break
                }
            }
            .accessibilityIdentifier("player.scrubber")

            HStack {
                Text(PlaybackTimeFormatter.format(displayedTime))
                    .font(.caption.weight(.medium))
                    .monospacedDigit()
                    .foregroundStyle(.white)
                    .accessibilityIdentifier("player.elapsedTime")

                Spacer()

                Text(PlaybackTimeFormatter.formatRemaining(current: displayedTime, duration: duration))
                    .font(.caption.weight(.medium))
                    .monospacedDigit()
                    .foregroundStyle(.white.opacity(colorSchemeContrast == .increased ? 0.95 : 0.78))
                    .accessibilityIdentifier("player.remainingTime")
            }
        }
        .environment(\.layoutDirection, .leftToRight)
    }
}
