import Testing
@testable import ReduxKit
#if canImport(SwiftUI)
import SwiftUI
#endif

@MainActor
struct ActionTimingTests {
    enum Action: Actionable { case start, followup, set(Int) }
    struct State: Hashable { var count = 0 }

    struct Reduce: Reducer {
        func reduce(oldState: State, with action: Action) -> State {
            var state = oldState
            if case let .set(value) = action { state.count = value }
            else { state.count += 1 }
            return state
        }
    }

    struct Followup: Middleware {
        func process(state: State, with action: Action) async -> Action? {
            await Task.yield()
            return action == .start ? .followup : nil
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func reportsEveryActionAndIncludesFollowupTime() async {
        var reports: [StoreActionTiming<Action>] = []
        let service = ClosureService<Action> {
            AsyncStream { continuation in
                continuation.yield(.start)
                continuation.finish()
            }
        }
        let store = Store(initialState: State(), reducer: Reduce(), middlewares: [Followup()],
                          services: [service], actionTiming: { reports.append($0) })
        await store.run()
        #expect(store.count == 2)
        #expect(reports.map(\.action) == [.followup, .start])
        guard reports.count == 2 else { return }
        #expect(reports[1].startedAt <= reports[0].startedAt)
        #expect(reports[1].finishedAt >= reports[0].finishedAt)
        #expect(reports[1].duration >= reports[0].duration)
        #expect(reports[0].duration >= .zero)
    }

    #if canImport(SwiftUI)
    @Test(.timeLimit(.minutes(1)))
    func synchronousBindingsReportAsynchronouslyButSkipUnchangedValues() async {
        let (reports, sink) = AsyncStream.makeStream(of: StoreActionTiming<Action>.self)
        let store = Store(initialState: State(), reducer: Reduce(), middlewares: [Followup()],
                          actionTiming: { sink.yield($0) })
        let first = store.binding(\.count, send: { .set($0) })
        first.wrappedValue = 1
        #expect(store.count == 1)
        first.wrappedValue = 1
        let second = store.binding(extract: { $0.count }, embed: { .set($0) })
        second.wrappedValue = 2
        #expect(store.count == 2)
        var iterator = reports.makeAsyncIterator()
        let a = await iterator.next()
        let b = await iterator.next()
        sink.finish()
        #expect(Set([a?.action, b?.action]) == Set([.set(1), .set(2)]))
        #expect(await iterator.next() == nil)
    }
    #endif
}
