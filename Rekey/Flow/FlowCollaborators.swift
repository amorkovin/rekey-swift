import Foundation

// Collaborators the action flow needs beyond the `Contracts/` services. They are defined here (not in
// `Contracts/`) because only the flow uses them; `AppServices`/`AppDelegate` supply the live versions.

/// Shows an error alert modally. Spec 02 §3.3 "Error UI natively": `.critical`, `messageText` = title,
/// `informativeText` = detail, buttons in `ErrorAlert.buttons` order, `NSApp.activate()` first.
@MainActor
protocol AlertPresenting: AnyObject {
    /// Runs the alert; returns true when the user clicked the remedy button (the first one).
    @discardableResult
    func present(_ alert: ErrorAlert) -> Bool
}

/// The translation window as seen by the translator hotkey. Spec 02 §6.3.
///
/// TODO(Stage 4): implemented by the real translation window; until then a placeholder in
/// `App/PlaceholderServices.swift` shows the grabbed text in the result window.
@MainActor
protocol TranslationWindowOpening: AnyObject {
    /// The window exists and is key: the hotkey then does nothing ("it just keeps it there",
    /// spec 02 §6.3 step 2) — no new grab.
    var isKeyWindow: Bool { get }

    /// Shows the window (creating it if needed) and brings it to the front. A non-nil `text` replaces
    /// the source text and is translated right away (`translator-fill {text, translate: true}`).
    func open(text: String?)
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
