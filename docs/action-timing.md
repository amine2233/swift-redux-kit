# Measure middleware execution time

Use `TimingMiddleware` from `ReduxKitExtensions` to measure an async middleware you already register with a store.

```swift
import ReduxKit
import ReduxKitExtensions

let timedMiddleware = TimingMiddleware(customerMiddleware) { timing in
    print("\(timing.action) took \(timing.duration)")
}

let store = Store(
    initialState: CustomerState(),
    reducer: CustomerReducer(),
    middlewares: [timedMiddleware]
)
```

The report covers the wrapped middleware invocation, including the time it spends suspended. Reduction runs before middleware begins. If the middleware returns a follow-up action, the store dispatches it after the timing report. The resulting invocation receives its own report.

The observer runs synchronously when the wrapped middleware returns. Keep it fast and use a concurrency-safe sink if reports can overlap.
