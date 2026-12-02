import Foundation

/// The Translator tab's language list: selection, inline add/rename, remove, drag and keyboard reorder.
/// Spec 03 §3.3 "Languages". A value type so every rule is unit-testable; the view renders it and the
/// model saves `languages` after each change that returns true.
struct LanguageListEditor: Equatable, Sendable {
    private(set) var items: [String]
    var selection: Int?
    /// The row showing the inline text field.
    private(set) var editing: Int?
    /// The row being edited was just added with "+" (dropped if its name is empty, a duplicate or cancelled).
    private(set) var editingIsNew = false

    init(languages: [String]) {
        items = languages
        selection = languages.isEmpty ? nil : 0
    }

    /// What to save: every non-empty name, in order (a new row still being typed has no name yet).
    var languages: [String] { items.filter { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty } }

    /// Replaces the list (Settings reopened) unless a row is being edited.
    mutating func reload(_ languages: [String]) {
        guard editing == nil, languages != items else { return }
        let selected = selection.flatMap { items.indices.contains($0) ? items[$0] : nil }
        items = languages
        selection = selected.flatMap { languages.firstIndex(of: $0) } ?? (languages.isEmpty ? nil : 0)
    }

    // MARK: Add / rename

    /// "+": appends an empty row in edit mode and selects it.
    mutating func add() {
        if editing != nil { _ = cancelEditing() }
        items.append("")
        selection = items.count - 1
        editing = items.count - 1
        editingIsNew = true
    }

    /// Double-click or Return on the list: rename the row.
    mutating func beginRenaming(at index: Int) {
        guard items.indices.contains(index) else { return }
        selection = index
        editing = index
        editingIsNew = false
    }

    /// Enter or focus loss: trims; an empty name or a case-insensitive duplicate of another language reverts
    /// the rename (a new row is dropped). Returns true when `languages` changed and should be saved.
    @discardableResult
    mutating func commitEditing(_ text: String) -> Bool {
        guard let index = editing, items.indices.contains(index) else {
            editing = nil
            return false
        }
        let name = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let duplicate = items.enumerated().contains { $0.offset != index && $0.element.caseInsensitiveCompare(name) == .orderedSame }
        let isNew = editingIsNew
        editing = nil
        editingIsNew = false
        if name.isEmpty || duplicate {
            if isNew { removeRow(at: index) }
            return false
        }
        guard items[index] != name else { return false }
        items[index] = name
        return true
    }

    /// Esc: leaves the name as it was (a new row is dropped). Returns true if a row was removed.
    @discardableResult
    mutating func cancelEditing() -> Bool {
        guard let index = editing else { return false }
        let isNew = editingIsNew
        editing = nil
        editingIsNew = false
        if isNew, items.indices.contains(index) {
            removeRow(at: index)
            return true
        }
        return false
    }

    // MARK: Remove

    /// "-", Backspace or Delete: removes the selected language without confirmation; the selection moves to
    /// the previous row. Returns true when something was removed.
    @discardableResult
    mutating func removeSelected() -> Bool {
        guard editing == nil, let index = selection, items.indices.contains(index) else { return false }
        removeRow(at: index)
        return true
    }

    private mutating func removeRow(at index: Int) {
        items.remove(at: index)
        selection = items.isEmpty ? nil : max(0, index - 1)
    }

    // MARK: Selection and reorder

    /// Plain ↑/↓: moves the selection, clamped at the ends.
    mutating func moveSelection(by offset: Int) {
        guard !items.isEmpty else { return }
        let current = selection ?? (offset > 0 ? -1 : items.count)
        selection = min(max(current + offset, 0), items.count - 1)
    }

    /// ⌘↑/⌘↓ (or ⌥↑/⌥↓): moves the selected language one row up or down. Returns true when it moved.
    @discardableResult
    mutating func moveSelectedLanguage(by offset: Int) -> Bool {
        guard editing == nil, let index = selection, items.indices.contains(index) else { return false }
        let target = index + offset
        guard items.indices.contains(target) else { return false }
        items.swapAt(index, target)
        selection = target
        return true
    }

    /// Drag and drop: moves the row at `source` so it lands before the row that was at `destination`
    /// (`destination == items.count` = to the end), like `onMove`. The moved row stays selected.
    /// Returns true when the order changed.
    @discardableResult
    mutating func move(from source: Int, to destination: Int) -> Bool {
        guard editing == nil, items.indices.contains(source), (0...items.count).contains(destination) else { return false }
        let target = destination > source ? destination - 1 : destination
        guard target != source else { return false }
        let item = items.remove(at: source)
        items.insert(item, at: target)
        selection = target
        return true
    }
}
