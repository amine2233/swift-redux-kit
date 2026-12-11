import ReduxKit
import ReduxKitExtensions
import Testing

@MainActor
struct TimingMiddlewareTests {
    enum Action: Actionable { case start, finished }

    struct State: Hashable {
        var actions: [Action] = []
    }

    struct DemoReducer: Reducer {
        func reduce(oldState: State, with action: Action) -> State {
            var state = oldState
            state.actions.append(action)
            return state
        }
    }

    struct FollowUpMiddleware: Middleware {
        func process(state: State, with action: Action) async -> Action? {
            guard action == .start, state.actions == [.start] else { return nil }
            await Task.yield()
            return .finished
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func measuresMiddlewareAndPreservesFollowUpActions() async {
        let (measurements, sink) = AsyncStream.makeStream(of: MiddlewareTiming<Action>.self)
        let middleware = TimingMiddleware(FollowUpMiddleware()) { sink.yield($0) }
        let store = Store(initialState: State(), reducer: DemoReducer(), middlewares: [middleware])

        await store.send(.start)
        sink.finish()

        var reports: [MiddlewareTiming<Action>] = []
        for await report in measurements {
            reports.append(report)
        }
        #expect(store.actions == [.start, .finished])
        #expect(reports.map(\.action) == [.start, .finished])
        #expect(reports.allSatisfy { $0.duration >= .zero })
    }
}
