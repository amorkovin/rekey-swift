import Foundation
import Testing

/// `AccessibilityPermissions` with a recording URL opener: never prompts or opens System Settings. Spec 02 §8.2.
@MainActor
struct PermissionsTests {
    @Test func opensTheAccessibilityPane() {
        var opened: [URL] = []
        let permissions = AccessibilityPermissions { opened.append($0); return true }
        permissions.openAccessibilitySettings()
        #expect(opened == [URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")])
    }

    @Test func fallsBackToSystemSettings() {
        var opened: [URL] = []
        let permissions = AccessibilityPermissions { opened.append($0); return false }
        permissions.openAccessibilitySettings()
        #expect(opened == [AccessibilityPermissions.accessibilityPaneURL, AccessibilityPermissions.systemSettingsURL])
        #expect(AccessibilityPermissions.systemSettingsURL.path == "/System/Applications/System Settings.app")
    }
}
