/// Monotonic wall-clock timing for one dispatched action.
///
/// For a parent action, elapsed time includes awaited middleware and recursively dispatched
/// follow-ups. Each follow-up also receives its own report. Concurrent action timings may overlap.
public struct StoreActionTiming<Action: Actionable>: Sendable {
    /// The action that completed processing.
    public let action: Action
    /// The monotonic instant immediately before reduction.
    public let startedAt: ContinuousClock.Instant
    /// The monotonic instant after middleware and follow-ups completed.
    public let finishedAt: ContinuousClock.Instant

    /// The elapsed time for this action.
    public var duration: Duration { startedAt.duration(to: finishedAt) }
}

/// A synchronous observer called on the main actor when an action finishes processing.
/// Keep it nonblocking; aggregate or enqueue measurements in an application-owned sink.
public typealias StoreActionTimingHandler<Action: Actionable> = @MainActor @Sendable (StoreActionTiming<Action>) -> Void
