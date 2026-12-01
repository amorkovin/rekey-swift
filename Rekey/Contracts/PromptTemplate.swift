import Foundation

/// Placeholder substitution for prompts. Spec 01 §1.5, §1.6, §6 item 6.
///
/// Replacement is literal and single-pass: text inserted for one placeholder is never scanned for
/// another (unlike Electron, where a selection containing `%lang%` got replaced too).
enum PromptTemplate {
    static let textPlaceholder = "%text%"
    static let languagePlaceholder = "%lang%"

    /// Action prompt: every `%text%` → `text`.
    static func fill(_ prompt: String, text: String) -> String {
        substitute(prompt, [textPlaceholder: text])
    }

    /// Translator prompt: every `%text%` → `text`, every `%lang%` → `language`, in one pass.
    static func fill(_ prompt: String, text: String, language: String) -> String {
        substitute(prompt, [textPlaceholder: text, languagePlaceholder: language])
    }

    /// Language detection prompt for the translation window (verbatim, first 400 characters). Spec 01 §1.6.
    static func detectLanguage(of text: String) -> String {
        "Name the language of the text below in English, one or two words, nothing else.\n\nText: "
            + String(text.prefix(400))
    }

    private static func substitute(_ template: String, _ values: [String: String]) -> String {
        var result = ""
        var rest = template[...]
        while !rest.isEmpty {
            let next = values.keys
                .compactMap { key in rest.range(of: key).map { (key, $0) } }
                .min { $0.1.lowerBound < $1.1.lowerBound }
            guard let (key, range) = next else { break }
            result += rest[..<range.lowerBound]
            result += values[key]!
            rest = rest[range.upperBound...]
        }
        result += rest
        return result
    }
}
