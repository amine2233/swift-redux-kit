# Compose feature reducers with `@compose`

Add the `ReduxKitMacros` product alongside `ReduxKit` in your app target, then import both modules. Put `@compose` on the parent reducer and give each feature its writable state property name, the name of its parent action case, and its reducer.

```swift
import ReduxKit
import ReduxKitMacros

@compose(
    .init(
        state: "profile",
        actionCase: "profile",
        reducer: ProfileReducer()
    ),
    .init(
        state: "settings",
        actionCase: "settings",
        reducer: SettingsReducer()
    )
)
struct AppReducer: Reducer {
    struct State: Hashable, Sendable {
        var profile = ProfileReducer.State()
        var settings = SettingsReducer.State()
    }

    enum Action: Actionable {
        case profile(ProfileReducer.Action)
        case settings(SettingsReducer.Action)
    }

    func reduce(oldState: State, with action: Action) -> State {
        featureReducers.reduce(oldState: oldState, with: action)
    }
}
```

Each action case must have one unlabeled payload of the corresponding feature reducer's action type. The macro generates the prisms and composes the lifted reducers in argument order. Sending `.profile(.saveTapped)` routes `.saveTapped` to `ProfileReducer` with `state.profile`. If the parent handles actions of its own, place the call to `featureReducers.reduce` before or after that logic as needed.
