# Logging example

Logging an action is an outbound side effect: use middleware, not a service that
redispatches the same action.

```swift
import ReduxKit
import ReduxKitExtensions

let logger = LoggerMiddleware<AppState, AppAction> { _, action in
    print("Redux action: \(action)")
}
// Supply logger in the Store's middlewares.
```

The default initializer logs the action and post-reduction state to stdout. A custom
sink can instead call your application's thread-safe logging client. The middleware
returns nil, so it does not create an action feedback loop. Redact sensitive data.

If an external logging subsystem exposes an incoming stream, a service can feed its
events into state, for example for a diagnostic dashboard:

```swift
enum DiagnosticsAction: Actionable {
    case logReceived(String)
}

let incomingLogs = ClosureService<DiagnosticsAction> {
    // This factory returns a fresh stream of mapped log actions for every run.
    diagnosticsClient.logActions()
}
```

The client owns the stream producer and its cleanup. Register the service when creating
the Store and start it with `await store.run()` or StoreRuntime. A reducer can append
the log messages to bounded diagnostic history. Do not feed the same outbound logger's
output back into this service, or it can produce a feedback loop.
