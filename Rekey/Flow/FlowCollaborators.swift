import Foundation

// Collaborators the action flow needs beyond the `Contracts/` services. They are defined here (not in
// `Contracts/`) because no other module implements or uses them: the live `AlertPresenting` is in `App/`
// (`ModalAlertPresenter`), which may depend on anything, and `AppDelegate` builds the hooks.

/// Shows an error alert modally. Spec 02 §3.3 "Error UI natively": `.critical`, `messageText` = title,
/// `informativeText` = detail, buttons in `ErrorAlert.buttons` order, `NSApp.activate()` first.
@MainActor
protocol AlertPresenting: AnyObject {
    /// Runs the alert; returns true when the user clicked the remedy button (the first one).
    @discardableResult
    func present(_ alert: ErrorAlert) -> Bool
}

/// Side effects of the flow that aren't services: waiting, the done sound, routing to Settings and
/// the busy state. Injected so tests run instantly and record what happened.
struct ActionRunnerHooks {
    /// Waits `duration`. Must not return early: the flow's task is never cancelled (Esc uses its own
    /// flag), so `Task.sleep` waits the full time.
    var sleep: @MainActor (Duration) async -> Void
    /// `playDoneSound()`: the Glass sound.
    var playDoneSound: @MainActor () -> Void
    /// The error pill's "Settings" button and the alert's "Open Settings" (`bus.emit('open-settings', tab)`).
    var openSettings: @MainActor (SettingsTab) -> Void
    /// `bus.emit('busy', …)`: the status item's busy icon.
    var busyChanged: @MainActor (Bool) -> Void

    init(
        sleep: @escaping @MainActor (Duration) async -> Void = { try? await Task.sleep(for: $0) },
        playDoneSound: @escaping @MainActor () -> Void = {},
        openSettings: @escaping @MainActor (SettingsTab) -> Void = { _ in },
        busyChanged: @escaping @MainActor (Bool) -> Void = { _ in }
    ) {
        self.sleep = sleep
        self.playDoneSound = playDoneSound
        self.openSettings = openSettings
        self.busyChanged = busyChanged
    }
}
