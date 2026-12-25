import Foundation

/// Balanced, leak-free wrapper around `URL.startAccessingSecurityScopedResource()`.
/// Guarantees `stopAccessingSecurityScopedResource()` is called exactly once when released.
public final class SecurityScopedResourceLease: @unchecked Sendable {
    public let url: URL
    private let lock = NSLock()
    private var isAccessing: Bool

    public init(url: URL) {
        self.url = url
        self.isAccessing = url.startAccessingSecurityScopedResource()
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
        }
    }

    deinit {
        release()
    }
}
