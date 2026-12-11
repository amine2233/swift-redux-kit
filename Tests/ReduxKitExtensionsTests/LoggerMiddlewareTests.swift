import ReduxKit
import ReduxKitExtensions
import Testing

@MainActor
struct LoggerMiddlewareTests {
    enum Action: Actionable { case logReceived(String) }
    struct State: Hashable { var messages: [String] = [] }

    struct Reduce: Reducer {
        func reduce(oldState: State, with action: Action) -> State {
            var state = oldState
            switch action {
            case let .logReceived(message): state.messages.append(message)
            }
            return state
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func loggerObservesExternalLogActionOnce() async {
        let (logs, sink) = AsyncStream.makeStream(of: [String].self)
        let service = ClosureService<Action> {
            AsyncStream { continuation in
                continuation.yield(.logReceived("ready"))
                continuation.finish()
            }
        }
        let middleware = LoggerMiddleware<State, Action> { state, _ in
            sink.yield(state.messages)
        }
        let store = Store(initialState: State(), reducer: Reduce(), middlewares: [middleware], services: [service])
        await store.run()
        sink.finish()
        var iterator = logs.makeAsyncIterator()
        #expect(await iterator.next() == ["ready"])
        #expect(await iterator.next() == nil)
        #expect(store.messages == ["ready"])
    }
}
