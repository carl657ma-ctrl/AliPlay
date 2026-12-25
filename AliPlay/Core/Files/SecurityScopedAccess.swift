import Foundation

/// Balanced, leak-free wrapper around `URL.startAccessingSecurityScopedResource()`.
/// Guarantees `stopAccessingSecurityScopedResource()` is called exactly once when released.
public final class SecurityScopedResourceLease: @unchecked Sendable {
    private static let counterLock = NSLock()
    private nonisolated(unsafe) static var _activeCount: Int = 0

    /// Diagnostic count of currently active security-scoped leases (verified == 0 in lifecycle leak tests).
    public static var activeLeaseCount: Int {
        counterLock.withLock { _activeCount }
    }

    public let url: URL
    private let lock = NSLock()
    private var isAccessing: Bool

    public init(url: URL) {
        self.url = url
        let started = url.startAccessingSecurityScopedResource()
        self.isAccessing = started
        if started {
            Self.counterLock.withLock { Self._activeCount += 1 }
        }
    }

    public var hasSecurityScope: Bool {
        lock.withLock { isAccessing }
    }

    public func release() {
        let shouldStop = lock.withLock { () -> Bool in
            guard isAccessing else { return false }
            isAccessing = false
            return true
        }
        if shouldStop {
            url.stopAccessingSecurityScopedResource()
            Self.counterLock.withLock { Self._activeCount = max(0, Self._activeCount - 1) }
        }
    }

    deinit {
        release()
    }
}
