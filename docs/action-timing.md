# Action timestamps and durations

Use the optional Store action timing observer to measure the complete action
pipeline, rather than measuring only one middleware or the long-lived service run.

```swift
let store = Store(
    initialState: AppState(),
    reducer: appReducer,
    middlewares: [appMiddleware],
    actionTiming: { report in
        print("\(report.action) took \(report.duration)")
    }
)
```

Each report provides the action, `startedAt`, `finishedAt` and `duration`. The
timestamps use Swift's monotonic ContinuousClock, not calendar time, so system
clock changes do not affect durations. The observer runs synchronously on the
main actor after the action's middleware completes. Keep the observer fast;
forward measurements to a logging or analytics sink if appropriate.

A parent action's duration is inclusive of middleware follow-ups, and each
follow-up also has its own report. Independent dispatches may overlap; summing
their times is not a total wall-clock measure. Service-emitted actions are
measured just like direct dispatches, excluding the long-lived service lifetime.
Core SwiftUI binding timings include the interval between synchronous reduction
and its asynchronous middleware task. Unchanged binding values do not dispatch
an action and do not produce a report.

The convenience initializers of all built-in undoable stores and TestStore accept
the same observer. It measures underlying reducer/middleware dispatches, not
snapshot-only undo/redo, and it does not inherit across deprecated derived stores
whose action types may differ. No timing is collected by default.
