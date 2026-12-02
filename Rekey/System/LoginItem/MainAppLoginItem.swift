import os
import ServiceManagement

/// `LaunchAtLoginManaging` with `SMAppService.mainApp` (macOS 13+). Spec 02 §9.2.
///
/// Registration points at the app's current location: when it runs from DerivedData the login item
/// opens the dev build, so don't leave it on while developing.
@MainActor
final class MainAppLoginItem: LaunchAtLoginManaging {
    private let log = Logger.rekey("login-item")

    init() {}

    var status: LaunchAtLoginStatus {
        Self.map(SMAppService.mainApp.status)
    }

    @discardableResult
    func setEnabled(_ enabled: Bool) -> LaunchAtLoginStatus {
        let service = SMAppService.mainApp
        do {
            if enabled {
                try service.register()
            } else if service.status != .notRegistered {
                try service.unregister()
            }
        } catch {
            let verb = enabled ? "register" : "unregister"
            log.error("Couldn't \(verb, privacy: .public) the login item: \(error.localizedDescription, privacy: .public)")
        }
        return status
    }

    func openSystemSettingsLoginItems() {
        SMAppService.openSystemSettingsLoginItems()
    }

    static func map(_ status: SMAppService.Status) -> LaunchAtLoginStatus {
        switch status {
        case .enabled: .enabled
        case .requiresApproval: .requiresApproval
        case .notRegistered, .notFound: .disabled
        @unknown default: .disabled
        }
    }
}
