# Analytics example

Analytics is an outbound side effect. An application can map Redux actions into
deliberately selected events and supply any analytics service without importing
a tracking SDK in ReduxKit.

```swift
import ReduxKit
import ReduxKitExtensions

let analytics = AnalyticsMiddleware<AppState, AppAction, String>(
    map: { state, action in
        guard state.analyticsConsent else { return nil }
        switch action {
        case .purchaseCompleted: return "purchase_completed"
        default: return nil
        }
    },
    track: { event in
        await analyticsClient.track(event)
    }
)
// Supply analytics in the Store's middlewares.
```

Mapping observes post-reduction state. The middleware awaits the sink and emits
no follow-up action. An application decides consent, event redaction, batching,
retry and transport; the library sends no telemetry by itself. Keep sensitive
data out of mapped events.

External analytics configuration (such as consent changes) can enter Redux
as an action source:

```swift
let consent = ClosureService<AppAction> {
    consentClient.consentActions() // fresh AsyncStream<AppAction> per run
}
```

The reducer handles consent state changes and the analytics middleware reads
that state before tracking. Run the service through the Store or StoreRuntime;
the client must clean up stream resources on cancellation.
