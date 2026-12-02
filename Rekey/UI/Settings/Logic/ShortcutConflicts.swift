import Foundation

/// Which shortcut a recorder edits. Spec 03 §2.4.
enum ShortcutSlot: Equatable, Hashable, Sendable {
    case action(UUID)
    /// The global shortcut that opens the translation window.
    case translator
    /// The translation window's window-local "previous language" accelerator.
    case previousLanguage
    /// The translation window's window-local "next language" accelerator.
    case nextLanguage
}

/// The current user of a shortcut, as named in the conflict warning.
enum ShortcutOwner: Equatable, Sendable {
    case action(name: String)
    case translator
    case previousLanguage
    case nextLanguage

    /// `“Fix grammar”`, `the translation window shortcut`, `Previous language`, `Next language`.
    var description: String {
        switch self {
        case .action(let name):
            let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
            return "“\(trimmed.isEmpty ? "Untitled" : trimmed)”"
        case .translator: return "the translation window shortcut"
        case .previousLanguage: return "Previous language"
        case .nextLanguage: return "Next language"
        }
    }
}

/// `shortcutOwner(accelerator, exceptId)` and the warning texts of spec 03 §2.4 / §2.5.
enum ShortcutConflicts {
    /// Who else uses `accelerator` (compared normalized, so `Control+Shift+Alt+U == Control+Alt+Shift+U`),
    /// ignoring `slot` itself. All four kinds compare against each other, enabled or not. An empty or
    /// unparsable accelerator never conflicts.
    static func owner(
        of accelerator: String,
        excluding slot: ShortcutSlot,
        actions: [Action],
        translator: TranslatorSettings
    ) -> ShortcutOwner? {
        let wanted = KeyCombo.normalize(accelerator)
        guard !wanted.isEmpty else { return nil }
        func same(_ other: String) -> Bool { KeyCombo.normalize(other) == wanted }

        for action in actions where slot != .action(action.id) && same(action.shortcut) {
            return .action(name: action.name)
        }
        if slot != .translator, same(translator.shortcut) { return .translator }
        if slot != .previousLanguage, same(translator.switchPrev) { return .previousLanguage }
        if slot != .nextLanguage, same(translator.switchNext) { return .nextLanguage }
        return nil
    }

    /// `⌃⌥⇧G is already used by “Fix grammar”.`
    static func conflictMessage(_ accelerator: String, owner: ShortcutOwner) -> String {
        "\(symbols(accelerator)) is already used by \(owner.description)."
    }

    /// Action editor warning for a registration failure (only shown for enabled actions).
    static func actionFailureMessage(_ accelerator: String) -> String {
        "\(symbols(accelerator)) couldn’t be registered — another app may be using it. Pick a different shortcut."
    }

    /// Translator tab warning for a registration failure of the "Open with" shortcut.
    static func translatorFailureMessage(_ accelerator: String) -> String {
        "\(symbols(accelerator)) couldn’t be registered — another app may be using it."
    }

    /// Action list row tooltip for a failed registration.
    static let rowFailureTooltip = "This shortcut couldn’t be registered"

    /// `⌃⌥⇧G`, or the raw string when it doesn't parse.
    static func symbols(_ accelerator: String) -> String {
        guard let combo = KeyCombo(accelerator: accelerator) else { return accelerator }
        let display = combo.displayString
        return display.isEmpty ? accelerator : display
    }
}
