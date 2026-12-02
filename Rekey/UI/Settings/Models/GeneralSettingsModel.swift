import Foundation
import os

/// Settings › General: provider, API key with its check, model, behavior switches, launch at login and
/// Accessibility. Spec 03 §3.1.
@MainActor
final class GeneralSettingsModel: ObservableObject {
    @Published private(set) var provider: ProviderID
    @Published private(set) var hint: KeyHint = .none
    /// What the user typed into the key field ("" = keep the saved key).
    @Published var newKey = ""
    @Published private(set) var keyState: KeyCheckState = .notSet
    /// The Model field's text: the provider's model (its default when none is stored).
    @Published var modelText = ""
    @Published private(set) var modelSuggestions: [String] = []
    @Published private(set) var showIndicator = true
    @Published private(set) var restoreClipboard = true
    @Published private(set) var playSound = false
    @Published private(set) var launchAtLogin: LaunchAtLoginStatus = .disabled
    @Published private(set) var accessibilityTrusted = false

    private let services: SettingsServices
    private let log = Logger.rekey("settings-window")
    /// Real model lists from successful key checks (`modelCache` in main).
    private var modelCache: [ProviderID: [String]] = [:]
    /// Increments with every check; a reply for an older check (or another provider) is dropped.
    private var checkGeneration = 0
    private var checkTask: Task<Void, Never>?

    init(services: SettingsServices) {
        self.services = services
        provider = services.settings.settings.general.provider
    }

    // MARK: Loading

    /// Reads everything from the services (window opened) and starts a key check when a key is saved.
    func reload() {
        provider = services.settings.settings.general.provider
        newKey = ""
        syncFromSettings(services.settings.settings)
        refreshSystemState()
        checkKey()
    }

    /// Applies a settings change (ours or from the menu / onboarding). When the active provider changed, the
    /// typed key is dropped and the new provider's key is checked.
    func syncFromSettings(_ settings: AppSettings) {
        let general = settings.general
        let providerChanged = provider != general.provider
        if providerChanged {
            provider = general.provider
            newKey = ""
        }
        let newHint = services.secrets.hint(for: provider)
        if hint != newHint { hint = newHint }
        let model = general.model(for: provider)
        if modelText != model { modelText = model }
        updateSuggestions()
        if showIndicator != general.showIndicator { showIndicator = general.showIndicator }
        if restoreClipboard != general.restoreClipboard { restoreClipboard = general.restoreClipboard }
        if playSound != general.playSound { playSound = general.playSound }
        if providerChanged { checkKey() }
    }

    /// Accessibility and the login item can change outside Rekey: re-read on tab show and window focus.
    func refreshSystemState() {
        let trusted = services.permissions.isAccessibilityTrusted
        if accessibilityTrusted != trusted { accessibilityTrusted = trusted }
        let login = services.launchAtLogin.status
        if launchAtLogin != login { launchAtLogin = login }
    }

    // MARK: Provider, key, model

    /// `settings:set-provider`: makes it the active provider and re-renders key, status, model and links.
    func selectProvider(_ newProvider: ProviderID) {
        guard newProvider != provider else { return }
        // A typed key and a typed model belong to the provider they were typed for. In the Electron UI the
        // blur happened before the change; the AppKit popup doesn't take focus, so commit them here.
        commitKey()
        commitPendingModel()
        services.update { $0.general.provider = newProvider }
        syncFromSettings(services.settings.settings) // switches the provider and starts its key check
    }

    /// Return or focus loss in the key field: saves a non-empty key first, then checks it. Empty does
    /// nothing (there is no way to delete a key from the UI).
    func commitKey() {
        let key = newKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty else { return }
        newKey = ""
        do {
            try services.secrets.setAPIKey(key, for: provider)
        } catch {
            log.error("Couldn't save the \(self.provider.rawValue, privacy: .public) API key: \(String(describing: error), privacy: .public)")
            keyState = .saveFailed
            return
        }
        checkKey()
    }

    /// `settings:check-key`: a models-list request with the saved key. Late replies for a provider that is
    /// no longer selected are discarded.
    func checkKey() {
        checkTask?.cancel()
        checkGeneration += 1
        let generation = checkGeneration
        let provider = provider
        hint = services.secrets.hint(for: provider)
        guard let key = (try? services.secrets.apiKey(for: provider)) ?? nil, !key.isEmpty else {
            modelCache[provider] = nil
            keyState = .notSet
            updateSuggestions()
            return
        }
        keyState = .checking
        let llm = services.llm
        checkTask = Task { [weak self] in
            let outcome: Result<[String], LLMError>
            do throws(LLMError) {
                outcome = .success(try await llm.listModels(provider: provider, apiKey: key))
            } catch {
                outcome = .failure(error)
            }
            self?.finishCheck(outcome, provider: provider, generation: generation)
        }
    }

    /// Waits for the running key check (tests).
    func waitForKeyCheck() async {
        await checkTask?.value
    }

    private func finishCheck(_ outcome: Result<[String], LLMError>, provider: ProviderID, generation: Int) {
        guard generation == checkGeneration, provider == self.provider else { return }
        switch outcome {
        case .success(let models):
            modelCache[provider] = models
            keyState = .connected
            updateSuggestions()
        case .failure(.canceled):
            return
        case .failure(let error):
            keyState = KeyCheckState.from(error, provider: provider)
        }
    }

    /// The provider's real list after a successful check, else its fallback list.
    private func updateSuggestions() {
        let cached = modelCache[provider] ?? []
        let suggestions = cached.isEmpty ? provider.info.fallbackModels : cached
        if modelSuggestions != suggestions { modelSuggestions = suggestions }
    }

    /// `settings:set-model`: any id is allowed; empty goes back to the provider's default.
    func commitModel(_ text: String? = nil) {
        let value = (text ?? modelText).trimmingCharacters(in: .whitespacesAndNewlines)
        let provider = provider
        let stored = (services.settings.settings.general.models[provider.rawValue] ?? "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        if stored != value {
            services.update { $0.general.setModel(value, for: provider) }
        }
        modelText = services.settings.settings.general.model(for: provider)
    }

    /// Commits the Model field when its text differs from the provider's model (an edit not yet committed by
    /// Return or focus loss). An untouched field writes nothing, so a default model stays implicit.
    func commitPendingModel() {
        if modelText != currentModel { commitModel() }
    }

    var currentModel: String { services.settings.settings.general.model(for: provider) }

    /// `#modelHint`.
    var modelHint: String {
        let info = provider.info
        return currentModel == info.defaultModel
            ? "Default model for \(info.name). Type another model id to use it."
            : "Default for \(info.name): \(info.defaultModel). Clear the field to go back to it."
    }

    /// `Get an API key from OpenAI` / `… from Anthropic`.
    var keyLinkTitle: String { "Get an API key from \(provider.shortName)" }

    // MARK: Behavior

    func setShowIndicator(_ value: Bool) {
        showIndicator = value
        services.update { $0.general.showIndicator = value }
    }

    func setRestoreClipboard(_ value: Bool) {
        restoreClipboard = value
        services.update { $0.general.restoreClipboard = value }
    }

    func setPlaySound(_ value: Bool) {
        playSound = value
        services.update { $0.general.playSound = value }
    }

    /// `settings:set-open-at-login`: the switch shows the state the system reports afterwards.
    func setLaunchAtLogin(_ value: Bool) {
        launchAtLogin = services.launchAtLogin.setEnabled(value)
    }

    func openLoginItemsSettings() {
        services.launchAtLogin.openSystemSettingsLoginItems()
    }

    // MARK: Accessibility

    /// `settings:open-accessibility`: the system prompt adds Rekey to the list, then the pane opens.
    func openAccessibility() {
        services.permissions.requestAccessibility()
        services.permissions.openAccessibilitySettings()
        refreshSystemState()
    }
}
