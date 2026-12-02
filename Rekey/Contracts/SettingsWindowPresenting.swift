import Foundation

/// The Settings window (General, Actions, Translator). Implemented in `UI/Settings`. Spec 03 §3,
/// spec 02 §6.6.
///
/// A single reusable `NSWindow` (760×660, min 680×500; spec 03 says 760×560, the owner chose 660 so that
/// General needs no scrolling): `show` creates it on first use, otherwise switches the existing window
/// to `tab` and brings it forward, activating Rekey. Changes are saved
/// immediately through `SettingsStoring` (no Save button), so the app's settings observer
/// re-registers hotkeys; registration failures are read back from `HotkeyRegistering.failures`.
@MainActor
protocol SettingsWindowPresenting: AnyObject {
    /// Opens the window on `tab` (menu "Settings…" → `.general`, "Edit Actions…" → `.actions`, the
    /// translation window's "Add languages in Settings" → `.translator`).
    func show(tab: SettingsTab)
}
