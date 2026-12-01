import AppKit
import Testing

/// Smoke tests for the shared value types in `Contracts/`.
struct AppSettingsTests {
    @Test func defaultsMatchSpec() {
        let settings = AppSettings.defaults()
        #expect(settings.schemaVersion == AppSettings.currentSchemaVersion)
        #expect(settings.general.provider == .openai)
        #expect(settings.general.activeModel == "gpt-4o-mini")
        #expect(settings.general.showIndicator)
        #expect(settings.general.restoreClipboard)
        #expect(!settings.general.playSound)
        #expect(settings.actions.map(\.name) == ["Fix grammar", "Simplify", "Translate to English", "Translate to Ukrainian"])
        #expect(settings.actions.map(\.shortcut) == ["Control+Alt+Shift+G", "Control+Alt+Shift+S", "Control+Alt+Shift+E", "Control+Alt+Shift+U"])
        #expect(settings.actions.allSatisfy { $0.mode == .replace && $0.enabled && $0.prompt.contains("%text%") })
        #expect(Set(settings.actions.map(\.id)).count == 4)
        #expect(settings.translator.shortcut == "Control+Shift+T")
        #expect(settings.translator.languages == ["English", "Ukrainian", "Russian"])
        #expect(settings.translator.selectedLanguage == "English")
        #expect(settings.translator.switchPrev == "Command+Left")
        #expect(settings.translator.switchNext == "Command+Right")
        #expect(!settings.paused)
        #expect(!settings.onboardingDone)
    }

    @Test func roundTripsThroughJSON() throws {
        var settings = AppSettings.defaults()
        settings.general.provider = .anthropic
        settings.general.setModel("claude-sonnet-5-5", for: .anthropic)
        settings.actions[1].mode = .window
        settings.actions[2].enabled = false
        settings.translator.languages = ["Deutsch"]
        settings.paused = true

        let data = try JSONEncoder().encode(settings)
        let decoded = try JSONDecoder().decode(AppSettings.self, from: data)
        #expect(decoded == settings)
        #expect(decoded.general.activeModel == "claude-sonnet-5-5")
    }

    @Test func decodesMissingAndInvalidFieldsLeniently() throws {
        let json = #"""
        {
          "general": {"provider": "mistral", "models": {"google": "  ", "openai": " gpt-4.1 "}},
          "actions": [{"id": "8f9a1c2e-1111-4a4a-9b9b-123456789abc", "name": "  Shout  ", "mode": "explode"}],
          "translator": {"shortcut": ""}
        }
        """#
        let settings = try JSONDecoder().decode(AppSettings.self, from: Data(json.utf8))
        #expect(settings.general.provider == .openai)
        #expect(settings.general.model(for: .google) == "gemini-3.5-flash-lite")
        #expect(settings.general.model(for: .openai) == "gpt-4.1")
        #expect(settings.general.showIndicator)

        let action = try #require(settings.actions.first)
        #expect(action.id == UUID(uuidString: "8F9A1C2E-1111-4A4A-9B9B-123456789ABC"))
        #expect(action.name == "Shout")
        #expect(action.shortcut == "")
        #expect(action.prompt == "")
        #expect(action.mode == .replace)
        #expect(action.enabled)

        #expect(settings.translator.shortcut == "")
        #expect(settings.translator.languages == ["English", "Ukrainian", "Russian"])
        #expect(!settings.paused)
    }

    @Test func emptyObjectDecodesToDefaults() throws {
        let settings = try JSONDecoder().decode(AppSettings.self, from: Data("{}".utf8))
        var expected = AppSettings.defaults()
        expected.actions = settings.actions // ids are random
        #expect(settings == expected)
        #expect(settings.actions.count == 4)
    }
}

struct PromptTemplateTests {
    @Test func fillsTextLiterally() {
        #expect(PromptTemplate.fill("Fix: %text% (%text%)", text: "a $1 \\0") == "Fix: a $1 \\0 (a $1 \\0)")
    }

    @Test func fillsTranslatorPromptInOnePass() {
        let prompt = TranslatorSettings.defaultPrompt
        let filled = PromptTemplate.fill(prompt, text: "keep %lang% and %text%", language: "Ukrainian")
        #expect(filled == "Translate the following text to Ukrainian language and return only the translation. Text to translate: keep %lang% and %text%")
    }

    @Test func detectionPromptUsesFirst400Characters() {
        let prompt = PromptTemplate.detectLanguage(of: String(repeating: "я", count: 500))
        #expect(prompt.hasPrefix("Name the language of the text below in English, one or two words, nothing else.\n\nText: "))
        #expect(prompt.filter { $0 == "я" }.count == 400)
    }
}

struct LLMErrorTests {
    @Test(arguments: [
        (LLMError.noAPIKey(.anthropic), "Add your Anthropic API key"),
        (.api(provider: .openai, status: 401, apiCode: "invalid_api_key", message: "401 (invalid_api_key): bad"), "API key rejected"),
        (.api(provider: .openai, status: 429, apiCode: "insufficient_quota", message: "429 (insufficient_quota): quota"), "OpenAI: out of credit"),
        (.api(provider: .deepseek, status: 402, apiCode: nil, message: "402: Insufficient Balance"), "DeepSeek: out of credit"),
        (.api(provider: .openai, status: 429, apiCode: "rate_limit_exceeded", message: "429: slow down"), "Too many requests — try again"),
        (.api(provider: .anthropic, status: 400, apiCode: "not_found_error", message: "400 (not_found_error): model: x"), "Model not available"),
        (.api(provider: .google, status: 404, apiCode: "NOT_FOUND", message: "404 (NOT_FOUND): no"), "Model not available"),
        (.api(provider: .anthropic, status: 529, apiCode: "overloaded_error", message: "529: busy"), "Anthropic is overloaded — try again"),
        (.network(provider: .google, message: "The Internet connection appears to be offline."), "No connection to Google"),
        (.api(provider: .google, status: nil, apiCode: "SAFETY", message: "Google returned no answer (SAFETY)"), "Request failed"),
        (.emptyAnswer(.openai), "Request failed"),
    ])
    func shortText(error: LLMError, expected: String) {
        #expect(error.shortText == expected)
    }

    @Test func keyAndModelPredicates() {
        #expect(LLMError.noAPIKey(.openai).isKeyError)
        #expect(LLMError.api(provider: .google, status: 401, apiCode: "INVALID_ARGUMENT", message: "x").isKeyError)
        #expect(!LLMError.canceled.isKeyError)
        #expect(LLMError.api(provider: .deepseek, status: 400, apiCode: nil, message: "Model Not Exist").isModelError)
        #expect(!LLMError.emptyAnswer(.openai).isModelError)
    }

    @Test func messages() {
        #expect(LLMError.noAPIKey(.google).message == "No Google API key — add one in Settings → General")
        #expect(LLMError.emptyAnswer(.anthropic).message == "Anthropic returned an empty answer")
    }
}

@MainActor
struct ShellTests {
    @Test func hotkeyBindingsFollowRegisterShortcutsRules() {
        var settings = AppSettings.defaults()
        settings.actions[0].enabled = false
        settings.actions[1].shortcut = ""
        let bindings = AppDelegate.hotkeyBindings(for: settings)
        #expect(bindings.map(\.accelerator) == ["Control+Alt+Shift+E", "Control+Alt+Shift+U", "Control+Shift+T"])
        #expect(bindings.last?.id == HotkeyBinding.translatorID)

        settings.paused = true
        #expect(AppDelegate.hotkeyBindings(for: settings).isEmpty)
    }

    @Test func statusMenuTitlesMatchSpec() {
        let state = StatusItemController.State(
            paused: false, hasAPIKey: true, activeModel: "gpt-4o-mini",
            actions: [.init(id: UUID(), name: "Fix grammar", shortcut: nil)], translatorShortcut: nil)
        let titles = StatusItemController.items(for: state, target: NSObject()).map(\.title)
        #expect(titles == ["Rekey", "", "Actions", "Fix grammar", "Edit Actions…", "", "Translation Window",
                           "Settings…", "", "Pause Rekey", "Quit Rekey"])

        let paused = StatusItemController.State(
            paused: true, hasAPIKey: false, activeModel: "", actions: [], translatorShortcut: nil)
        let pausedTitles = StatusItemController.items(for: paused, target: NSObject()).map(\.title)
        #expect(pausedTitles.contains("No actions enabled"))
        #expect(pausedTitles.contains("Resume Rekey"))
    }

    @Test func settingsObserversAreNotifiedUntilCancelled() throws {
        let store = InMemorySettingsStore()
        var seen: [Bool] = []
        let token = store.observe { seen.append($0.paused) }
        try store.update { $0.paused = true }
        token.cancel()
        try store.update { $0.paused = false }
        #expect(seen == [true])
    }
}
