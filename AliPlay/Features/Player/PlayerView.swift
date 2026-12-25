import SwiftUI

/// Full-screen pure-black player hosting the active engine video surface,
/// native gesture recognizer overlay, Liquid Glass HUD & feedback overlays,
/// iCloud/loading indicators, audio-only view, and error recovery overlay.
struct PlayerView: View {
    @Bindable var session: PlaybackSessionController
    let onClose: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    private enum PlayerSheet: Identifiable {
        case tracks
        case inspector
        var id: Self { self }
    }

    /// One sheet only: two .sheet modifiers on the same view conflict in SwiftUI
    /// presentation, the same defect class that broke Home's Open Video picker.
    private var presentedSheet: Binding<PlayerSheet?> {
        Binding(
            get: {
                if session.isTrackSheetPresented { return .tracks }
                if session.isInspectorSheetPresented { return .inspector }
                return nil
            },
            set: { newValue in
                session.isTrackSheetPresented = newValue == .tracks
                session.isInspectorSheetPresented = newValue == .inspector
            }
        )
    }

    var body: some View {
        ZStack {
            Color.black
                .ignoresSafeArea()

            videoSurface

            if session.isAudioOnly {
                audioOnlyBackdrop
            }

            // Native UIKit gesture recognizer layer sits cleanly beneath the HUD so scrubber & buttons
            // never fight taps, swipes, brightness/volume drags, pinch zoom/pan, or temporary 2x.
            PlayerGestureOverlay(
                isControlsLocked: session.isControlsLocked,
                duration: session.duration,
                currentZoomScale: session.videoZoomScale,
                currentPanOffset: session.videoPanOffset,
                onSingleTap: {
                    withAnimation(AliPlayDesign.standardAnimation(reduceMotion: reduceMotion)) {
                        session.toggleHUD()
                    }
                },
                onDoubleTapSkip: { delta in
                    session.handleDoubleTapSkip(delta: delta)
                },
                onLongPressSpeedChanged: { active in
                    if active {
                        session.beginTemporaryDoubleSpeed()
                    } else {
                        session.endTemporaryDoubleSpeed()
                    }
                },
                onScrubBegan: {
                    session.beginGestureScrub()
                },
                onScrubChanged: { deltaSeconds in
                    session.updateGestureScrub(deltaSeconds: deltaSeconds)
                },
                onScrubEnded: { commit in
                    session.endGestureScrub(commit: commit)
                },
                onBrightnessChanged: { value in
                    session.showGestureGauge(.brightness(value))
                },
                onVolumeChanged: { value in
                    session.showGestureGauge(.volume(value))
                },
                onGaugeEnded: {
                    session.dismissGestureGaugeAfterDelay()
                },
                onZoomPanChanged: { scale, offset, viewportSize in
                    session.updateZoomAndPan(scale: scale, offset: offset, viewportSize: viewportSize)
                }
            )
            .ignoresSafeArea()

            PlayerFeedbackOverlays(session: session)

            switch session.state {
            case let .downloadingFromICloud(progress):
                iCloudLoadingOverlay(progress: progress)
            case let .failed(message):
                errorOverlay(message: message)
            default:
                if session.isHUDVisible && !session.isControlsLocked {
                    PlayerHUDView(
                        session: session,
                        onClose: onClose
                    )
                    .transition(.opacity)
                }
            }
        }
        .statusBarHidden(!session.isHUDVisible || session.isControlsLocked)
        .persistentSystemOverlays(session.isHUDVisible && !session.isControlsLocked ? .automatic : .hidden)
        .sheet(item: presentedSheet) { sheet in
            switch sheet {
            case .tracks:
                TrackSelectionSheet(session: session)
                    .environment(\.dynamicTypeSize, dynamicTypeSize)
            case .inspector:
                MediaInspectorSheet(session: session)
                    .environment(\.dynamicTypeSize, dynamicTypeSize)
            }
        }
    }

    @ViewBuilder
    private var videoSurface: some View {
        if let avEngine = session.avFoundationEngine {
            AVPlayerSurfaceView(
                player: avEngine.player,
                aspectMode: session.aspectMode,
                zoomScale: session.videoZoomScale,
                panOffset: session.videoPanOffset,
                detachForBackgroundAudio: session.isInBackgroundWithoutPiP,
                pipToggleRequestID: session.pipToggleRequestID,
                onPiPPossibilityChanged: { possible in
                    session.isPictureInPicturePossible = possible
                },
                onPiPActiveChanged: { active in
                    session.isPictureInPictureActive = active
                }
            )
            .ignoresSafeArea()
        } else if let mpvEngine = session.mpvEngine {
            MPVMetalSurfaceView(metalLayer: mpvEngine.metalLayer)
                .ignoresSafeArea()
        }
    }

    private var audioOnlyBackdrop: some View {
        VStack(spacing: AliPlayDesign.Spacing.medium) {
            Image(systemName: "waveform.circle.fill")
                .font(.system(size: 72, weight: .light))
                .foregroundStyle(.white.opacity(0.85))
                .symbolRenderingMode(.hierarchical)
                .accessibilityHidden(true)

            Text(session.displayTitle)
                .font(.title3.weight(.semibold))
                .foregroundStyle(.white)
                .multilineTextAlignment(.center)
                .padding(.horizontal, AliPlayDesign.Spacing.xLarge)

            Text("player.audioOnly")
                .font(.subheadline)
                .foregroundStyle(.white.opacity(0.65))
        }
        .allowsHitTesting(false)
    }

    private func iCloudLoadingOverlay(progress: Double?) -> some View {
        VStack(spacing: AliPlayDesign.Spacing.standard) {
            ProgressView()
                .controlSize(.large)
                .tint(.white)

            Text("player.downloadingICloud")
                .font(.headline)
                .foregroundStyle(.white)

            if let progress {
                ProgressView(value: progress)
                    .frame(maxWidth: 220)
                    .tint(Color.accentColor)
            }

            GlassEffectContainer(spacing: AliPlayDesign.GlassSpacing.toolbar) {
                Button(String(localized: "common.cancel"), role: .cancel, action: onClose)
                    .buttonStyle(.glass)
            }
        }
        .padding(AliPlayDesign.Spacing.xLarge)
        .background(
            RoundedRectangle(cornerRadius: AliPlayDesign.Radius.hudCapsule, style: .continuous)
                .fill(Color(white: 0.11))
        )
        .padding(AliPlayDesign.Spacing.xLarge)
        .environment(\.colorScheme, .dark)
    }

    private func errorOverlay(message: String) -> some View {
        VStack(spacing: AliPlayDesign.Spacing.standard) {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.system(size: 40))
                .foregroundStyle(.yellow)
                .accessibilityHidden(true)

            Text("player.error.title")
                .font(.headline)
                .foregroundStyle(.white)

            Text(message)
                .font(.subheadline)
                .foregroundStyle(.white.opacity(0.82))
                .multilineTextAlignment(.center)
                .frame(maxWidth: 340)

            GlassEffectContainer(spacing: AliPlayDesign.GlassSpacing.toolbar) {
                HStack(spacing: AliPlayDesign.Spacing.medium) {
                    Button(String(localized: "player.close"), role: .cancel, action: onClose)
                        .buttonStyle(.glass)
                        .accessibilityIdentifier("player.errorCloseButton")

                    Button(String(localized: "common.retry")) {
                        session.retry()
                    }
                    .buttonStyle(.glassProminent)
                    .accessibilityIdentifier("player.errorRetryButton")
                }
            }
        }
        .padding(AliPlayDesign.Spacing.xLarge)
        .background(
            RoundedRectangle(cornerRadius: AliPlayDesign.Radius.hudCapsule, style: .continuous)
                .fill(Color(white: 0.11))
        )
        .padding(AliPlayDesign.Spacing.xLarge)
        .environment(\.colorScheme, .dark)
    }
}
