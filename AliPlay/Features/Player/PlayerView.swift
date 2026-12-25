import SwiftUI

/// Full-screen pure-black player hosting the active engine video surface,
/// Liquid Glass HUD, iCloud/loading indicators, audio-only view, and error recovery overlay.
struct PlayerView: View {
    @Bindable var session: PlaybackSessionController
    let onClose: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack {
            Color.black
                .ignoresSafeArea()

            videoSurface

            if session.isAudioOnly {
                audioOnlyBackdrop
            }

            // Tap layer to toggle HUD visibility smoothly.
            Color.clear
                .contentShape(Rectangle())
                .ignoresSafeArea()
                .onTapGesture {
                    withAnimation(AliPlayDesign.standardAnimation(reduceMotion: reduceMotion)) {
                        session.toggleHUD()
                    }
                }

            switch session.state {
            case let .downloadingFromICloud(progress):
                iCloudLoadingOverlay(progress: progress)
            case let .failed(message):
                errorOverlay(message: message)
            default:
                if session.isHUDVisible {
                    PlayerHUDView(session: session, onClose: onClose)
                        .transition(.opacity)
                }
            }
        }
        .statusBarHidden(!session.isHUDVisible)
        .persistentSystemOverlays(session.isHUDVisible ? .automatic : .hidden)
        .sheet(isPresented: $session.isTrackSheetPresented) {
            TrackSelectionSheet(session: session)
        }
    }

    @ViewBuilder
    private var videoSurface: some View {
        if let avEngine = session.avFoundationEngine {
            AVPlayerSurfaceView(
                player: avEngine.player,
                aspectMode: session.aspectMode,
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
    }
}
