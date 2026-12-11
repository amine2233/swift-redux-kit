import ReduxKit
import ReduxKitExtensions
import Testing

@MainActor
struct AnalyticsMiddlewareTests {
    enum Action: Actionable { case consentChanged(Bool), purchaseCompleted, refresh }
    struct State: Hashable { var consent = false }
    struct Reduce: Reducer {
        func reduce(oldState: State, with action: Action) -> State {
            var state = oldState
            if case let .consentChanged(enabled) = action { state.consent = enabled }
            return state
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func analyticsUsesPostReductionStateAndFiltersEvents() async {
        let (events, sink) = AsyncStream.makeStream(of: String.self)
        let analytics = AnalyticsMiddleware<State, Action, String>(
            map: { state, action in
                state.consent && action == .purchaseCompleted ? "purchase_completed" : nil
            },
            track: { event in sink.yield(event) }
        )
        let consentService = ClosureService<Action> {
            AsyncStream { continuation in
                continuation.yield(.consentChanged(true))
                continuation.finish()
            }
        }
        let store = Store(initialState: State(), reducer: Reduce(), middlewares: [analytics], services: [consentService])
        await store.send(.purchaseCompleted)
        await store.run()
        await store.send(.refresh)
        await store.send(.purchaseCompleted)
        sink.finish()
        var iterator = events.makeAsyncIterator()
        #expect(await iterator.next() == "purchase_completed")
        #expect(await iterator.next() == nil)
    }
}
