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

                    emptyLibraryState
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
                        coordinator.handleIncomingURL(first)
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
            .sheet(item: $coordinator.activeInspection, onDismiss: {
                coordinator.dismissInspection()
            }) { inspection in
                FileInspectionSheet(inspection: inspection) {
                    coordinator.dismissInspection()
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

            GlassEffectContainer(spacing: AliPlayDesign.GlassSpacing.toolbar) {
                Button {
                    isPresentingFileImporter = true
                } label: {
                    Label("home.openVideo", systemImage: "film.stack")
                        .font(.headline)
                        .padding(.horizontal, AliPlayDesign.Spacing.large)
                        .padding(.vertical, AliPlayDesign.Spacing.medium)
                }
                .buttonStyle(.glassProminent)
                .accessibilityIdentifier("home.openVideoButton")
            }
            .padding(.top, AliPlayDesign.Spacing.small)

            Spacer(minLength: AliPlayDesign.Spacing.section)
        }
        .frame(maxWidth: .infinity)
    }
}

private struct FileInspectionSheet: View {
    let inspection: OpenedMediaInspection
    let onDismiss: () -> Void

    var body: some View {
        NavigationStack {
            List {
                Section {
                    LabeledContent(String(localized: "inspector.fileName"), value: inspection.fileName)
                    LabeledContent(String(localized: "inspector.format"), value: "\(inspection.fileExtension) • \(inspection.contentTypeDescription)")
                    if let bytes = inspection.fileSizeBytes {
                        LabeledContent(
                            String(localized: "inspector.size"),
                            value: ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
                        )
                    }
                    LabeledContent(
                        String(localized: "inspector.accessMode"),
                        value: inspection.openedInPlace
                            ? String(localized: "inspector.inPlace")
                            : String(localized: "inspector.inbox")
                    )
                    LabeledContent(String(localized: "inspector.engine"), value: inspection.preferredEngine.displayName)
                } header: {
                    Text("inspector.section.details")
                }
            }
            .listStyle(.insetGrouped)
            .navigationTitle(Text("inspector.title"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(String(localized: "common.done"), action: onDismiss)
                }
            }
        }
        .presentationDetents([.medium])
    }
}
