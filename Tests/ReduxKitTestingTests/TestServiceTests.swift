import ReduxKit
import ReduxKitTesting
import Testing

@Suite(.timeLimit(.minutes(1)))
@MainActor
struct TestServiceTests {
    enum Action: Actionable { case tick }

    @Test
    func freshSubscriptionEachRun() async {
        let service = TestService<Action>()
        var subscriptions = service.subscriptions.makeAsyncIterator()
        for _ in 0 ..< 2 {
            let stream = service.actions()
            guard let continuation = await subscriptions.next() else {
                Issue.record("Missing subscription")
                return
            }

            continuation.yield(.tick)
            continuation.finish()
            var iterator = stream.makeAsyncIterator()
            #expect(await iterator.next() == .tick)
            #expect(await iterator.next() == nil)
        }
    }
}
