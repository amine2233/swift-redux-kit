import ReduxKit

/// Describes a feature's writable state, parent action case, and reducer for `compose`.
public struct ReducerComposition {
    /// The action case must have a single unlabeled payload of the reducer's action type.
    public init(
        state: String,
        actionCase: String,
        reducer: any Reducer
    ) {}
}

/// Adds a `featureReducers` member that applies the supplied reducers in declaration order.
///
/// Call that member from the parent reducer's `reduce(oldState:with:)` implementation.
@attached(member, names: named(featureReducers))
public macro compose(_ features: ReducerComposition...) =
    #externalMacro(module: "ReduxKitCompilerPlugin", type: "ComposeMacro")
