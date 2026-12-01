import Foundation

/// What happens with the LLM answer. Raw values match the Electron `mode` field. Spec 01 §1.5.
enum ResultMode: String, Codable, CaseIterable, Sendable {
    /// ⌘X the selection, paste the answer over it.
    case replace
    /// ⌘C the selection, put the answer on the clipboard.
    case copy
    /// ⌘C the selection, show the answer in the result window.
    case window

    /// Unknown values decode as `.replace` (`normalizeAction`).
    init(from decoder: Decoder) throws {
        let raw = try decoder.singleValueContainer().decode(String.self)
        self = ResultMode(rawValue: raw) ?? .replace
    }
}

/// A user-defined action: name + global shortcut + prompt + result mode. Spec 01 §1.5.
///
/// Decoding is lenient and applies the `normalizeAction` defaults for missing fields, except the
/// `"Action N"` name fallback, which needs the array index — the settings store applies it.
struct Action: Codable, Equatable, Identifiable, Sendable {
    var id: UUID
    var name: String
    /// Electron accelerator string, e.g. `Control+Alt+Shift+G`. Empty = no shortcut.
    var shortcut: String
    /// Prompt with the `%text%` placeholder (see `PromptTemplate`).
    var prompt: String
    var mode: ResultMode
    var enabled: Bool

    init(
        id: UUID = UUID(),
        name: String,
        shortcut: String = "",
        prompt: String,
        mode: ResultMode = .replace,
        enabled: Bool = true
    ) {
        self.id = id
        self.name = name
        self.shortcut = shortcut
        self.prompt = prompt
        self.mode = mode
        self.enabled = enabled
    }

    private enum CodingKeys: String, CodingKey {
        case id, name, shortcut, prompt, mode, enabled
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = (try? c.decodeIfPresent(UUID.self, forKey: .id)) ?? UUID()
        name = ((try? c.decodeIfPresent(String.self, forKey: .name)) ?? "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        shortcut = (try? c.decodeIfPresent(String.self, forKey: .shortcut)) ?? ""
        prompt = (try? c.decodeIfPresent(String.self, forKey: .prompt)) ?? ""
        mode = (try? c.decodeIfPresent(ResultMode.self, forKey: .mode)) ?? .replace
        enabled = (try? c.decodeIfPresent(Bool.self, forKey: .enabled)) ?? true
    }
}

extension Action {
    /// The four actions of a fresh install, in order, with new ids. Spec 01 §1.5 (verbatim).
    static func defaults() -> [Action] {
        [
            Action(
                name: "Fix grammar",
                shortcut: "Control+Alt+Shift+G",
                prompt: "Fix spelling, grammar and punctuation in the following text. Do not change the style or language. Return only the corrected text. Text: %text%"
            ),
            Action(
                name: "Simplify",
                shortcut: "Control+Alt+Shift+S",
                prompt: "Rewrite the following text in plain, simple language. Keep the meaning and the original language. Return only the rewritten text. Text: %text%"
            ),
            Action(
                name: "Translate to English",
                shortcut: "Control+Alt+Shift+E",
                prompt: "Translate the following text to English language and return only the translation. Text to translate: %text%"
            ),
            Action(
                name: "Translate to Ukrainian",
                shortcut: "Control+Alt+Shift+U",
                prompt: "Translate the following text to Ukrainian language and return only the translation. Text to translate: %text%"
            ),
        ]
    }

    /// `newAction()`: the template for "+" in Settings › Actions (not saved until the list is saved).
    static func newAction() -> Action {
        Action(
            name: "New action",
            shortcut: "",
            prompt: "Describe what to do with the selected text. Text: %text%",
            mode: .replace,
            enabled: true
        )
    }
}
