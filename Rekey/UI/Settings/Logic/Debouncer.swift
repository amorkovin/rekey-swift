import Foundation

/// Runs the last scheduled save after a quiet period; `flush()` runs it right away. Spec 03 §2.7
/// ("Debounce used for text edits: 400 ms, with `flush()` on blur / selection change / window close").
@MainActor
final class Debouncer {
    private let delay: Duration
    private let sleep: @MainActor (Duration) async throws -> Void
    private var pending: (@MainActor () -> Void)?
    private var task: Task<Void, Never>?

    /// - Parameter sleep: waits `delay`; throws when cancelled. Tests inject a controllable one.
    init(
        delay: Duration = .milliseconds(400),
        sleep: @escaping @MainActor (Duration) async throws -> Void = { try await Task.sleep(for: $0) }
    ) {
        self.delay = delay
        self.sleep = sleep
    }

    /// True while a scheduled action hasn't run yet.
    var isPending: Bool { pending != nil }

    /// Replaces any pending action with `action` and restarts the delay.
    func schedule(_ action: @escaping @MainActor () -> Void) {
        pending = action
        task?.cancel()
        task = Task { [weak self, delay, sleep] in
            do {
                try await sleep(delay)
            } catch {
                return
            }
            self?.fire()
        }
    }

    /// Runs the pending action now (if any) and cancels the timer.
    func flush() {
        task?.cancel()
        task = nil
        fire()
    }

    /// Drops the pending action.
    func cancel() {
        task?.cancel()
        task = nil
        pending = nil
    }

    private func fire() {
        guard let action = pending else { return }
        pending = nil
        action()
    }
}
