import AppKit
import SwiftUI

/// The editable Model field with suggestions (HTML `<input list=…>`): an `NSComboBox`. Spec 03 §3.1 "Model".
/// Commits on Return, focus loss or picking a suggestion; any typed id is allowed.
struct ModelComboBox: NSViewRepresentable {
    @Binding var text: String
    let placeholder: String
    let suggestions: [String]
    /// Whose model the field shows (the provider). When it changes, an edit in progress is dropped (the caller
    /// commits it for the old owner first) and the field shows `text` even while it has focus.
    let owner: AnyHashable
    let onCommit: (String) -> Void

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeNSView(context: Context) -> NSComboBox {
        let box = NSComboBox()
        box.usesDataSource = false
        box.completes = true
        box.isButtonBordered = true
        box.numberOfVisibleItems = 12
        box.font = .systemFont(ofSize: NSFont.systemFontSize)
        box.delegate = context.coordinator
        box.setAccessibilityLabel("Model")
        box.cell?.isScrollable = true
        context.coordinator.parent = self
        context.coordinator.update(box)
        return box
    }

    func updateNSView(_ box: NSComboBox, context: Context) {
        context.coordinator.parent = self
        context.coordinator.update(box)
    }

    @MainActor
    final class Coordinator: NSObject, NSComboBoxDelegate {
        var parent: ModelComboBox?
        /// Between the first keystroke and the end of editing the field owns the text.
        private(set) var isTyping = false
        private var owner: AnyHashable?
        /// Set while an edit is dropped: its end-of-editing callback must not commit.
        private var isDroppingEdit = false

        func update(_ box: NSComboBox) {
            guard let parent else { return }
            if box.placeholderString != parent.placeholder { box.placeholderString = parent.placeholder }
            let current = box.objectValues as? [String] ?? []
            if current != parent.suggestions {
                box.removeAllItems()
                box.addItems(withObjectValues: parent.suggestions)
            }
            if owner != parent.owner {
                let isFirstUpdate = owner == nil
                owner = parent.owner
                if !isFirstUpdate { dropEdit(box) }
            }
            if !isTyping, box.stringValue != parent.text {
                box.stringValue = parent.text
            }
        }

        /// Another provider was selected while the field was being edited: its text belongs to the old one.
        private func dropEdit(_ box: NSComboBox) {
            isTyping = false
            guard box.currentEditor() != nil else { return }
            isDroppingEdit = true
            box.abortEditing()
            isDroppingEdit = false
        }

        func controlTextDidChange(_ notification: Notification) {
            guard let box = notification.object as? NSComboBox else { return }
            isTyping = true
            parent?.text = box.currentEditor()?.string ?? box.stringValue
        }

        func controlTextDidEndEditing(_ notification: Notification) {
            guard let box = notification.object as? NSComboBox, !isDroppingEdit else { return }
            commit(box.stringValue)
        }

        func comboBoxSelectionDidChange(_ notification: Notification) {
            guard let box = notification.object as? NSComboBox,
                  let value = box.objectValueOfSelectedItem as? String else { return }
            box.stringValue = value
            commit(value)
        }

        private func commit(_ value: String) {
            isTyping = false
            parent?.text = value
            parent?.onCommit(value)
        }
    }
}
