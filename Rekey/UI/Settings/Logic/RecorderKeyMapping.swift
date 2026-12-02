import Carbon.HIToolbox

/// What a key press means to the shortcut recorder while it listens. Spec 03 §2.2, §2.3; spec 02 §2.4.
enum RecorderKeyResult: Equatable, Sendable {
    /// Stop without changing the shortcut (Esc or Tab without modifiers).
    case cancel
    /// Stop and clear the shortcut (Backspace or Delete without modifiers).
    case clear
    /// A complete, allowed combo: stop and store this accelerator (canonical Electron format).
    case accept(String)
    /// Not allowed: keep listening and show this warning inside the recorder.
    case reject(String)
    /// A key the accelerator format can't express (e.g. Caps Lock, media keys): keep listening.
    case ignore
}

/// `acceleratorFromEvent` plus the recorder's key rules, as pure functions of the physical key code and the
/// held ⌃⌥⇧⌘ (layout independent: `event.keyCode`, never `event.characters`).
enum RecorderKeyMapping {
    /// Spec 03 §2.2, verbatim.
    static let needsModifierMessage = "Add ⌃, ⌥ or ⌘ — a shortcut without them would block typing"
    /// Since macOS 15 Carbon hotkeys with only ⌥ or ⌥⇧ never fire (spec 02 §2.4). Not in the Electron UI.
    static let optionOnlyMessage = "Add ⌃ or ⌘ — macOS ignores global shortcuts with only ⌥ or ⌥⇧"

    /// - Parameter isGlobal: the shortcut is registered system-wide (actions, "Open with"), so ⌥-only and
    ///   ⌥⇧-only combos are rejected; the translation window's window-local accelerators allow them.
    static func result(keyCode: UInt16, modifiers: KeyModifiers, isGlobal: Bool) -> RecorderKeyResult {
        if modifiers.isEmpty {
            switch Int(keyCode) {
            case kVK_Escape, kVK_Tab: return .cancel
            case kVK_Delete, kVK_ForwardDelete: return .clear
            default: break
            }
        }
        guard KeyCombo.keyName(for: keyCode) != nil else { return .ignore }
        let combo = KeyCombo(keyCode: keyCode, modifiers: modifiers)
        if !combo.isFunctionKey && modifiers.isDisjoint(with: [.control, .option, .command]) {
            return .reject(needsModifierMessage)
        }
        if isGlobal && combo.isOptionOnly {
            return .reject(optionOnlyMessage)
        }
        return .accept(combo.accelerator)
    }

    /// Caps shown while only modifiers are held (followed by " …"); empty when none are held.
    static func partialSymbols(_ modifiers: KeyModifiers) -> [String] {
        modifiers.symbols
    }
}
