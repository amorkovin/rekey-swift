import Foundation

/// An LLM provider. Raw values are the ids stored in settings (and in the Electron `config.json`).
/// UI order is `allCases` order. Spec 01 §1.4.
enum ProviderID: String, Codable, CaseIterable, Identifiable, Sendable {
    case openai
    case anthropic
    case google
    case deepseek

    /// `DEFAULT_PROVIDER`. Unknown ids read from disk are coerced to this. Spec 01 §1.3.
    static let `default`: ProviderID = .openai

    var id: String { rawValue }

    /// Static provider metadata (verbatim from `default-values.js`).
    var info: ProviderInfo {
        switch self {
        case .openai:
            ProviderInfo(
                name: "OpenAI",
                shortName: nil,
                defaultModel: "gpt-4o-mini",
                fallbackModels: ["gpt-4o-mini", "gpt-4o", "gpt-4.1-nano", "gpt-4.1-mini", "gpt-4.1"],
                keyPlaceholder: "sk-proj-…",
                keyURL: URL(string: "https://platform.openai.com/api-keys")!
            )
        case .anthropic:
            ProviderInfo(
                name: "Anthropic (Claude)",
                shortName: "Anthropic",
                defaultModel: "claude-haiku-5-5",
                fallbackModels: ["claude-haiku-5-5", "claude-sonnet-5-5", "claude-opus-5-5"],
                keyPlaceholder: "sk-ant-…",
                keyURL: URL(string: "https://console.anthropic.com/settings/keys")!
            )
        case .google:
            ProviderInfo(
                name: "Google (Gemini)",
                shortName: "Google",
                defaultModel: "gemini-3.5-flash-lite",
                fallbackModels: ["gemini-3.5-flash-lite", "gemini-3.8-flash"],
                keyPlaceholder: "AIza…",
                keyURL: URL(string: "https://aistudio.google.com/apikey")!
            )
        case .deepseek:
            ProviderInfo(
                name: "DeepSeek",
                shortName: nil,
                defaultModel: "deepseek-flash",
                fallbackModels: ["deepseek-flash", "deepseek-v4-pro"],
                keyPlaceholder: "sk-…",
                keyURL: URL(string: "https://platform.deepseek.com/api_keys")!
            )
        }
    }

    /// Full name for pickers, e.g. "Anthropic (Claude)".
    var displayName: String { info.name }

    /// `providerName(id)`: `shortName || name`, e.g. "Anthropic". Used in error texts and the menu.
    var shortName: String { info.shortName ?? info.name }

    var defaultModel: String { info.defaultModel }
}

/// Provider metadata. Spec 01 §1.4. Model ids are data and may be placeholders; the user can type any id.
struct ProviderInfo: Equatable, Sendable {
    let name: String
    let shortName: String?
    let defaultModel: String
    /// Suggestions used when the provider's model list can't be fetched.
    let fallbackModels: [String]
    let keyPlaceholder: String
    let keyURL: URL
}
