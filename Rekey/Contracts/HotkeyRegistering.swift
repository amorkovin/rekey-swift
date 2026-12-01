import Foundation

/// Global hotkeys via Carbon `RegisterEventHotKey`. Implemented in `System/Hotkeys`. Spec 02 §2.
///
/// Accelerators are Electron strings (`Control+Alt+Shift+G`), parsed order-insensitively with the
/// aliases of spec 02 §2.1 into physical key codes. An unparsable accelerator, an unknown key or an
/// `OSStatus` error (e.g. `eventHotKeyExistsErr`) is a failure, never a crash.
@MainActor
protocol HotkeyRegistering: AnyObject {
    /// Called on the main actor with `HotkeyBinding.id` when a registered hotkey is pressed.
    var onHotkey: (@MainActor (String) -> Void)? { get set }

    /// Unregisters everything, then registers `bindings` (empty accelerators are skipped) and
    /// remembers them for `resume()`. Returns the bindings that couldn't be registered, which are
    /// also kept in `failures`. While suspended, only remembers the bindings and returns the current
    /// `failures` (Electron `applyChanges` semantics). Pausing = registering an empty list.
    @discardableResult
    func register(_ bindings: [HotkeyBinding]) -> [HotkeyFailure]

    /// Failures of the last actual registration.
    var failures: [HotkeyFailure] { get }

    /// True between `suspend()` and `resume()`.
    var isSuspended: Bool { get }

    /// Unregisters all hotkeys (not Esc) while the Settings shortcut recorder listens. Spec 02 §2.4.
    func suspend()

    /// Re-registers the remembered bindings and returns the failures.
    @discardableResult
    func resume() -> [HotkeyFailure]

    /// Registers a global, unmodified Esc while an action runs; `handler` cancels the action.
    /// Esc is swallowed system-wide until `disableEscape()`. Returns false if registration failed
    /// (the indicator still shows "esc to cancel"). Spec 02 §2.3.
    @discardableResult
    func enableEscape(_ handler: @escaping @MainActor () -> Void) -> Bool

    /// Releases Esc. Safe to call when it isn't registered; call it on every exit path.
    func disableEscape()

    /// Unregisters everything, including Esc (app termination).
    func unregisterAll()
}

/// One hotkey to register. Spec 02 §2.2.
struct HotkeyBinding: Equatable, Sendable {
    /// Action id (`UUID.uuidString`) or `HotkeyBinding.translatorID`.
    var id: String
    /// Shown in the "couldn't be registered" alert and in Settings.
    var name: String
    /// Electron accelerator string.
    var accelerator: String

    /// Id and name of the translation window binding.
    static let translatorID = "translator"
    static let translatorName = "Translation window"

    init(id: String, name: String, accelerator: String) {
        self.id = id
        self.name = name
        self.accelerator = accelerator
    }
}

/// A binding that couldn't be registered: `{id, name, shortcut}`. Spec 02 §2.2.
struct HotkeyFailure: Equatable, Sendable {
    var id: String
    var name: String
    /// The raw accelerator string.
    var shortcut: String

    init(id: String, name: String, shortcut: String) {
        self.id = id
        self.name = name
        self.shortcut = shortcut
    }
}
