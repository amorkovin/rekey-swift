import Foundation
import Testing

private let newShapeConfig = """
{
\t"general": {
\t\t"provider": "anthropic",
\t\t"models": { "anthropic": " claude-sonnet-5-5 ", "openai": "gpt-4o" },
\t\t"showIndicator": false,
\t\t"restoreClipboard": true,
\t\t"playSound": true,
\t\t"model": "gpt-4o"
\t},
\t"actions": [
\t\t{ "id": "11111111-2222-4333-8444-555555555555", "name": "Fix grammar", "shortcut": "Control+Shift+Alt+G", "prompt": "Fix: %text%", "mode": "replace", "enabled": true },
\t\t{ "id": "AAAAAAAA-BBBB-4CCC-8DDD-EEEEEEEEEEEE", "name": "   ", "shortcut": "Command+Left", "prompt": "Explain: %text%", "mode": "window", "enabled": false },
\t\t{ "id": "99999999-8888-4777-8666-555555555555", "name": "Copy it", "mode": "bogus" }
\t],
\t"preferencesTextareaTranslator": {
\t\t"shortcut": "Control+Shift+T",
\t\t"languages": ["German", "French"],
\t\t"prompt": "To %lang%: %text%",
\t\t"selectedLanguage": "French",
\t\t"switchPrev": "Command+Up",
\t\t"switchNext": "Command+Down"
\t},
\t"paused": true,
\t"apiKeys": { "app": "AAAA", "dev": "BBBB" },
\t"providerKeys": { "deepseek": { "app": "CCCC" } }
}
"""

private let oldShapeConfig = """
{
\t"general": { "model": "gpt-4.1-mini", "showIndicator": true },
\t"promptsSettings": [
\t\t{ "shortcut": "Control+Alt+Shift+E", "prompt": "Please translate this text to english: %text%" },
\t\t{ "shortcut": "Control+Alt+Shift+X", "prompt": "Do something odd: %text%" }
\t],
\t"openAiApiKey": "plain"
}
"""

private struct Sandbox {
    let root: URL
    var ownDir: URL { root.appendingPathComponent("Rekey") }
    var ownFile: URL { ownDir.appendingPathComponent("settings.json") }
    var electronFile: URL { root.appendingPathComponent("electron/config.json") }

    init() throws {
        root = FileManager.default.temporaryDirectory.appendingPathComponent("rekey-tests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: root.appendingPathComponent("electron"), withIntermediateDirectories: true)
    }

    func writeElectron(_ text: String) throws {
        try text.write(to: electronFile, atomically: true, encoding: .utf8)
    }

    @MainActor func store() -> SettingsStore {
        SettingsStore(directory: ownDir, electronConfigURL: electronFile)
    }

    func cleanup() { try? FileManager.default.removeItem(at: root) }
}

@MainActor
struct SettingsStoreTests {
    @Test func firstLaunchWithoutAnyFilesCreatesDefaults() throws {
        let box = try Sandbox(); defer { box.cleanup() }
        let store = box.store()
        #expect(store.load() == .createdDefaults)
        #expect(store.settings.actions.count == 4)
        #expect(FileManager.default.fileExists(atPath: box.ownFile.path))
    }

    @Test func importsNewShapePreservingIdsAndAccelerators() throws {
        let box = try Sandbox(); defer { box.cleanup() }
        try box.writeElectron(newShapeConfig)
        let store = box.store()
        #expect(store.load() == .importedFromElectron)
        let s = store.settings
        #expect(s.general.provider == .anthropic)
        #expect(s.general.model(for: .anthropic) == "claude-sonnet-5-5")
        #expect(s.general.model(for: .openai) == "gpt-4o")
        #expect(s.general.model(for: .google) == ProviderID.google.defaultModel)
        #expect(!s.general.showIndicator && s.general.playSound && s.general.restoreClipboard)
        #expect(s.paused)
        #expect(!s.onboardingDone) // keys are not imported: the wizard shows once

        #expect(s.actions.count == 3)
        #expect(s.actions[0].id == UUID(uuidString: "11111111-2222-4333-8444-555555555555"))
        #expect(s.actions[0].shortcut == "Control+Shift+Alt+G")
        #expect(s.actions[1].id == UUID(uuidString: "AAAAAAAA-BBBB-4CCC-8DDD-EEEEEEEEEEEE"))
        #expect(s.actions[1].name == "Action 2")
        #expect(s.actions[1].mode == .window && !s.actions[1].enabled)
        #expect(s.actions[1].shortcut == "Command+Left")
        #expect(s.actions[2].mode == .replace && s.actions[2].enabled && s.actions[2].prompt == "")

        #expect(s.translator.languages == ["German", "French"])
        #expect(s.translator.selectedLanguage == "French")
        #expect(s.translator.switchPrev == "Command+Up")
    }

    @Test func importsOldShape() throws {
        let box = try Sandbox(); defer { box.cleanup() }
        try box.writeElectron(oldShapeConfig)
        let store = box.store()
        #expect(store.load() == .importedFromElectron)
        let s = store.settings
        #expect(s.general.provider == .openai)
        #expect(s.general.model(for: .openai) == "gpt-4.1-mini")
        #expect(s.actions.map(\.name) == ["Translate to English", "Action 2"])
        #expect(s.actions.map(\.shortcut) == ["Control+Alt+Shift+E", "Control+Alt+Shift+X"])
        #expect(s.actions.allSatisfy { $0.mode == .replace && $0.enabled })
        #expect(s.translator == TranslatorSettings())
        #expect(!s.onboardingDone)
    }

    @Test func importDoesNotModifyElectronFileAndRunsOnce() throws {
        let box = try Sandbox(); defer { box.cleanup() }
        try box.writeElectron(newShapeConfig)
        let before = try Data(contentsOf: box.electronFile)
        let store = box.store()
        store.load()
        try store.update { $0.general.playSound = false }
        #expect(try Data(contentsOf: box.electronFile) == before)

        // A later change to the Electron file is ignored: own file exists now.
        try box.writeElectron(oldShapeConfig)
        let second = box.store()
        #expect(second.load() == .loaded)
        #expect(second.settings.general.provider == .anthropic)
        #expect(!second.settings.general.playSound)
    }

    @Test func corruptElectronConfigFallsBackToDefaults() throws {
        let box = try Sandbox(); defer { box.cleanup() }
        try box.writeElectron("{ not json")
        #expect(box.store().load() == .createdDefaults)
        try box.writeElectron("[1,2,3]")
        try? FileManager.default.removeItem(at: box.ownDir)
        #expect(box.store().load() == .createdDefaults)
    }

    @Test func corruptOwnFileIsMovedAsideAndDefaultsUsed() throws {
        let box = try Sandbox(); defer { box.cleanup() }
        try FileManager.default.createDirectory(at: box.ownDir, withIntermediateDirectories: true)
        try "garbage".write(to: box.ownFile, atomically: true, encoding: .utf8)
        let store = box.store()
        guard case .recoveredFromCorruptFile(let backup) = store.load() else {
            Issue.record("expected recovery"); return
        }
        #expect(FileManager.default.fileExists(atPath: backup))
        #expect(store.settings.actions.count == 4)
        #expect(box.store().load() == .loaded)
    }

    @Test func saveRoundTripsAndNotifiesObservers() throws {
        let box = try Sandbox(); defer { box.cleanup() }
        let store = box.store()
        store.load()
        var seen: [AppSettings] = []
        let token = store.observe { seen.append($0) }
        try store.update {
            $0.general.provider = .google
            $0.actions[0].name = "  "
        }
        #expect(seen.count == 1)
        #expect(seen[0].actions[0].name == "Action 1")
        let reloaded = box.store()
        reloaded.load()
        #expect(reloaded.settings == store.settings)
        #expect(reloaded.settings.general.provider == .google)
        token.cancel()
        try store.update { $0.paused = true }
        #expect(seen.count == 1)
    }

    @Test func observersAreNotifiedEvenWhenWriteFails() throws {
        let box = try Sandbox(); defer { box.cleanup() }
        // Make the settings directory a regular file so writes fail.
        try "x".write(to: box.ownDir, atomically: true, encoding: .utf8)
        let store = box.store()
        var count = 0
        let token = store.observe { _ in count += 1 }
        #expect(throws: (any Error).self) { try store.update { $0.paused = true } }
        #expect(count == 1)
        #expect(store.settings.paused)
        _ = token
    }

    @Test func reimportReplacesActionsTranslatorAndGeneral() throws {
        let box = try Sandbox(); defer { box.cleanup() }
        let store = box.store()
        store.load()
        #expect(try store.importFromElectron() == false)
        try box.writeElectron(newShapeConfig)
        try store.update { $0.onboardingDone = true; $0.paused = false }
        #expect(try store.importFromElectron())
        #expect(store.settings.actions.count == 3)
        #expect(store.settings.general.provider == .anthropic)
        #expect(!store.settings.paused)
    }

    @Test func nameFromPromptMatchesElectronRegex() {
        #expect(ElectronConfigImporter.nameFromPrompt("translate the text to ukrainian", index: 0) == "Translate to Ukrainian")
        #expect(ElectronConfigImporter.nameFromPrompt("Rewrite", index: 4) == "Action 5")
    }

    @Test func emptyTranslatorPrefsFallBackToDefaultsButEmptyShortcutIsKept() {
        let empty = #"{"preferencesTextareaTranslator": {"shortcut": "", "languages": [], "prompt": ""}}"#
        #expect(ElectronConfigImporter.parse(Data(empty.utf8))?.translator == TranslatorSettings())
        let noShortcut = #"{"preferencesTextareaTranslator": {"shortcut": "", "languages": ["German"], "prompt": ""}}"#
        #expect(ElectronConfigImporter.parse(Data(noShortcut.utf8))?.translator.shortcut == "")
    }

    /// Keys are not imported, so the first Swift launch always runs the wizard (spec 01 §1.8, Swift port note).
    @Test func importedOnboardingIsNeverDone() {
        let configs = [
            #"{"general": {}}"#,
            #"{"onboardingDone": true, "providerKeys": {"openai": {"app": "AAAA"}}}"#,
            #"{"openAiApiKey": "plain"}"#,
            #"{"apiKeys": {"app": "AAAA"}}"#,
        ]
        for cfg in configs {
            #expect(ElectronConfigImporter.parse(Data(cfg.utf8))?.onboardingDone == false, "\(cfg)")
        }
    }
}
