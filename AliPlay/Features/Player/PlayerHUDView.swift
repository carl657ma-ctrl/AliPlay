import SwiftUI

/// Native iOS 26 Liquid Glass HUD overlay for the full-screen video player.
/// Enforces dark-mode smoked optical glass over the black cinema canvas so white iconography
/// and tabular timestamps maintain >= 7:1 contrast across black, pure white, bright, dark, and busy frames.
struct PlayerHUDView: View {
    @Bindable var session: PlaybackSessionController
    let onClose: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var colorSchemeContrast
    @State private var scrubPreviewTime: TimeInterval?
    @State private var isLandscapeViewport = false

    private var isHighContrastMode: Bool {
        reduceTransparency || colorSchemeContrast == .increased
    }

    private var topScrimOpacity: Double {
        isHighContrastMode ? 0.80 : 0.60
    }

    private var bottomScrimOpacity: Double {
        isHighContrastMode ? 0.86 : 0.68
    }

    private var hudGlassTintOpacity: Double {
        isHighContrastMode ? 0.68 : 0.46
    }

    private var interactiveControlGlass: Glass {
        .regular.tint(.black.opacity(hudGlassTintOpacity)).interactive()
    }

    private var staticCapsuleGlass: Glass {
        .regular.tint(.black.opacity(hudGlassTintOpacity))
    }

    var body: some View {
        ZStack {
            // Subtle edge scrims guarantee legibility over pure white or busy video frames (DESIGN.md §1).
            VStack(spacing: 0) {
                LinearGradient(
                    colors: [Color.black.opacity(topScrimOpacity), Color.black.opacity(0.0)],
                    startPoint: .top,
                    endPoint: .bottom
                )
                .frame(height: 148)

                Spacer()

                LinearGradient(
                    colors: [Color.black.opacity(0.0), Color.black.opacity(bottomScrimOpacity)],
                    startPoint: .top,
                    endPoint: .bottom
                )
                .frame(height: 216)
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
        .onGeometryChange(for: Bool.self) { proxy in
            proxy.size.width > proxy.size.height
        } action: { isLandscape in
            isLandscapeViewport = isLandscape
        }
        .environment(\.colorScheme, .dark)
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
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .glassEffect(interactiveControlGlass, in: .circle)
                .accessibilityLabel(Text("player.close"))
                .accessibilityIdentifier("player.closeButton")

                VStack(alignment: .leading, spacing: 2) {
                    Text(session.displayTitle)
                        .font(.headline)
                        .foregroundStyle(.white)
                        .lineLimit(1)
                        .truncationMode(.middle)
                        .shadow(color: .black.opacity(0.55), radius: 2, y: 1)
                        .accessibilityIdentifier("player.titleLabel")

                    if let subtitle = topSubtitleBadgeText {
                        Text(subtitle)
                            .font(.caption2.weight(.medium))
                            .foregroundStyle(.white.opacity(0.84))
                            .lineLimit(1)
                            .monospacedDigit()
                            .shadow(color: .black.opacity(0.55), radius: 2, y: 1)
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
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .glassEffect(interactiveControlGlass, in: .circle)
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

                    Section {
                        Button {
                            session.isInspectorSheetPresented = true
                        } label: {
                            Label("player.menu.info", systemImage: "info.circle")
                        }
                        .accessibilityIdentifier("player.menu.infoButton")
                    }
                } label: {
                    Image(systemName: "ellipsis")
                        .font(.body.weight(.semibold))
                        .foregroundStyle(.white)
                        .frame(width: AliPlayDesign.TouchTarget.minimum, height: AliPlayDesign.TouchTarget.minimum)
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .glassEffect(interactiveControlGlass, in: .circle)
                .accessibilityLabel(Text("player.menu.more"))
                .accessibilityIdentifier("player.moreMenuButton")
            }
        }
    }

    // MARK: - Centre Transport Cluster

    private var centreCluster: some View {
        let clusterSpacing: CGFloat = session.hasPlaylist ? AliPlayDesign.Spacing.standard : AliPlayDesign.GlassSpacing.transportCluster

        return GlassEffectContainer(spacing: clusterSpacing) {
            HStack(spacing: clusterSpacing) {
                if session.hasPlaylist {
                    Button {
                        session.playPreviousTrack()
                    } label: {
                        Image(systemName: "backward.end.fill")
                            .font(.body.weight(.semibold))
                            .foregroundStyle(.white)
                            .frame(width: AliPlayDesign.TouchTarget.minimum, height: AliPlayDesign.TouchTarget.minimum)
                            .contentShape(Circle())
                    }
                    .buttonStyle(.plain)
                    .glassEffect(interactiveControlGlass, in: .circle)
                    .disabled(!session.hasPreviousTrack && session.currentTime <= 5)
                    .opacity(session.hasPreviousTrack || session.currentTime > 5 ? 1 : 0.42)
                    .accessibilityLabel(Text("player.previousTrack"))
                    .accessibilityIdentifier("player.previousTrackButton")
                }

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
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .glassEffect(interactiveControlGlass, in: .circle)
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
                    .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .glassEffect(interactiveControlGlass, in: .circle)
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
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .glassEffect(interactiveControlGlass, in: .circle)
                .accessibilityLabel(Text("player.skipForward10"))
                .accessibilityIdentifier("player.skipForwardButton")

                if session.hasPlaylist {
                    Button {
                        session.playNextTrack()
                    } label: {
                        Image(systemName: "forward.end.fill")
                            .font(.body.weight(.semibold))
                            .foregroundStyle(.white)
                            .frame(width: AliPlayDesign.TouchTarget.minimum, height: AliPlayDesign.TouchTarget.minimum)
                            .contentShape(Circle())
                    }
                    .buttonStyle(.plain)
                    .glassEffect(interactiveControlGlass, in: .circle)
                    .disabled(!session.hasNextTrack)
                    .opacity(session.hasNextTrack ? 1 : 0.42)
                    .accessibilityLabel(Text("player.nextTrack"))
                    .accessibilityIdentifier("player.nextTrackButton")
                }
            }
            // Per Apple media HIG, transport controls stay L->R (backward left, forward right) matching the timeline in RTL locales.
            .environment(\.layoutDirection, .leftToRight)
        }
    }

    // MARK: - Bottom Scrubber & Controls Capsule

    private var bottomBar: some View {
        GlassEffectContainer(spacing: AliPlayDesign.Spacing.medium) {
            VStack(spacing: AliPlayDesign.Spacing.medium) {
                if let scrubPreviewTime {
                    Text(PlaybackTimeFormatter.format(scrubPreviewTime))
                        .font(.subheadline.weight(.semibold))
                        .monospacedDigit()
                        .foregroundStyle(.white)
                        .padding(.horizontal, AliPlayDesign.Spacing.medium)
                        .padding(.vertical, AliPlayDesign.Spacing.xSmall)
                        .glassEffect(staticCapsuleGlass, in: .capsule)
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

                    HStack(spacing: AliPlayDesign.Spacing.small) {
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
                                .frame(
                                    minWidth: AliPlayDesign.TouchTarget.minimum,
                                    minHeight: AliPlayDesign.TouchTarget.minimum
                                )
                                .contentShape(Rectangle())
                        }
                        .accessibilityLabel(Text("player.speed"))
                        .accessibilityValue(Text(session.playbackSpeed.formattedLabel))
                        .accessibilityIdentifier("player.speedButton")

                        Button {
                            session.cycleAspectMode()
                        } label: {
                            Image(systemName: aspectSymbolName)
                                .font(.body.weight(.medium))
                                .foregroundStyle(.white)
                                .frame(
                                    width: AliPlayDesign.TouchTarget.minimum,
                                    height: AliPlayDesign.TouchTarget.minimum
                                )
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(Text("player.aspect"))
                        .accessibilityValue(Text(session.aspectMode.localizedTitle))
                        .accessibilityIdentifier("player.aspectButton")

                        Spacer(minLength: AliPlayDesign.Spacing.xSmall)

                        if session.capabilities.supportsPictureInPicture {
                            Button {
                                session.togglePictureInPicture()
                            } label: {
                                Image(systemName: session.isPictureInPictureActive ? "pip.exit" : "pip.enter")
                                    .font(.body.weight(.medium))
                                    .foregroundStyle(.white)
                                    .frame(
                                        width: AliPlayDesign.TouchTarget.minimum,
                                        height: AliPlayDesign.TouchTarget.minimum
                                    )
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .disabled(!session.isPictureInPicturePossible && !session.isPictureInPictureActive)
                            .opacity(session.isPictureInPicturePossible || session.isPictureInPictureActive ? 1 : 0.45)
                            .accessibilityLabel(Text("player.pip"))
                            .accessibilityIdentifier("player.pipButton")
                        }

                        if session.capabilities.supportsAirPlay {
                            AirPlayRoutePickerView()
                                .frame(
                                    width: AliPlayDesign.TouchTarget.minimum,
                                    height: AliPlayDesign.TouchTarget.minimum
                                )
                                .accessibilityLabel(Text("player.airplay"))
                                .accessibilityIdentifier("player.airplayButton")
                        }

                        Button {
                            withAnimation(AliPlayDesign.standardAnimation(reduceMotion: reduceMotion)) {
                                session.toggleControlsLock()
                            }
                        } label: {
                            Image(systemName: "lock.open")
                                .font(.body.weight(.medium))
                                .foregroundStyle(.white)
                                .frame(
                                    width: AliPlayDesign.TouchTarget.minimum,
                                    height: AliPlayDesign.TouchTarget.minimum
                                )
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(Text("player.lockControls"))
                        .accessibilityIdentifier("player.lockButton")

                        Button {
                            session.rotateOrientation()
                        } label: {
                            Image(systemName: isLandscapeViewport ? "rectangle.portrait.rotate" : "rectangle.landscape.rotate")
                                .font(.body.weight(.medium))
                                .foregroundStyle(.white)
                                .frame(
                                    width: AliPlayDesign.TouchTarget.minimum,
                                    height: AliPlayDesign.TouchTarget.minimum
                                )
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(Text("player.rotate"))
                        .accessibilityIdentifier("player.rotateButton")
                    }
                }
                .padding(.horizontal, AliPlayDesign.Spacing.standard)
                .padding(.vertical, AliPlayDesign.Spacing.medium)
                .glassEffect(staticCapsuleGlass, in: .rect(cornerRadius: AliPlayDesign.Radius.hudCapsule, style: .continuous))
            }
        }
    }

    private var aspectSymbolName: String {
        switch session.aspectMode {
        case .fit: "aspectratio"
        case .fill: "arrow.up.left.and.arrow.down.right"
        case .cropZoom: "crop"
        }
    }

    private var topSubtitleBadgeText: String? {
        var badges: [String] = []
        if let playlist = session.playlistBadgeText { badges.append(playlist) }
        if let res = session.verifiedResolution { badges.append(res) }
        if let hdr = session.verifiedHDR.badgeText { badges.append(hdr) }
        if let codec = session.videoCodecSummary { badges.append(codec) }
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
