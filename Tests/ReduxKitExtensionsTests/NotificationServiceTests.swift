import Foundation
import ReduxKit
import ReduxKitExtensions
import Testing

@Suite(.timeLimit(.minutes(1)))
@MainActor
struct NotificationServiceTests {
    enum Action: Actionable { case deleted(UUID) }
    struct State: Hashable { var deleted: [UUID] = [] }
    struct DeleteReducer: Reducer {
        func reduce(oldState: State, with action: Action) -> State {
            var state = oldState
            if case let .deleted(id) = action { state.deleted.append(id) }
            return state
        }
    }

    @Test
    func discardingAnUnconsumedStreamRemovesTheObserver() async {
        let center = NotificationCenter()
        let name = Notification.Name("discarded")
        let (mapped, mapping) = AsyncStream.makeStream(of: UUID.self)
        let service = NotificationService<Action>(name: name, center: center) { notification in
            guard let id = notification.userInfo?["id"] as? UUID else { return nil }
            mapping.yield(id)
            return .deleted(id)
        }
        // A stream that never gets iterated must not retain the observer indefinitely.
        var stream: AsyncStream<Action>? = service.actions()
        #expect(stream != nil)
        stream = nil
        center.post(name: name, object: nil, userInfo: ["id": UUID()])
        mapping.finish()
        var iterator = mapped.makeAsyncIterator()
        #expect(await iterator.next() == nil)
    }

    @Test
    func mappingCancellationAndRestartThroughWrapper() async {
        let center = NotificationCenter()
        let name = Notification.Name("customerDeleted")
        let (ready, readiness) = AsyncStream.makeStream(of: Void.self)
        let (mapped, mapping) = AsyncStream.makeStream(of: UUID.self)
        let notifications = NotificationService<Action>(name: name, center: center) { notification in
            guard let id = notification.userInfo?["id"] as? UUID else { return nil }

            mapping.yield(id)
            return .deleted(id)
        }
        let service = ClosureService<Action> {
            let stream = notifications.actions()
            readiness.yield(())
            return stream
        }
        let store = Store(
            initialState: State(),
            reducer: DeleteReducer(),
            middlewares: [any Middleware<State, Action>](),
            services: [service]
        )
        let undo = UndoableStore(store: store)
        let runtime = StoreRuntime()
        var subscriptions = ready.makeAsyncIterator()
        var mappings = mapped.makeAsyncIterator()

        for _ in 0 ..< 2 {
            runtime.start(undo)
            guard await subscriptions.next() != nil else { Issue.record("Missing subscription"); return }

            // Explicit services and registered services share the core gate even through Storeable.
            let erased: any Storeable<State, Action> = undo
            await erased.run([service])
            await store.run()
            let id = UUID()
            center.post(name: name, object: nil, userInfo: ["id": "invalid"])
            center.post(name: .init("unrelated"), object: nil, userInfo: ["id": id])
            center.post(name: name, object: nil, userInfo: ["id": id])
            #expect(await mappings.next() == id)
            let deadline = ContinuousClock.now + .seconds(2)
            while !undo.canUndo, ContinuousClock.now < deadline {
                await Task.yield()
            }
            #expect(undo.deleted == [id])
            await runtime.stop()
            #expect(await undo.undo())
            #expect(undo.deleted.isEmpty)
        }

        // Finishing the mapping stream exposes an unexpected extra observer callback if one leaked.
        center.post(name: name, object: nil, userInfo: ["id": UUID()])
        mapping.finish()
        #expect(await mappings.next() == nil)
        readiness.finish()
    }
}
