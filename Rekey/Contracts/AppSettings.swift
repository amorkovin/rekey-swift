import Foundation

/// Everything Rekey persists except API keys (Keychain) and launch-at-login (`SMAppService`).
/// Stored as JSON in `~/Library/Application Support/Rekey/` by the settings store. Spec 01 §1.2, §1.8.
///
/// Decoding is lenient: missing or invalid fields fall back to the defaults below, so older or
/// hand-edited files load. This is the app's own schema, not the Electron `config.json` shape
/// (the Electron importer maps that one; spec 01 §1.8).
struct AppSettings: Codable, Equatable, Sendable {
    /// Bump when the stored shape changes in a way that needs a migration.
    static let currentSchemaVersion = 1

    var schemaVersion: Int
    var general: GeneralSettings
    var actions: [Action]
    var translator: TranslatorSettings
    /// Tray "Pause Rekey": no global shortcuts are registered while true. Spec 01 §1.2.
    var paused: Bool
    /// Onboarding finished (or skipped because a key existed). Spec 01 §1.7.
    var onboardingDone: Bool

    init(
        schemaVersion: Int = AppSettings.currentSchemaVersion,
        general: GeneralSettings = GeneralSettings(),
        actions: [Action] = Action.defaults(),
        translator: TranslatorSettings = TranslatorSettings(),
        paused: Bool = false,
        onboardingDone: Bool = false
    ) {
        self.schemaVersion = schemaVersion
        self.general = general
        self.actions = actions
        self.translator = translator
        self.paused = paused
        self.onboardingDone = onboardingDone
    }

    /// Fresh-install settings (new action ids on every call).
    static func defaults() -> AppSettings { AppSettings() }

    private enum CodingKeys: String, CodingKey {
        case schemaVersion, general, actions, translator, paused, onboardingDone
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        schemaVersion = (try? c.decodeIfPresent(Int.self, forKey: .schemaVersion)) ?? AppSettings.currentSchemaVersion
        general = (try? c.decodeIfPresent(GeneralSettings.self, forKey: .general)) ?? GeneralSettings()
        actions = (try? c.decodeIfPresent([Action].self, forKey: .actions)) ?? Action.defaults()
        translator = (try? c.decodeIfPresent(TranslatorSettings.self, forKey: .translator)) ?? TranslatorSettings()
        paused = (try? c.decodeIfPresent(Bool.self, forKey: .paused)) ?? false
        onboardingDone = (try? c.decodeIfPresent(Bool.self, forKey: .onboardingDone)) ?? false
    }
}

/// `general` block. Spec 01 §1.3. (The legacy `general.model` field is read only by the Electron importer.)
struct GeneralSettings: Codable, Equatable, Sendable {
    /// Active provider, used by actions, "Try on sample text" and the translation window.
    var provider: ProviderID
    /// Provider id (raw value) → model id. Missing or blank = that provider's default model.
    /// Keyed by `String` so unknown providers in the file don't break decoding.
    var models: [String: String]
    /// Show the progress pill next to the cursor.
    var showIndicator: Bool
    /// Restore the clipboard after a replace.
    var restoreClipboard: Bool
    /// Play the Glass sound on success.
    var playSound: Bool

    init(
        provider: ProviderID = .default,
        models: [String: String] = [:],
        showIndicator: Bool = true,
        restoreClipboard: Bool = true,
        playSound: Bool = false
    ) {
        self.provider = provider
        self.models = models
        self.showIndicator = showIndicator
        self.restoreClipboard = restoreClipboard
        self.playSound = playSound
    }

    /// `modelFor(provider)`: the trimmed stored model, or the provider's default.
    func model(for provider: ProviderID) -> String {
        let stored = (models[provider.rawValue] ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        return stored.isEmpty ? provider.defaultModel : stored
    }

    /// The model of the active provider.
    var activeModel: String { model(for: provider) }

    /// `setModel(provider, model)`: stores the trimmed id; blank resets to the default.
    mutating func setModel(_ model: String, for provider: ProviderID) {
        models[provider.rawValue] = model.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private enum CodingKeys: String, CodingKey {
        case provider, models, showIndicator, restoreClipboard, playSound
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let rawProvider = (try? c.decodeIfPresent(String.self, forKey: .provider)) ?? ""
        provider = ProviderID(rawValue: rawProvider) ?? .default
        models = (try? c.decodeIfPresent([String: String].self, forKey: .models)) ?? [:]
        showIndicator = (try? c.decodeIfPresent(Bool.self, forKey: .showIndicator)) ?? true
        restoreClipboard = (try? c.decodeIfPresent(Bool.self, forKey: .restoreClipboard)) ?? true
        playSound = (try? c.decodeIfPresent(Bool.self, forKey: .playSound)) ?? false
    }
}

/// Translation window preferences (Electron `preferencesTextareaTranslator`). Spec 01 §1.6.
struct TranslatorSettings: Codable, Equatable, Sendable {
    /// `DEFAULT_TRANSLATOR_PROMPT`, placeholders `%text%` and `%lang%`.
    static let defaultPrompt =
        "Translate the following text to %lang% language and return only the translation. Text to translate: %text%"

    /// Global shortcut that opens the translation window with the selection. Empty = none.
    var shortcut: String
    /// Target languages, in the user's order (English names, used in the prompt as is).
    var languages: [String]
    var prompt: String
    /// Last picked language; falls back to the first language when not in the list.
    var selectedLanguage: String
    /// Window-local (not global) accelerators for previous / next language.
    var switchPrev: String
    var switchNext: String

    init(
        shortcut: String = "Control+Shift+T",
        languages: [String] = ["English", "Ukrainian", "Russian"],
        prompt: String = TranslatorSettings.defaultPrompt,
        selectedLanguage: String = "English",
        switchPrev: String = "Command+Left",
        switchNext: String = "Command+Right"
    ) {
        self.shortcut = shortcut
        self.languages = languages
        self.prompt = prompt
        self.selectedLanguage = selectedLanguage
        self.switchPrev = switchPrev
        self.switchNext = switchNext
    }

    private enum CodingKeys: String, CodingKey {
        case shortcut, languages, prompt, selectedLanguage, switchPrev, switchNext
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let defaults = TranslatorSettings()
        shortcut = (try? c.decodeIfPresent(String.self, forKey: .shortcut)) ?? defaults.shortcut
        languages = (try? c.decodeIfPresent([String].self, forKey: .languages)) ?? defaults.languages
        prompt = (try? c.decodeIfPresent(String.self, forKey: .prompt)) ?? defaults.prompt
        selectedLanguage = (try? c.decodeIfPresent(String.self, forKey: .selectedLanguage)) ?? defaults.selectedLanguage
        switchPrev = (try? c.decodeIfPresent(String.self, forKey: .switchPrev)) ?? defaults.switchPrev
        switchNext = (try? c.decodeIfPresent(String.self, forKey: .switchNext)) ?? defaults.switchNext
    }

    /// The language to use: the saved one if still in the list, else the first, else nil.
    var effectiveLanguage: String? {
        languages.contains(selectedLanguage) ? selectedLanguage : languages.first
    }
}
