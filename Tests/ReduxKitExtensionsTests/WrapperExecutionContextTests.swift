import ReduxKit
import ReduxKitExtensions
import Testing

private enum WrapperScope {
    @TaskLocal static var value = "caller"
}

private struct WrapperContext: StoreExecutionContext {
    func execute(_ operation: @MainActor () -> Void) {
        WrapperScope.$value.withValue("store") { operation() }
    }

    func executeAsync(_ operation: @MainActor () async -> Void) async {
        await WrapperScope.$value.withValue("store") { await operation() }
    }
}

@Suite(.timeLimit(.minutes(1)))
@MainActor
struct WrapperExecutionContextTests {
    struct State: UndoableState { var count = 0 }

    enum Action: InvertibleActionable, DescriptiveActionable {
        case add(Int)

        func inverse(state: State) -> Self? {
            #expect(WrapperScope.value == "store")
            switch self { case let .add(value): return .add(-value) }
        }

        var undoDescription: String {
            "Add"
        }
    }

    struct Record: Reducer {
        func reduce(oldState: State, with action: Action) -> State {
            #expect(WrapperScope.value == "store")
            var state = oldState
            switch action { case let .add(value): state.count += value }
            return state
        }
    }

    struct Lifecycle: Middleware {
        func process(
            state: State,
            with action: UndoRedoLifecycleAction<Action>
        ) async -> UndoRedoLifecycleAction<Action>? {
            #expect(WrapperScope.value == "store")
            await Task.yield()
            #expect(WrapperScope.value == "store")
            return nil
        }
    }

    private func service() -> ClosureService<Action> {
        ClosureService {
            #expect(WrapperScope.value == "store")
            return AsyncStream { continuation in
                continuation.yield(.add(2))
                continuation.finish()
            }
        }
    }

    @Test
    func descriptiveAndActionableServiceHistory() async {
        let descriptive = DescriptiveUndoableStore(
            initialState: State(), reducer: Record(), services: [service()],
            executionContext: WrapperContext()
        )
        await descriptive.run()
        #expect(descriptive.count == 2)
        #expect(await descriptive.undo())
        #expect(descriptive.count == Int.zero)

        let actionable = ActionableUndoableStore(
            initialState: State(), reducer: Record(), services: [service()],
            lifecycleMiddlewares: [Lifecycle()], executionContext: WrapperContext()
        )
        await actionable.run()
        #expect(actionable.count == 2)
        #expect(await actionable.undo())
        #expect(actionable.count == Int.zero)
        #expect(await actionable.redo())
        #expect(actionable.count == 2)
        #expect(WrapperScope.value == "caller")
    }
}
