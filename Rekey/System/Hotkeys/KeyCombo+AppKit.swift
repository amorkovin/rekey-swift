import AppKit

// `KeyCombo` ⇄ AppKit: `NSEvent` (shortcut recorder, window-local keys such as the translation window's
// `Command+Left`) and `NSMenuItem` key equivalents (status menu display). Spec 02 §2.4, §5.2, §6.3.

extension KeyModifiers {
    /// The ⌃⌥⇧⌘ part of `flags`; Caps Lock, Fn and the numeric-pad flag are ignored.
    init(_ flags: NSEvent.ModifierFlags) {
        var modifiers: KeyModifiers = []
        if flags.contains(.control) { modifiers.insert(.control) }
        if flags.contains(.option) { modifiers.insert(.option) }
        if flags.contains(.shift) { modifiers.insert(.shift) }
        if flags.contains(.command) { modifiers.insert(.command) }
        self = modifiers
    }

    /// For `NSMenuItem.keyEquivalentModifierMask`.
    var eventFlags: NSEvent.ModifierFlags {
        var flags: NSEvent.ModifierFlags = []
        if contains(.control) { flags.insert(.control) }
        if contains(.option) { flags.insert(.option) }
        if contains(.shift) { flags.insert(.shift) }
        if contains(.command) { flags.insert(.command) }
        return flags
    }
}

extension KeyCombo {
    /// The physical key and ⌃⌥⇧⌘ of a `.keyDown` event. Nil for other event types.
    init?(event: NSEvent) {
        guard event.type == .keyDown || event.type == .keyUp else { return nil }
        self.init(keyCode: event.keyCode, modifiers: KeyModifiers(event.modifierFlags))
    }

    /// Same physical key and exactly the same ⌃⌥⇧⌘. `ui/shared.js` `matchesAccelerator`.
    func matches(_ event: NSEvent) -> Bool {
        KeyCombo(event: event) == self
    }

    /// `NSMenuItem.keyEquivalent` for showing the shortcut in a menu (lowercase letter, digit, punctuation or a
    /// function-key character), or nil when a menu can't show this key. Keypad digits show as plain digits.
    var menuKeyEquivalent: String? {
        guard let name = Self.keyName(for: keyCode) else { return nil }
        if let special = Self.menuSpecialKeys[name] {
            return Self.character(special)
        }
        if isFunctionKey, let number = Int(name.dropFirst()) {
            return Self.character(NSF1FunctionKey + number - 1)
        }
        if name.hasPrefix("num"), let digit = name.last, digit.isNumber { return String(digit) }
        if name.count == 1 { return name.lowercased() }
        return nil
    }

    private static func character(_ code: Int) -> String? {
        Unicode.Scalar(UInt32(code)).map { String(Character($0)) }
    }

    private static let menuSpecialKeys: [String: Int] = [
        "Up": NSUpArrowFunctionKey, "Down": NSDownArrowFunctionKey,
        "Left": NSLeftArrowFunctionKey, "Right": NSRightArrowFunctionKey,
        "Home": NSHomeFunctionKey, "End": NSEndFunctionKey,
        "PageUp": NSPageUpFunctionKey, "PageDown": NSPageDownFunctionKey,
        "Delete": NSDeleteFunctionKey,
        "Return": 0x0D, "Tab": 0x09, "Escape": 0x1B, "Backspace": 0x08, "Space": 0x20,
    ]
}
