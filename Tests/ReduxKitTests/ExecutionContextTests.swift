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
        let runtime = StoreRuntime()
        runtime.start(store)
        runtime.start(store)
        guard let first = await subscriptions.next() else { Issue.record("Missing subscription"); return }

        await store.run()
        first.yield(.start)
        first.finish()
        await waitUntil { !runtime.isRunning }
        #expect(!runtime.isRunning)
        #expect(store.values == ["service", "service"])
        // Natural completion or a cancellation may win; a fresh run must always be possible.
        runtime.start(store)
        guard let fresh = await subscriptions.next() else { Issue.record("Missing restart"); return }

        async let stop1: Void = runtime.stop()
        async let stop2: Void = runtime.stop()
        _ = await (stop1, stop2)
        fresh.finish()
        #expect(!runtime.isRunning)
        #expect(store.values.allSatisfy { $0 == "service" })
    }

    @Test
    func runtimeReleaseCancelsTheService() async {
        let (ready, readiness) = AsyncStream.makeStream(of: Void.self)
        let (ended, termination) = AsyncStream.makeStream(of: Void.self)
        let service = ClosureService<Action> {
            AsyncStream { continuation in
                continuation.onTermination = { _ in termination.yield(()); termination.finish() }
                readiness.yield(())
            }
        }
        let store = Store(
            initialState: State(),
            reducer: Record(),
            middlewares: [Effects(nested: nil)],
            services: [service]
        )
        var runtime: StoreRuntime? = StoreRuntime()
        weak var weakRuntime = runtime
        runtime?.start(store)
        var subscribes = ready.makeAsyncIterator()
        guard await subscribes.next() != nil else { Issue.record("Missing subscription"); return }

        runtime = nil
        #expect(weakRuntime == nil)
        var terminations = ended.makeAsyncIterator()
        #expect(await terminations.next() != nil)
        readiness.finish()
    }

    @Test
    func startWhileStoppingDoesNotReplaceTheRun() async {
        let (ready, readiness) = AsyncStream.makeStream(of: Void.self)
        let (stopping, cancellation) = AsyncStream.makeStream(of: Void.self)
        let (release, releaseContinuation) = AsyncStream.makeStream(of: Void.self)
        let (replacementReady, replacementReadiness) = AsyncStream.makeStream(of: Void.self)
        let original = ControlledRun(ready: readiness, cancelled: cancellation, release: release)
        let replacement = ControlledRun(
            ready: replacementReadiness,
            cancelled: cancellation,
            release: release
        )
        let runtime = StoreRuntime()
        runtime.start(original)
        var subscriptions = ready.makeAsyncIterator()
        guard await subscriptions.next() != nil else { Issue.record("Original did not start"); return }

        let stop = Task { await runtime.stop() }
        var cancellations = stopping.makeAsyncIterator()
        guard await cancellations.next() != nil else { Issue.record("Not cancelled"); return }

        runtime.start(replacement)
        #expect(runtime.isRunning)
        #expect(replacement.runCount == 0)
        releaseContinuation.finish()
        await stop.value
        runtime.start(replacement)
        var replacements = replacementReady.makeAsyncIterator()
        #expect(await replacements.next() != nil)
        await runtime.stop()
        #expect(replacement.runCount == 1)
        #expect(!runtime.isRunning)
    }

    @MainActor
    private final class ControlledRun: StoreRunnable {
        let ready: AsyncStream<Void>.Continuation
        let cancelled: AsyncStream<Void>.Continuation
        let release: AsyncStream<Void>
        private(set) var runCount = 0

        init(
            ready: AsyncStream<Void>.Continuation,
            cancelled: AsyncStream<Void>.Continuation,
            release: AsyncStream<Void>
        ) {
            self.ready = ready
            self.cancelled = cancelled
            self.release = release
        }

        func run() async {
            runCount += 1
            // An intentionally separately owned task models cleanup that must be awaited even after
            // cancellation. This allows the test to hold the runtime in its stopping state.
            let cleanup = Task { [release] in
                for await _ in release {}
            }
            await withTaskCancellationHandler {
                ready.yield(())
                await cleanup.value
            } onCancel: { [cancelled] in
                cancelled.yield(())
            }
        }
    }

    private func waitUntil(_ condition: @MainActor () -> Bool) async {
        let deadline = ContinuousClock.now + .seconds(2)
        while !condition(), ContinuousClock.now < deadline {
            await Task.yield()
        }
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
