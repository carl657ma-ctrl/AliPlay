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
#if DEBUG
        if UITestSupport.isUITestMode {
            appSettings = AppSettings(defaults: UITestSupport.makeIsolatedDefaults())
            store = PlaybackPersistenceStore(storageURL: UITestSupport.makeIsolatedStorageURL())
        } else {
            appSettings = AppSettings()
            store = PlaybackPersistenceStore()
        }
#else
        appSettings = AppSettings()
        store = PlaybackPersistenceStore()
#endif
        _settings = State(initialValue: appSettings)
        _persistence = State(initialValue: store)
        _coordinator = State(initialValue: AppCoordinator(settings: appSettings, persistence: store))
    }

    var body: some Scene {
        WindowGroup {
#if DEBUG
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
#else
            RootContainerView(settings: settings, coordinator: coordinator)
                .onOpenURL { url in
                    coordinator.openVideoURL(url)
                }
#endif
        }
    }
}

/// Switches cleanly between Home and full-screen Player without flashing Home on cold launch from Files.
private struct RootContainerView: View {
    @Bindable var settings: AppSettings
    @Bindable var coordinator: AppCoordinator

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
        .onChange(of: AliPlayIntentRouter.shared.pendingAction, initial: true) { _, newAction in
            guard let action = newAction else { return }
            _ = AliPlayIntentRouter.shared.consumePendingAction()
            coordinator.handleIntentAction(action)
        }
    }
}
