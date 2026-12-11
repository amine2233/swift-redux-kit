import ReduxKit
import ReduxKitMacros
import Testing

private struct Counter: Reducer {
    struct State: Hashable {
        var count = 0
    }

    enum Action: Actionable {
        case increment
    }

    func reduce(oldState: State, with action: Action) -> State {
        var state = oldState
        state.count += 1
        return state
    }
}

private struct Toggle: Reducer {
    enum Action: Actionable {
        case flip
    }

    func reduce(oldState: Bool, with action: Action) -> Bool {
        !oldState
    }
}

@compose(
    .init(state: "counter", actionCase: "counter", reducer: Counter()),
    .init(state: "enabled", actionCase: "toggle", reducer: Toggle())
)
private struct AppReducer: Reducer {
    struct State: Hashable {
        var counter = Counter.State()
        var enabled = false
    }

    enum Action: Actionable {
        case counter(Counter.Action)
        case toggle(Toggle.Action)
        case unrelated
    }

    func reduce(oldState: State, with action: Action) -> State {
        featureReducers.reduce(oldState: oldState, with: action)
    }
}

@Test func routesActionsToTheirMatchingFeature() {
    let reducer = AppReducer()
    let initial = AppReducer.State()

    let counted = reducer.reduce(oldState: initial, with: .counter(.increment))
    #expect(counted.counter.count == 1)
    #expect(!counted.enabled)

    let toggled = reducer.reduce(oldState: counted, with: .toggle(.flip))
    #expect(toggled.counter.count == 1)
    #expect(toggled.enabled)

    #expect(reducer.reduce(oldState: toggled, with: .unrelated) == toggled)
}
