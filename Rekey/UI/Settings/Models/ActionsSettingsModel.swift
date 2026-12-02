import Foundation

/// Settings › Actions: the action list and the editor of the selected action. Spec 03 §3.2.
///
/// Holds a working copy of `actions`. Name and prompt edits update it at once (the list shows the new name)
/// and are saved after 400 ms, flushed on blur, selection change, add/remove and window close; every other
/// change is saved immediately. A save writes the whole array through `SettingsStoring`, whose observer
/// re-registers the hotkeys; the failures are then read back from `HotkeyStatusModel`.
@MainActor
final class ActionsSettingsModel: ObservableObject {
    @Published private(set) var actions: [Action] = []
    @Published private(set) var selectedID: UUID?
    /// `⌃⌥⇧G is already used by “Fix grammar”.` until the next successful shortcut change or selection change.
    @Published private(set) var conflictWarning: String?
    /// The model actions use, for `Uses the model from General (<model>)`.
    @Published private(set) var activeModel = ""

    let hotkeyStatus: HotkeyStatusModel
    private let services: SettingsServices
    private let debouncer: Debouncer

    init(services: SettingsServices, hotkeyStatus: HotkeyStatusModel, debouncer: Debouncer = Debouncer()) {
        self.services = services
        self.hotkeyStatus = hotkeyStatus
        self.debouncer = debouncer
    }

    // MARK: Loading

    /// Re-reads the actions (window opened). Pending edits are saved first.
    func reload() {
        flush()
        let settings = services.settings.settings
        actions = settings.actions
        if selectedID.map({ id in !actions.contains { $0.id == id } }) ?? true {
            selectedID = actions.first?.id
        }
        conflictWarning = nil
        syncFromSettings(settings)
        hotkeyStatus.refresh()
    }

    /// A settings change (ours or the menu's): only the model name is taken over; the working copy of the
    /// actions is ours.
    func syncFromSettings(_ settings: AppSettings) {
        let model = settings.general.activeModel
        if activeModel != model { activeModel = model }
    }

    // MARK: Selection

    var selectedAction: Action? {
        selectedID.flatMap { id in actions.first { $0.id == id } }
    }

    private var selectedIndex: Int? {
        selectedID.flatMap { id in actions.firstIndex { $0.id == id } }
    }

    func select(_ id: UUID?) {
        guard id != selectedID else { return }
        flush()
        conflictWarning = nil
        selectedID = id
    }

    /// ↑/↓ in the list.
    func moveSelection(by offset: Int) {
        guard !actions.isEmpty else { return }
        let current = selectedIndex ?? (offset > 0 ? -1 : actions.count)
        select(actions[min(max(current + offset, 0), actions.count - 1)].id)
    }

    // MARK: Add / remove

    /// "+": appends `Action.newAction()`, selects and saves it. Returns its id (the view focuses Name).
    @discardableResult
    func add() -> UUID {
        flush()
        let action = Action.newAction()
        actions.append(action)
        conflictWarning = nil
        selectedID = action.id
        save()
        return action.id
    }

    /// "-" after the confirmation: removes the action and selects the previous one.
    func remove(_ id: UUID) {
        flush()
        guard let index = actions.firstIndex(where: { $0.id == id }) else { return }
        actions.remove(at: index)
        conflictWarning = nil
        selectedID = actions.isEmpty ? nil : actions[max(0, index - 1)].id
        save()
    }

    /// `Remove the action “<name>”?`
    static func removeConfirmation(for action: Action) -> String {
        "Remove the action “\(displayName(action.name))”?"
    }

    /// The list shows `Untitled` for an empty name.
    static func displayName(_ name: String) -> String {
        name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "Untitled" : name
    }

    // MARK: Editing the selected action

    /// Live name edit; saved after the debounce.
    func setName(_ name: String) {
        edit(debounced: true) { $0.name = name }
    }

    /// Live prompt edit; saved after the debounce.
    func setPrompt(_ prompt: String) {
        edit(debounced: true) { $0.prompt = prompt }
    }

    func setMode(_ mode: ResultMode) {
        edit(debounced: false) { $0.mode = mode }
    }

    func setEnabled(_ enabled: Bool) {
        edit(debounced: false) { $0.enabled = enabled }
    }

    /// The recorder's `onChange`: rejected (false, with a warning) when another shortcut of Rekey uses the
    /// combo; otherwise stored and saved right away. "" clears the shortcut.
    func setShortcut(_ accelerator: String) -> Bool {
        guard let action = selectedAction else { return false }
        if let owner = ShortcutConflicts.owner(of: accelerator, excluding: .action(action.id),
                                               actions: actions, translator: services.settings.settings.translator) {
            conflictWarning = ShortcutConflicts.conflictMessage(accelerator, owner: owner)
            return false
        }
        conflictWarning = nil
        edit(debounced: false) { $0.shortcut = accelerator }
        return true
    }

    /// The registration failure of an action's shortcut, if any (tooltip in the list).
    func hasRegistrationFailure(_ action: Action) -> Bool {
        hotkeyStatus.failure(id: action.id.uuidString) != nil
    }

    /// The warning under the editor box: a conflict, else (for an enabled action) a registration failure.
    var warning: String? {
        if let conflictWarning { return conflictWarning }
        guard let action = selectedAction, action.enabled, !action.shortcut.isEmpty,
              let failure = hotkeyStatus.failure(id: action.id.uuidString) else { return nil }
        return ShortcutConflicts.actionFailureMessage(failure.shortcut)
    }

    /// Whether the recorder shows the problem (warn) border.
    var shortcutHasProblem: Bool {
        guard let action = selectedAction, action.enabled else { return false }
        return hotkeyStatus.failure(id: action.id.uuidString) != nil
    }

    /// `Uses the model from General (<model>)`.
    var modelNote: String { "Uses the model from General (\(activeModel))" }

    /// Whether the prompt has the `%text%` placeholder (the hint turns into a warning otherwise).
    static func promptHasPlaceholder(_ prompt: String) -> Bool {
        prompt.contains(PromptTemplate.textPlaceholder)
    }

    private func edit(debounced: Bool, _ change: (inout Action) -> Void) {
        guard let index = selectedIndex else { return }
        var action = actions[index]
        change(&action)
        guard action != actions[index] else { return }
        actions[index] = action
        if debounced {
            debouncer.schedule { [weak self] in self?.save() }
        } else {
            debouncer.cancel()
            save()
        }
    }

    // MARK: Saving

    /// Saves a pending name/prompt edit now.
    func flush() {
        debouncer.flush()
    }

    var hasPendingEdits: Bool { debouncer.isPending }

    private func save() {
        let actions = actions
        services.update { $0.actions = actions }
        hotkeyStatus.refresh()
    }
}
