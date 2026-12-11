import ReduxKit

/// Maps selected Redux actions to application-defined analytics events without dispatching follow-ups.
public struct AnalyticsMiddleware<State: Sendable & Hashable, Action: Actionable, Event: Sendable>: Middleware {
    private let map: @Sendable (State, Action) -> Event?
    private let track: @Sendable (Event) async -> Void

    /// Creates middleware that tracks only actions mapped to an analytics event.
    /// - Parameters:
    ///   - map: Maps post-reduction state and action to an event, or nil to ignore.
    ///   - track: An awaited, application-provided analytics sink.
    public init(
        map: @escaping @Sendable (State, Action) -> Event?,
        track: @escaping @Sendable (Event) async -> Void
    ) {
        self.map = map
        self.track = track
    }

    /// Tracks a selected event once. Analytics never creates a follow-up action.
    public func process(state: State, with action: Action) async -> Action? {
        if let event = map(state, action) {
            await track(event)
        }
        return nil
    }
}
