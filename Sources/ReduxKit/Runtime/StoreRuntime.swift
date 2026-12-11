/// A store whose registered external services can be run for a caller-owned lifetime.
@MainActor
public protocol StoreRunnable: Sendable {
    /// Runs registered services until completion or cooperative cancellation.
    func run() async
}

/// Owns at most one active service run independently of any UI framework.
@MainActor
public final class StoreRuntime {
    private var task: Task<Void, Never>?
    private var generation = 0

    /// Creates an idle runtime.
    public init() {}

    /// Whether a run is active, including while cancellation is being awaited.
    public var isRunning: Bool {
        task != nil
    }

    /// Starts a run. Calls while running or stopping are ignored.
    /// Returning does not guarantee that subscriptions have been registered.
    /// - Parameter store: The store or wrapper whose service run is owned.
    public func start(_ store: any StoreRunnable) {
        guard task == nil else { return }

        generation += 1
        let current = generation
        task = Task { [weak self] in
            await store.run()
            self?.complete(current)
        }
    }

    /// Cancels the active run and waits for its cooperative completion.
    public func stop() async {
        guard let task else { return }

        let current = generation
        task.cancel()
        await task.value
        complete(current)
    }

    private func complete(_ current: Int) {
        guard generation == current else { return }

        task = nil
    }

    deinit {
        task?.cancel()
    }
}
