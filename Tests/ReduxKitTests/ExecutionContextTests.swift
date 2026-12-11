import Testing
@testable import ReduxKit
#if canImport(SwiftUI)
import SwiftUI
#endif

private enum Scope {
    @TaskLocal static var value = "caller"
}

private struct Snapshot: StoreExecutionContext {
    let value = Scope.value

    func execute(_ operation: @MainActor () -> Void) {
        Scope.$value.withValue(value) { operation() }
    }

    func executeAsync(_ operation: @MainActor () async -> Void) async {
        await Scope.$value.withValue(value) { await operation() }
    }
}

@Suite(.timeLimit(.minutes(1)))
@MainActor
struct ExecutionContextTests {
    struct State: Hashable {
        var values: [String] = []
        var count = 0
    }

    enum Action: Actionable {
        case start
        case followup
        case set(Int)
    }

    struct Record: Reducer {
        func reduce(oldState: State, with action: Action) -> State {
            var state = oldState
            state.values.append(Scope.value)
            if case let .set(value) = action { state.count = value }
            return state
        }
    }

    struct Effects: Middleware {
        let nested: Store<State, Action>?
        func process(state: State, with action: Action) async -> Action? {
            let before = Scope.value
            #expect(state.values.last == before)
            await Task.yield()
            #expect(Scope.value == before)
            if case .start = action {
                if let nested {
                    await nested.send(.followup)
                    #expect(Scope.value == before)
                }
                return .followup
            }
            return nil
        }
    }

    private func makeStore(_ name: String, nested: Store<State, Action>? = nil) -> Store<State, Action> {
        Scope.$value.withValue(name) {
            Store(
                initialState: State(),
                reducer: Record(),
                middlewares: [Effects(nested: nested)],
                executionContext: Snapshot()
            )
        }
    }

    @Test
    func independentAndNestedScopes() async {
        let second = makeStore("second")
        let first = makeStore("first", nested: second)
        async let a: Void = first.send(.start)
        async let b: Void = second.send(.start)
        _ = await (a, b)
        #expect(first.values == ["first", "first"])
        #expect(second.values == ["second", "second", "second"])
        #expect(Scope.value == "caller")
    }

    @Test
    func defaultIsTransparent() async {
        let store = Store(initialState: State(), reducer: Record(), middlewares: [Effects(nested: nil)], executionContext: .default)
        await Scope.$value.withValue("ambient") {
            await store.send(.start)
        }
        #expect(store.values == ["ambient", "ambient"])
    }

    @Test
    func serviceScopeAndDuplicateRuns() async {
        let (ready, readiness) = AsyncStream.makeStream(of: AsyncStream<Action>.Continuation.self)
        let service = ClosureService<Action> {
            #expect(Scope.value == "service")
            let (stream, continuation) = AsyncStream.makeStream(of: Action.self)
            readiness.yield(continuation)
            return stream
        }
        let store = Scope.$value.withValue("service") {
            Store(
                initialState: State(),
                reducer: Record(),
                middlewares: [Effects(nested: nil)],
                services: [service],
                executionContext: Snapshot()
            )
        }
        var subscriptions = ready.makeAsyncIterator()
        let firstRun = Task { await store.run() }
        guard let first = await subscriptions.next() else {
            Issue.record("Missing subscription")
            return
        }
        await store.run()
        first.yield(.start)
        first.finish()
        await firstRun.value
        #expect(store.values == ["service", "service"])

        let secondRun = Task { await store.run() }
        guard let second = await subscriptions.next() else {
            Issue.record("Missing restart")
            return
        }
        second.finish()
        await secondRun.value
        #expect(Scope.value == "caller")
    }

#if canImport(SwiftUI)
    @Test
    func bindingsScopeSynchronousReductionAndMiddleware() async {
        let (effects, signal) = AsyncStream.makeStream(of: String.self)
        let middleware = ClosureMiddleware<State, Action> { _, _ in
            signal.yield(Scope.value)
            return nil
        }
        let store = Scope.$value.withValue("binding") {
            Store(
                initialState: State(),
                reducer: Record(),
                middlewares: [middleware],
                executionContext: Snapshot()
            )
        }
        let first = store.binding(\.count, send: { value in
            #expect(Scope.value == "binding")
            return .set(value)
        })
        first.wrappedValue = 1
        #expect(store.count == 1)
        let second = store.binding(extract: { $0.count }, embed: { .set($0) })
        second.wrappedValue = 2
        #expect(store.count == 2)
        #expect(store.values == ["binding", "binding"])
        var iterator = effects.makeAsyncIterator()
        #expect(await iterator.next() == "binding")
        #expect(await iterator.next() == "binding")
        signal.finish()
    }
#endif
}
