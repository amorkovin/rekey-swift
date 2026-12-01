import Foundation
import os

/// Keeps a change subscription alive; the subscription ends on `cancel()` or when the token is released.
/// Returned by `SettingsStoring.observe` and `SpeechSpeaking.observe`.
final class ObservationToken: Sendable {
    private let onCancel: OSAllocatedUnfairLock<(@Sendable () -> Void)?>

    init(onCancel: @escaping @Sendable () -> Void) {
        self.onCancel = OSAllocatedUnfairLock(initialState: onCancel)
    }

    func cancel() {
        let handler = onCancel.withLock { handler in
            defer { handler = nil }
            return handler
        }
        handler?()
    }

    deinit {
        cancel()
    }
}

/// A small helper for implementations: a list of main-actor observers with token-based removal.
@MainActor
final class ObserverList<Value> {
    private var observers: [UUID: @MainActor (Value) -> Void] = [:]

    init() {}

    func add(_ handler: @escaping @MainActor (Value) -> Void) -> ObservationToken {
        let id = UUID()
        observers[id] = handler
        return ObservationToken { [weak self] in
            if Thread.isMainThread {
                MainActor.assumeIsolated { self?.observers[id] = nil }
            } else {
                Task { @MainActor in self?.observers[id] = nil }
            }
        }
    }

    func notify(_ value: Value) {
        for handler in observers.values {
            handler(value)
        }
    }
}

/// Settings window tabs. Spec 02 §6.6, spec 03 §3.
enum SettingsTab: String, CaseIterable, Sendable {
    case general
    case actions
    case translator
}
