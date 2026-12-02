import Carbon.HIToolbox
import Foundation
import Testing

// Pure logic of the Settings window: conflict checks (spec 03 §2.4), recorder key rules (§2.2),
// the language list (§3.3), the debouncer (§2.7) and key-check texts (§3.1).

struct ShortcutConflictsTests {
    let fix = Action(name: "Fix grammar", shortcut: "Control+Alt+Shift+G", prompt: "%text%")
    let simplify = Action(name: "Simplify", shortcut: "Control+Alt+Shift+S", prompt: "%text%")
    let translator = TranslatorSettings()

    @Test func findsAnotherActionByNormalizedAccelerator() {
        let owner = ShortcutConflicts.owner(of: "Shift+Ctrl+Option+G", excluding: .action(simplify.id),
                                            actions: [fix, simplify], translator: translator)
        #expect(owner == .action(name: "Fix grammar"))
        #expect(ShortcutConflicts.conflictMessage("Control+Alt+Shift+G", owner: owner!)
            == "⌃⌥⇧G is already used by “Fix grammar”.")
    }

    @Test func ignoresTheEditedSlotItself() {
        #expect(ShortcutConflicts.owner(of: "Control+Alt+Shift+G", excluding: .action(fix.id),
                                        actions: [fix, simplify], translator: translator) == nil)
        #expect(ShortcutConflicts.owner(of: "Control+Shift+T", excluding: .translator,
                                        actions: [fix], translator: translator) == nil)
    }

    @Test func allFourKindsCompareAgainstEachOther() {
        #expect(ShortcutConflicts.owner(of: "Control+Shift+T", excluding: .action(fix.id),
                                        actions: [fix], translator: translator) == .translator)
        #expect(ShortcutConflicts.owner(of: "Command+Left", excluding: .action(fix.id),
                                        actions: [fix], translator: translator) == .previousLanguage)
        #expect(ShortcutConflicts.owner(of: "Command+Right", excluding: .previousLanguage,
                                        actions: [fix], translator: translator) == .nextLanguage)
        #expect(ShortcutConflicts.owner(of: "Control+Alt+Shift+G", excluding: .nextLanguage,
                                        actions: [fix], translator: translator) == .action(name: "Fix grammar"))
    }

    @Test func disabledActionsStillOwnTheirShortcut() {
        var disabled = fix
        disabled.enabled = false
        #expect(ShortcutConflicts.owner(of: "Control+Alt+Shift+G", excluding: .translator,
                                        actions: [disabled], translator: translator) == .action(name: "Fix grammar"))
    }

    @Test func emptyNeverConflicts() {
        var empty = fix
        empty.shortcut = ""
        #expect(ShortcutConflicts.owner(of: "", excluding: .translator, actions: [empty], translator: translator) == nil)
    }

    @Test func ownerDescriptions() {
        #expect(ShortcutOwner.translator.description == "the translation window shortcut")
        #expect(ShortcutOwner.previousLanguage.description == "Previous language")
        #expect(ShortcutOwner.nextLanguage.description == "Next language")
        #expect(ShortcutOwner.action(name: "  ").description == "“Untitled”")
    }

    @Test func failureMessages() {
        #expect(ShortcutConflicts.actionFailureMessage("Control+Alt+Shift+G")
            == "⌃⌥⇧G couldn’t be registered — another app may be using it. Pick a different shortcut.")
        #expect(ShortcutConflicts.translatorFailureMessage("Control+Shift+T")
            == "⌃⇧T couldn’t be registered — another app may be using it.")
    }
}

struct RecorderKeyMappingTests {
    private func result(_ code: Int, _ modifiers: KeyModifiers, global: Bool = true) -> RecorderKeyResult {
        RecorderKeyMapping.result(keyCode: UInt16(code), modifiers: modifiers, isGlobal: global)
    }

    @Test func escapeAndTabCancelBackspaceAndDeleteClear() {
        #expect(result(kVK_Escape, []) == .cancel)
        #expect(result(kVK_Tab, []) == .cancel)
        #expect(result(kVK_Delete, []) == .clear)
        #expect(result(kVK_ForwardDelete, []) == .clear)
    }

    @Test func combosAreStoredInCanonicalElectronFormat() {
        #expect(result(kVK_ANSI_G, [.shift, .command, .option, .control]) == .accept("Control+Alt+Shift+Command+G"))
        #expect(result(kVK_ANSI_G, [.control, .option, .shift]) == .accept("Control+Alt+Shift+G"))
        #expect(result(kVK_LeftArrow, [.command]) == .accept("Command+Left"))
        #expect(result(kVK_ANSI_KeypadEnter, [.control]) == .accept("Control+Return"))
        #expect(result(kVK_ANSI_Keypad5, [.control]) == .accept("Control+num5"))
        #expect(result(kVK_Escape, [.control]) == .accept("Control+Escape"))
        #expect(result(kVK_ANSI_W, [.command]) == .accept("Command+W"))
    }

    @Test func needsControlOptionOrCommandUnlessFunctionKey() {
        #expect(result(kVK_ANSI_G, []) == .reject(RecorderKeyMapping.needsModifierMessage))
        #expect(result(kVK_ANSI_G, [.shift]) == .reject(RecorderKeyMapping.needsModifierMessage))
        #expect(RecorderKeyMapping.needsModifierMessage == "Add ⌃, ⌥ or ⌘ — a shortcut without them would block typing")
        #expect(result(kVK_F5, []) == .accept("F5"))
        #expect(result(kVK_F12, [.shift]) == .accept("Shift+F12"))
    }

    @Test func optionOnlyIsRejectedOnlyForGlobalShortcuts() {
        #expect(result(kVK_ANSI_T, [.option]) == .reject(RecorderKeyMapping.optionOnlyMessage))
        #expect(result(kVK_ANSI_T, [.option, .shift]) == .reject(RecorderKeyMapping.optionOnlyMessage))
        #expect(result(kVK_LeftArrow, [.option], global: false) == .accept("Alt+Left"))
        #expect(result(kVK_ANSI_T, [.option, .control]) == .accept("Control+Alt+T"))
    }

    @Test func unnamedKeysKeepListening() {
        #expect(result(kVK_CapsLock, [.control]) == .ignore)
        #expect(result(kVK_Function, [.command]) == .ignore)
    }

    @Test func partialShowsHeldModifiersInOrder() {
        #expect(RecorderKeyMapping.partialSymbols([.command, .control]) == ["⌃", "⌘"])
        #expect(RecorderKeyMapping.partialSymbols([]) == [])
    }
}

struct LanguageListEditorTests {
    @Test func addThenNameAppends() {
        var list = LanguageListEditor(languages: ["English"])
        list.add()
        #expect(list.items == ["English", ""])
        #expect(list.editing == 1 && list.selection == 1)
        #expect(list.languages == ["English"])
        do { let result = list.commitEditing("  German "); #expect(result == true) }
        #expect(list.items == ["English", "German"])
        #expect(list.editing == nil)
    }

    @Test func newRowWithEmptyOrDuplicateNameIsDropped() {
        var list = LanguageListEditor(languages: ["English", "Russian"])
        list.add()
        do { let result = list.commitEditing("   "); #expect(result == false) }
        #expect(list.items == ["English", "Russian"])
        #expect(list.selection == 1)
        list.add()
        do { let result = list.commitEditing("english"); #expect(result == false) }
        #expect(list.items == ["English", "Russian"])
    }

    @Test func escDropsANewRowAndKeepsARenamedOne() {
        var list = LanguageListEditor(languages: ["English"])
        list.add()
        do { let result = list.cancelEditing(); #expect(result == true) }
        #expect(list.items == ["English"])
        list.beginRenaming(at: 0)
        do { let result = list.cancelEditing(); #expect(result == false) }
        #expect(list.items == ["English"])
    }

    @Test func renameRevertsOnEmptyOrDuplicateAndTrims() {
        var list = LanguageListEditor(languages: ["English", "Russian"])
        list.beginRenaming(at: 1)
        do { let result = list.commitEditing(""); #expect(result == false) }
        list.beginRenaming(at: 1)
        do { let result = list.commitEditing("ENGLISH"); #expect(result == false) }
        #expect(list.items == ["English", "Russian"])
        list.beginRenaming(at: 1)
        do { let result = list.commitEditing(" Ukrainian "); #expect(result == true) }
        #expect(list.items == ["English", "Ukrainian"])
        list.beginRenaming(at: 0)
        do { let result = list.commitEditing("English"); #expect(result == false) } // unchanged: nothing to save
        list.beginRenaming(at: 0)
        do { let result = list.commitEditing("english"); #expect(result == true) } // only its own case changes
    }

    @Test func removeSelectsThePreviousRow() {
        var list = LanguageListEditor(languages: ["A", "B", "C"])
        list.selection = 2
        do { let result = list.removeSelected(); #expect(result) }
        #expect(list.items == ["A", "B"] && list.selection == 1)
        list.selection = 0
        do { let result = list.removeSelected(); #expect(result) }
        #expect(list.items == ["B"] && list.selection == 0)
        do { let result = list.removeSelected(); #expect(result) }
        #expect(list.items.isEmpty && list.selection == nil)
        do { let result = list.removeSelected(); #expect(!result) }
    }

    @Test func keyboardReorderMovesTheSelectedRowAndClamps() {
        var list = LanguageListEditor(languages: ["A", "B", "C"])
        list.selection = 0
        do { let result = list.moveSelectedLanguage(by: -1); #expect(!result) }
        do { let result = list.moveSelectedLanguage(by: 1); #expect(result) }
        #expect(list.items == ["B", "A", "C"] && list.selection == 1)
        list.moveSelection(by: 5)
        #expect(list.selection == 2)
        list.moveSelection(by: -1)
        #expect(list.selection == 1)
    }

    @Test func dragMoveUsesInsertionIndexes() {
        var list = LanguageListEditor(languages: ["A", "B", "C", "D"])
        do { let result = list.move(from: 0, to: 2); #expect(result) } // before C
        #expect(list.items == ["B", "A", "C", "D"] && list.selection == 1)
        do { let result = list.move(from: 3, to: 0); #expect(result) }
        #expect(list.items == ["D", "B", "A", "C"] && list.selection == 0)
        do { let result = list.move(from: 0, to: 4); #expect(result) } // to the end
        #expect(list.items == ["B", "A", "C", "D"] && list.selection == 3)
        do { let result = list.move(from: 1, to: 1); #expect(!result) }
        do { let result = list.move(from: 1, to: 2); #expect(!result) } // right after itself
    }

    @Test func reloadKeepsTheSelectedLanguage() {
        var list = LanguageListEditor(languages: ["A", "B"])
        list.selection = 1
        list.reload(["B", "C"])
        #expect(list.selection == 0)
    }
}

@MainActor
struct DebouncerTests {
    @Test func runsOnlyTheLastActionAfterTheDelay() async {
        let sleeper = ManualSleeper()
        let debouncer = Debouncer(sleep: { try await sleeper.sleep($0) })
        var runs: [Int] = []
        debouncer.schedule { runs.append(1) }
        debouncer.schedule { runs.append(2) }
        #expect(debouncer.isPending)
        await sleeper.wake()
        #expect(runs == [2])
        #expect(!debouncer.isPending)
    }

    @Test func flushRunsNowAndOnce() async {
        let sleeper = ManualSleeper()
        let debouncer = Debouncer(sleep: { try await sleeper.sleep($0) })
        var runs = 0
        debouncer.schedule { runs += 1 }
        debouncer.flush()
        #expect(runs == 1)
        await sleeper.wake()
        debouncer.flush()
        #expect(runs == 1)
    }

    @Test func cancelDropsThePendingAction() async {
        let sleeper = ManualSleeper()
        let debouncer = Debouncer(sleep: { try await sleeper.sleep($0) })
        var runs = 0
        debouncer.schedule { runs += 1 }
        debouncer.cancel()
        await sleeper.wake()
        debouncer.flush()
        #expect(runs == 0)
    }

    @Test func realDelayFires() async throws {
        let debouncer = Debouncer(delay: .milliseconds(10))
        var runs = 0
        debouncer.schedule { runs += 1 }
        try await Task.sleep(for: .milliseconds(200))
        #expect(runs == 1)
    }
}

struct KeyCheckStateTests {
    @Test func textsAndTones() {
        #expect(KeyCheckState.notSet.text == "Not set")
        #expect(KeyCheckState.checking.text == "Checking…")
        #expect(KeyCheckState.connected.text == "Connected")
        #expect(KeyCheckState.rejected(.anthropic).text == "Key rejected by Anthropic")
        #expect(KeyCheckState.unreachable(.google).text == "Couldn’t reach Google")
        #expect(KeyCheckState.connected.tone == .ok)
        #expect(KeyCheckState.rejected(.openai).tone == .bad)
        #expect(KeyCheckState.unreachable(.openai).tone == .warn)
        #expect(KeyCheckState.checking.tone == .muted)
    }

    @Test func errorsMapTo401OrUnreachable() {
        #expect(KeyCheckState.from(.api(provider: .openai, status: 401, apiCode: nil, message: "x"), provider: .openai) == .rejected(.openai))
        #expect(KeyCheckState.from(.api(provider: .openai, status: 500, apiCode: nil, message: "x"), provider: .openai) == .unreachable(.openai))
        #expect(KeyCheckState.from(.network(provider: .deepseek, message: "offline"), provider: .deepseek) == .unreachable(.deepseek))
    }
}
