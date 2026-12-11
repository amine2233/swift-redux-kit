import Observation

/// Type that stores the state of the feature or module allowing feeding actions.
///
/// The ``Store`` type serves as the single source of truth for your state and handles state mutations through
/// actions.
/// It coordinates between the state, reducer, and middlewares to maintain a predictable state container.
@Observable @dynamicMemberLookup @MainActor
public final class Store<State: Sendable & Hashable, Action: Sendable & Actionable>: StoreRunnable {
    private var state: State
    private let reducer: any Reducer<State, Action>
    private let middlewares: any Collection<any Middleware<State, Action>>
    /// The services registered at initialisation.
    ///
    /// Exposed at package level so wrapping stores can run them through their own ``send(_:)``.
    package let services: [any StoreService<Action>]
    /// The immutable context shared with built-in store wrappers.
    package let executionContext: any StoreExecutionContext
    private let actionTiming: StoreActionTimingHandler<Action>?
    @ObservationIgnored private var isRunningServices = false

    /// Creates an instance of `Store` with the folowing parameters.
    /// - Parameters:
    ///   - state: The initial state
    ///   - reducer: The reduce
    ///   - middlewares: The middlewares
    ///   - services: The services emitting actions from outside the store, started by ``run()``
    ///   - executionContext: Scope installed for dispatch, bindings and service runs.
    ///   - actionTiming: Optional observer receiving a timing report for each completed action.
    public init(
        initialState state: State,
        reducer: some Reducer<State, Action>,
        middlewares: some Collection<any Middleware<State, Action>>,
        services: [any StoreService<Action>] = [],
        executionContext: any StoreExecutionContext = .default,
        actionTiming: StoreActionTimingHandler<Action>? = nil
    ) {
        self.state = state
        self.reducer = reducer
        self.middlewares = middlewares
        self.services = services
        self.executionContext = executionContext
        self.actionTiming = actionTiming
    }

    /// A subscript providing access to the state of the store.
    public subscript<T>(dynamicMember keyPath: KeyPath<State, T> & Sendable) -> T {
        state[keyPath: keyPath]
    }

    /// Use this method to mutate the state of the store by feeding actions.
    ///
    /// The reducer handles the action synchronously and updates `state` before any middleware runs,
    /// so middleware observes the post-reduction state when it processes the action.
    /// Independent sends may interleave when middleware suspends; follow-ups are depth-first.
    /// - Parameter action: An action defined in the reducer.
    public func send(_ action: Action) async {
        await executionContext.executeAsync {
            await process(action)
        }
    }

    private func process(_ action: Action) async {
        let startedAt = actionTiming == nil ? nil : ContinuousClock.now
        defer { reportTiming(for: action, startedAt: startedAt) }
        let newState = reducer.reduce(oldState: state, with: action)
        if newState != state {
            self.state = newState
        }
        await intercept(action)
    }

    /// Runs every service registered at initialisation, feeding their actions into the store.
    ///
    /// Concurrent runs on the same underlying store are ignored; a completed or cancelled run can restart.
    /// The call returns once every service has finished its stream. Cancelling the task that awaits
    /// this method tears all of them down, so the call site is whatever owns the store's lifetime — a
    /// view via the `task` modifier:
    ///
    /// ```swift
    /// Content()
    ///     .task { await store.run() }
    /// ```
    ///
    /// an app-lifetime store started once and never cancelled:
    ///
    /// ```swift
    /// init() {
    ///     Task { await AppStore.shared.run() }
    /// }
    /// ```
    ///
    /// or any `async` entry point, where it doubles as the main loop:
    ///
    /// ```swift
    /// static func main() async {
    ///     await store.run()
    /// }
    /// ```
    public func run() async {
        await run(services) { [self] action in
            await send(action)
        }
    }

    /// Runs explicitly supplied services instead of the registered services.
    /// A concurrent run on the same underlying store is ignored.
    /// - Parameter services: The services to run concurrently.
    public func run(_ services: [any StoreService<Action>]) async {
        await run(services) { [self] action in
            await send(action)
        }
    }

    /// Shared ownership gate for the core store and all built-in wrappers.
    package func run(
        _ services: [any StoreService<Action>],
        send: @escaping @MainActor @Sendable (Action) async -> Void
    ) async {
        guard !isRunningServices, !services.isEmpty, !Task.isCancelled else { return }

        isRunningServices = true
        defer { isRunningServices = false }
        await executionContext.executeAsync {
            await runServices(services, send: send)
        }
    }

    private func reportTiming(for action: Action, startedAt: ContinuousClock.Instant?) {
        guard let startedAt, let actionTiming else { return }
        actionTiming(StoreActionTiming(action: action, startedAt: startedAt, finishedAt: .now))
    }

    private func intercept(_ action: Action) async {
        for middleware in middlewares {
            if let nextAction = await middleware.process(state: state, with: action) {
                await process(nextAction)
            }
        }
    }

    /// Sets the state directly without going through the reducer.
    /// This method is package-internal and intended for use by UndoableStore.
    /// - Parameter newState: The state to set
    package func setState(_ newState: State) {
        if newState != state {
            self.state = newState
        }
    }
}

extension Store {
    /// Use this method to create another ``Store`` deriving from the current one.
    @available(*, deprecated, message: "Use multiple stores instead of derived store")
    public func derived<DerivedState: Hashable, DerivedAction: Hashable>(
        deriveState: @Sendable @escaping (State) -> DerivedState,
        deriveAction: @Sendable @escaping (DerivedAction) -> Action
    ) -> Store<DerivedState, DerivedAction> {
        let store = Store<DerivedState, DerivedAction>(
            initialState: deriveState(state),
            reducer: IdentityReducer(),
            middlewares: [
                ClosureMiddleware { [weak self] _, action in
                    guard let self else { return nil }

                    await self.send(deriveAction(action))
                    return nil
                }
            ],
            executionContext: executionContext
        )

        enableStateObservation(for: store, deriveState: deriveState)

        return store
    }

    private func enableStateObservation<DerivedState: Hashable, DerivedAction: Hashable>(
        for store: Store<DerivedState, DerivedAction>,
        deriveState: @Sendable @escaping (State) -> DerivedState
    ) {
        withObservationTracking {
            let newState = deriveState(state)
            if store.state != newState {
                store.state = newState
            }
        } onChange: {
            Task {
                await self.enableStateObservation(for: store, deriveState: deriveState)
            }
        }
    }
}

#if canImport(SwiftUI)
import SwiftUI

extension Store {
    /// Use this method to create a `SwiftUI.Binding` from any instance of `Store`.
    /// - Parameters:
    ///   - extract: The state extraction
    ///   - embed: The embed action
    ///
    /// - Returns: A `Binding` object that allows reading from the state using the extract and
    ///   embeding an action when the value is changed.
    public func binding<Value: Equatable>(
        extract: @escaping (State) -> Value,
        embed: @escaping (Value) -> Action
    ) -> Binding<Value> {
        .init(
            get: { extract(self.state) },
            set: { newValue, transaction in
                var pendingAction: Action?
                var startedAt: ContinuousClock.Instant?
                self.executionContext.execute {
                    let action = embed(newValue)
                    guard newValue != extract(self.state) else { return }

                    startedAt = self.actionTiming == nil ? nil : ContinuousClock.now
                    withTransaction(transaction) {
                        self.state = self.reducer.reduce(oldState: self.state, with: action)
                    }
                    pendingAction = action
                }
                guard let action = pendingAction else { return }

                Task {
                    await self.executionContext.executeAsync {
                        defer { self.reportTiming(for: action, startedAt: startedAt) }
                        await self.intercept(action)
                    }
                }
            }
        )
    }
}
#endif

#if canImport(SwiftUI)
import SwiftUI

extension Store {
    /// Creates a `Binding` that allows two-way data binding between a state value and an action.
    ///
    /// - Parameters:
    ///   - keyPath: A key path to access a specific value from the current state.
    ///   - send: A closure that takes the updated value and returns an `Action` to be sent.
    ///
    /// - Returns: A `Binding` object that allows reading from the state using the key path and
    ///   sending an action when the value is changed.
    public func binding<Value: Equatable>(
        _ keyPath: KeyPath<State, Value>,
        send: @escaping (Value) -> Action
    ) -> Binding<Value> {
        .init(
            get: { self.state[keyPath: keyPath] },
            set: { newValue, transaction in
                var pendingAction: Action?
                var startedAt: ContinuousClock.Instant?
                self.executionContext.execute {
                    let action = send(newValue)
                    guard newValue != self.state[keyPath: keyPath] else { return }

                    startedAt = self.actionTiming == nil ? nil : ContinuousClock.now
                    withTransaction(transaction) {
                        self.state = self.reducer.reduce(oldState: self.state, with: action)
                    }
                    pendingAction = action
                }
                guard let action = pendingAction else { return }

                Task {
                    await self.executionContext.executeAsync {
                        defer { self.reportTiming(for: action, startedAt: startedAt) }
                        await self.intercept(action)
                    }
                }
            }
        )
    }
}
#endif
