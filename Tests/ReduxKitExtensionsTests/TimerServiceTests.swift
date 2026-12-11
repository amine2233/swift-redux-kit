import ReduxKit
import ReduxKitExtensions
import Testing

private struct ManualClock: Clock {
    typealias Instant = ContinuousClock.Instant
    let sleeps: AsyncStream<AsyncStream<Void>.Continuation>.Continuation
    var now: Instant {
        ContinuousClock.now
    }

    var minimumResolution: Duration {
        .nanoseconds(1)
    }

    func sleep(until deadline: Instant, tolerance: Duration?) async throws {
        let (stream, continuation) = AsyncStream.makeStream(of: Void.self)
        sleeps.yield(continuation)
        var iterator = stream.makeAsyncIterator()
        _ = await iterator.next()
        try Task.checkCancellation()
    }
}

@Suite(.timeLimit(.minutes(1)))
struct TimerServiceTests {
    enum Action: Actionable { case tick }

    @Test
    func emitsAfterClockAdvancesAndCancels() async {
        let (requests, sleeps) = AsyncStream.makeStream(of: AsyncStream<Void>.Continuation.self)
        let timer = TimerService(interval: .seconds(10), clock: ManualClock(sleeps: sleeps)) { Action.tick }
        let (ticks, output) = AsyncStream.makeStream(of: Action.self)
        let consumer = Task {
            for await tick in timer.actions() {
                output.yield(tick)
            }
            output.finish()
        }

        var waits = requests.makeAsyncIterator()
        var received = ticks.makeAsyncIterator()
        guard let first = await waits.next() else { Issue.record("No first sleep"); return }

        first.yield(())
        first.finish()
        #expect(await received.next() == .tick)
        guard let second = await waits.next() else { Issue.record("No second sleep"); return }

        second.yield(())
        second.finish()
        #expect(await received.next() == .tick)
        guard await waits.next() != nil else { Issue.record("No third sleep"); return }

        consumer.cancel()
        await consumer.value
        #expect(await received.next() == nil)
        sleeps.finish()
    }
}
