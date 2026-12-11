# ReduxKit

A unidirectional state container with scoped execution and caller-owned external services.

## Overview

A ``Store`` reduces actions synchronously, then awaits middleware. Middleware can
emit further actions, processed depth-first within the same execution context.
Independent sends may interleave during suspension.

Supply a ``StoreExecutionContext`` at initialization to scope dispatch, service
creation, and binding setters. The default ``DefaultExecutionContext`` preserves
the caller's scope. Context adapters are responsible for exactly-once, awaited
execution and restoring the previous scope. Task-local snapshots do not clone
referenced objects and are not inherited by arbitrary external callbacks.

A ``StoreService`` converts an external event source into a stream of actions.
Give each run a fresh stream and use termination handlers to release resources.
Concurrent runs on a single Store are ignored; cancellation and natural completion
allow restart. The caller can await the run directly or use ``StoreRuntime`` to own
the task. Starting a runtime is not a subscription readiness guarantee.

## Topics

### Dispatch

- ``Store``
- ``Reducer``
- ``Middleware``

### Execution and lifecycle

- ``StoreExecutionContext``
- ``DefaultExecutionContext``
- ``StoreService``
- ``ClosureService``
- ``StoreRunnable``
- ``StoreRuntime``
