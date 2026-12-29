# ReduxKit

The redux implementation

## Installation

Add this package to your Package.swift as dependency and to your target.

```swift
dependencies: [
    .package(
        url: "https://github.com/amine2233/swift-redux-kit.git",
        from: "1.1.0"
    )
],
targets: [
    .target(name: "App", dependencies: [
        .product(name: "ReduxKit", package: "redux-kit"),
        .product(name: "ReduxKitExtensions", package: "redux-kit"),
        .product(name: "ReduxKitUI", package: "redux-kit"),
        .product(name: "ReduxKitTesting", package: "redux-kit")
    ]),
]
```

Import in your code

```swift
import ReduxKit
```

## Compose feature reducers

Use the optional `ReduxKitMacros` product to [compose feature reducers with `@compose`](docs/compose.md).

## Undo and redo over part of the state

`UndoableStore`, `DescriptiveUndoableStore` and `ActionableUndoableStore` wrap a store and snapshot its
whole state. When only a *slice* of the state should be undoable (the document, not the selection, the
playback or the panels), wrap the reducer instead:

```swift
struct EditorState: SnapshotUndoable {
    var document = Document()
    var selection: Int?
    var history = UndoHistory<Document>(limit: 100)

    var undoableSnapshot: Document {
        get { document }
        set { document = newValue }
    }
    var undoHistory: UndoHistory<Document> {
        get { history }
        set { history = newValue }
    }
}

let reducer = EditorReducer().undoable { action in
    switch action {
    case .typed: .record(coalescing: "text")   // a burst of keystrokes is one step
    case .deleted, .inserted: .record()
    case .selected: .boundary                  // ends a coalescing run, never recorded
    case .undo: .undo
    case .redo: .redo
    case .projectOpened: .reset                // clears the history
    default: .ignore
    }
}
```

A change is recorded only when the snapshot really changed, the history is capped
(`UndoHistory.defaultLimit` is 100), and undo/redo restore the snapshot without running the wrapped
reducer. Read `state.canUndo` / `state.canRedo` to enable the buttons.

## Execution contexts and external events

A store can retain an execution context independently of its observable state. The
`.default` execution context is transparent; existing initializers need no changes.

```mermaid
flowchart LR
    Event[External event] --> Service[StoreService]
    Service --> Action
    Action --> Store
    Store --> Reducer
    Reducer --> State
    State --> Middleware
    Middleware -->|Optional follow-up| Action
```

Services emit actions from outside the store; middleware reacts to dispatched actions.
Neither service nor middleware directly changes state. The reducer remains synchronous,
and middleware follow-ups are processed depth-first. Independent sends may interleave
while middleware suspends; there is no global serialization guarantee.

### Execution context and CascadeKit previews

A context is an immutable, Sendable adapter supplied by the application. ReduxKit has
no dependency on any DI framework. A public send executes reducer and middleware,
including recursive follow-ups, inside one asynchronous scope. Independent sends,
including those triggered by a service, establish their own scope. A nested send to a
different store installs that store's context and restores the caller when it returns.
The long-lived service run itself installs a separate scope before creating
structured service tasks; it is not an individual action trace.

For example, an application using CascadeKit can implement an adapter like this
(the exact dependency types belong to the application, not ReduxKit):

```swift
import ReduxKit
import CascadeKit

struct CascadeExecutionContext: StoreExecutionContext {
    private let dependencies: DependencyValues

    init(dependencies: DependencyValues = .current) {
        self.dependencies = dependencies
    }

    @MainActor
    func execute(_ operation: @MainActor () -> Void) {
        DependencyValues.$current.withValue(dependencies) { operation() }
    }

    @MainActor
    func executeAsync(_ operation: @MainActor () async -> Void) async {
        await DependencyValues.$current.withValue(dependencies) {
            await operation()
        }
    }
}
```

The application factory supplies `executionContext: CascadeExecutionContext()` when
constructing its Store, capturing the dependency values in effect at that time:

```swift
#Preview("Customers") {
    let store = withDependencies {
        $0.context = .preview
        $0.apiClient = .mockCustomers
    } operation: {
        makeCustomerStore() // supplies CascadeExecutionContext()
    }
    CustomerView(store: store)
}
```

An adapter must execute the operation exactly once, inline or awaited, and restore
the caller's scope. It must not silently schedule/detach operations or suppress
cancellation. TaskLocal bindings inherit into structured child tasks and Task-created
tasks; detached tasks and arbitrary external callbacks do not inherit them. A snapshot
does not clone referenced dependencies or isolate global default caches.

Both core SwiftUI binding setters execute their embed/extract comparison and reducer
synchronously within the store context, preserving the supplied transaction; middleware
runs in a separate task with the async context explicitly re-established. Binding getters
and ordinary state reads execute in the caller's scope. Undoable wrapper binding setters
remain asynchronous as before, but their action mapping and dispatch are scoped.
Actionable undo/redo inverse computation and lifecycle middleware also use the store
context. Deprecated derived stores inherit the parent's execution context for dispatch;
state projection closures still run in the caller/observation scope. Thunk producers
passed to `send(thunk:)` run in the caller's scope; the resulting action is scoped
by Store.send. Standalone reducer/middleware probes likewise use the caller's scope.

### Migration

No dependency, platform target, or Store generic parameter changes are required.
Provide a custom `executionContext:` only when you need explicit scoping. If you use
`Storeable.run(_ services:)`, the built-in wrappers share the underlying run guard;
custom Storeable implementations retain the default direct service runner and may
override the new protocol requirement to implement their own lifecycle guard.

## Inspiration Links

- [0.2.6] <https://github.com/mecid/swift-unidirectional-flow/tree/0.2.6> (using combine)
- [Redux-like state container in SwiftUI. Basics](https://swiftwithmajid.com/2019/09/18/redux-like-state-container-in-swiftui/)
- [Redux-like state container in SwiftUI. Best practices](https://swiftwithmajid.com/2019/09/25/redux-like-state-container-in-swiftui-part2/)
- [Redux-like state container in SwiftUI. Container Views.](https://swiftwithmajid.com/2019/10/02/redux-like-state-container-in-swiftui-part3/)
- [Redux-like state container in SwiftUI. Connectors.](https://swiftwithmajid.com/2021/02/03/redux-like-state-container-in-swiftui-part4/)
- [Redux-like state container in SwiftUI. Swift concurrency model.](https://swiftwithmajid.com/2022/02/17/redux-like-state-container-in-swiftui-part5/)

## Informations

> [!warning]
> :warning: This version of package is just a clone for
> [swift-unidirectional-flow-0.2.6](https://github.com/mecid/swift-unidirectional-flow/tree/0.2.6) to be able to use Combine.
> To use the new framework `Observable` please use the last version of [swift-unidirectional-flow](https://github.com/mecid/swift-unidirectional-flow).

## How to Use This Skill

### Option A: Using skills.sh (recommended)

Install this skill with a single command:

```bash
npx skills add https://github.com/amine2233/swift-redux-kit.git --skill dev-skills
```

To install a specific version:

```bash
npx skills add https://github.com/amine2233/swift-redux-kit.git --skill dev-skills --version 1.1.0
```

Then use the skill in your AI agent, for example:
> Use the dev skills and analyze the current project for dev improvements

### Option B: Claude Code Plugin

#### Personal Usage

To install this Skill for your personal use in Claude Code:

1. Add the marketplace:

   ```bash
   /plugin marketplace add https://github.com/amine2233/swift-redux-kit.git
   ```

2. Install the Skill (latest version):

   ```bash
   /plugin install redux-kit-expert@redux-kit-skill
   ```

   Or install a specific version:

   ```bash
   /plugin install redux-kit-expert@redux-kit-skill --version 2.5.0
   ```

#### Project Configuration

To automatically provide this Skill to everyone working in a repository, configure the repository's `.claude/settings.json`:

```json
{
  "enabledPlugins": {
    "rredux-kit-expert@redux-kit-skill": true
  },
  "extraKnownMarketplaces": {
    "dev-skills": {
      "source": {
        "source": "github",
        "repo": "amine2233/swift-redux-kit.git"
      }
    }
  }
}
```

To pin a specific version in your project configuration:

```json
{
  "enabledPlugins": {
    "redux-kit-expert@redux-kit-skill": "1.1.0"
  },
  "extraKnownMarketplaces": {
    "redux-kit-expert": {
      "source": {
        "source": "github",
        "repo": "amine2233/swift-redux-kit.git",
        "version": "1.1.0"
      }
    }
  }
}
```

When team members open the project, Claude Code will prompt them to install the Skill.

### Option C: Manual install

1) **Clone** this repository.
2) **Install or symlink** the `$HOME/Developer/...` folder
   following your tool’s official skills installation docs (see links below).
3) **Use your AI tool** as usual and ask it to use the “dev-skills” skill for dev skills tasks.

#### Where to Save Skills

Follow your tool’s official documentation, here are a few popular ones:

- **Codex:** [Where to save skills](https://developers.openai.com/codex/skills/#where-to-save-skills)
- **Claude:** [Using Skills](https://platform.claude.com/docs/en/agents-and-tools/agent-skills/overview#using-skills)
- **Cursor:** [Enabling Skills](https://cursor.com/docs/context/skills#enabling-skills)

**How to verify**:

Your agent should reference the triage/playbook in `redux-kit-expert/SKILL.md` and jump into the relevant reference file for your error or task.

## References

- [Claude Skills](https://github.com/Jeffallan/claude-skills/tree/main)
- [Swift-Concurrency-Agent-Skil](https://github.com/AvdLee/Swift-Concurrency-Agent-Skill)
