import Foundation
import Testing

// Unit tests of the translation window's logic (spec 03 §4): no UI, all collaborators faked.

// MARK: - Fakes

/// Answers completions from a handler, recording every call.
private final class FakeLLM: LLMClient, @unchecked Sendable {
    struct Call: Equatable {
        var prompt: String
        var provider: ProviderID
        var model: String
        var apiKey: String
    }

    typealias Handler = @Sendable (String) async -> Result<String, LLMError>

    private let lock = NSLock()
    private var recorded: [Call] = []
    private let handler: Handler

    init(handler: @escaping Handler = { _ in .success("ok") }) { self.handler = handler }

    var calls: [Call] { lock.withLock { recorded } }
    var translationCalls: [Call] { calls.filter { !$0.prompt.hasPrefix("Name the language") } }

    func complete(prompt: String, provider: ProviderID, model: String, apiKey: String) async throws(LLMError) -> String {
        lock.withLock { recorded.append(Call(prompt: prompt, provider: provider, model: model, apiKey: apiKey)) }
        return try await handler(prompt).get()
    }

    func listModels(provider: ProviderID, apiKey: String) async throws(LLMError) -> [String] { [] }
}

/// Suspends callers until `open()`.
private actor Gate {
    private var isOpen = false
    private var waiters: [CheckedContinuation<Void, Never>] = []

    func wait() async {
        if isOpen { return }
        await withCheckedContinuation { waiters.append($0) }
    }

    func open() {
        isOpen = true
        waiters.forEach { $0.resume() }
        waiters = []
    }
}

@MainActor
private final class FakeSpeech: SpeechSpeaking {
    private(set) var speakingTag: SpeechTag?
    private(set) var spoken: [(text: String, tag: SpeechTag)] = []
    private(set) var stopCount = 0
    private let observers = ObserverList<SpeechTag?>()

    func speak(_ text: String, tag: SpeechTag) {
        spoken.append((text, tag))
        speakingTag = tag
        observers.notify(tag)
    }

    func stop() {
        stopCount += 1
        speakingTag = nil
        observers.notify(nil)
    }

    func observe(_ handler: @escaping @MainActor (SpeechTag?) -> Void) -> ObservationToken {
        observers.add { handler($0) }
    }
}

@MainActor
private final class FakeClipboard: ClipboardManaging {
    private(set) var written: [String] = []
    var changeCount: Int { written.count }
    func snapshot() -> ClipboardSnapshot { ClipboardSnapshot(items: [], changeCount: changeCount) }
    func restore(_ snapshot: ClipboardSnapshot) {}
    func clear() -> Int { changeCount }
    func readText() -> String? { written.last }
    func writeText(_ text: String, transient: Bool) -> Int {
        written.append(text)
        return changeCount
    }
    func waitForChange(from baseline: Int, timeout: Duration) async -> Bool { false }
}

@MainActor
private struct Rig {
    let model: TranslationViewModel
    let llm: FakeLLM
    let settings: InMemorySettingsStore
    let secrets: InMemorySecretsStore
    let speech: FakeSpeech
    let clipboard: FakeClipboard

    init(
        translator: TranslatorSettings = TranslatorSettings(),
        general: GeneralSettings = GeneralSettings(),
        key: String? = "KEY",
        llm: FakeLLM = FakeLLM()
    ) {
        var appSettings = AppSettings.defaults()
        appSettings.translator = translator
        appSettings.general = general
        settings = InMemorySettingsStore(settings: appSettings)
        secrets = InMemorySecretsStore()
        if let key { try? secrets.setAPIKey(key, for: general.provider) }
        speech = FakeSpeech()
        clipboard = FakeClipboard()
        self.llm = llm
        model = TranslationViewModel(llm: llm, settings: settings, secrets: secrets, speech: speech, clipboard: clipboard)
    }

    /// Translates and waits for the translation and the detection to settle.
    func translate(_ text: String) async {
        model.source = text
        let task = model.translate()
        await task?.value
        await model.detectTask?.value
    }
}

private func combo(_ accelerator: String) -> KeyCombo {
    KeyCombo(accelerator: accelerator)!
}

// MARK: - Tests

@MainActor
struct TranslationViewModelTests {
    // MARK: Prompt and provider

    @Test func buildsThePromptFromTheSavedTranslatorPrompt() async {
        let translator = TranslatorSettings(prompt: "To %lang%: %text% (%lang%)", selectedLanguage: "Russian")
        let rig = Rig(translator: translator)
        await rig.translate("  Hello %lang%  ")
        // Trimmed text, every placeholder replaced once, inserted text is not scanned again.
        #expect(rig.llm.translationCalls.map(\.prompt) == ["To Russian: Hello %lang% (Russian)"])
        #expect(rig.model.output == .text("ok"))
    }

    @Test func usesTheActiveProviderItsModelAndKey() async {
        var general = GeneralSettings(provider: .anthropic)
        general.setModel("claude-x", for: .anthropic)
        let rig = Rig(general: general, key: "sk-ant-1")
        await rig.translate("Hi")
        #expect(rig.llm.translationCalls.first?.provider == .anthropic)
        #expect(rig.llm.translationCalls.first?.model == "claude-x")
        #expect(rig.llm.translationCalls.first?.apiKey == "sk-ant-1")
    }

    @Test func emptySourceOnlyFocusesTheEditor() {
        let rig = Rig()
        let before = rig.model.focusRequest
        rig.model.source = "   \n"
        #expect(rig.model.translate() == nil)
        #expect(rig.model.focusRequest == before + 1)
        #expect(rig.model.output == .empty)
        #expect(rig.llm.calls.isEmpty)
    }

    @Test func fillSetsTheSourceAndTranslatesRightAway() async {
        let rig = Rig()
        rig.model.fill(text: "Bonjour", translate: true)
        await rig.model.translateTask?.value
        #expect(rig.model.source == "Bonjour")
        #expect(rig.model.output == .text("ok"))
    }

    // MARK: Errors

    @Test func missingKeyShowsTheAddKeyText() async {
        let rig = Rig(general: GeneralSettings(provider: .anthropic), key: nil)
        await rig.translate("Hi")
        #expect(rig.model.output == .failure(TranslationFailure(.noAPIKey(.anthropic))))
        guard case .failure(let failure) = rig.model.output else {
            Issue.record("expected a failure")
            return
        }
        #expect(failure.message == "Add your Anthropic API key in Settings → General.")
        #expect(failure.opensGeneralSettings)
        #expect(rig.llm.calls.isEmpty) // no request without a key
    }

    @Test func rejectedKeyShowsTheCheckKeyText() {
        let failure = TranslationFailure(.api(provider: .google, status: 401, apiCode: nil, message: "401: bad"))
        #expect(failure.message == "Google rejected the API key. Check it in Settings → General.")
        #expect(failure.opensGeneralSettings)
    }

    @Test func otherErrorsShowTheirMessage() async {
        let error = LLMError.api(provider: .openai, status: 429, apiCode: nil, message: "429: slow down")
        let rig = Rig(llm: FakeLLM { _ in .failure(error) })
        await rig.translate("Hi")
        guard case .failure(let failure) = rig.model.output else {
            Issue.record("expected a failure")
            return
        }
        #expect(failure.message == "Translation failed: 429: slow down")
        #expect(!failure.opensGeneralSettings)
    }

    @Test func detectionFailureIsSilentAndRetriedNextTime() async {
        let rig = Rig(llm: FakeLLM { prompt in
            prompt.hasPrefix("Name the language") ? .failure(.network(provider: .openai, message: "offline")) : .success("Hallo")
        })
        await rig.translate("Hi")
        #expect(rig.model.output == .text("Hallo"))
        #expect(rig.model.detectedLanguage == "")
        await rig.translate("Hi")
        #expect(rig.llm.calls.filter { $0.prompt.hasPrefix("Name the language") }.count == 2)
    }

    // MARK: Stale replies

    @Test func aNewerRequestSupersedesAnOlderOne() async {
        let gate = Gate()
        let rig = Rig(llm: FakeLLM { prompt in
            if prompt.hasPrefix("Name the language") { return .success("English") }
            if prompt.contains("first") {
                await gate.wait()
                return .success("OLD")
            }
            return .success("NEW")
        })
        rig.model.source = "first"
        let first = rig.model.translate()
        rig.model.source = "second"
        await rig.model.translate()?.value
        #expect(rig.model.output == .text("NEW"))

        await gate.open()
        await first?.value
        #expect(rig.model.output == .text("NEW")) // the late reply is ignored
    }

    @Test func aLateDetectionIsIgnoredAfterTheSourceWasCleared() async {
        let gate = Gate()
        let rig = Rig(llm: FakeLLM { prompt in
            if prompt.hasPrefix("Name the language") {
                await gate.wait()
                return .success("French")
            }
            return .success("ok")
        })
        rig.model.source = "Bonjour"
        await rig.model.translate()?.value
        rig.model.source = ""
        await gate.open()
        await rig.model.detectTask?.value
        #expect(rig.model.detectedLanguage == "")
    }

    // MARK: Language switching

    @Test func stepsClampAtTheEnds() {
        let rig = Rig(translator: TranslatorSettings(languages: ["A", "B", "C"], selectedLanguage: "A"))
        rig.model.stepLanguage(by: -1)
        #expect(rig.model.selectedLanguage == "A")
        rig.model.stepLanguage(by: 1)
        rig.model.stepLanguage(by: 1)
        rig.model.stepLanguage(by: 1)
        #expect(rig.model.selectedLanguage == "C")
    }

    @Test func switchingPersistsTheSelectedLanguage() {
        let rig = Rig(translator: TranslatorSettings(languages: ["A", "B"], selectedLanguage: "A"))
        rig.model.selectLanguage("B")
        #expect(rig.settings.settings.translator.selectedLanguage == "B")
    }

    @Test func switchingBeforeAnyTranslationOnlySwitches() async {
        let rig = Rig(translator: TranslatorSettings(languages: ["A", "B"], selectedLanguage: "A"))
        rig.model.source = "Hello"
        rig.model.selectLanguage("B")
        #expect(rig.model.translateTask == nil)
        #expect(rig.llm.calls.isEmpty)
        #expect(rig.model.output == .empty)
    }

    @Test func switchingAfterATranslationTranslatesAgain() async {
        let rig = Rig(translator: TranslatorSettings(
            languages: ["A", "B"], prompt: "%lang%: %text%", selectedLanguage: "A"
        ))
        await rig.translate("Hello")
        rig.model.selectLanguage("B")
        await rig.model.translateTask?.value
        #expect(rig.llm.translationCalls.map(\.prompt) == ["A: Hello", "B: Hello"])
    }

    @Test func switchingWithAnEmptySourceDoesNotTranslate() async {
        let rig = Rig(translator: TranslatorSettings(languages: ["A", "B"], selectedLanguage: "A"))
        await rig.translate("Hello")
        rig.model.source = ""
        rig.model.selectLanguage("B")
        #expect(rig.llm.translationCalls.count == 1)
    }

    @Test func reselectingTheSameLanguageDoesNothing() async {
        let rig = Rig(translator: TranslatorSettings(languages: ["A", "B"], selectedLanguage: "A"))
        await rig.translate("Hello")
        rig.model.selectLanguage("A")
        #expect(rig.llm.translationCalls.count == 1)
    }

    // MARK: Preferences

    @Test func missingSelectedLanguageFallsBackToTheFirst() {
        let rig = Rig(translator: TranslatorSettings(languages: ["German", "French"], selectedLanguage: "Klingon"))
        #expect(rig.model.selectedLanguage == "German")
    }

    @Test func reloadPicksUpChangesMadeInSettings() throws {
        let rig = Rig(translator: TranslatorSettings(languages: ["A", "B"], selectedLanguage: "B"))
        try rig.settings.update {
            $0.translator.languages = ["A", "C"]
            $0.translator.switchNext = "Command+Down"
        }
        rig.model.reloadPreferences()
        #expect(rig.model.languages == ["A", "C"])
        #expect(rig.model.selectedLanguage == "A") // "B" is gone
        #expect(rig.model.switchNext == "Command+Down")
    }

    @Test func noLanguagesMeansNothingToTranslateInto() {
        let rig = Rig(translator: TranslatorSettings(languages: [], selectedLanguage: ""))
        #expect(rig.model.selectedLanguage == nil)
        rig.model.source = "Hello"
        #expect(rig.model.translate() == nil)
        rig.model.stepLanguage(by: 1) // must not crash
        #expect(rig.llm.calls.isEmpty)
    }

    // MARK: Accelerators

    @Test func defaultSwitchAccelerators() {
        let rig = Rig()
        #expect(rig.model.keyAction(for: combo("Command+Left")) == .previousLanguage)
        #expect(rig.model.keyAction(for: combo("Command+Right")) == .nextLanguage)
        // Exact modifiers only.
        #expect(rig.model.keyAction(for: combo("Command+Shift+Left")) == nil)
        #expect(rig.model.keyAction(for: combo("Left")) == nil)
    }

    @Test func customSwitchAccelerators() {
        let rig = Rig(translator: TranslatorSettings(switchPrev: "Control+Alt+J", switchNext: "ctrl+option+k"))
        #expect(rig.model.keyAction(for: combo("Control+Alt+J")) == .previousLanguage)
        #expect(rig.model.keyAction(for: combo("Control+Alt+K")) == .nextLanguage)
        #expect(rig.model.keyAction(for: combo("Command+Left")) == nil)
    }

    @Test func emptySwitchAccelerators() {
        let rig = Rig(translator: TranslatorSettings(switchPrev: "", switchNext: ""))
        #expect(rig.model.keyAction(for: combo("Command+Left")) == nil)
        #expect(rig.model.switchHint.previous.isEmpty && rig.model.switchHint.next.isEmpty)
        #expect(rig.model.switchHintAccessibilityLabel == nil)
    }

    @Test func switchHintShowsKeyCaps() {
        let rig = Rig()
        #expect(rig.model.switchHint.previous == ["⌘", "←"])
        #expect(rig.model.switchHint.next == ["⌘", "→"])
        #expect(rig.model.switchHintAccessibilityLabel == "Command Left and Command Right switches the language")
    }

    @Test func windowShortcuts() {
        let rig = Rig()
        #expect(rig.model.keyAction(for: combo("Command+Return")) == .translate)
        #expect(rig.model.keyAction(for: combo("Command+Alt+C")) == .copy)
        #expect(rig.model.keyAction(for: combo("Escape")) == .close)
        #expect(rig.model.keyAction(for: combo("Command+C")) == nil)
        #expect(rig.model.keyAction(for: combo("Shift+Escape")) == nil)
    }

    // MARK: Detection

    @Test func detectionSendsTheFirst400CharactersAndCleansTheAnswer() async {
        let rig = Rig(llm: FakeLLM { prompt in
            prompt.hasPrefix("Name the language") ? .success("  «English.»\n") : .success("done")
        })
        await rig.translate(String(repeating: "a", count: 500))
        let detect = rig.llm.calls.first { $0.prompt.hasPrefix("Name the language") }
        #expect(detect?.prompt.hasSuffix("Text: " + String(repeating: "a", count: 400)) == true)
        #expect(rig.model.detectedLanguage == "English")
    }

    /// Spec 01 §1.6: trim, remove `. ! " ' « »`, first line, "" when longer than 30.
    @Test func detectedLanguageCleanup() {
        #expect(TranslationViewModel.cleanDetectedLanguage("English.") == "English")
        #expect(TranslationViewModel.cleanDetectedLanguage("  Brazilian Portuguese!\n") == "Brazilian Portuguese")
        #expect(TranslationViewModel.cleanDetectedLanguage("Ukrainian\nThe text is in Ukrainian.") == "Ukrainian")
        #expect(TranslationViewModel.cleanDetectedLanguage("\"German\"") == "German")
        #expect(TranslationViewModel.cleanDetectedLanguage("'French'") == "French")
        #expect(TranslationViewModel.cleanDetectedLanguage("«Русский»") == "Русский")
        #expect(TranslationViewModel.cleanDetectedLanguage(String(repeating: "x", count: 30)) == String(repeating: "x", count: 30))
        #expect(TranslationViewModel.cleanDetectedLanguage(String(repeating: "x", count: 31)) == "")
        #expect(TranslationViewModel.cleanDetectedLanguage("The language of this text is English.") == "")
        #expect(TranslationViewModel.cleanDetectedLanguage("") == "")
    }

    @Test func detectionIsNotRepeatedForTheSameText() async {
        let rig = Rig(translator: TranslatorSettings(languages: ["A", "B"], selectedLanguage: "A"))
        await rig.translate("Hello")
        rig.model.selectLanguage("B")
        await rig.model.translateTask?.value
        await rig.model.detectTask?.value
        #expect(rig.llm.calls.filter { $0.prompt.hasPrefix("Name the language") }.count == 1)
    }

    @Test func clearingTheSourceClearsTheDetectedLanguage() async {
        let rig = Rig(llm: FakeLLM { prompt in .success(prompt.hasPrefix("Name the language") ? "German" : "x") })
        await rig.translate("Hallo")
        #expect(rig.model.detectedLanguage == "German")
        rig.model.source = ""
        #expect(rig.model.detectedLanguage == "")
    }

    // MARK: Copy and speech

    @Test func copyWritesTheTranslationAndFlashes() async {
        let rig = Rig(llm: FakeLLM { _ in .success("Hola") })
        rig.model.copy() // nothing to copy yet
        #expect(rig.clipboard.written.isEmpty)

        await rig.translate("Hello")
        rig.model.copy()
        #expect(rig.clipboard.written == ["Hola"])
        #expect(rig.model.copied)
        #expect(rig.model.flashCount == 1)

        rig.model.translate() // a new result resets the label
        #expect(!rig.model.copied)
    }

    @Test func speakButtonsToggleAndSwitchBetweenSourceAndResult() async {
        let rig = Rig(llm: FakeLLM { _ in .success("Hola") })
        #expect(!rig.model.canSpeak(.input))
        #expect(!rig.model.canSpeak(.translated))
        await rig.translate("Hello")
        #expect(rig.model.canSpeak(.input) && rig.model.canSpeak(.translated))

        rig.model.toggleSpeakSource()
        #expect(rig.speech.spoken.last?.text == "Hello" && rig.speech.spoken.last?.tag == .input)
        #expect(rig.model.speakingTag == .input)

        rig.model.toggleSpeakTranslation() // speak() itself stops the other voice
        #expect(rig.speech.spoken.last?.text == "Hola" && rig.speech.spoken.last?.tag == .translated)
        #expect(rig.model.speakingTag == .translated)

        rig.model.toggleSpeakTranslation() // the same button again stops
        #expect(rig.model.speakingTag == nil)
    }

    @Test func closingStopsOwnSpeechOnly() {
        let rig = Rig()
        rig.speech.speak("x", tag: .result)
        rig.model.stopOwnSpeech()
        #expect(rig.speech.stopCount == 0) // the result window's speech is not ours

        rig.speech.speak("y", tag: .input)
        rig.model.stopOwnSpeech()
        #expect(rig.speech.speakingTag == nil)
    }
}
