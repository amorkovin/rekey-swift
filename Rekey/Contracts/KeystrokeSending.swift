import Foundation

/// Posts ⌘X / ⌘C / ⌘V into the frontmost app with `CGEvent`. Implemented in `System/Keystrokes`.
/// Spec 02 §3.3 "Keystrokes", spec 01 §4.5.
///
/// Uses the physical ANSI key codes (X = 7, C = 8, V = 9) and posts the full sequence
/// ⌘ down → key down → key up → ⌘ up with flags set to exactly `.maskCommand`, so modifiers still
/// held from the hotkey don't leak in. Timing around the keystroke (the 800 ms wait for modifier
/// release, the 600 ms before restoring the clipboard) belongs to the action flow, not here.
@MainActor
protocol KeystrokeSending: AnyObject {
    /// Checks Accessibility first: without it `CGEvent.post` drops events silently, so this throws
    /// `.accessibilityNotTrusted` instead of pretending to succeed.
    func send(_ command: EditCommand) async throws(KeystrokeError)
}

/// The three shortcuts Rekey sends.
enum EditCommand: Sendable, CaseIterable {
    case cut
    case copy
    case paste
}

enum KeystrokeError: Error, Equatable, Sendable {
    /// Rekey isn't allowed in Privacy & Security › Accessibility (native equivalent of osascript's 1002).
    case accessibilityNotTrusted
    /// `CGEvent` / `CGEventSource` couldn't be created.
    case eventCreationFailed
}
