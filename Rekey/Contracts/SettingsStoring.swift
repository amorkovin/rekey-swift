import Foundation

/// Owns `AppSettings`: loading, saving, change notification and the one-time import from the
/// Electron app. Implemented in `Core/Settings`. Spec 01 §1, §1.8.
///
/// Storage: JSON in `~/Library/Application Support/Rekey/` (atomic writes). The Electron config
/// `~/Library/Application Support/hotkey-translator-electron/config.json` is only ever read, never written.
@MainActor
protocol SettingsStoring: AnyObject {
    /// Current settings, already normalized (action names/ids, provider coercion, translator defaults).
    var settings: AppSettings { get }

    /// Loads settings at startup. If the app's own file doesn't exist yet, imports the Electron config
    /// once (old and new shapes, spec 01 §1.8), else starts from defaults; the result is saved
    /// immediately so the import never runs again. Never throws: an unreadable own file is moved
    /// aside and defaults are used (reported via the outcome).
    @discardableResult
    func load() -> SettingsLoadOutcome

    /// Replaces all settings, writes them to disk and notifies observers (also when the write fails).
    func save(_ settings: AppSettings) throws

    /// Read-modify-write convenience around `save`.
    func update(_ change: (inout AppSettings) -> Void) throws

    /// Calls `handler` after every change (not immediately). Keep the token to stay subscribed.
    /// This is the native `settings-changed` bus event (spec 01 §5).
    func observe(_ handler: @escaping @MainActor (AppSettings) -> Void) -> ObservationToken

    /// User-initiated re-import from the Electron config (spec 01 §1.8 item 3). Replaces actions,
    /// translator prefs and general settings; returns false when there is no Electron config.
    func importFromElectron() throws -> Bool
}

/// How `SettingsStoring.load()` obtained the settings.
enum SettingsLoadOutcome: Equatable, Sendable {
    /// Read the app's own settings file.
    case loaded
    /// First launch: imported from the Electron app's `config.json`.
    case importedFromElectron
    /// First launch without an Electron config: defaults.
    case createdDefaults
    /// The own file was unreadable; it was moved to `backupPath` and defaults were used.
    case recoveredFromCorruptFile(backupPath: String)
}
