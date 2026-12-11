import Foundation
import ReduxKit

/// Observes notifications and maps them to actions synchronously on the posting thread.
/// Uses cross-platform Foundation NotificationCenter, including on Linux.
public struct NotificationService<Action: Actionable>: StoreService {
    private let name: Notification.Name
    private let center: NotificationCenter
    private let bufferingPolicy: AsyncStream<Action>.Continuation.BufferingPolicy
    private let transform: @Sendable (Notification) -> Action?

    /// Creates a service. The default buffer retains the newest 64 pending actions, dropping older
    /// pending actions on overflow. The transform can be called concurrently, outside TaskLocal scope.
    public init(
        name: Notification.Name,
        center: NotificationCenter = .default,
        bufferingPolicy: AsyncStream<Action>.Continuation.BufferingPolicy = .bufferingNewest(64),
        transform: @escaping @Sendable (Notification) -> Action?
    ) {
        self.name = name
        self.center = center
        self.bufferingPolicy = bufferingPolicy
        self.transform = transform
    }

    /// Registers the observer synchronously, returning a fresh stream for each run.
    public func actions() -> AsyncStream<Action> {
        AsyncStream(bufferingPolicy: bufferingPolicy) { continuation in
            let observation = NotificationObservation(center: center)
            continuation.onTermination = { _ in observation.cancel() }
            let token = center.addObserver(forName: name, object: nil, queue: nil) { notification in
                if let action = transform(notification) {
                    continuation.yield(action)
                }
            }
            observation.install(token)
        }
    }
}

/// Foundation observer tokens are not Sendable on all supported SDKs. The lock protects the token
/// and cancellation flag; ownership is transferred once, and removal occurs outside the lock.
private final class NotificationObservation: @unchecked Sendable {
    private let center: NotificationCenter
    private let lock = NSLock()
    private var token: (any NSObjectProtocol)?
    private var cancelled = false

    init(center: NotificationCenter) {
        self.center = center
    }

    func install(_ token: any NSObjectProtocol) {
        lock.lock()
        if cancelled {
            lock.unlock()
            center.removeObserver(token)
        } else {
            self.token = token
            lock.unlock()
        }
    }

    func cancel() {
        lock.lock()
        cancelled = true
        let token = token
        self.token = nil
        lock.unlock()
        if let token {
            center.removeObserver(token)
        }
    }
}
