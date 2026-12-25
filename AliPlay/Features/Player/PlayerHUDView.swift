import SwiftUI

/// Native iOS 26 Liquid Glass HUD overlay for the full-screen video player.
/// Groups neighboring controls in `GlassEffectContainer` and hides any control unsupported by the active engine.
struct PlayerHUDView: View {
    @Bindable var session: PlaybackSessionController
    let onClose: () -> Void

    @State private var scrubPreviewTime: TimeInterval?

    var body: some View {
        ZStack {
            // Subtle edge scrims guarantee legibility over pure white or busy video frames (DESIGN.md §1).
            VStack(spacing: 0) {
                LinearGradient(
                    colors: [Color.black.opacity(0.55), Color.black.opacity(0.0)],
                    startPoint: .top,
                    endPoint: .bottom
                )
                .frame(height: 136)

                Spacer()

                LinearGradient(
                    colors: [Color.black.opacity(0.0), Color.black.opacity(0.62)],
                    startPoint: .top,
                    endPoint: .bottom
                )
                .frame(height: 200)
            }
            .ignoresSafeArea()
            .allowsHitTesting(false)

            VStack(spacing: 0) {
                topBar
                Spacer()
                centreCluster
                Spacer()
                bottomBar
            }
            .padding(.horizontal, AliPlayDesign.Spacing.standard)
            .padding(.vertical, AliPlayDesign.Spacing.medium)
        }
    }

    // MARK: - Top Bar

    private var topBar: some View {
        GlassEffectContainer(spacing: AliPlayDesign.GlassSpacing.toolbar) {
            HStack(spacing: AliPlayDesign.Spacing.medium) {
                Button(action: onClose) {
                    Image(systemName: "chevron.backward")
                        .font(.body.weight(.semibold))
                        .foregroundStyle(.white)
                        .frame(width: AliPlayDesign.TouchTarget.minimum, height: AliPlayDesign.TouchTarget.minimum)
                }
                .buttonStyle(.plain)
                .glassEffect(.regular.interactive(), in: .circle)
                .accessibilityLabel(Text("player.close"))
                .accessibilityIdentifier("player.closeButton")

                VStack(alignment: .leading, spacing: 2) {
                    Text(session.displayTitle)
                        .font(.headline)
                        .foregroundStyle(.white)
                        .lineLimit(1)
                        .truncationMode(.middle)
                        .accessibilityIdentifier("player.titleLabel")

                    if let subtitle = topSubtitleBadgeText {
                        Text(subtitle)
                            .font(.caption2.weight(.medium))
                            .foregroundStyle(.white.opacity(0.78))
                            .lineLimit(1)
                    }
                }

                Spacer(minLength: AliPlayDesign.Spacing.small)

                Button {
                    session.isTrackSheetPresented = true
                } label: {
                    Image(systemName: "captions.bubble")
                        .font(.body.weight(.medium))
                        .foregroundStyle(.white)
                        .frame(width: AliPlayDesign.TouchTarget.minimum, height: AliPlayDesign.TouchTarget.minimum)
                }
                .buttonStyle(.plain)
                .glassEffect(.regular.interactive(), in: .circle)
                .accessibilityLabel(Text("tracks.sheetTitle"))
                .accessibilityIdentifier("player.tracksButton")

                Menu {
                    Button {
                        session.startOver()
                    } label: {
                        Label("player.menu.startOver", systemImage: "arrow.counterclockwise")
                    }

                    Menu {
                        ForEach(LoopMode.allCases) { mode in
                            Button {
                                session.loopMode = mode
                            } label: {
                                if session.loopMode == mode {
                                    Label(mode.localizedTitle, systemImage: "checkmark")
                                } else {
                                    Text(mode.localizedTitle)
                                }
                            }
                        }
                    } label: {
                        Label("player.menu.loop", systemImage: "repeat")
                    }

                    if session.capabilities.supportsFrameStep && session.state == .paused {
                        Section {
                            Button {
                                session.stepFrame(forward: false)
                            } label: {
                                Label("player.menu.stepBackward", systemImage: "backward.frame")
                            }
                            Button {
                                session.stepFrame(forward: true)
                            } label: {
                                Label("player.menu.stepForward", systemImage: "forward.frame")
                            }
                        }
                    }
                } label: {
                    Image(systemName: "ellipsis")
                        .font(.body.weight(.semibold))
                        .foregroundStyle(.white)
                        .frame(width: AliPlayDesign.TouchTarget.minimum, height: AliPlayDesign.TouchTarget.minimum)
                }
                .buttonStyle(.plain)
                .glassEffect(.regular.interactive(), in: .circle)
                .accessibilityLabel(Text("player.menu.more"))
                .accessibilityIdentifier("player.moreMenuButton")
            }
        }
    }

    // MARK: - Centre Transport Cluster

    private var centreCluster: some View {
        GlassEffectContainer(spacing: AliPlayDesign.GlassSpacing.transportCluster) {
            HStack(spacing: AliPlayDesign.GlassSpacing.transportCluster) {
                Button {
                    session.skip(by: -10)
                } label: {
                    Image(systemName: "gobackward.10")
                        .font(.title2.weight(.medium))
                        .foregroundStyle(.white)
                        .frame(
                            width: AliPlayDesign.TouchTarget.secondaryTransport,
                            height: AliPlayDesign.TouchTarget.secondaryTransport
                        )
                }
                .buttonStyle(.plain)
                .glassEffect(.regular.interactive(), in: .circle)
                .accessibilityLabel(Text("player.skipBackward10"))
                .accessibilityIdentifier("player.skipBackwardButton")

                Button {
                    session.togglePlayPause()
                } label: {
                    Group {
                        if session.state == .buffering || session.state == .loading {
                            ProgressView()
                                .tint(.white)
                        } else {
                            Image(systemName: session.state == .playing ? "pause.fill" : "play.fill")
                                .font(.title.weight(.semibold))
                                .foregroundStyle(.white)
                        }
                    }
                    .frame(
                        width: AliPlayDesign.TouchTarget.primaryTransport,
                        height: AliPlayDesign.TouchTarget.primaryTransport
                    )
                }
                .buttonStyle(.plain)
                .glassEffect(.regular.interactive(), in: .circle)
                .accessibilityLabel(
                    Text(session.state == .playing ? "player.pause" : "player.play")
                )
                .accessibilityIdentifier("player.playPauseButton")

                Button {
                    session.skip(by: 10)
                } label: {
                    Image(systemName: "goforward.10")
                        .font(.title2.weight(.medium))
                        .foregroundStyle(.white)
                        .frame(
                            width: AliPlayDesign.TouchTarget.secondaryTransport,
                            height: AliPlayDesign.TouchTarget.secondaryTransport
                        )
                }
                .buttonStyle(.plain)
                .glassEffect(.regular.interactive(), in: .circle)
                .accessibilityLabel(Text("player.skipForward10"))
                .accessibilityIdentifier("player.skipForwardButton")
            }
        }
    }

    // MARK: - Bottom Scrubber & Controls Capsule

    private var bottomBar: some View {
        VStack(spacing: AliPlayDesign.Spacing.medium) {
            if let scrubPreviewTime {
                Text(PlaybackTimeFormatter.format(scrubPreviewTime))
                    .font(.subheadline.weight(.semibold))
                    .monospacedDigit()
                    .foregroundStyle(.white)
                    .padding(.horizontal, AliPlayDesign.Spacing.medium)
                    .padding(.vertical, AliPlayDesign.Spacing.xSmall)
                    .glassEffect(.regular, in: .capsule)
            }

            VStack(spacing: AliPlayDesign.Spacing.small) {
                PlayerScrubberView(
                    currentTime: session.currentTime,
                    duration: session.duration,
                    onBeginScrubbing: {
                        session.beginScrubbing()
                    },
                    onScrubChanged: { time in
                        scrubPreviewTime = time
                    },
                    onEndScrubbing: { time in
                        scrubPreviewTime = nil
                        session.endScrubbing(at: time)
                    }
                )

                HStack(spacing: AliPlayDesign.Spacing.medium) {
                    Menu {
                        ForEach(PlaybackSpeed.allCases) { speed in
                            Button {
                                session.setSpeed(speed)
                            } label: {
                                if session.playbackSpeed == speed {
                                    Label(speed.formattedLabel, systemImage: "checkmark")
                                } else {
                                    Text(speed.formattedLabel)
                                }
                            }
                        }
                    } label: {
                        Text(session.playbackSpeed.formattedLabel)
                            .font(.subheadline.weight(.semibold))
                            .monospacedDigit()
                            .foregroundStyle(.white)
                            .frame(minWidth: AliPlayDesign.TouchTarget.minimum, minHeight: 36)
                            .contentShape(Rectangle())
                    }
                    .accessibilityLabel(Text("player.speed"))
                    .accessibilityIdentifier("player.speedButton")

                    Button {
                        session.cycleAspectMode()
                    } label: {
                        Label(session.aspectMode.localizedTitle, systemImage: "aspectratio")
                            .labelStyle(.iconOnly)
                            .font(.body.weight(.medium))
                            .foregroundStyle(.white)
                            .frame(width: AliPlayDesign.TouchTarget.minimum, height: 36)
                    }
                    .accessibilityLabel(Text("player.aspect"))
                    .accessibilityValue(Text(session.aspectMode.localizedTitle))
                    .accessibilityIdentifier("player.aspectButton")

                    Spacer(minLength: AliPlayDesign.Spacing.small)

                    if session.capabilities.supportsPictureInPicture {
                        Button {
                            session.togglePictureInPicture()
                        } label: {
                            Image(systemName: session.isPictureInPictureActive ? "pip.exit" : "pip.enter")
                                .font(.body.weight(.medium))
                                .foregroundStyle(.white)
                                .frame(width: AliPlayDesign.TouchTarget.minimum, height: 36)
                        }
                        .disabled(!session.isPictureInPicturePossible && !session.isPictureInPictureActive)
                        .opacity(session.isPictureInPicturePossible || session.isPictureInPictureActive ? 1 : 0.45)
                        .accessibilityLabel(Text("player.pip"))
                        .accessibilityIdentifier("player.pipButton")
                    }

                    if session.capabilities.supportsAirPlay {
                        AirPlayRoutePickerView()
                            .frame(width: AliPlayDesign.TouchTarget.minimum, height: 36)
                            .accessibilityLabel(Text("player.airplay"))
                            .accessibilityIdentifier("player.airplayButton")
                    }
                }
            }
            .padding(.horizontal, AliPlayDesign.Spacing.standard)
            .padding(.vertical, AliPlayDesign.Spacing.medium)
            .glassEffect(.regular, in: .rect(cornerRadius: AliPlayDesign.Radius.hudCapsule, style: .continuous))
        }
    }

    private var topSubtitleBadgeText: String? {
        var badges: [String] = []
        if let res = session.verifiedResolution { badges.append(res) }
        if let hdr = session.verifiedHDR.badgeText { badges.append(hdr) }
        if let codec = session.videoCodecSummary { badges.append(codec) }
        badges.append(session.engineKind.displayName)
        return badges.isEmpty ? nil : badges.joined(separator: " • ")
    }
}

extension AspectMode {
    var localizedTitle: LocalizedStringKey {
        switch self {
        case .fit: "aspect.fit"
        case .fill: "aspect.fill"
        case .cropZoom: "aspect.cropZoom"
        }
    }
}

extension LoopMode {
    var localizedTitle: LocalizedStringKey {
        switch self {
        case .off: "loop.off"
        case .one: "loop.one"
        case .all: "loop.all"
        }
    }
}
