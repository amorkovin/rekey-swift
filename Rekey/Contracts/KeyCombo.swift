import Foundation

/// A parsed shortcut: a physical (layout-independent) virtual key code plus modifiers.
/// Spec 02 §2.1, §2.4.
///
/// Settings keep shortcuts as Electron accelerator strings (`Control+Alt+Shift+G`); this is the
/// in-memory form used for registration, menu key equivalents and window-local matching.
/// Parsing and formatting (`init?(accelerator:)`, `accelerator`, display symbols `⌃⌥⇧⌘`) are
/// implemented by the Hotkeys module as an extension of this type in `System/Hotkeys/`.
struct KeyCombo: Hashable, Sendable {
    /// Carbon virtual key code (`kVK_*`), the same value as `NSEvent.keyCode`.
    var keyCode: UInt16
    var modifiers: KeyModifiers

    init(keyCode: UInt16, modifiers: KeyModifiers) {
        self.keyCode = keyCode
        self.modifiers = modifiers
    }
}

/// Shortcut modifiers in canonical accelerator order: Control, Alt (Option), Shift, Command.
struct KeyModifiers: OptionSet, Hashable, Sendable {
    let rawValue: UInt8

    init(rawValue: UInt8) { self.rawValue = rawValue }

    static let control = KeyModifiers(rawValue: 1 << 0)
    static let option = KeyModifiers(rawValue: 1 << 1)
    static let shift = KeyModifiers(rawValue: 1 << 2)
    static let command = KeyModifiers(rawValue: 1 << 3)
}
