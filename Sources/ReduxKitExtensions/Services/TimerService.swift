import ReduxKit

/// Emits a periodic action after each interval, starting after the first interval has elapsed.
public struct TimerService<Action: Actionable>: StoreService {
    private let interval: Duration
    private let sleep: @Sendable (Duration) async throws -> Void
    private let action: @Sendable () -> Action

    /// Creates a timer with a positive interval and an injectable clock.
    /// The stream retains only the newest pending tick; slow consumers may miss ticks.
    public init<C: Clock>(
        interval: Duration,
        clock: C,
        action: @escaping @Sendable () -> Action
    ) where C.Duration == Duration {
        precondition(interval > .zero, "Timer interval must be positive")
        self.interval = interval
        self.sleep = { try await clock.sleep(for: $0) }
        self.action = action
    }

    /// Creates a timer using a continuous clock.
    public init(interval: Duration, action: @escaping @Sendable () -> Action) {
        self.init(interval: interval, clock: ContinuousClock(), action: action)
    }

    /// Creates a fresh timer stream; cancellation stops its producer task.
    public func actions() -> AsyncStream<Action> {
        AsyncStream(bufferingPolicy: .bufferingNewest(1)) { continuation in
            let task = Task {
                defer { continuation.finish() }
                do {
                    while !Task.isCancelled {
                        try await sleep(interval)
                        try Task.checkCancellation()
                        if case .terminated = continuation.yield(action()) { return }
                    }
                } catch {
                    // Cancellation (or a failed custom clock) ends the stream.
                }
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }
}
