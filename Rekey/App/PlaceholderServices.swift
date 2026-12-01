import Foundation
import os

// Stand-ins for parts that don't exist yet, plus small in-memory services that unit tests use as fakes.
// They have no side effects outside the process (no files, Keychain, pasteboard, hotkeys or permission
// prompts). Delete each one once nothing uses it.

private let log = Logger.rekey("placeholder")

/// Keeps settings in memory only; `load()` starts from the given settings. Used by tests.
@MainActor
final class InMemorySettingsStore: SettingsStoring {
    private(set) var settings: AppSettings
    private let observers = ObserverList<AppSettings>()

    init(settings: AppSettings = .defaults()) {
        self.settings = settings
    }

    func load() -> SettingsLoadOutcome { .createdDefaults }

    func save(_ settings: AppSettings) throws {
        self.settings = settings
        observers.notify(settings)
    }

    func update(_ change: (inout AppSettings) -> Void) throws {
        var copy = settings
        change(&copy)
        try save(copy)
    }

    func observe(_ handler: @escaping @MainActor (AppSettings) -> Void) -> ObservationToken {
        observers.add(handler)
    }

    func importFromElectron() throws -> Bool { false }
}

/// Keeps API keys in memory only. Used by tests.
@MainActor
final class InMemorySecretsStore: SecretsStoring {
    private var keys: [ProviderID: String] = [:]

    init() {}

    func apiKey(for provider: ProviderID) throws(SecretsError) -> String? { keys[provider] }

    func setAPIKey(_ key: String, for provider: ProviderID) throws(SecretsError) {
        let trimmed = key.trimmingCharacters(in: .whitespacesAndNewlines)
        keys[provider] = trimmed.isEmpty ? nil : trimmed
    }

    func deleteAPIKey(for provider: ProviderID) throws(SecretsError) { keys[provider] = nil }

    func hint(for provider: ProviderID) -> KeyHint { KeyHint(key: keys[provider]) }
}

/// TODO(Stage 4): replace with the real translation window (spec 02 §6.3, spec 03).
///
/// Until then the translator hotkey shows the grabbed selection in the result window, so the grab can be
/// checked by hand; with no selection (or from the menu) it only logs.
@MainActor
final class PlaceholderTranslationWindow: TranslationWindowOpening {
    private let resultWindow: any ResultPresenting

    init(resultWindow: any ResultPresenting) {
        self.resultWindow = resultWindow
    }

    var isKeyWindow: Bool { false }

    func open(text: String?) {
        guard let text else {
            log.info("Translation window is not implemented yet (stage 4)")
            return
        }
        resultWindow.show(title: "Translate", text: text)
    }
}
