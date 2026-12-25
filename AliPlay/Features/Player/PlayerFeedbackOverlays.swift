import SwiftUI

/// Floating Liquid Glass visual feedback pills for player gestures:
/// cumulative double-tap skip, horizontal swipe scrub preview, brightness/volume gauges,
/// temporary 2.0x speed, zoom reset, and Locked-state Unlock pill.
struct PlayerFeedbackOverlays: View {
    @Bindable var session: PlaybackSessionController
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var colorSchemeContrast

    private var pillGlass: Glass {
        let opacity = (reduceTransparency || colorSchemeContrast == .increased) ? 0.68 : 0.46
        return .regular.tint(.black.opacity(opacity))
    }

    private var interactivePillGlass: Glass {
        let opacity = (reduceTransparency || colorSchemeContrast == .increased) ? 0.68 : 0.46
        return .regular.tint(.black.opacity(opacity)).interactive()
    }

    var body: some View {
        ZStack {
            // Top center temporary 2.0x indicator OR active zoom reset pill
            VStack(spacing: AliPlayDesign.Spacing.small) {
                if session.isTemporaryDoubleSpeedActive {
                    HStack(spacing: AliPlayDesign.Spacing.xSmall) {
                        Image(systemName: "forward.fill")
                            .font(.caption.weight(.semibold))
                        Text("2.0×")
                            .font(.subheadline.weight(.semibold))
                            .monospacedDigit()
                    }
                    .foregroundStyle(.white)
                    .padding(.horizontal, AliPlayDesign.Spacing.medium)
                    .padding(.vertical, AliPlayDesign.Spacing.small)
                    .glassEffect(pillGlass, in: .capsule)
                    .accessibilityLabel(Text("player.gesture.tempSpeed2x"))
                    .transition(.opacity)
                } else if session.videoZoomScale > 1.04 && !session.isControlsLocked {
                    Button {
                        session.resetZoomAndPan()
                    } label: {
                        HStack(spacing: AliPlayDesign.Spacing.xSmall) {
                            Image(systemName: "arrow.down.right.and.arrow.up.left")
                                .font(.caption.weight(.semibold))
                            Text(String(format: "%.1f×", session.videoZoomScale))
                                .font(.subheadline.weight(.semibold))
                                .monospacedDigit()
                        }
                        .foregroundStyle(.white)
                        .padding(.horizontal, AliPlayDesign.Spacing.standard)
                        .frame(minHeight: AliPlayDesign.TouchTarget.minimum)
                        .contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                    .glassEffect(interactivePillGlass, in: .capsule)
                    .accessibilityLabel(Text("player.gesture.resetZoom"))
                    .accessibilityIdentifier("player.resetZoomButton")
                    .transition(.opacity)
                }
                Spacer()
            }
            .padding(.top, AliPlayDesign.Spacing.xLarge)

            // Cumulative double-tap skip feedback (-10s physically left, +10s physically right in all locales)
            if session.cumulativeSkipDelta != 0 {
                HStack {
                    if session.cumulativeSkipDelta < 0 {
                        skipFeedbackPill(delta: session.cumulativeSkipDelta)
                            .padding(.leading, AliPlayDesign.Spacing.section)
                        Spacer()
                    } else {
                        Spacer()
                        skipFeedbackPill(delta: session.cumulativeSkipDelta)
                            .padding(.trailing, AliPlayDesign.Spacing.section)
                    }
                }
                .environment(\.layoutDirection, .leftToRight)
                .allowsHitTesting(false)
                .transition(.opacity)
            }

            // Center horizontal swipe scrub preview (target time + relative delta)
            if let scrubTarget = session.gestureScrubTargetTime {
                VStack(spacing: AliPlayDesign.Spacing.xSmall) {
                    Text(PlaybackTimeFormatter.format(scrubTarget))
                        .font(.title2.weight(.semibold))
                        .monospacedDigit()
                        .foregroundStyle(.white)

                    Text(formattedScrubDelta(session.gestureScrubDelta))
                        .font(.subheadline.weight(.medium))
                        .monospacedDigit()
                        .foregroundStyle(.white.opacity(0.84))
                }
                .padding(.horizontal, AliPlayDesign.Spacing.large)
                .padding(.vertical, AliPlayDesign.Spacing.medium)
                .glassEffect(pillGlass, in: .rect(cornerRadius: AliPlayDesign.Radius.banner, style: .continuous))
                .allowsHitTesting(false)
                .transition(.opacity)
            }

            // Brightness / Volume vertical drag gauge pill
            if let gauge = session.activeGestureGauge {
                gaugePill(gauge)
                    .allowsHitTesting(false)
                    .transition(.opacity)
            }

            // Controls-locked floating Unlock pill
            if session.isControlsLocked && session.isUnlockPillVisible {
                VStack {
                    Spacer()
                    GlassEffectContainer(spacing: AliPlayDesign.GlassSpacing.toolbar) {
                        Button {
                            withAnimation(AliPlayDesign.standardAnimation(reduceMotion: reduceMotion)) {
                                session.toggleControlsLock()
                            }
                        } label: {
                            Label("player.unlockControls", systemImage: "lock.fill")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(.white)
                                .padding(.horizontal, AliPlayDesign.Spacing.standard)
                                .frame(minHeight: AliPlayDesign.TouchTarget.minimum)
                                .contentShape(Capsule())
                        }
                        .buttonStyle(.plain)
                        .glassEffect(interactivePillGlass, in: .capsule)
                        .accessibilityIdentifier("player.unlockButton")
                    }
                    .padding(.bottom, AliPlayDesign.Spacing.xLarge)
                }
                .transition(.opacity)
            }
        }
        .environment(\.colorScheme, .dark)
        .animation(AliPlayDesign.standardAnimation(reduceMotion: reduceMotion), value: session.cumulativeSkipDelta != 0)
        .animation(AliPlayDesign.standardAnimation(reduceMotion: reduceMotion), value: session.isTemporaryDoubleSpeedActive)
        .animation(AliPlayDesign.standardAnimation(reduceMotion: reduceMotion), value: session.activeGestureGauge != nil)
        .animation(AliPlayDesign.standardAnimation(reduceMotion: reduceMotion), value: session.isUnlockPillVisible)
    }

    private func skipFeedbackPill(delta: Int) -> some View {
        HStack(spacing: AliPlayDesign.Spacing.small) {
            Image(systemName: delta < 0 ? "gobackward.10" : "goforward.10")
                .font(.title3.weight(.semibold))
            Text(delta > 0 ? "+\(delta)s" : "\(delta)s")
                .font(.headline.weight(.semibold))
                .monospacedDigit()
        }
        .foregroundStyle(.white)
        .padding(.horizontal, AliPlayDesign.Spacing.standard)
        .padding(.vertical, AliPlayDesign.Spacing.medium)
        .glassEffect(pillGlass, in: .capsule)
    }

    private func gaugePill(_ gauge: GestureGaugeState) -> some View {
        let iconName: String
        let value: Float
        let labelKey: LocalizedStringKey

        switch gauge {
        case let .brightness(level):
            iconName = level < 0.35 ? "sun.min.fill" : "sun.max.fill"
            value = level
            labelKey = "player.gesture.brightness"
        case let .volume(level):
            if level <= 0.01 {
                iconName = "speaker.slash.fill"
            } else if level < 0.45 {
                iconName = "speaker.wave.1.fill"
            } else if level < 0.8 {
                iconName = "speaker.wave.2.fill"
            } else {
                iconName = "speaker.wave.3.fill"
            }
            value = level
            labelKey = "player.gesture.volume"
        }

        let percent = Int((min(1, max(0, value)) * 100).rounded())

        return HStack(spacing: AliPlayDesign.Spacing.medium) {
            Image(systemName: iconName)
                .font(.body.weight(.semibold))
                .foregroundStyle(.white)
                .frame(minWidth: 24)

            ProgressView(value: Double(value), total: 1.0)
                .tint(.white)
                .frame(width: 112)

            Text("\(percent)%")
                .font(.caption.weight(.semibold))
                .monospacedDigit()
                .foregroundStyle(.white)
                .frame(minWidth: 38, alignment: .trailing)
                .fixedSize(horizontal: true, vertical: false)
        }
        .padding(.horizontal, AliPlayDesign.Spacing.standard)
        .padding(.vertical, AliPlayDesign.Spacing.medium)
        .glassEffect(pillGlass, in: .capsule)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(labelKey))
        .accessibilityValue(Text("\(percent)%"))
    }

    private func formattedScrubDelta(_ delta: TimeInterval) -> String {
        let sign = delta >= 0 ? "+" : "-"
        return "\(sign)\(PlaybackTimeFormatter.format(abs(delta)))"
    }
}
