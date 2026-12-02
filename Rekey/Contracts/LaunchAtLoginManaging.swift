import Foundation

/// "Open Rekey at login": the app's own login item via `SMAppService.mainApp`. Implemented in
/// `System/LoginItem`. Spec 02 §9.2, spec 03 §3.1 (Behavior group).
///
/// Not stored in the settings file: the system owns the state (the user can change it in System
/// Settings › General › Login Items), so callers re-read `status` instead of caching it.
@MainActor
protocol LaunchAtLoginManaging: AnyObject {
    /// The current registration state, read from the system on every call.
    var status: LaunchAtLoginStatus { get }

    /// Registers (`true`) or unregisters (`false`) the login item and returns the state afterwards,
    /// which is what the switch shows (`settings:set-open-at-login` returns the actual value). Errors
    /// are logged, never thrown: the returned state tells the caller what happened.
    @discardableResult
    func setEnabled(_ enabled: Bool) -> LaunchAtLoginStatus

    /// Opens System Settings › General › Login Items (for `.requiresApproval`).
    func openSystemSettingsLoginItems()
}

/// `SMAppService.Status`, reduced to what the UI distinguishes.
enum LaunchAtLoginStatus: Equatable, Sendable {
    /// Registered and allowed: the switch is on.
    case enabled
    /// Not registered (or the app couldn't be found): the switch is off.
    case disabled
    /// Registered, but the user has to allow it in System Settings › Login Items: the switch is off
    /// and a hint with a button is shown.
    case requiresApproval

    /// Whether the "Open Rekey at login" switch is on.
    var isOn: Bool { self == .enabled }
}
