import SwiftUI
import UniformTypeIdentifiers

struct HomeView: View {
    @Bindable var settings: AppSettings
    @Bindable var coordinator: AppCoordinator
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.verticalSizeClass) private var verticalSizeClass
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    /// One importer only: two .fileImporter modifiers on the same view conflict in
    /// SwiftUI presentation, which left Open Video unresponsive after the first video.
    private enum ImporterMode {
        case video
        case folder
    }

    private enum HomeSheet: Identifiable {
        case settings
        case defaultGuide
        var id: Self { self }
    }

    @State private var presentedSheet: HomeSheet?
    @State private var importerMode: ImporterMode = .video
    @State private var isPresentingImporter = false
    @State private var searchText = ""
    @State private var sortOrder: RecentsSortOrder = .recent
    @State private var layoutMode: RecentsLayoutMode = .grid

    private var filteredRecords: [PlaybackRecord] {
        RecentsFilter.apply(
            records: coordinator.persistence.records,
            query: searchText,
            sortOrder: sortOrder
        )
    }

    private var gridColumns: [GridItem] {
        if horizontalSizeClass == .regular || verticalSizeClass == .compact {
            return [GridItem(.adaptive(minimum: 260, maximum: 360), spacing: AliPlayDesign.Spacing.standard)]
        }
        return [GridItem(.flexible(), spacing: AliPlayDesign.Spacing.standard)]
    }

    var body: some View {
        NavigationStack {
            Group {
                if coordinator.persistence.records.isEmpty {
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
                } else {
                    populatedRecentsContent
                        .searchable(
                            text: $searchText,
                            placement: .navigationBarDrawer(displayMode: .automatic),
                            prompt: Text("home.search.prompt")
                        )
                }
            }
            .background(ambientBackground)
            .navigationTitle(Text("app.name"))
            .navigationBarTitleDisplayMode(.large)
            .toolbar {
                if !coordinator.persistence.records.isEmpty {
                    ToolbarItem(placement: .topBarTrailing) {
                        Menu {
                            Picker(String(localized: "home.sort.title"), selection: $sortOrder) {
                                ForEach(RecentsSortOrder.allCases) { order in
                                    Text(order.localizedTitle).tag(order)
                                }
                            }

                            Divider()

                            Picker(String(localized: "home.layout.title"), selection: $layoutMode) {
                                Label("home.layout.grid", systemImage: "square.grid.2x2")
                                    .tag(RecentsLayoutMode.grid)
                                Label("home.layout.list", systemImage: "list.bullet")
                                    .tag(RecentsLayoutMode.list)
                            }
                        } label: {
                            Image(systemName: "arrow.up.arrow.down")
                                .accessibilityLabel(Text("home.sort.title"))
                        }
                        .accessibilityIdentifier("home.sortMenuButton")
                    }
                }

                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        presentedSheet = .settings
                    } label: {
                        Image(systemName: "gearshape")
                            .accessibilityLabel(Text("settings.title"))
                    }
                    .accessibilityIdentifier("home.settingsButton")
                }
            }
            .fileImporter(
                isPresented: $isPresentingImporter,
                allowedContentTypes: importerMode == .video
                    ? MediaFormatRegistry.supportedVideoContentTypes
                    : [.folder],
                allowsMultipleSelection: importerMode == .video
            ) { result in
                switch result {
                case let .success(urls):
                    if importerMode == .video {
                        coordinator.openSelection(urls: urls)
                    } else if let folderURL = urls.first {
                        coordinator.openFolder(url: folderURL)
                    }
                case let .failure(error):
                    coordinator.lastErrorMessage = error.localizedDescription
                }
            }
            .sheet(item: $presentedSheet) { sheet in
                switch sheet {
                case .settings:
                    SettingsView(settings: settings, coordinator: coordinator)
                        .environment(\.dynamicTypeSize, dynamicTypeSize)
                case .defaultGuide:
                    NavigationStack {
                        DefaultPlayerGuideView()
                            .toolbar {
                                ToolbarItem(placement: .confirmationAction) {
                                    Button(String(localized: "common.done")) {
                                        presentedSheet = nil
                                    }
                                }
                            }
                    }
                    .environment(\.dynamicTypeSize, dynamicTypeSize)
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
            .onChange(of: coordinator.shouldPresentVideoPickerFromIntent, initial: true) { _, shouldPresent in
                if shouldPresent {
                    coordinator.shouldPresentVideoPickerFromIntent = false
                    presentImporter(.video)
                }
            }
        }
    }

    // MARK: - Populated Continue Watching / Recents

    private var populatedRecentsContent: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: AliPlayDesign.Spacing.large) {
                if !settings.hasDismissedDefaultPlayerTip && searchText.isEmpty {
                    defaultPlayerTipCard
                        .transition(.opacity)
                }

                // Primary Open Video + Open Folder actions cleanly grouped
                HStack(spacing: AliPlayDesign.Spacing.medium) {
                    openActionsRow
                    Spacer(minLength: 0)
                }

                if filteredRecords.isEmpty {
                    ContentUnavailableView.search(text: searchText)
                        .padding(.top, AliPlayDesign.Spacing.section)
                } else {
                    Text("home.section.continueWatching")
                        .font(.title3.weight(.semibold))
                        .foregroundStyle(.primary)

                    if layoutMode == .grid {
                        LazyVGrid(columns: gridColumns, spacing: AliPlayDesign.Spacing.standard) {
                            ForEach(filteredRecords) { record in
                                recentButton(for: record) {
                                    RecentVideoCardView(record: record) {
                                        coordinator.persistence.resolveBookmark(for: record)
                                    }
                                }
                            }
                        }
                    } else {
                        LazyVStack(spacing: AliPlayDesign.Spacing.medium) {
                            ForEach(filteredRecords) { record in
                                recentButton(for: record) {
                                    RecentVideoRowView(record: record) {
                                        coordinator.persistence.resolveBookmark(for: record)
                                    }
                                }
                            }
                        }
                    }
                }
            }
            .padding(.horizontal, AliPlayDesign.Spacing.standard)
            .padding(.vertical, AliPlayDesign.Spacing.standard)
        }
    }

    private func recentButton<Content: View>(
        for record: PlaybackRecord,
        @ViewBuilder content: () -> Content
    ) -> some View {
        Button {
            coordinator.openRecord(record)
        } label: {
            content()
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("home.recentCard.\(record.id)")
        .contextMenu {
            Button {
                coordinator.openRecord(record)
            } label: {
                Label("home.context.play", systemImage: "play.fill")
            }

            if record.progressFraction > 0 && !record.isWatched {
                Button {
                    coordinator.openRecord(record, startOver: true)
                } label: {
                    Label("player.menu.startOver", systemImage: "arrow.counterclockwise")
                }
            }

            Button {
                coordinator.persistence.setWatched(!record.isWatched, for: record.id)
            } label: {
                Label(
                    record.isWatched ? "home.context.markUnwatched" : "home.context.markWatched",
                    systemImage: record.isWatched ? "eye.slash" : "checkmark.circle"
                )
            }

            Divider()

            Button(role: .destructive) {
                withAnimation(AliPlayDesign.standardAnimation(reduceMotion: reduceMotion)) {
                    coordinator.removeRecord(record)
                }
            } label: {
                Label("home.context.remove", systemImage: "trash")
            }
        }
    }

    // MARK: - Default Player Tip & Empty State

    private var defaultPlayerTipCard: some View {
        VStack(alignment: .leading, spacing: AliPlayDesign.Spacing.medium) {
            if dynamicTypeSize.isAccessibilitySize {
                HStack {
                    Image(systemName: "folder.badge.gearshape")
                        .font(.title3)
                        .foregroundStyle(Color.accentColor)
                        .accessibilityHidden(true)
                    Spacer()
                    dismissDefaultTipButton
                }

                VStack(alignment: .leading, spacing: AliPlayDesign.Spacing.xSmall) {
                    Text("home.defaultTip.title")
                        .font(.headline)
                        .foregroundStyle(.primary)

                    Text("home.defaultTip.body")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            } else {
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

                    dismissDefaultTipButton
                }
            }

            Button {
                presentedSheet = .defaultGuide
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

    private var dismissDefaultTipButton: some View {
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

            openActionsRow
                .padding(.top, AliPlayDesign.Spacing.small)

            Spacer(minLength: AliPlayDesign.Spacing.section)
        }
        .frame(maxWidth: .infinity)
    }

    private var openActionsRow: some View {
        GlassEffectContainer(spacing: AliPlayDesign.GlassSpacing.toolbar) {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: AliPlayDesign.Spacing.medium) {
                    openVideoPrimaryButton
                    openFolderSecondaryButton
                }
                VStack(alignment: .leading, spacing: AliPlayDesign.Spacing.medium) {
                    openVideoPrimaryButton
                    openFolderSecondaryButton
                }
            }
        }
    }

    private var openVideoPrimaryButton: some View {
        Button {
            presentImporter(.video)
        } label: {
            Label("home.openVideo", systemImage: "film.stack")
                .font(.headline)
                .padding(.horizontal, AliPlayDesign.Spacing.standard)
                .padding(.vertical, AliPlayDesign.Spacing.small)
        }
        .buttonStyle(.glass)
        .tint(Color.accentColor)
        .accessibilityIdentifier("home.openVideoButton")
    }

    private var openFolderSecondaryButton: some View {
        Button {
            presentImporter(.folder)
        } label: {
            Label("home.openFolder", systemImage: "folder")
                .font(.subheadline.weight(.semibold))
                .padding(.horizontal, AliPlayDesign.Spacing.medium)
                .padding(.vertical, AliPlayDesign.Spacing.small)
        }
        .buttonStyle(.glass)
        .accessibilityIdentifier("home.openFolderButton")
    }

    private func presentImporter(_ mode: ImporterMode) {
        importerMode = mode
        // Present on the next run-loop turn so the importer reads the new mode's
        // content types, and so a just-dismissed player/picker cannot swallow it.
        DispatchQueue.main.async {
            isPresentingImporter = true
        }
    }

    /// Soft ambient colour the Liquid Glass controls can refract; plain
    /// systemBackground (pure black in dark mode) made the glass read as flat pills.
    private var ambientBackground: some View {
        ZStack {
            Color(.systemBackground)
            LinearGradient(
                colors: [
                    Color.accentColor.opacity(0.28),
                    Color.purple.opacity(0.16),
                    Color.clear
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
            Circle()
                .fill(Color.teal.opacity(0.20))
                .frame(width: 340, height: 340)
                .blur(radius: 90)
                .offset(x: 140, y: -260)
            Circle()
                .fill(Color.orange.opacity(0.14))
                .frame(width: 300, height: 300)
                .blur(radius: 100)
                .offset(x: -160, y: 320)
        }
        .ignoresSafeArea()
        .accessibilityHidden(true)
    }
}
