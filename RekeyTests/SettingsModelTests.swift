import AppKit
import Testing

// The Settings window's view models against in-memory services. Spec 03 §3.

@MainActor
struct SettingsWindowControllerTests {
    @Test func closingTheWindowSavesATypedKeyAndModel() async throws {
        let h = SettingsHarness()
        let controller = SettingsWindowController(services: h.services) // the window is never created
        controller.general.reload()
        controller.general.newKey = "sk-typed-1234"
        controller.general.modelText = "gpt-typed"
        controller.windowWillClose(Notification(name: NSWindow.willCloseNotification))
        #expect(try h.secrets.apiKey(for: .openai) == "sk-typed-1234")
        #expect(h.store.settings.general.models["openai"] == "gpt-typed")
        await controller.general.waitForKeyCheck()
    }

    @Test func closingWithoutEditsWritesNothing() {
        let h = SettingsHarness()
        let controller = SettingsWindowController(services: h.services)
        controller.general.reload()
        controller.windowWillClose(Notification(name: NSWindow.willCloseNotification))
        #expect(h.store.settings.general.models.isEmpty)
        #expect(!h.secrets.hint(for: .openai).hasKey)
    }
}

@MainActor
struct GeneralSettingsModelTests {
    @Test func noKeyIsNotSetWithFallbackSuggestions() {
        let h = SettingsHarness()
        let model = GeneralSettingsModel(services: h.services)
        model.reload()
        #expect(model.keyState == .notSet)
        #expect(model.hint == .none)
        #expect(model.modelSuggestions == ProviderID.openai.info.fallbackModels)
        #expect(model.modelText == "gpt-4o-mini")
    }

    @Test func savedKeyIsCheckedAndRealModelsReplaceTheFallback() async {
        let h = SettingsHarness(keys: [.openai: "sk-test-1234"])
        h.llm.modelLists[.openai] = .success(["gpt-a", "gpt-b"])
        let model = GeneralSettingsModel(services: h.services)
        model.reload()
        #expect(model.keyState == .checking)
        #expect(model.hint == KeyHint(hasKey: true, last4: "1234"))
        await model.waitForKeyCheck()
        #expect(model.keyState == .connected)
        #expect(model.modelSuggestions == ["gpt-a", "gpt-b"])
    }

    @Test func rejectedAndUnreachableKeys() async {
        let h = SettingsHarness(keys: [.openai: "bad", .google: "key"])
        h.llm.modelLists[.openai] = .failure(.api(provider: .openai, status: 401, apiCode: nil, message: "nope"))
        h.llm.modelLists[.google] = .failure(.network(provider: .google, message: "offline"))
        let model = GeneralSettingsModel(services: h.services)
        model.reload()
        await model.waitForKeyCheck()
        #expect(model.keyState == .rejected(.openai))
        #expect(model.keyState.text == "Key rejected by OpenAI")
        model.selectProvider(.google)
        await model.waitForKeyCheck()
        #expect(model.keyState == .unreachable(.google))
        #expect(model.keyState.text == "Couldn’t reach Google")
    }

    @Test func lateReplyForThePreviousProviderIsDropped() async {
        let h = SettingsHarness(keys: [.openai: "slow", .anthropic: "fast"])
        h.llm.modelLists[.openai] = .success(["gpt-x"])
        h.llm.modelLists[.anthropic] = .failure(.api(provider: .anthropic, status: 401, apiCode: nil, message: "no"))
        let model = GeneralSettingsModel(services: h.services)
        model.reload() // openai check starts
        model.selectProvider(.anthropic)
        await model.waitForKeyCheck()
        #expect(model.provider == .anthropic)
        #expect(model.keyState == .rejected(.anthropic))
        #expect(model.modelSuggestions == ProviderID.anthropic.info.fallbackModels)
        #expect(h.store.settings.general.provider == .anthropic)
    }

    @Test func committingAKeySavesItFirstThenChecks() async throws {
        let h = SettingsHarness()
        h.llm.modelLists[.openai] = .success(["gpt-z"])
        let model = GeneralSettingsModel(services: h.services)
        model.reload()
        model.newKey = "  sk-new-key-9876 "
        model.commitKey()
        #expect(model.newKey == "")
        #expect(try h.secrets.apiKey(for: .openai) == "sk-new-key-9876")
        #expect(model.hint == KeyHint(hasKey: true, last4: "9876"))
        #expect(model.keyState == .checking)
        await model.waitForKeyCheck()
        #expect(model.keyState == .connected)
    }

    @Test func emptyKeyDoesNothing() throws {
        let h = SettingsHarness(keys: [.openai: "keep-0000"])
        let model = GeneralSettingsModel(services: h.services)
        model.newKey = "   "
        model.commitKey()
        #expect(try h.secrets.apiKey(for: .openai) == "keep-0000")
    }

    @Test func aTypedKeyIsSavedForItsProviderBeforeSwitching() throws {
        let h = SettingsHarness()
        let model = GeneralSettingsModel(services: h.services)
        model.reload()
        model.newKey = "typed-openai"
        model.selectProvider(.deepseek)
        #expect(try h.secrets.apiKey(for: .openai) == "typed-openai")
        #expect(try h.secrets.apiKey(for: .deepseek) == nil)
        #expect(model.newKey == "")
        #expect(model.keyState == .notSet)
    }

    @Test func aTypedModelIsSavedForItsProviderBeforeSwitching() {
        let h = SettingsHarness()
        let model = GeneralSettingsModel(services: h.services)
        model.reload()
        model.modelText = "gpt-typed" // typed, not committed yet
        model.selectProvider(.anthropic)
        #expect(h.store.settings.general.models["openai"] == "gpt-typed")
        #expect(h.store.settings.general.models["anthropic"] == nil)
        #expect(model.modelText == "claude-haiku-5-5")
    }

    @Test func anUntouchedModelIsNotWrittenWhenSwitching() {
        let h = SettingsHarness()
        let model = GeneralSettingsModel(services: h.services)
        model.reload()
        model.selectProvider(.anthropic)
        #expect(h.store.settings.general.models["openai"] == nil)
    }

    @Test func modelIsPerProviderAndEmptyMeansDefault() {
        let h = SettingsHarness()
        let model = GeneralSettingsModel(services: h.services)
        model.reload()
        #expect(model.modelHint == "Default model for OpenAI. Type another model id to use it.")
        model.commitModel(" gpt-4.1 ")
        #expect(h.store.settings.general.model(for: .openai) == "gpt-4.1")
        #expect(model.modelText == "gpt-4.1")
        #expect(model.modelHint == "Default for OpenAI: gpt-4o-mini. Clear the field to go back to it.")
        model.commitModel("")
        #expect(h.store.settings.general.models["openai"] == "")
        #expect(model.modelText == "gpt-4o-mini")
        model.selectProvider(.anthropic)
        #expect(model.modelText == "claude-haiku-5-5")
        #expect(model.keyLinkTitle == "Get an API key from Anthropic")
        #expect(model.modelHint == "Default model for Anthropic (Claude). Type another model id to use it.")
    }

    @Test func behaviorSwitchesAreSaved() {
        let h = SettingsHarness()
        let model = GeneralSettingsModel(services: h.services)
        model.reload()
        model.setShowIndicator(false)
        model.setRestoreClipboard(false)
        model.setPlaySound(true)
        #expect(h.store.settings.general.showIndicator == false)
        #expect(h.store.settings.general.restoreClipboard == false)
        #expect(h.store.settings.general.playSound == true)
    }

    @Test func launchAtLoginShowsTheActualState() {
        let h = SettingsHarness()
        h.loginItem.stateWhenEnabled = .requiresApproval
        let model = GeneralSettingsModel(services: h.services)
        model.reload()
        model.setLaunchAtLogin(true)
        #expect(model.launchAtLogin == .requiresApproval)
        #expect(!model.launchAtLogin.isOn)
        model.openLoginItemsSettings()
        #expect(h.loginItem.openedSettings == 1)
    }

    @Test func accessibilityIsReadAndOpened() {
        let h = SettingsHarness()
        let model = GeneralSettingsModel(services: h.services)
        model.reload()
        #expect(!model.accessibilityTrusted)
        h.permissions.isAccessibilityTrusted = true
        model.refreshSystemState()
        #expect(model.accessibilityTrusted)
        model.openAccessibility()
        #expect(h.permissions.opened == 1)
    }

    @Test func providerChangedElsewhereIsPickedUp() {
        let h = SettingsHarness()
        let model = GeneralSettingsModel(services: h.services)
        model.reload()
        try? h.store.update { $0.general.provider = .google }
        model.syncFromSettings(h.store.settings)
        #expect(model.provider == .google)
        #expect(model.modelText == "gemini-3.5-flash-lite")
    }
}

@MainActor
struct ActionsSettingsModelTests {
    private func makeModel(_ h: SettingsHarness, sleeper: ManualSleeper = ManualSleeper()) -> ActionsSettingsModel {
        let model = ActionsSettingsModel(services: h.services, hotkeyStatus: h.hotkeyStatus,
                                         debouncer: Debouncer(sleep: { try await sleeper.sleep($0) }))
        model.reload()
        return model
    }

    @Test func selectsTheFirstActionOnLoad() {
        let h = SettingsHarness()
        let model = makeModel(h)
        #expect(model.selectedAction?.name == "Fix grammar")
        #expect(model.modelNote == "Uses the model from General (gpt-4o-mini)")
    }

    @Test func nameEditsAreLiveButSavedAfterTheDebounce() async {
        let h = SettingsHarness()
        let sleeper = ManualSleeper()
        let model = makeModel(h, sleeper: sleeper)
        model.setName("Fix it")
        #expect(model.actions[0].name == "Fix it")
        #expect(h.store.settings.actions[0].name == "Fix grammar")
        await sleeper.wake()
        #expect(h.store.settings.actions[0].name == "Fix it")
    }

    @Test func changingTheSelectionFlushesPendingEdits() {
        let h = SettingsHarness()
        let model = makeModel(h)
        model.setPrompt("New %text%")
        model.select(model.actions[1].id)
        #expect(h.store.settings.actions[0].prompt == "New %text%")
        #expect(!model.hasPendingEdits)
    }

    @Test func conflictingShortcutIsRejectedWithAWarning() {
        let h = SettingsHarness()
        let model = makeModel(h)
        model.select(model.actions[1].id)
        #expect(model.setShortcut("Control+Shift+Alt+G") == false)
        #expect(model.warning == "⌃⌥⇧G is already used by “Fix grammar”.")
        #expect(h.store.settings.actions[1].shortcut == "Control+Alt+Shift+S")
        #expect(model.setShortcut("Control+Alt+Shift+K"))
        #expect(model.warning == nil)
        #expect(h.store.settings.actions[1].shortcut == "Control+Alt+Shift+K")
        #expect(model.setShortcut("Control+Shift+T") == false)
        #expect(model.warning == "⌃⇧T is already used by the translation window shortcut.")
        model.select(model.actions[0].id)
        #expect(model.warning == nil)
    }

    @Test func clearingTheShortcutIsAllowed() {
        let h = SettingsHarness()
        let model = makeModel(h)
        #expect(model.setShortcut(""))
        #expect(h.store.settings.actions[0].shortcut == "")
        #expect(!h.hotkeys.bindings.contains { $0.id == model.actions[0].id.uuidString })
    }

    @Test func registrationFailureShowsForEnabledActionsOnly() {
        let h = SettingsHarness()
        h.hotkeys.takenAccelerators = ["Control+Alt+Shift+J"]
        let model = makeModel(h)
        #expect(model.setShortcut("Control+Alt+Shift+J"))
        #expect(model.hasRegistrationFailure(model.actions[0]))
        #expect(model.shortcutHasProblem)
        #expect(model.warning == "⌃⌥⇧J couldn’t be registered — another app may be using it. Pick a different shortcut.")
        model.setEnabled(false)
        #expect(model.warning == nil)
        #expect(!model.shortcutHasProblem)
    }

    @Test func modeAndEnabledAreSavedImmediately() {
        let h = SettingsHarness()
        let model = makeModel(h)
        model.setMode(.window)
        model.setEnabled(false)
        #expect(h.store.settings.actions[0].mode == .window)
        #expect(h.store.settings.actions[0].enabled == false)
    }

    @Test func addAppendsSelectsAndSaves() {
        let h = SettingsHarness()
        let model = makeModel(h)
        let id = model.add()
        #expect(model.selectedID == id)
        #expect(h.store.settings.actions.last?.name == "New action")
        #expect(h.store.settings.actions.count == 5)
    }

    @Test func removeSelectsThePreviousAndCanEmptyTheList() {
        let h = SettingsHarness()
        let model = makeModel(h)
        let ids = model.actions.map(\.id)
        #expect(ActionsSettingsModel.removeConfirmation(for: model.actions[2]) == "Remove the action “Translate to English”?")
        model.remove(ids[2])
        #expect(model.selectedID == ids[1])
        model.remove(ids[0])
        #expect(model.selectedID == ids[1])
        for id in model.actions.map(\.id) { model.remove(id) }
        #expect(model.actions.isEmpty)
        #expect(model.selectedID == nil)
        #expect(h.store.settings.actions.isEmpty)
    }

    @Test func promptPlaceholderCheck() {
        #expect(ActionsSettingsModel.promptHasPlaceholder("Fix: %text%"))
        #expect(!ActionsSettingsModel.promptHasPlaceholder("Fix this"))
        #expect(ActionsSettingsModel.displayName(" ") == "Untitled")
    }
}

@MainActor
struct HotkeyStatusModelTests {
    @Test func suspendsOnceWhileAnyRecorderListensAndResumesAfter() {
        let h = SettingsHarness()
        let status = h.hotkeyStatus
        status.beginRecording()
        status.beginRecording()
        #expect(h.hotkeys.isSuspended)
        status.endRecording()
        #expect(h.hotkeys.isSuspended)
        status.endRecording()
        #expect(!h.hotkeys.isSuspended)
        #expect(h.hotkeys.events.filter { $0 == "suspend" }.count == 1)
        #expect(h.hotkeys.events.filter { $0 == "resume" }.count == 1)
        status.endRecording() // unbalanced: ignored
        #expect(h.hotkeys.events.filter { $0 == "resume" }.count == 1)
    }

    @Test func aShortcutSavedWhileSuspendedIsRegisteredOnResume() {
        let h = SettingsHarness()
        h.hotkeys.takenAccelerators = ["Control+Alt+Shift+J"]
        let model = ActionsSettingsModel(services: h.services, hotkeyStatus: h.hotkeyStatus)
        model.reload()
        h.hotkeyStatus.beginRecording()
        #expect(model.setShortcut("Control+Alt+Shift+J"))
        #expect(!model.hasRegistrationFailure(model.actions[0])) // stale while suspended
        h.hotkeyStatus.endRecording()
        #expect(model.hasRegistrationFailure(model.actions[0]))
    }

    @Test func cancelAllResumes() {
        let h = SettingsHarness()
        h.hotkeyStatus.beginRecording()
        h.hotkeyStatus.cancelAllRecordings()
        #expect(!h.hotkeys.isSuspended)
        #expect(h.hotkeyStatus.cancelRecordingsSignal == 1)
        h.hotkeyStatus.endRecording()
        #expect(h.hotkeys.events.filter { $0 == "resume" }.count == 1)
    }
}

@MainActor
struct TranslatorSettingsModelTests {
    private func makeModel(_ h: SettingsHarness, sleeper: ManualSleeper = ManualSleeper()) -> TranslatorSettingsModel {
        let model = TranslatorSettingsModel(services: h.services, hotkeyStatus: h.hotkeyStatus,
                                            debouncer: Debouncer(sleep: { try await sleeper.sleep($0) }))
        model.reload()
        return model
    }

    @Test func loadsTheTranslatorSettings() {
        let h = SettingsHarness()
        let model = makeModel(h)
        #expect(model.shortcut == "Control+Shift+T")
        #expect(model.switchPrev == "Command+Left")
        #expect(model.list.items == ["English", "Ukrainian", "Russian"])
    }

    @Test func shortcutsAreCheckedAgainstActionsAndEachOther() {
        let h = SettingsHarness()
        let model = makeModel(h)
        #expect(model.setShortcut("Control+Alt+Shift+G", for: .nextLanguage) == false)
        #expect(model.warning == "⌃⌥⇧G is already used by “Fix grammar”.")
        #expect(model.setShortcut("Command+Left", for: .nextLanguage) == false)
        #expect(model.warning == "⌘← is already used by Previous language.")
        #expect(model.setShortcut("Command+Down", for: .nextLanguage))
        #expect(model.warning == nil)
        #expect(h.store.settings.translator.switchNext == "Command+Down")
        #expect(model.setShortcut("", for: .translator))
        #expect(h.store.settings.translator.shortcut == "")
        #expect(!h.hotkeys.bindings.contains { $0.id == HotkeyBinding.translatorID })
    }

    @Test func openWithFailureIsShown() {
        let h = SettingsHarness()
        h.hotkeys.takenAccelerators = ["Control+Shift+Y"]
        let model = makeModel(h)
        #expect(model.setShortcut("Control+Shift+Y", for: .translator))
        #expect(model.shortcutHasProblem)
        #expect(model.warning == "⌃⇧Y couldn’t be registered — another app may be using it.")
    }

    @Test func savesPatchOnlyOwnedFields() {
        var settings = AppSettings.defaults()
        settings.translator.selectedLanguage = "Russian"
        let h = SettingsHarness(settings: settings)
        let model = makeModel(h)
        model.editList { list in
            list.selection = 0
            return list.moveSelectedLanguage(by: 1)
        }
        #expect(h.store.settings.translator.languages == ["Ukrainian", "English", "Russian"])
        #expect(h.store.settings.translator.selectedLanguage == "Russian")
    }

    @Test func addingAnEmptyRowSavesNothingUntilNamed() {
        let h = SettingsHarness()
        let model = makeModel(h)
        model.editList { list in
            list.add()
            return false
        }
        #expect(h.store.settings.translator.languages == ["English", "Ukrainian", "Russian"])
        model.editList { $0.commitEditing("German") }
        #expect(h.store.settings.translator.languages == ["English", "Ukrainian", "Russian", "German"])
    }

    @Test func promptIsDebouncedAndRestoreDefaultSavesAtOnce() async {
        let h = SettingsHarness()
        let sleeper = ManualSleeper()
        let model = makeModel(h, sleeper: sleeper)
        model.setPrompt("To %lang%: %text%")
        #expect(h.store.settings.translator.prompt == TranslatorSettings.defaultPrompt)
        await sleeper.wake()
        #expect(h.store.settings.translator.prompt == "To %lang%: %text%")
        model.setPrompt("pending")
        model.restoreDefaultPrompt()
        #expect(model.prompt == TranslatorSettings.defaultPrompt)
        #expect(h.store.settings.translator.prompt == TranslatorSettings.defaultPrompt)
        await sleeper.wake()
        #expect(h.store.settings.translator.prompt == TranslatorSettings.defaultPrompt)
    }
}

@MainActor
struct TryActionModelTests {
    @Test func noKeyAsksToAddOne() {
        var settings = AppSettings.defaults()
        settings.general.provider = .anthropic
        let h = SettingsHarness(settings: settings)
        let model = TryActionModel(actionName: "", prompt: "Fix: %text%", services: h.services)
        #expect(model.title == "Try “Untitled”")
        model.run()
        #expect(model.state == .failure("Add your Anthropic API key in General first."))
    }

    @Test func runsTheFilledPromptOnTheActiveProvider() async {
        let h = SettingsHarness(keys: [.openai: "k"])
        h.llm.completion = .success("Fixed.")
        let model = TryActionModel(actionName: "Fix grammar", prompt: "Fix: %text% / %text%", services: h.services)
        #expect(model.title == "Try “Fix grammar”")
        #expect(model.sample.hasPrefix("In light of the fact"))
        model.sample = "abc"
        model.run()
        #expect(model.isRunning)
        await model.waitForRun()
        #expect(model.state == .success("Fixed."))
        #expect(h.llm.prompts == ["Fix: abc / abc"])
    }

    @Test func errorsShowTheirMessage() async {
        let h = SettingsHarness(keys: [.openai: "k"])
        h.llm.completion = .failure(.api(provider: .openai, status: 429, apiCode: nil, message: "429: slow down"))
        let model = TryActionModel(actionName: "X", prompt: "%text%", services: h.services)
        model.run()
        await model.waitForRun()
        #expect(model.state == .failure("429: slow down"))
    }
}
