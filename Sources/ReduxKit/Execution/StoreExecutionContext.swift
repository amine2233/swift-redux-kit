/// Establishes an execution scope for store operations without imposing a dependency framework.
///
/// Implementations must invoke the operation exactly once, inline (or awaited for async work),
/// preserve cancellation, and restore the caller's scope on return. Do not detach or enqueue work.
public protocol StoreExecutionContext: Sendable {
    /// Runs synchronous work in the context.
    @MainActor
    func execute(_ operation: @MainActor () -> Void)

    /// Runs asynchronous work in the context, awaiting its completion.
    @MainActor
    func executeAsync(_ operation: @MainActor () async -> Void) async
}

/// A transparent execution context that preserves the caller's existing scope.
public struct DefaultExecutionContext: StoreExecutionContext {
    /// Creates a pass-through context.
    public init() {}

    public func execute(_ operation: @MainActor () -> Void) {
        operation()
    }

    public func executeAsync(_ operation: @MainActor () async -> Void) async {
        await operation()
    }
}

extension StoreExecutionContext where Self == DefaultExecutionContext {
    /// The transparent, pass-through execution context.
    public static var `default`: Self {
        .init()
    }
}
