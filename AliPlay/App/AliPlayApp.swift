import SwiftUI

@main
struct AliPlayApp: App {
    @UIApplicationDelegateAdaptor(AliPlayAppDelegate.self) private var appDelegate
    @State private var settings: AppSettings
    @State private var persistence: PlaybackPersistenceStore
    @State private var coordinator: AppCoordinator

    init() {
        let appSettings = AppSettings()
        let store = PlaybackPersistenceStore()
        _settings = State(initialValue: appSettings)
        _persistence = State(initialValue: store)
        _coordinator = State(initialValue: AppCoordinator(settings: appSettings, persistence: store))
    }

    var body: some Scene {
        WindowGroup {
            RootContainerView(settings: settings, coordinator: coordinator)
                .onOpenURL { url in
                    coordinator.openVideoURL(url)
                }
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
    }
}
