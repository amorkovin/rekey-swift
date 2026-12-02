import Foundation

// Fakes for the Settings window models: no Keychain, network, hotkeys, login items or permission prompts.

@MainActor
final class SettingsFakeHotkeys: HotkeyRegistering {
    var onHotkey: (@MainActor (String) -> Void)?
    private(set) var failures: [HotkeyFailure] = []
    private(set) var isSuspended = false
    private(set) var events: [String] = []
    private(set) var bindings: [HotkeyBinding] = []
    /// Accelerators that "another app" holds.
    var takenAccelerators: Set<String> = []

    func register(_ bindings: [HotkeyBinding]) -> [HotkeyFailure] {
        self.bindings = bindings
        events.append("register")
        guard !isSuspended else { return failures }
        return apply()
    }

    func suspend() {
        isSuspended = true
        events.append("suspend")
    }

    func resume() -> [HotkeyFailure] {
        isSuspended = false
        events.append("resume")
        return apply()
    }

    private func apply() -> [HotkeyFailure] {
        failures = bindings
            .filter { takenAccelerators.contains($0.accelerator) }
            .map { HotkeyFailure(id: $0.id, name: $0.name, shortcut: $0.accelerator) }
        return failures
    }

    func enableEscape(_ handler: @escaping @MainActor () -> Void) -> Bool { true }
    func disableEscape() {}
    func unregisterAll() {}
}

final class SettingsFakeLLM: LLMClient, @unchecked Sendable {
    /// Per provider: the models list or the error `listModels` returns.
    nonisolated(unsafe) var modelLists: [ProviderID: Result<[String], LLMError>] = [:]
    nonisolated(unsafe) var completion: Result<String, LLMError> = .success("ANSWER")
    nonisolated(unsafe) var prompts: [String] = []
    /// When set, `listModels` waits for this before answering (to test late replies).
    nonisolated(unsafe) var listGate: (@Sendable () async -> Void)?

    func complete(prompt: String, provider: ProviderID, model: String, apiKey: String) async throws(LLMError) -> String {
        prompts.append(prompt)
        return try completion.get()
    }

    func listModels(provider: ProviderID, apiKey: String) async throws(LLMError) -> [String] {
        if let listGate { await listGate() }
        return try (modelLists[provider] ?? .success([])).get()
    }
}

@MainActor
final class SettingsFakePermissions: PermissionsChecking {
    var isAccessibilityTrusted = false
    private(set) var opened = 0

    func requestAccessibility() -> Bool { isAccessibilityTrusted }
    func openAccessibilitySettings() { opened += 1 }
}

@MainActor
final class SettingsFakeLoginItem: LaunchAtLoginManaging {
    var status: LaunchAtLoginStatus = .disabled
    /// What `setEnabled(true)` ends up as (e.g. `.requiresApproval`).
    var stateWhenEnabled: LaunchAtLoginStatus = .enabled
    private(set) var openedSettings = 0

    func setEnabled(_ enabled: Bool) -> LaunchAtLoginStatus {
        status = enabled ? stateWhenEnabled : .disabled
        return status
    }

    func openSystemSettingsLoginItems() { openedSettings += 1 }
}

/// A settings store, the services built on it, and an observer that re-registers hotkeys like `AppDelegate`.
@MainActor
final class SettingsHarness {
    let store: InMemorySettingsStore
    let secrets = InMemorySecretsStore()
    let llm = SettingsFakeLLM()
    let hotkeys = SettingsFakeHotkeys()
    let permissions = SettingsFakePermissions()
    let loginItem = SettingsFakeLoginItem()
    let services: SettingsServices
    let hotkeyStatus: HotkeyStatusModel
    private var observation: ObservationToken?

    init(settings: AppSettings = .defaults(), keys: [ProviderID: String] = [:]) {
        store = InMemorySettingsStore(settings: settings)
        for (provider, key) in keys {
            try? secrets.setAPIKey(key, for: provider)
        }
        services = SettingsServices(
            settings: store, secrets: secrets, llm: llm, hotkeys: hotkeys,
            permissions: permissions, launchAtLogin: loginItem
        )
        _ = hotkeys.register(AppDelegate.hotkeyBindings(for: settings))
        hotkeyStatus = HotkeyStatusModel(hotkeys: hotkeys)
        observation = store.observe { [hotkeys] settings in
            _ = hotkeys.register(AppDelegate.hotkeyBindings(for: settings))
        }
    }
}

/// A sleep that only returns when the test opens the gate (for `Debouncer`).
@MainActor
final class ManualSleeper {
    private var waiting: [CheckedContinuation<Void, Never>] = []
    private(set) var sleeps = 0

    func sleep(_ duration: Duration) async throws {
        sleeps += 1
        await withCheckedContinuation { waiting.append($0) }
        try Task.checkCancellation()
    }

    /// Lets every pending sleep return.
    func wake() async {
        for _ in 0..<5 { await Task.yield() } // let freshly scheduled tasks start sleeping
        let pending = waiting
        waiting = []
        pending.forEach { $0.resume() }
        for _ in 0..<5 { await Task.yield() }
    }
}
