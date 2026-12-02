import Foundation
import Observation
import os

/// State and logic of the onboarding wizard. Spec 03 §6, spec 02 §6.5.
@MainActor
@Observable
final class OnboardingViewModel {
    enum KeyStatus: Equatable {
        case none
        /// `A key is already saved`
        case saved
        /// `Checking…`
        case checking
        case error(String)
        /// `Key saved`
        case keySaved
    }

    static let stepCount = 3

    /// 1…3.
    private(set) var step = 1
    private(set) var provider: ProviderID
    private(set) var hint: KeyHint
    private(set) var status: KeyStatus
    private(set) var accessibilityAllowed: Bool
    /// A key check is in flight.
    private(set) var isChecking = false

    /// What the user typed into the key field; "" keeps the saved key. Typing clears the status.
    var newKey = "" {
        didSet {
            guard newKey != oldValue, !isChecking else { return }
            status = newKey.isEmpty ? savedStatus : .none
        }
    }

    /// Key caps of the first enabled action with a shortcut, and its name. Nil when there is none.
    let exampleShortcut: [String]?
    let exampleActionName: String?

    @ObservationIgnored private let settings: any SettingsStoring
    @ObservationIgnored private let secrets: any SecretsStoring
    @ObservationIgnored private let llm: any LLMClient
    @ObservationIgnored private let permissions: any PermissionsChecking
    @ObservationIgnored private let openURL: (URL) -> Void
    @ObservationIgnored private let sleep: @MainActor (Duration) async -> Void
    @ObservationIgnored private let onFinish: () -> Void
    @ObservationIgnored private let log = Logger.rekey("onboarding")

    init(
        settings: any SettingsStoring,
        secrets: any SecretsStoring,
        llm: any LLMClient,
        permissions: any PermissionsChecking,
        openURL: @escaping (URL) -> Void,
        sleep: @escaping @MainActor (Duration) async -> Void = { try? await Task.sleep(for: $0) },
        onFinish: @escaping () -> Void
    ) {
        self.settings = settings
        self.secrets = secrets
        self.llm = llm
        self.permissions = permissions
        self.openURL = openURL
        self.sleep = sleep
        self.onFinish = onFinish

        let provider = settings.settings.general.provider
        let hint = secrets.hint(for: provider)
        self.provider = provider
        self.hint = hint
        self.status = hint.hasKey ? .saved : .none
        self.accessibilityAllowed = permissions.isAccessibilityTrusted

        let example = settings.settings.actions.lazy
            .filter { $0.enabled }
            .compactMap { action -> (String, [String])? in
                guard let combo = KeyCombo(accelerator: action.shortcut), !combo.displaySymbols.isEmpty else { return nil }
                return (action.name, combo.displaySymbols)
            }
            .first
        self.exampleActionName = example?.0
        self.exampleShortcut = example?.1
    }

    // MARK: Step 2

    var providers: [ProviderID] { ProviderID.allCases }

    var keyPlaceholder: String { provider.info.keyPlaceholder }
    var keyURL: URL { provider.info.keyURL }

    /// Disabled when the field is empty and no key is saved (and while a check runs).
    var canContinueFromKeyStep: Bool {
        !isChecking && (!trimmedKey.isEmpty || hint.hasKey)
    }

    /// Whether the primary button is enabled on the current step.
    var canAdvance: Bool { step == 2 ? canContinueFromKeyStep : true }

    var primaryTitle: String {
        switch step {
        case 1: "Get started"
        case 2: "Continue"
        default: "Finish"
        }
    }

    private var trimmedKey: String { newKey.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var savedStatus: KeyStatus { hint.hasKey ? .saved : .none }

    /// Makes `provider` the active provider and reloads its key state (`onboarding:set-provider`).
    func selectProvider(_ provider: ProviderID) {
        guard !isChecking, provider != self.provider else { return }
        do {
            try settings.update { $0.general.provider = provider }
        } catch {
            log.error("Could not save the provider: \(String(describing: error), privacy: .public)")
        }
        self.provider = provider
        hint = secrets.hint(for: provider)
        newKey = ""
        status = savedStatus
    }

    func openKeyPage() {
        openURL(keyURL)
    }

    // MARK: Navigation

    func back() {
        guard step > 1, !isChecking else { return }
        step -= 1
    }

    /// The primary button: `Get started` / `Continue` / `Finish`.
    func advance() async {
        switch step {
        case 1: step = 2
        case 2: await continueFromKeyStep()
        default: finish()
        }
    }

    /// Validates and saves a typed key, then moves on (`onboarding:set-key`). Only a 401 blocks; offline or a
    /// provider outage saves the key anyway. An empty field with a saved key just advances.
    func continueFromKeyStep() async {
        guard step == 2, canContinueFromKeyStep else { return }
        let key = trimmedKey
        guard !key.isEmpty else {
            step = 3
            return
        }

        let provider = provider
        isChecking = true
        status = .checking
        defer { isChecking = false }

        do {
            _ = try await llm.listModels(provider: provider, apiKey: key)
        } catch where error.status == 401 {
            status = .error("\(provider.shortName) rejected this key. Check that it was copied whole.")
            return
        } catch {
            log.info("Key check for \(provider.rawValue, privacy: .public) failed (\(error.shortText, privacy: .public)); saving the key anyway")
        }

        do {
            try secrets.setAPIKey(key, for: provider)
        } catch {
            log.error("Could not save the key to the Keychain: \(String(describing: error), privacy: .public)")
            status = .error("Couldn’t save the key to the Keychain.")
            return
        }
        hint = secrets.hint(for: provider)
        newKey = ""
        status = .keySaved
        step = 3
        // The window was closed while this check ran: the key is saved now, so the wizard is done (the same
        // rule as closing with a saved key).
        if isClosed { markDone() }
    }

    // MARK: Closing

    /// The window was closed before the wizard finished.
    @ObservationIgnored private var isClosed = false

    /// Closing early counts as done when the active provider already has a key; otherwise the wizard comes back
    /// on the next launch. A key check in flight decides when it ends: a saved key marks the wizard done, a
    /// rejected one doesn't.
    func windowClosedEarly() {
        isClosed = true
        guard !isChecking else { return }
        if secrets.hint(for: settings.settings.general.provider).hasKey { markDone() }
    }

    // MARK: Step 3

    func openAccessibilitySettings() {
        permissions.requestAccessibility()
        permissions.openAccessibilitySettings()
    }

    func refreshAccessibility() {
        accessibilityAllowed = permissions.isAccessibilityTrusted
    }

    /// Polls every second until access is allowed. Run from a `.task` that is alive only while step 3 is visible.
    func pollAccessibility() async {
        refreshAccessibility()
        while !accessibilityAllowed, !Task.isCancelled {
            await sleep(.seconds(1))
            if Task.isCancelled { return }
            refreshAccessibility()
        }
    }

    /// Never blocked by the permission.
    func finish() {
        markDone()
        onFinish()
    }

    private func markDone() {
        do {
            try settings.update { $0.onboardingDone = true }
        } catch {
            log.error("Could not save onboardingDone: \(String(describing: error), privacy: .public)")
        }
    }
}
