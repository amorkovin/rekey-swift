import Foundation

/// Settings › Translator: the three accelerators, the language list and the prompt. Spec 03 §3.3.
///
/// Saves patch only the fields this tab owns (`selectedLanguage` belongs to the translation window).
@MainActor
final class TranslatorSettingsModel: ObservableObject {
    @Published private(set) var shortcut = ""
    @Published private(set) var switchPrev = ""
    @Published private(set) var switchNext = ""
    @Published var list = LanguageListEditor(languages: [])
    @Published private(set) var prompt = ""
    /// A conflict warning, hidden again on the next successful shortcut change.
    @Published private(set) var conflictWarning: String?

    let hotkeyStatus: HotkeyStatusModel
    private let services: SettingsServices
    private let debouncer: Debouncer

    init(services: SettingsServices, hotkeyStatus: HotkeyStatusModel, debouncer: Debouncer = Debouncer()) {
        self.services = services
        self.hotkeyStatus = hotkeyStatus
        self.debouncer = debouncer
    }

    /// Re-reads the translator settings (window opened). A pending prompt edit is saved first.
    func reload() {
        flush()
        let translator = services.settings.settings.translator
        shortcut = translator.shortcut
        switchPrev = translator.switchPrev
        switchNext = translator.switchNext
        prompt = translator.prompt
        list.reload(translator.languages)
        conflictWarning = nil
        hotkeyStatus.refresh()
    }

    // MARK: Shortcuts

    func accelerator(for slot: ShortcutSlot) -> String {
        switch slot {
        case .translator: shortcut
        case .previousLanguage: switchPrev
        case .nextLanguage: switchNext
        case .action: ""
        }
    }

    /// A recorder's `onChange` for `.translator`, `.previousLanguage` or `.nextLanguage`.
    func setShortcut(_ accelerator: String, for slot: ShortcutSlot) -> Bool {
        let settings = services.settings.settings
        if let owner = ShortcutConflicts.owner(of: accelerator, excluding: slot,
                                               actions: settings.actions, translator: settings.translator) {
            conflictWarning = ShortcutConflicts.conflictMessage(accelerator, owner: owner)
            return false
        }
        conflictWarning = nil
        switch slot {
        case .translator:
            shortcut = accelerator
            save { $0.shortcut = accelerator }
        case .previousLanguage:
            switchPrev = accelerator
            save { $0.switchPrev = accelerator }
        case .nextLanguage:
            switchNext = accelerator
            save { $0.switchNext = accelerator }
        case .action:
            return false
        }
        return true
    }

    /// Conflict warning, else the "Open with" registration failure.
    var warning: String? {
        if let conflictWarning { return conflictWarning }
        guard !shortcut.isEmpty, let failure = hotkeyStatus.failure(id: HotkeyBinding.translatorID) else { return nil }
        return ShortcutConflicts.translatorFailureMessage(failure.shortcut)
    }

    var shortcutHasProblem: Bool {
        !shortcut.isEmpty && hotkeyStatus.failure(id: HotkeyBinding.translatorID) != nil
    }

    // MARK: Languages

    /// Applies a list operation and saves `languages` when it reports a change.
    func editList(_ operation: (inout LanguageListEditor) -> Bool) {
        var copy = list
        let changed = operation(&copy)
        list = copy
        if changed { saveLanguages() }
    }

    func saveLanguages() {
        let languages = list.languages
        save { $0.languages = languages }
    }

    // MARK: Prompt

    func setPrompt(_ text: String) {
        guard text != prompt else { return }
        prompt = text
        debouncer.schedule { [weak self] in self?.savePrompt() }
    }

    /// `Restore default`.
    func restoreDefaultPrompt() {
        debouncer.cancel()
        prompt = TranslatorSettings.defaultPrompt
        savePrompt()
    }

    func flush() {
        debouncer.flush()
    }

    private func savePrompt() {
        let prompt = prompt
        save { $0.prompt = prompt }
    }

    private func save(_ change: @escaping (inout TranslatorSettings) -> Void) {
        services.update { change(&$0.translator) }
        hotkeyStatus.refresh()
    }
}
