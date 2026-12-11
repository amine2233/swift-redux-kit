import ReduxKit

/// A controllable service that publishes a fresh action continuation for each subscription.
/// Use one iterator over subscriptions to drive runs deterministically, then finish the action stream.
public struct TestService<Action: Actionable>: StoreService {
    /// Each element is the continuation of a newly created action stream, ready to accept actions.
    public let subscriptions: AsyncStream<AsyncStream<Action>.Continuation>
    private let subscriptionContinuation: AsyncStream<AsyncStream<Action>.Continuation>.Continuation

    /// Creates a service with no active subscription.
    public init() {
        (self.subscriptions, self.subscriptionContinuation) = AsyncStream.makeStream()
    }

    /// Creates a fresh stream and announces readiness synchronously.
    public func actions() -> AsyncStream<Action> {
        let (stream, continuation) = AsyncStream.makeStream(of: Action.self)
        subscriptionContinuation.yield(continuation)
        return stream
    }
}
