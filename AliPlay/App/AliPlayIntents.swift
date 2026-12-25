import AppIntents
import Foundation
import Observation

/// Pending action dispatched from Apple Shortcuts / Spotlight App Intents into the running app.
public enum AliPlayIntentAction: Equatable, Sendable {
    case openVideoPicker
    case continueWatching
}

/// Main-actor bridge delivering App Intent actions cleanly into SwiftUI without app extensions or paid entitlements.
@MainActor
@Observable
public final class AliPlayIntentRouter {
    public static let shared = AliPlayIntentRouter()

    public var pendingAction: AliPlayIntentAction?

    private init() {}

    public func consumePendingAction() -> AliPlayIntentAction? {
        defer { pendingAction = nil }
        return pendingAction
    }
}

/// Shortcut: "Open Video" in AliPlay — launches the app and immediately presents the native Files video picker.
public struct OpenVideoAppIntent: AppIntent {
    public static let title: LocalizedStringResource = "intent.openVideo.title"
    public static let description: IntentDescription? = IntentDescription("intent.openVideo.description")
    public static let supportedModes: IntentModes = .foreground(.immediate)

    public init() {}

    @MainActor
    public func perform() async throws -> some IntentResult {
        AliPlayIntentRouter.shared.pendingAction = .openVideoPicker
        return .result()
    }
}

/// Shortcut: "Continue Watching" in AliPlay — launches the app and immediately resumes the latest unwatched video.
public struct ContinueWatchingAppIntent: AppIntent {
    public static let title: LocalizedStringResource = "intent.continueWatching.title"
    public static let description: IntentDescription? = IntentDescription("intent.continueWatching.description")
    public static let supportedModes: IntentModes = .foreground(.immediate)

    public init() {}

    @MainActor
    public func perform() async throws -> some IntentResult {
        AliPlayIntentRouter.shared.pendingAction = .continueWatching
        return .result()
    }
}

/// Registers built-in AliPlay shortcuts automatically in the iOS Shortcuts app without paid entitlements.
public struct AliPlayShortcutsProvider: AppShortcutsProvider {
    public static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: OpenVideoAppIntent(),
            phrases: [
                "Open a video in \(.applicationName)",
                "Open Video in \(.applicationName)",
            ],
            shortTitle: "intent.openVideo.title",
            systemImageName: "film.stack"
        )
        AppShortcut(
            intent: ContinueWatchingAppIntent(),
            phrases: [
                "Continue watching in \(.applicationName)",
                "Resume video in \(.applicationName)",
            ],
            shortTitle: "intent.continueWatching.title",
            systemImageName: "play.circle"
        )
    }
}
