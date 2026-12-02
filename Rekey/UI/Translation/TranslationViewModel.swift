import Foundation

/// A translation that did not produce text, as the result pane shows it. Spec 03 §4 "States".
struct TranslationFailure: Equatable, Sendable {
    var message: String
    /// Key problems (missing / rejected) make the message a link to Settings → General.
    var opensGeneralSettings: Bool

    /// `NO_API_KEY` and 401 have their own texts, anything else is `Translation failed: <message>`.
    /// `<Provider>` is the short provider name, or `AI provider` when the error has none.
    init(_ error: LLMError) {
        let name = error.provider?.shortName ?? "AI provider"
        if case .noAPIKey = error {
            message = "Add your \(name) API key in Settings → General."
        } else if error.status == 401 {
            message = "\(name) rejected the API key. Check it in Settings → General."
        } else {
            message = "Translation failed: \(error.message)"
        }
        opensGeneralSettings = error.isKeyError
    }
}

/// What a window-level key press does. Spec 03 §4 "Behaviors".
enum TranslationKeyAction: Equatable, Sendable {
    case translate
    case copy
    case close
    case previousLanguage
    case nextLanguage
}

/// State and logic of the translation window (spec 03 §4); the view and the window controller only
/// display it and forward events. All collaborators are injected, so it is unit-tested without UI.
@MainActor
final class TranslationViewModel: ObservableObject {
    /// The result pane's state.
    enum Output: Equatable {
        case empty
        case translating
        case text(String)
        case failure(TranslationFailure)
    }

    // MARK: Published state

    /// The source text; kept in sync with the editor. Clearing it clears `detectedLanguage`.
    @Published var source = "" {
        didSet {
            if source.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { resetDetection() }
        }
    }
    @Published private(set) var languages: [String] = []
    /// The picked language (the saved one, or the first when it is gone); nil without languages.
    @Published private(set) var selectedLanguage: String?
    @Published private(set) var switchPrev = ""
    @Published private(set) var switchNext = ""
    @Published private(set) var output: Output = .empty
    /// `Detected: <Language>` text; blank until known.
    @Published private(set) var detectedLanguage = ""
    /// The Copy button reads `Copied` until the next result.
    @Published private(set) var copied = false
    /// Bumped on every copy; the result pane flashes.
    @Published private(set) var flashCount = 0
    @Published private(set) var speakingTag: SpeechTag?
    /// Bumped when the source editor should take focus (caret at the end).
    @Published private(set) var focusRequest = 0

    // MARK: Collaborators and bookkeeping

    private let llm: any LLMClient
    private let settings: any SettingsStoring
    private let secrets: any SecretsStoring
    private let speech: any SpeechSpeaking
    private let clipboard: any ClipboardManaging
    private var speechToken: ObservationToken?

    /// Monotonic ids: a reply whose id is no longer current is ignored.
    private var requestID = 0
    private var detectID = 0
    /// The text language detection last ran for (it is not repeated for the same text).
    private var lastDetectedText: String?
    /// Something was translated since the window was opened: switching language then re-translates.
    private var hasTranslated = false

    /// The in-flight tasks, so tests can wait for them.
    private(set) var translateTask: Task<Void, Never>?
    private(set) var detectTask: Task<Void, Never>?

    init(
        llm: any LLMClient,
        settings: any SettingsStoring,
        secrets: any SecretsStoring,
        speech: any SpeechSpeaking,
        clipboard: any ClipboardManaging
    ) {
        self.llm = llm
        self.settings = settings
        self.secrets = secrets
        self.speech = speech
        self.clipboard = clipboard
        speakingTag = speech.speakingTag
        speechToken = speech.observe { [weak self] tag in self?.speakingTag = tag }
        reloadPreferences()
    }

    // MARK: Derived

    var translatedText: String? {
        if case .text(let text) = output { return text }
        return nil
    }

    var isTranslating: Bool { output == .translating }

    var trimmedSource: String { source.trimmingCharacters(in: .whitespacesAndNewlines) }

    /// Key cap symbols of the previous / next language accelerators (empty when unset or unparseable).
    var switchHint: (previous: [String], next: [String]) {
        (KeyCombo(accelerator: switchPrev)?.displaySymbols ?? [], KeyCombo(accelerator: switchNext)?.displaySymbols ?? [])
    }

    /// `<labels> switches the language`, or nil when both accelerators are empty.
    var switchHintAccessibilityLabel: String? {
        let labels = [switchPrev, switchNext].compactMap { KeyCombo(accelerator: $0)?.spokenLabel }
        return labels.isEmpty ? nil : labels.joined(separator: " and ") + " switches the language"
    }

    // MARK: Preferences (`translator:get`)

    /// Re-reads languages, the selection and the switch accelerators; at load and on every window focus.
    /// A selected language that is no longer in the list falls back to the first one (not persisted).
    func reloadPreferences() {
        let translator = settings.settings.translator
        languages = translator.languages
        selectedLanguage = translator.effectiveLanguage
        switchPrev = translator.switchPrev
        switchNext = translator.switchNext
    }

    /// Picks `language`, persists it and, if something was translated already, translates again.
    func selectLanguage(_ language: String) {
        guard languages.contains(language), language != selectedLanguage else { return }
        selectedLanguage = language
        try? settings.update { $0.translator.selectedLanguage = language }
        if hasTranslated && !trimmedSource.isEmpty { translate() }
    }

    /// Steps the selection by `delta` and stops at the ends (no wrap).
    func stepLanguage(by delta: Int) {
        guard !languages.isEmpty else { return }
        let current = selectedLanguage.flatMap { languages.firstIndex(of: $0) } ?? 0
        let target = min(max(current + delta, 0), languages.count - 1)
        selectLanguage(languages[target])
    }

    // MARK: Keys

    /// The window action for a key press, or nil. The user's `switchPrev` / `switchNext` come first.
    func keyAction(for combo: KeyCombo) -> TranslationKeyAction? {
        if KeyCombo(accelerator: switchPrev) == combo { return .previousLanguage }
        if KeyCombo(accelerator: switchNext) == combo { return .nextLanguage }
        switch (combo.keyCode, combo.modifiers) {
        case (Self.returnKey, [.command]), (Self.keypadEnterKey, [.command]): return .translate
        case (Self.cKey, [.command, .option]): return .copy
        case (Self.escapeKey, []): return .close
        default: return nil
        }
    }

    private static let returnKey: UInt16 = 36
    private static let keypadEnterKey: UInt16 = 76
    private static let cKey: UInt16 = 8
    private static let escapeKey: UInt16 = 53

    // MARK: Translating

    /// `translator-fill`: sets the source, focuses it and translates right away when asked.
    func fill(text: String, translate shouldTranslate: Bool) {
        source = text
        requestFocus()
        if shouldTranslate { translate() }
    }

    func requestFocus() { focusRequest += 1 }

    /// Translates the trimmed source into the selected language. An empty source only focuses the editor.
    @discardableResult
    func translate() -> Task<Void, Never>? {
        let text = trimmedSource
        guard !text.isEmpty else {
            requestFocus()
            return nil
        }
        guard let language = selectedLanguage else { return nil }

        requestID += 1
        let id = requestID
        hasTranslated = true
        copied = false
        output = .translating
        detectIfNeeded(text)

        let prompt = PromptTemplate.fill(settings.settings.translator.prompt, text: text, language: language)
        let task = Task { [weak self] in
            guard let self else { return }
            let result = await self.complete(prompt)
            guard id == self.requestID else { return }
            switch result {
            case .success(let translation): self.output = .text(translation)
            case .failure(let error): self.output = .failure(TranslationFailure(error))
            }
        }
        translateTask = task
        return task
    }

    // MARK: Language detection (`translator:detect`)

    private func detectIfNeeded(_ text: String) {
        guard text != lastDetectedText else { return }
        lastDetectedText = text
        detectID += 1
        let id = detectID
        detectTask = Task { [weak self] in
            guard let self else { return }
            let result = await self.complete(PromptTemplate.detectLanguage(of: text))
            guard id == self.detectID else { return }
            switch result {
            case .success(let answer): self.detectedLanguage = Self.cleanDetectedLanguage(answer)
            case .failure: self.lastDetectedText = nil // silent; the next Translate tries again
            }
        }
    }

    private func resetDetection() {
        detectID += 1
        lastDetectedText = nil
        detectedLanguage = ""
    }

    /// Spec 01 §1.6 (`answer.trim().replace(/[.!"'«»]/g, '').split('\n')[0]`): trim, drop `. ! " ' « »`, take
    /// the first line; longer than 30 (UTF-16 units, like JS `length`) gives "".
    static func cleanDetectedLanguage(_ answer: String) -> String {
        let removed: Set<Character> = [".", "!", "\"", "'", "«", "»"]
        let cleaned = String(answer.trimmingCharacters(in: .whitespacesAndNewlines).filter { !removed.contains($0) })
        let firstLine = cleaned.components(separatedBy: "\n")[0]
        return firstLine.utf16.count <= 30 ? firstLine : ""
    }

    /// One completion with the active provider, its model and key.
    private func complete(_ prompt: String) async -> Result<String, LLMError> {
        let general = settings.settings.general
        let provider = general.provider
        let key = ((try? secrets.apiKey(for: provider)) ?? nil) ?? ""
        guard !key.isEmpty else { return .failure(.noAPIKey(provider)) }
        do {
            return .success(try await llm.complete(prompt: prompt, provider: provider, model: general.activeModel, apiKey: key))
        } catch {
            return .failure(error)
        }
    }

    // MARK: Copy and speech

    func copy() {
        guard let text = translatedText else { return }
        clipboard.writeText(text, transient: false)
        copied = true
        flashCount += 1
    }

    func toggleSpeakSource() { toggleSpeak(source, tag: .input) }

    func toggleSpeakTranslation() { toggleSpeak(translatedText ?? "", tag: .translated) }

    private func toggleSpeak(_ text: String, tag: SpeechTag) {
        if speakingTag == tag {
            speech.stop()
        } else {
            speech.speak(text, tag: tag)
        }
    }

    /// Speak buttons are disabled when idle and there is nothing to read.
    func canSpeak(_ tag: SpeechTag) -> Bool {
        if speakingTag == tag { return true }
        let text = tag == .input ? source : (translatedText ?? "")
        return !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    /// Window closing: stop what this window is reading.
    func stopOwnSpeech() {
        if speech.speakingTag == .input || speech.speakingTag == .translated { speech.stop() }
    }
}
