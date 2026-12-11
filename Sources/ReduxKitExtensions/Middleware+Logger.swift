import ReduxKit

/// Observes dispatched actions and post-reduction state without emitting another action.
///
/// Use the default console sink while debugging, or inject a Sendable sink backed by
/// your application's logging service. Avoid logging sensitive state in production.
public struct LoggerMiddleware<State: Sendable & Hashable, Action: Actionable>: Middleware {
    private let log: @Sendable (State, Action) -> Void

    /// Creates a logger with the default console output.
    public init() {
        self.init { state, action in
            print("------ ACTION Start ------")
            print("Received [\(action)]")
            print("Current state:")
            print(state)
            print("------ ACTION End ------")
        }
    }

    /// Creates a logger with an application-provided sink.
    /// - Parameter log: Called with the post-reduction state and dispatched action.
    public init(log: @escaping @Sendable (State, Action) -> Void) {
        self.log = log
    }

    /// Logs the action without generating a follow-up action.
    public func process(state: State, with action: Action) async -> Action? {
        log(state, action)
        return nil
    }
}
