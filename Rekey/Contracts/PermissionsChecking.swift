import Foundation

/// Accessibility trust — the only permission Rekey needs. Implemented in `System/Permissions`.
/// Spec 02 §8.2.
@MainActor
protocol PermissionsChecking: AnyObject {
    /// `AXIsProcessTrusted()` (no prompt). Checked before every action and polled by onboarding/Settings.
    var isAccessibilityTrusted: Bool { get }

    /// `AXIsProcessTrustedWithOptions` with the prompt option: shows macOS's own dialog and adds Rekey
    /// to the Accessibility list. Returns the current trust value.
    @discardableResult
    func requestAccessibility() -> Bool

    /// Opens System Settings › Privacy & Security › Accessibility
    /// (`x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility`),
    /// falling back to System Settings if the deep link doesn't open.
    func openAccessibilitySettings()
}
