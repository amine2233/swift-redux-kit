import ReduxKit

// Reducer-level undo/redo. Unlike ``UndoableStore`` (which snapshots the whole state), the history lives
// inside the state and only covers a *slice* of it, so UI flags, playback or selection stay out of the
// history. Cohesive unit: the history value, the state protocol, the disposition and the wrapping reducer.

/// What the undo layer does with an action.
public enum UndoDisposition: Sendable {
    /// Not the history's business: the action is reduced and the history is left alone.
    case ignore
    /// Reduced, not recorded, but it ends the current coalescing run (e.g. a selection change between two
    /// typing bursts).
    case boundary
    /// Reduced and, when the undoable snapshot changed, recorded as one history step.
    ///
    /// Consecutive recorded actions that share the same non-nil `coalescing` key form a single step, so a
    /// burst of keystrokes is undone at once.
    case record(coalescing: String? = nil)
    /// Restores the previous snapshot. The wrapped reducer is not run.
    case undo
    /// Re-applies the snapshot that was undone. The wrapped reducer is not run.
    case redo
    /// Reduced, then the history is cleared (e.g. another project was opened).
    case reset
}

/// A bounded undo/redo history of snapshots.
public struct UndoHistory<Snapshot: Hashable & Sendable>: Hashable, Sendable {
    /// Default cap on the number of undo steps kept.
    public static var defaultLimit: Int {
        100
    }

    public private(set) var past: [Snapshot]
    public private(set) var future: [Snapshot]
    /// Maximum number of undo steps kept; the oldest ones are dropped first. Must be positive.
    public let limit: Int
    /// The coalescing key of the last recorded step, while that run is still open.
    private var openRun: String?

    public init(limit: Int = UndoHistory.defaultLimit) {
        self.past = []
        self.future = []
        self.limit = max(1, limit)
        self.openRun = nil
    }

    public var canUndo: Bool {
        !past.isEmpty
    }

    public var canRedo: Bool {
        !future.isEmpty
    }

    /// Records the snapshot that was current *before* a change.
    public mutating func record(previous: Snapshot, coalescing key: String? = nil) {
        future.removeAll()
        if let key, openRun == key, !past.isEmpty {
            // Same run: the step already holds the snapshot from before the run started.
            return
        }
        past.append(previous)
        if past.count > limit {
            past.removeFirst(past.count - limit)
        }
        openRun = key
    }

    /// Ends the current coalescing run: the next recorded change starts a new step.
    public mutating func endRun() {
        openRun = nil
    }

    /// Returns the snapshot to restore, and keeps `current` for redo.
    public mutating func undo(current: Snapshot) -> Snapshot? {
        guard let previous = past.popLast() else { return nil }

        future.append(current)
        openRun = nil
        return previous
    }

    /// Returns the snapshot to restore, and keeps `current` for undo.
    public mutating func redo(current: Snapshot) -> Snapshot? {
        guard let next = future.popLast() else { return nil }

        past.append(current)
        if past.count > limit {
            past.removeFirst(past.count - limit)
        }
        openRun = nil
        return next
    }

    public mutating func clear() {
        past.removeAll()
        future.removeAll()
        openRun = nil
    }
}

/// A state that carries an undo history over one slice of itself.
public protocol SnapshotUndoable: Hashable, Sendable {
    /// The slice of the state that undo and redo restore.
    associatedtype Snapshot: Hashable & Sendable

    /// Reads and writes the undoable slice; writing must not touch the history or anything outside the slice.
    var undoableSnapshot: Snapshot { get set }
    var undoHistory: UndoHistory<Snapshot> { get set }
}

extension SnapshotUndoable {
    public var canUndo: Bool {
        undoHistory.canUndo
    }

    public var canRedo: Bool {
        undoHistory.canRedo
    }
}

/// Adds undo/redo over a slice of the state to any reducer.
///
/// `classify` tells the wrapper what each action means for the history; everything else is left to the
/// wrapped reducer. A change is recorded only when the undoable snapshot really changed, so no-op actions
/// never create empty steps.
public struct UndoableReducer<Base: Reducer>: Reducer where Base.State: SnapshotUndoable {
    public typealias State = Base.State
    public typealias Action = Base.Action

    private let base: Base
    private let classify: @Sendable (Base.Action) -> UndoDisposition

    public init(
        _ base: Base,
        classify: @escaping @Sendable (Base.Action) -> UndoDisposition
    ) {
        self.base = base
        self.classify = classify
    }

    public func reduce(oldState: Base.State, with action: Base.Action) -> Base.State {
        switch classify(action) {
        case .ignore:
            return base.reduce(oldState: oldState, with: action)
        case .boundary:
            var state = base.reduce(oldState: oldState, with: action)
            state.undoHistory.endRun()
            return state
        case let .record(key):
            var state = base.reduce(oldState: oldState, with: action)
            let before = oldState.undoableSnapshot
            if state.undoableSnapshot != before {
                state.undoHistory.record(previous: before, coalescing: key)
            }
            return state
        case .undo:
            var state = oldState
            guard let snapshot = state.undoHistory.undo(current: state.undoableSnapshot) else { return oldState }

            state.undoableSnapshot = snapshot
            return state
        case .redo:
            var state = oldState
            guard let snapshot = state.undoHistory.redo(current: state.undoableSnapshot) else { return oldState }

            state.undoableSnapshot = snapshot
            return state
        case .reset:
            var state = base.reduce(oldState: oldState, with: action)
            state.undoHistory.clear()
            return state
        }
    }
}

extension Reducer where State: SnapshotUndoable {
    /// Wraps the reducer with undo/redo; see ``UndoableReducer``.
    public func undoable(
        classify: @escaping @Sendable (Action) -> UndoDisposition
    ) -> UndoableReducer<Self> {
        UndoableReducer(self, classify: classify)
    }
}
