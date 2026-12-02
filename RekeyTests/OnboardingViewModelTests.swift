import Foundation
import Testing

/// `OnboardingViewModel` with in-memory settings/secrets and fake LLM, permissions and links.
@MainActor
struct OnboardingViewModelTests {
    // MARK: Navigation

    @Test func startsOnTheWelcomeStepAndWalksForwardAndBack() async {
        let h = Harness()
        #expect(h.model.step == 1)
        #expect(h.model.primaryTitle == "Get started")
        await h.model.advance()
        #expect(h.model.step == 2)
        #expect(h.model.primaryTitle == "Continue")
        h.model.back()
        #expect(h.model.step == 1)
        h.model.back() // no step before the first
        #expect(h.model.step == 1)
    }

    @Test func stepThreeIsFinish() async {
        let h = Harness()
        h.model.newKey = "sk-key"
        await h.model.advance()
        await h.model.advance()
        #expect(h.model.step == 3)
        #expect(h.model.primaryTitle == "Finish")
        h.model.back()
        #expect(h.model.step == 2)
    }

    // MARK: Continue rules

    @Test func continueIsDisabledWithoutTypedOrSavedKey() async {
        let h = Harness()
        await h.model.advance()
        #expect(!h.model.canAdvance)
        await h.model.continueFromKeyStep()
        #expect(h.model.step == 2)
        h.model.newKey = "   "
        #expect(!h.model.canAdvance)
        h.model.newKey = "sk-typed"
        #expect(h.model.canAdvance)
    }

    @Test func continueIsEnabledWithASavedKeyAndAnEmptyField() async throws {
        let h = Harness()
        try h.secrets.setAPIKey("sk-saved-1234", for: .openai)
        let model = h.makeModel()
        #expect(model.status == .saved)
        await model.advance()
        #expect(model.canAdvance)
        await model.continueFromKeyStep()
        #expect(model.step == 3)
        #expect(h.llm.checked.isEmpty) // nothing typed, nothing checked
    }

    // MARK: Key check

    @Test func acceptedKeyIsCheckedAndSaved() async throws {
        let h = Harness()
        await h.model.advance()
        h.model.newKey = "  sk-good  "
        await h.model.continueFromKeyStep()
        #expect(h.llm.checked == [.init(provider: .openai, key: "sk-good")])
        #expect(try h.secrets.apiKey(for: .openai) == "sk-good")
        #expect(h.model.status == .keySaved)
        #expect(h.model.hint == KeyHint(hasKey: true, last4: "good"))
        #expect(h.model.newKey == "")
        #expect(h.model.step == 3)
    }

    @Test func rejectedKeyStaysAndIsNotSaved() async throws {
        let h = Harness()
        h.llm.result = .failure(.api(provider: .openai, status: 401, apiCode: nil, message: "401 nope"))
        await h.model.advance()
        h.model.newKey = "sk-bad"
        await h.model.continueFromKeyStep()
        #expect(h.model.step == 2)
        #expect(h.model.status == .error("OpenAI rejected this key. Check that it was copied whole."))
        #expect(try h.secrets.apiKey(for: .openai) == nil)
        #expect(h.model.newKey == "sk-bad")
        #expect(!h.model.isChecking)
    }

    @Test func rejectedKeyMessageUsesTheShortProviderName() async {
        let h = Harness(provider: .anthropic)
        h.llm.result = .failure(.api(provider: .anthropic, status: 401, apiCode: nil, message: "401"))
        await h.model.advance()
        h.model.newKey = "sk-ant-bad"
        await h.model.continueFromKeyStep()
        #expect(h.model.status == .error("Anthropic rejected this key. Check that it was copied whole."))
    }

    @Test func offlineStillSavesTheKey() async throws {
        let h = Harness()
        h.llm.result = .failure(.network(provider: .openai, message: "offline"))
        await h.model.advance()
        h.model.newKey = "sk-offline"
        await h.model.continueFromKeyStep()
        #expect(try h.secrets.apiKey(for: .openai) == "sk-offline")
        #expect(h.model.status == .keySaved)
        #expect(h.model.step == 3)
    }

    @Test func providerOutageStillSavesTheKey() async throws {
        let h = Harness()
        h.llm.result = .failure(.api(provider: .openai, status: 503, apiCode: nil, message: "503"))
        await h.model.advance()
        h.model.newKey = "sk-down"
        await h.model.continueFromKeyStep()
        #expect(try h.secrets.apiKey(for: .openai) == "sk-down")
        #expect(h.model.step == 3)
    }

    @Test func typingClearsTheStatus() async {
        let h = Harness()
        h.llm.result = .failure(.api(provider: .openai, status: 401, apiCode: nil, message: "401"))
        await h.model.advance()
        h.model.newKey = "sk-bad"
        await h.model.continueFromKeyStep()
        h.model.newKey = "sk-bad2"
        #expect(h.model.status == .none)
    }

    // MARK: Provider

    @Test func changingTheProviderMakesItActiveAndReloadsTheKeyState() async throws {
        let h = Harness()
        try h.secrets.setAPIKey("sk-ant-wxyz", for: .anthropic)
        await h.model.advance()
        h.model.newKey = "half-typed"
        h.model.selectProvider(.anthropic)
        #expect(h.settings.settings.general.provider == .anthropic)
        #expect(h.model.provider == .anthropic)
        #expect(h.model.hint == KeyHint(hasKey: true, last4: "wxyz"))
        #expect(h.model.status == .saved)
        #expect(h.model.newKey == "")
        #expect(h.model.keyPlaceholder == "sk-ant-…")
        #expect(h.model.keyURL == ProviderID.anthropic.info.keyURL)

        h.model.selectProvider(.google)
        #expect(h.settings.settings.general.provider == .google)
        #expect(h.model.hint == .none)
        #expect(h.model.status == .none)
        #expect(!h.model.canAdvance)
    }

    @Test func openKeyPageOpensTheProviderURL() {
        let h = Harness()
        h.model.selectProvider(.deepseek)
        h.model.openKeyPage()
        #expect(h.opened == [ProviderID.deepseek.info.keyURL])
    }

    // MARK: Accessibility and Finish

    @Test func openButtonPromptsAndOpensSystemSettings() {
        let h = Harness()
        h.model.openAccessibilitySettings()
        #expect(h.permissions.events == ["request", "open"])
    }

    @Test func accessibilityPollingStopsOnceAllowed() async {
        let h = Harness()
        h.permissions.trusted = false
        var sleeps = 0
        let model = h.makeModel(sleep: { _ in
            sleeps += 1
            if sleeps == 3 { h.permissions.trusted = true }
        })
        await model.pollAccessibility()
        #expect(model.accessibilityAllowed)
        #expect(sleeps == 3) // stopped as soon as access was allowed
    }

    @Test func finishSetsOnboardingDoneEvenWithoutAccessibilityOrKey() {
        let h = Harness()
        h.permissions.trusted = false
        #expect(!h.settings.settings.onboardingDone)
        h.model.finish()
        #expect(h.settings.settings.onboardingDone)
        #expect(h.finishCount == 1)
    }

    // MARK: Closing early

    @Test func closingWithASavedKeyIsDoneWithoutOneItIsNot() throws {
        let without = Harness()
        without.model.windowClosedEarly()
        #expect(!without.settings.settings.onboardingDone)

        let with = Harness()
        try with.secrets.setAPIKey("sk-saved-1234", for: .openai)
        with.model.windowClosedEarly()
        #expect(with.settings.settings.onboardingDone)
        #expect(with.finishCount == 0)
    }

    @Test func closingDuringTheKeyCheckIsDoneOnceTheKeyIsSaved() async throws {
        let h = Harness()
        let release = h.llm.holdChecks()
        await h.model.advance()
        h.model.newKey = "sk-good"
        let check = Task { await h.model.continueFromKeyStep() }
        while !h.model.isChecking { await Task.yield() }
        h.model.windowClosedEarly()
        #expect(!h.settings.settings.onboardingDone) // no key yet
        release()
        await check.value
        #expect(try h.secrets.apiKey(for: .openai) == "sk-good")
        #expect(h.settings.settings.onboardingDone)
    }

    @Test func closingDuringARejectedKeyCheckIsNotDone() async throws {
        let h = Harness()
        h.llm.result = .failure(.api(provider: .openai, status: 401, apiCode: nil, message: "401"))
        let release = h.llm.holdChecks()
        await h.model.advance()
        h.model.newKey = "sk-bad"
        let check = Task { await h.model.continueFromKeyStep() }
        while !h.model.isChecking { await Task.yield() }
        h.model.windowClosedEarly()
        release()
        await check.value
        #expect(try h.secrets.apiKey(for: .openai) == nil)
        #expect(!h.settings.settings.onboardingDone)
    }

    // MARK: Step 1 example

    @Test func exampleIsTheFirstEnabledActionWithAShortcut() throws {
        var settings = AppSettings.defaults()
        settings.actions = [
            Action(name: "No shortcut", shortcut: "", prompt: "%text%"),
            Action(name: "Disabled", shortcut: "Control+Alt+Shift+D", prompt: "%text%", enabled: false),
            Action(name: "Shout", shortcut: "Control+Alt+Shift+G", prompt: "%text%"),
            Action(name: "Later", shortcut: "Control+Alt+Shift+L", prompt: "%text%"),
        ]
        let h = Harness(settings: settings)
        let model = h.model
        #expect(model.exampleActionName == "Shout")
        #expect(model.exampleShortcut == ["⌃", "⌥", "⇧", "G"])
    }

    @Test func noActionWithAShortcutFallsBack() {
        var settings = AppSettings.defaults()
        settings.actions = [
            Action(name: "No shortcut", shortcut: "", prompt: "%text%"),
            Action(name: "Disabled", shortcut: "Control+Alt+Shift+D", prompt: "%text%", enabled: false),
        ]
        let h = Harness(settings: settings)
        let model = h.model
        #expect(model.exampleActionName == nil)
        #expect(model.exampleShortcut == nil)
        settings.actions = []
        #expect(Harness(settings: settings).model.exampleShortcut == nil)
    }
}

// MARK: - Harness and fakes

@MainActor
private final class Harness {
    let settings: InMemorySettingsStore
    let secrets = InMemorySecretsStore()
    let llm = FakeLLM()
    let permissions = FakePermissions()
    private(set) var opened: [URL] = []
    private(set) var finishCount = 0
    private(set) var modelStorage: OnboardingViewModel?
    var model: OnboardingViewModel { modelStorage! }

    init(provider: ProviderID = .openai, settings: AppSettings? = nil) {
        var initial = settings ?? .defaults()
        initial.general.provider = provider
        self.settings = InMemorySettingsStore(settings: initial)
        self.modelStorage = makeModel()
    }

    func makeModel(sleep: @escaping @MainActor (Duration) async -> Void = { _ in }) -> OnboardingViewModel {
        OnboardingViewModel(
            settings: settings, secrets: secrets, llm: llm, permissions: permissions,
            openURL: { [unowned self] in opened.append($0) },
            sleep: sleep,
            onFinish: { [unowned self] in finishCount += 1 }
        )
    }
}

private final class FakeLLM: LLMClient, @unchecked Sendable {
    struct Check: Equatable {
        var provider: ProviderID
        var key: String
    }

    private let lock = NSLock()
    private var _checked: [Check] = []
    private var _result: Result<[String], LLMError> = .success(["model"])

    private var _gate: AsyncStream<Void>?

    var checked: [Check] { lock.withLock { _checked } }
    var result: Result<[String], LLMError> {
        get { lock.withLock { _result } }
        set { lock.withLock { _result = newValue } }
    }

    /// Makes `listModels` wait until the returned function is called.
    func holdChecks() -> () -> Void {
        let (stream, continuation) = AsyncStream<Void>.makeStream()
        lock.withLock { _gate = stream }
        return { continuation.finish() }
    }

    func complete(prompt: String, provider: ProviderID, model: String, apiKey: String) async throws(LLMError) -> String { "" }

    func listModels(provider: ProviderID, apiKey: String) async throws(LLMError) -> [String] {
        lock.withLock { _checked.append(Check(provider: provider, key: apiKey)) }
        if let gate = lock.withLock({ _gate }) {
            for await _ in gate {}
        }
        return try result.get()
    }
}

@MainActor
private final class FakePermissions: PermissionsChecking {
    var trusted = true
    private(set) var events: [String] = []

    var isAccessibilityTrusted: Bool { trusted }

    func requestAccessibility() -> Bool {
        events.append("request")
        return trusted
    }

    func openAccessibilitySettings() { events.append("open") }
}
