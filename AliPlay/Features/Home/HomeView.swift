import SwiftUI
import UniformTypeIdentifiers

struct HomeView: View {
    @Bindable var settings: AppSettings
    @Bindable var coordinator: AppCoordinator
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var isPresentingFileImporter = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: AliPlayDesign.Spacing.xLarge) {
                    if !settings.hasDismissedDefaultPlayerTip {
                        defaultPlayerTipCard
                            .transition(.opacity)
                    }

                    if coordinator.persistence.records.isEmpty {
                        emptyLibraryState
                    } else {
                        populatedRecentsPreview
                    }
                }
                .padding(.horizontal, AliPlayDesign.Spacing.standard)
                .padding(.vertical, AliPlayDesign.Spacing.large)
            }
            .background(Color(.systemBackground))
            .navigationTitle(Text("app.name"))
            .navigationBarTitleDisplayMode(.large)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        coordinator.isPresentingSettings = true
                    } label: {
                        Image(systemName: "gearshape")
                            .accessibilityLabel(Text("settings.title"))
                    }
                    .accessibilityIdentifier("home.settingsButton")
                }
            }
            .fileImporter(
                isPresented: $isPresentingFileImporter,
                allowedContentTypes: MediaFormatRegistry.supportedVideoContentTypes,
                allowsMultipleSelection: false
            ) { result in
                switch result {
                case let .success(urls):
                    if let first = urls.first {
                        coordinator.openVideoURL(first)
                    }
                case let .failure(error):
                    coordinator.lastErrorMessage = error.localizedDescription
                }
            }
            .sheet(isPresented: $coordinator.isPresentingSettings) {
                SettingsView(settings: settings, coordinator: coordinator)
            }
            .sheet(isPresented: $coordinator.isPresentingDefaultGuide) {
                NavigationStack {
                    DefaultPlayerGuideView()
                        .toolbar {
                            ToolbarItem(placement: .confirmationAction) {
                                Button(String(localized: "common.done")) {
                                    coordinator.isPresentingDefaultGuide = false
                                }
                            }
                        }
                }
            }
            .alert(
                Text("error.title"),
                isPresented: Binding(
                    get: { coordinator.lastErrorMessage != nil },
                    set: { if !$0 { coordinator.lastErrorMessage = nil } }
                ),
                actions: {
                    Button(String(localized: "common.ok"), role: .cancel) {
                        coordinator.lastErrorMessage = nil
                    }
                },
                message: {
                    Text(coordinator.lastErrorMessage ?? "")
                }
            )
        }
    }

    private var defaultPlayerTipCard: some View {
        VStack(alignment: .leading, spacing: AliPlayDesign.Spacing.medium) {
            HStack(alignment: .top, spacing: AliPlayDesign.Spacing.medium) {
                Image(systemName: "folder.badge.gearshape")
                    .font(.title3)
                    .foregroundStyle(Color.accentColor)
                    .accessibilityHidden(true)

                VStack(alignment: .leading, spacing: AliPlayDesign.Spacing.xSmall) {
                    Text("home.defaultTip.title")
                        .font(.headline)
                        .foregroundStyle(.primary)

                    Text("home.defaultTip.body")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }

                Spacer(minLength: AliPlayDesign.Spacing.small)

                Button {
                    withAnimation(AliPlayDesign.standardAnimation(reduceMotion: reduceMotion)) {
                        settings.dismissDefaultPlayerTip()
                    }
                } label: {
                    Image(systemName: "xmark")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(.secondary)
                        .frame(width: AliPlayDesign.TouchTarget.minimum, height: AliPlayDesign.TouchTarget.minimum)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Text("home.defaultTip.dismiss"))
                .accessibilityIdentifier("home.dismissDefaultTipButton")
            }

            Button {
                coordinator.isPresentingDefaultGuide = true
            } label: {
                Label("home.defaultTip.action", systemImage: "arrow.up.forward.app")
                    .font(.subheadline.weight(.semibold))
            }
            .buttonStyle(.bordered)
            .accessibilityIdentifier("home.defaultTipLearnMoreButton")
        }
        .padding(AliPlayDesign.Spacing.standard)
        .background(
            RoundedRectangle(cornerRadius: AliPlayDesign.Radius.banner, style: .continuous)
                .fill(Color(.secondarySystemBackground))
        )
    }

    private var emptyLibraryState: some View {
        VStack(spacing: AliPlayDesign.Spacing.large) {
            Spacer(minLength: AliPlayDesign.Spacing.section)

            Image(systemName: "play.rectangle.on.rectangle")
                .font(.system(size: 56, weight: .light))
                .foregroundStyle(Color.accentColor)
                .symbolRenderingMode(.hierarchical)
                .accessibilityHidden(true)

            VStack(spacing: AliPlayDesign.Spacing.small) {
                Text("home.empty.title")
                    .font(.title2.weight(.semibold))
                    .foregroundStyle(.primary)
                    .multilineTextAlignment(.center)

                Text("home.empty.subtitle")
                    .font(.body)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: 420)
            }

            openVideoButton
                .padding(.top, AliPlayDesign.Spacing.small)

            Spacer(minLength: AliPlayDesign.Spacing.section)
        }
        .frame(maxWidth: .infinity)
    }

    private var populatedRecentsPreview: some View {
        VStack(alignment: .leading, spacing: AliPlayDesign.Spacing.standard) {
            HStack {
                Text("home.section.continueWatching")
                    .font(.title3.weight(.semibold))
                Spacer()
                openVideoButton
            }

            LazyVStack(spacing: AliPlayDesign.Spacing.medium) {
                ForEach(coordinator.persistence.records) { record in
                    Button {
                        coordinator.openRecord(record)
                    } label: {
                        HStack(spacing: AliPlayDesign.Spacing.medium) {
                            ZStack {
                                RoundedRectangle(cornerRadius: AliPlayDesign.Radius.badge, style: .continuous)
                                    .fill(Color(.tertiarySystemFill))
                                Image(systemName: "play.fill")
                                    .font(.headline)
                                    .foregroundStyle(Color.accentColor)
                            }
                            .frame(width: 64, height: 36)

                            VStack(alignment: .leading, spacing: 4) {
                                Text(record.displayTitle)
                                    .font(.headline)
                                    .foregroundStyle(.primary)
                                    .lineLimit(1)

                                HStack(spacing: AliPlayDesign.Spacing.small) {
                                    if record.duration > 0 {
                                        Text(PlaybackTimeFormatter.format(record.duration))
                                            .font(.caption)
                                            .monospacedDigit()
                                            .foregroundStyle(.secondary)
                                    }
                                    if let res = record.verifiedResolution {
                                        Text(res)
                                            .font(.caption2.weight(.semibold))
                                            .foregroundStyle(.secondary)
                                    }
                                    if let hdr = record.verifiedHDR.badgeText {
                                        Text(hdr)
                                            .font(.caption2.weight(.semibold))
                                            .foregroundStyle(Color.accentColor)
                                    }
                                }

                                if record.progressFraction > 0 && !record.isWatched {
                                    ProgressView(value: record.progressFraction)
                                        .tint(Color.accentColor)
                                }
                            }
                            Spacer()
                        }
                        .padding(AliPlayDesign.Spacing.medium)
                        .background(
                            RoundedRectangle(cornerRadius: AliPlayDesign.Radius.card, style: .continuous)
                                .fill(Color(.secondarySystemBackground))
                        )
                    }
                    .buttonStyle(.plain)
                    .contextMenu {
                        Button {
                            coordinator.openRecord(record)
                        } label: {
                            Label("home.context.play", systemImage: "play.fill")
                        }
                        Button {
                            coordinator.persistence.setWatched(!record.isWatched, for: record.id)
                        } label: {
                            Label(
                                record.isWatched ? "home.context.markUnwatched" : "home.context.markWatched",
                                systemImage: record.isWatched ? "eye.slash" : "checkmark.circle"
                            )
                        }
                        Button(role: .destructive) {
                            coordinator.persistence.removeRecord(id: record.id)
                        } label: {
                            Label("home.context.remove", systemImage: "trash")
                        }
                    }
                }
            }
        }
    }

    private var openVideoButton: some View {
        GlassEffectContainer(spacing: AliPlayDesign.GlassSpacing.toolbar) {
            Button {
                isPresentingFileImporter = true
            } label: {
                Label("home.openVideo", systemImage: "film.stack")
                    .font(.headline)
                    .padding(.horizontal, AliPlayDesign.Spacing.standard)
                    .padding(.vertical, AliPlayDesign.Spacing.small)
            }
            .buttonStyle(.glassProminent)
            .accessibilityIdentifier("home.openVideoButton")
        }
    }
}
