import Testing
@testable import ReduxKit
@testable import ReduxKitExtensions

struct UndoableReducerTests {
    struct Document: Hashable, Sendable {
        var text = ""
        var count = 0
    }

    struct State: SnapshotUndoable {
        var document = Document()
        /// Outside the undoable slice.
        var selection: Int?
        var isPanelOpen = false
        var history = UndoHistory<Document>(limit: 3)

        var undoableSnapshot: Document {
            get { document }
            set { document = newValue }
        }

        var undoHistory: UndoHistory<Document> {
            get { history }
            set { history = newValue }
        }
    }

    enum Action: Actionable {
        case type(String)
        case increment
        case noOp
        case select(Int?)
        case togglePanel
        case reload
        case undo
        case redo
    }

    struct Base: Reducer {
        func reduce(oldState: State, with action: Action) -> State {
            var state = oldState
            switch action {
            case let .type(text):
                state.document.text = text
            case .increment:
                state.document.count += 1
            case let .select(id):
                state.selection = id
            case .togglePanel:
                state.isPanelOpen.toggle()
            case .reload:
                state.document = Document(text: "loaded")
            case .noOp, .undo, .redo:
                break
            }
            return state
        }
    }

    private let reducer = Base().undoable { action in
        switch action {
        case .type:
            .record(coalescing: "text")
        case .increment, .noOp:
            .record()
        case .select:
            .boundary
        case .togglePanel:
            .ignore
        case .reload:
            .reset
        case .undo:
            .undo
        case .redo:
            .redo
        }
    }

    private func run(_ actions: [Action], from state: State = State()) -> State {
        actions.reduce(state) { reducer.reduce(oldState: $0, with: $1) }
    }

    @Test
    func undoRestoresThePreviousSnapshotAndRedoReappliesIt() {
        var state = run([.increment, .increment])
        #expect(state.document.count == 2)
        #expect(state.canUndo)
        #expect(!state.canRedo)

        state = run([.undo], from: state)
        #expect(state.document.count == 1)
        #expect(state.canRedo)

        state = run([.undo], from: state)
        #expect(state.document.count == 0)
        #expect(!state.canUndo)

        state = run([.redo, .redo], from: state)
        #expect(state.document.count == 2)
        #expect(!state.canRedo)
    }

    @Test
    func undoAndRedoAreNoOpsWithoutHistory() {
        let state = State()
        #expect(run([.undo], from: state) == state)
        #expect(run([.redo], from: state) == state)
    }

    @Test
    func aNewChangeDropsTheRedoStack() {
        var state = run([.increment, .increment, .undo])
        #expect(state.canRedo)

        state = run([.type("a")], from: state)
        #expect(!state.canRedo)
        #expect(state.document == Document(text: "a", count: 1))
    }

    @Test
    func consecutiveCoalescedChangesAreOneStep() {
        var state = run([.type("h"), .type("he"), .type("hel"), .type("hello")])
        #expect(state.history.past.count == 1)

        state = run([.undo], from: state)
        #expect(state.document.text.isEmpty)
        #expect(!state.canUndo)

        state = run([.redo], from: state)
        #expect(state.document.text == "hello")
    }

    @Test
    func anotherRecordedChangeEndsTheRun() {
        let state = run([.type("a"), .type("ab"), .increment, .type("abc")])
        #expect(state.history.past.count == 3)
    }

    @Test
    func aBoundaryEndsTheRunWithoutRecording() {
        var state = run([.type("a"), .select(1), .type("ab")])
        #expect(state.history.past.count == 2)
        #expect(state.selection == 1)

        state = run([.undo], from: state)
        #expect(state.document.text == "a")
        // Selection is outside the slice: undo leaves it where it is.
        #expect(state.selection == 1)
    }

    @Test
    func undoEndsTheRun() {
        let state = run([.type("a"), .undo, .type("b"), .undo])
        // "b" must not have been merged into the undone "a" step.
        #expect(state.document.text.isEmpty)
        #expect(!state.canUndo)
        #expect(state.canRedo)
    }

    @Test
    func theHistoryIsCapped() {
        let state = run([.increment, .increment, .increment, .increment, .increment])
        #expect(state.history.past.count == 3)
        #expect(state.document.count == 5)

        let undone = run([.undo, .undo, .undo, .undo], from: state)
        #expect(undone.document.count == 2)
        #expect(!undone.canUndo)
    }

    @Test
    func ignoredActionsNeverTouchTheHistory() {
        let state = run([.increment, .togglePanel, .select(4)])
        #expect(state.history.past.count == 1)
        #expect(state.isPanelOpen)
        #expect(state.selection == 4)
    }

    @Test
    func aRecordThatChangesNothingCreatesNoStep() {
        let state = run([.noOp, .type("")])
        #expect(!state.canUndo)
    }

    @Test
    func resetClearsTheHistory() {
        let state = run([.increment, .increment, .undo, .reload])
        #expect(!state.canUndo)
        #expect(!state.canRedo)
        #expect(state.document.text == "loaded")
    }

    @Test
    func undoDoesNotRunTheWrappedReducer() {
        var state = run([.increment])
        state.selection = 9
        state = run([.undo], from: state)
        #expect(state.selection == 9)
        #expect(state.document.count == 0)
    }

    @Test
    func historyLimitIsAtLeastOne() {
        var history = UndoHistory<Int>(limit: 0)
        history.record(previous: 1)
        history.record(previous: 2)
        #expect(history.past == [2])
        #expect(UndoHistory<Int>.defaultLimit == 100)
    }
}
