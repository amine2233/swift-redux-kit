import ReduxKit

/// Monotonic wall-clock timing for one middleware invocation.
public struct MiddlewareTiming<Action: Actionable>: Sendable {
    /// The action passed to the wrapped middleware.
    public let action: Action
    /// The monotonic instant before the wrapped middleware began.
    public let startedAt: ContinuousClock.Instant
    /// The monotonic instant after the wrapped middleware returned.
    public let finishedAt: ContinuousClock.Instant

    /// The elapsed time for the wrapped middleware, including suspension.
    public var duration: Duration { startedAt.duration(to: finishedAt) }
}

/// Measures an existing middleware and forwards its result to the store.
public struct TimingMiddleware<State: Sendable & Hashable, Action: Actionable>: Middleware {
    private let middleware: any Middleware<State, Action>
    private let observe: @Sendable (MiddlewareTiming<Action>) -> Void

    /// Wraps a middleware and calls the observer once per completed invocation.
    /// Keep the observer fast. Independent invocations may overlap.
    public init(
        _ middleware: any Middleware<State, Action>,
        observe: @escaping @Sendable (MiddlewareTiming<Action>) -> Void
    ) {
        self.middleware = middleware
        self.observe = observe
    }

    /// Measures the wrapped middleware and returns its follow-up action, if any.
    public func process(state: State, with action: Action) async -> Action? {
        let startedAt = ContinuousClock.now
        let followUp = await middleware.process(state: state, with: action)
        observe(MiddlewareTiming(action: action, startedAt: startedAt, finishedAt: .now))
        return followUp
    }
}
