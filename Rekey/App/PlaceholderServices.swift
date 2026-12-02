import Foundation

// Small in-memory services that unit tests use as fakes.
// They have no side effects outside the process (no files, Keychain, pasteboard, hotkeys or permission
// prompts). Delete each one once nothing uses it.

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
