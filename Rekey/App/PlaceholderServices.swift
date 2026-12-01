import Foundation
import os

// Stand-ins so the app builds and runs before the stage 2 modules land. They have no side effects
// outside the process (no files, Keychain, pasteboard, hotkeys or permission prompts), which also
// makes them usable as fakes in unit tests. Delete each one once its real module is wired in
// `AppServices.live()` and no test uses it.

private let log = Logger.rekey("placeholder")

/// Keeps settings in memory only; `load()` starts from defaults.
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

/// Keeps API keys in memory only.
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

/// Fails every request.
struct UnavailableLLMClient: LLMClient {
    func complete(prompt: String, provider: ProviderID, model: String, apiKey: String) async throws(LLMError) -> String {
        guard !apiKey.isEmpty else { throw .noAPIKey(provider) }
        throw .network(provider: provider, message: "The LLM client is not implemented yet")
    }

    func listModels(provider: ProviderID, apiKey: String) async throws(LLMError) -> [String] {
        guard !apiKey.isEmpty else { throw .noAPIKey(provider) }
        throw .network(provider: provider, message: "The LLM client is not implemented yet")
    }
}

/// Remembers bindings but registers nothing, so nothing ever fires.
@MainActor
final class InactiveHotkeys: HotkeyRegistering {
    var onHotkey: (@MainActor (String) -> Void)?
    private(set) var failures: [HotkeyFailure] = []
    private(set) var isSuspended = false
    private(set) var bindings: [HotkeyBinding] = []

    init() {}

    func register(_ bindings: [HotkeyBinding]) -> [HotkeyFailure] {
        self.bindings = bindings
        log.debug("Hotkeys not implemented; \(bindings.count) binding(s) ignored")
        return failures
    }

    func suspend() { isSuspended = true }

    func resume() -> [HotkeyFailure] {
        isSuspended = false
        return failures
    }

    func enableEscape(_ handler: @escaping @MainActor () -> Void) -> Bool { false }

    func disableEscape() {}

    func unregisterAll() { bindings = [] }
}

/// Posts nothing.
@MainActor
final class UnavailableKeystrokes: KeystrokeSending {
    init() {}

    func send(_ command: EditCommand) async throws(KeystrokeError) {
        throw .eventCreationFailed
    }
}

/// A private pasteboard in memory; never touches `NSPasteboard.general`.
@MainActor
final class InMemoryClipboard: ClipboardManaging {
    private static let plainText = "public.utf8-plain-text"
    private(set) var changeCount = 0
    private var items: [ClipboardSnapshot.Item] = []

    init() {}

    func snapshot() -> ClipboardSnapshot { ClipboardSnapshot(items: items, changeCount: changeCount) }

    func restore(_ snapshot: ClipboardSnapshot) {
        items = snapshot.items
        changeCount += 1
    }

    func clear() -> Int {
        items = []
        changeCount += 1
        return changeCount
    }

    func readText() -> String? {
        let data = items.first?.entries.first { $0.type == Self.plainText }?.data
        let text = data.flatMap { String(data: $0, encoding: .utf8) }
        return text?.isEmpty == false ? text : nil
    }

    func writeText(_ text: String, transient: Bool) -> Int {
        items = [ClipboardSnapshot.Item(entries: [ClipboardSnapshot.Entry(type: Self.plainText, data: Data(text.utf8))])]
        changeCount += 1
        return changeCount
    }

    func waitForChange(from baseline: Int, timeout: Duration) async -> Bool {
        changeCount != baseline
    }
}

/// Reports "not trusted" and never prompts or opens System Settings.
@MainActor
final class PlaceholderPermissions: PermissionsChecking {
    init() {}

    var isAccessibilityTrusted: Bool { false }

    func requestAccessibility() -> Bool {
        log.debug("Permissions not implemented; Accessibility prompt skipped")
        return false
    }

    func openAccessibilitySettings() {}
}

/// Behaves like "Show progress next to the cursor" turned off.
@MainActor
final class DisabledIndicator: IndicatorPresenting {
    init() {}

    func show(_ state: IndicatorState, onClick: (@MainActor () -> Void)?) -> Bool { false }

    func hide() {}
}

/// Logs instead of showing a window.
@MainActor
final class PlaceholderResultWindow: ResultPresenting {
    init() {}

    func show(title: String, text: String) {
        log.debug("Result window not implemented; result of \(title, privacy: .public) dropped")
    }

    func close() {}
}

/// Never speaks.
@MainActor
final class SilentSpeech: SpeechSpeaking {
    let speakingTag: SpeechTag? = nil
    private let observers = ObserverList<SpeechTag?>()

    init() {}

    func speak(_ text: String, tag: SpeechTag) {}

    func stop() {}

    func observe(_ handler: @escaping @MainActor (SpeechTag?) -> Void) -> ObservationToken {
        observers.add(handler)
    }
}
