import AppKit
import ApplicationServices
import os

/// Accessibility trust, the only permission Rekey needs (for posting ⌘X/⌘C/⌘V). Spec 02 §8.2.
@MainActor
final class AccessibilityPermissions: PermissionsChecking {
    /// Privacy & Security › Accessibility (titled "Device Control and Data Access" on macOS 27).
    static let accessibilityPaneURL = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!
    /// Fallback when the deep link doesn't open.
    static let systemSettingsURL = URL(fileURLWithPath: "/System/Applications/System Settings.app")

    private let openURL: @MainActor (URL) -> Bool
    private let log = Logger.rekey("permissions")

    /// - Parameter openURL: opens a URL, `NSWorkspace.shared.open` by default; tests pass a recorder.
    init(openURL: @escaping @MainActor (URL) -> Bool = { NSWorkspace.shared.open($0) }) {
        self.openURL = openURL
    }

    var isAccessibilityTrusted: Bool { AXIsProcessTrusted() }

    @discardableResult
    func requestAccessibility() -> Bool {
        // The literal value of `kAXTrustedCheckOptionPrompt` (a global `var`, not concurrency-safe in Swift 6).
        let options = ["AXTrustedCheckOptionPrompt": true] as CFDictionary
        return AXIsProcessTrustedWithOptions(options)
    }

    func openAccessibilitySettings() {
        if openURL(Self.accessibilityPaneURL) { return }
        log.error("Couldn't open the Accessibility pane; opening System Settings")
        if !openURL(Self.systemSettingsURL) {
            log.error("Couldn't open System Settings")
        }
    }
}
