import SwiftUI

@main
struct AliPlayApp: App {
    @State private var settings = AppSettings()
    @State private var coordinator = AppCoordinator()

    var body: some Scene {
        WindowGroup {
            HomeView(settings: settings, coordinator: coordinator)
                .onOpenURL { url in
                    coordinator.handleIncomingURL(url)
                }
        }
    }
}
