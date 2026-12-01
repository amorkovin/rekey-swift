import ApplicationServices
import Carbon.HIToolbox
import CoreGraphics

/// Posts ⌘X / ⌘C / ⌘V into the frontmost app with `CGEvent`. Spec 02 §3.3 "Keystrokes", spec 01 §4.5.
///
/// - Physical key codes `kVK_ANSI_X/C/V` (7/8/9), like Electron's `key code` via System Events: layout-independent
///   (⌘V still pastes with a Russian layout active).
/// - The full sequence ⌘ down → key down → key up → ⌘ up, every event with flags set to exactly `.maskCommand`
///   (`[]` on ⌘ up): modifiers the user still holds from the hotkey don't leak in, and apps that track modifier
///   key events (Chromium/Electron apps, terminals, remote desktops) see a real ⌘ press.
/// - Posted at `.cgSessionEventTap`: the events enter the user session's event stream, where the window server
///   routes them to the frontmost app exactly like typed keys, but below the HID layer, so the synthetic ⌘
///   down/up don't change the HID system's physical modifier state (a lost ⌘ up can't leave a "stuck" ⌘ for the
///   user's real keyboard). It is also the tap that clipboard managers' "paste" (Maccy, Clipy) post ⌘V to.
/// - Without Accessibility `CGEvent.post` drops events silently, so trust is checked first and reported as
///   `.accessibilityNotTrusted`.
@MainActor
final class CGEventKeystrokeSender: KeystrokeSending {
    typealias Poster = @MainActor (CGEvent) -> Void

    private let isTrusted: @MainActor () -> Bool
    private let gap: Duration
    private let post: Poster

    /// - Parameters:
    ///   - isTrusted: Accessibility check, `AXIsProcessTrusted()` by default.
    ///   - gap: pause between the four events, so apps see the ⌘ press before the key.
    ///   - post: posts one event; tests pass a recorder so nothing reaches other apps.
    init(
        isTrusted: @escaping @MainActor () -> Bool = { AXIsProcessTrusted() },
        gap: Duration = .milliseconds(5),
        post: @escaping Poster = { $0.post(tap: .cgSessionEventTap) }
    ) {
        self.isTrusted = isTrusted
        self.gap = gap
        self.post = post
    }

    func send(_ command: EditCommand) async throws(KeystrokeError) {
        guard isTrusted() else { throw .accessibilityNotTrusted }
        let events = try Self.events(for: command)
        for (index, event) in events.enumerated() {
            if index > 0, gap > .zero {
                // Never stop half-way: the ⌘ up must be posted even if the task is cancelled.
                try? await Task.sleep(for: gap)
            }
            post(event)
        }
    }

    /// The physical key for a command.
    static func keyCode(for command: EditCommand) -> CGKeyCode {
        switch command {
        case .cut: CGKeyCode(kVK_ANSI_X)
        case .copy: CGKeyCode(kVK_ANSI_C)
        case .paste: CGKeyCode(kVK_ANSI_V)
        }
    }

    /// ⌘ down, key down, key up, ⌘ up — built but not posted.
    static func events(for command: EditCommand) throws(KeystrokeError) -> [CGEvent] {
        // The session's combined state, like real keys; the flags set below override whatever it reports as held.
        let source = CGEventSource(stateID: .combinedSessionState)
        let commandKey = CGKeyCode(kVK_Command)
        let key = keyCode(for: command)
        let specs: [(code: CGKeyCode, down: Bool, flags: CGEventFlags)] = [
            (commandKey, true, .maskCommand),
            (key, true, .maskCommand),
            (key, false, .maskCommand),
            (commandKey, false, []),
        ]
        var events: [CGEvent] = []
        for spec in specs {
            guard let event = CGEvent(keyboardEventSource: source, virtualKey: spec.code, keyDown: spec.down) else {
                throw .eventCreationFailed
            }
            event.flags = spec.flags
            events.append(event)
        }
        return events
    }
}
