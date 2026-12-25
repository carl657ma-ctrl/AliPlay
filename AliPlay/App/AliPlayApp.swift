import SwiftUI

@main
struct AliPlayApp: App {
    @UIApplicationDelegateAdaptor(AliPlayAppDelegate.self) private var appDelegate
    @State private var settings: AppSettings
    @State private var persistence: PlaybackPersistenceStore
    @State private var coordinator: AppCoordinator

    init() {
        let appSettings: AppSettings
        let store: PlaybackPersistenceStore
        if UITestSupport.isUITestMode {
            appSettings = AppSettings(defaults: UITestSupport.makeIsolatedDefaults())
            store = PlaybackPersistenceStore(storageURL: UITestSupport.makeIsolatedStorageURL())
        } else {
            appSettings = AppSettings()
            store = PlaybackPersistenceStore()
        }
        _settings = State(initialValue: appSettings)
        _persistence = State(initialValue: store)
        _coordinator = State(initialValue: AppCoordinator(settings: appSettings, persistence: store))
    }

    var body: some Scene {
        WindowGroup {
            let root = RootContainerView(settings: settings, coordinator: coordinator)
                .preferredColorScheme(UITestSupport.forcedColorScheme)
                .onOpenURL { url in
                    coordinator.openVideoURL(url)
                }
                .task {
                    await UITestSupport.bootstrapIfNeeded(coordinator: coordinator)
                }

            if let forcedSize = UITestSupport.forcedDynamicTypeSize {
                root.environment(\.dynamicTypeSize, forcedSize)
            } else {
                root
            }
        }
    }
}

/// Switches cleanly between Home and full-screen Player without flashing Home on cold launch from Files.
private struct RootContainerView: View {
    @Bindable var settings: AppSettings
    @Bindable var coordinator: AppCoordinator
    @State private var intentRouter = AliPlayIntentRouter.shared

    var body: some View {
        ZStack {
            if let session = coordinator.activeSession {
                PlayerView(session: session) {
                    coordinator.closePlayer()
                }
                .transition(.opacity)
            } else {
                HomeView(settings: settings, coordinator: coordinator)
                    .transition(.opacity)
            }
        }
        .onChange(of: intentRouter.pendingAction) { _, newAction in
            guard let action = newAction else { return }
            _ = intentRouter.consumePendingAction()
            handleIntentAction(action)
        }
    }

    private func handleIntentAction(_ action: AliPlayIntentAction) {
        switch action {
        case .openVideoPicker:
            if coordinator.activeSession != nil {
                coordinator.closePlayer()
            }
            coordinator.shouldPresentVideoPickerFromIntent = true
        case .continueWatching:
            if let nextRecord = coordinator.persistence.records.first(where: { !$0.isWatched })
                ?? coordinator.persistence.records.first {
                coordinator.openRecord(nextRecord)
            } else {
                coordinator.shouldPresentVideoPickerFromIntent = true
            }
        }
    }
}
