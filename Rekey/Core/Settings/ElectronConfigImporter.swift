import Foundation
import os

/// Reads the Electron app's `config.json` (read-only, never written) and maps it to `AppSettings`.
/// Handles the old shape (`general.model`, `promptsSettings`, no `provider`/`models`) and the
/// v1.1.0 shape. Spec 01 §1.3, §1.5–§1.8.
enum ElectronConfigImporter {
    private static let log = Logger.rekey("settings-import")

    /// `~/Library/Application Support/hotkey-translator-electron/config.json`.
    static var defaultConfigURL: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("hotkey-translator-electron", isDirectory: true)
            .appendingPathComponent("config.json")
    }

    /// Parses the config at `url`. Returns nil when the file is missing, unreadable or not a JSON object.
    static func read(from url: URL) -> AppSettings? {
        guard FileManager.default.fileExists(atPath: url.path) else { return nil }
        let data: Data
        do { data = try Data(contentsOf: url) } catch {
            log.error("Can't read the Electron config: \(error.localizedDescription, privacy: .public)")
            return nil
        }
        return parse(data)
    }

    static func parse(_ data: Data) -> AppSettings? {
        guard let root = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else {
            log.error("The Electron config is not a JSON object")
            return nil
        }

        // general (§1.3)
        var generalDict = root["general"] as? [String: Any] ?? [:]
        if !(generalDict["models"] is [String: Any]) {
            let legacy = (generalDict["model"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            generalDict["models"] = legacy.isEmpty ? [:] : [ProviderID.openai.rawValue: legacy]
        }
        var general = decode(GeneralSettings.self, from: generalDict) ?? GeneralSettings()
        general.models = general.models.mapValues { $0.trimmingCharacters(in: .whitespacesAndNewlines) }

        // actions (§1.5)
        var actions: [Action]
        if let list = root["actions"] as? [Any] {
            actions = list.map { decode(Action.self, from: $0) ?? Action(name: "", prompt: "") }
        } else if let legacy = root["promptsSettings"] as? [Any], !legacy.isEmpty {
            actions = legacy.enumerated().map { index, item in
                var action = decode(Action.self, from: item) ?? Action(name: "", prompt: "")
                action.name = nameFromPrompt(action.prompt, index: index)
                return action
            }
        } else {
            actions = Action.defaults()
        }
        actions = SettingsNormalizer.normalizeActions(actions)

        // translator (§1.6)
        let translator = parseTranslator(root["preferencesTextareaTranslator"])

        // onboarding (§1.7): undefined + any key blob means done.
        let onboardingDone: Bool
        if let done = root["onboardingDone"] as? Bool {
            onboardingDone = done
        } else {
            onboardingDone = hasAnyKeyBlob(root)
        }

        return AppSettings(
            general: general,
            actions: actions,
            translator: translator,
            paused: (root["paused"] as? Bool) == true,
            onboardingDone: onboardingDone
        )
    }

    /// `nameFromPrompt`: "Translate to <Lang>" when the prompt looks like a translation, else "Action N".
    static func nameFromPrompt(_ prompt: String, index: Int) -> String {
        let pattern = #"translate\b.*?\bto\s+([A-Za-z]+)"#
        if let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]),
           let match = regex.firstMatch(in: prompt, range: NSRange(prompt.startIndex..., in: prompt)),
           let range = Range(match.range(at: 1), in: prompt) {
            let lang = String(prompt[range])
            return "Translate to " + lang.prefix(1).uppercased() + lang.dropFirst()
        }
        return "Action \(index + 1)"
    }

    private static func parseTranslator(_ value: Any?) -> TranslatorSettings {
        guard let dict = value as? [String: Any] else { return TranslatorSettings() }
        let defaults = TranslatorSettings()
        let shortcut = dict["shortcut"] as? String ?? ""
        let languages = (dict["languages"] as? [Any])?.compactMap { $0 as? String } ?? []
        let prompt = dict["prompt"] as? String ?? ""
        // Nothing configured at all: full defaults. An empty shortcut alone is kept.
        if shortcut.isEmpty && languages.isEmpty && prompt.isEmpty { return defaults }
        return TranslatorSettings(
            shortcut: shortcut,
            languages: languages,
            prompt: prompt,
            selectedLanguage: dict["selectedLanguage"] as? String ?? "",
            switchPrev: dict["switchPrev"] as? String ?? defaults.switchPrev,
            switchNext: dict["switchNext"] as? String ?? defaults.switchNext
        )
    }

    private static func hasAnyKeyBlob(_ root: [String: Any]) -> Bool {
        if let legacy = root["openAiApiKey"] as? String, !legacy.isEmpty { return true }
        if let keys = root["apiKeys"] as? [String: Any], !keys.isEmpty { return true }
        if let providers = root["providerKeys"] as? [String: Any] {
            for case let slots as [String: Any] in providers.values where !slots.isEmpty { return true }
        }
        return false
    }

    private static func decode<T: Decodable>(_ type: T.Type, from object: Any) -> T? {
        guard JSONSerialization.isValidJSONObject(object),
              let data = try? JSONSerialization.data(withJSONObject: object) else { return nil }
        return try? JSONDecoder().decode(type, from: data)
    }
}

/// Normalization shared by load, save and import (`normalizeAction`).
enum SettingsNormalizer {
    /// Applies the `"Action N"` name fallback (index-based).
    static func normalizeActions(_ actions: [Action]) -> [Action] {
        actions.enumerated().map { index, action in
            var action = action
            action.name = action.name.trimmingCharacters(in: .whitespacesAndNewlines)
            if action.name.isEmpty { action.name = "Action \(index + 1)" }
            return action
        }
    }

    static func normalize(_ settings: AppSettings) -> AppSettings {
        var result = settings
        result.actions = normalizeActions(result.actions)
        return result
    }
}
