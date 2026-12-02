import AppKit
import SwiftUI

/// The editable Model field with suggestions (HTML `<input list=…>`): an `NSComboBox`. Spec 03 §3.1 "Model".
/// Commits on Return, focus loss or picking a suggestion; any typed id is allowed.
struct ModelComboBox: NSViewRepresentable {
    @Binding var text: String
    let placeholder: String
    let suggestions: [String]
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
        update(box, isTyping: false)
        return box
    }

    func updateNSView(_ box: NSComboBox, context: Context) {
        context.coordinator.parent = self
        update(box, isTyping: context.coordinator.isTyping)
    }

    private func update(_ box: NSComboBox, isTyping: Bool) {
        if box.placeholderString != placeholder { box.placeholderString = placeholder }
        let current = box.objectValues as? [String] ?? []
        if current != suggestions {
            box.removeAllItems()
            box.addItems(withObjectValues: suggestions)
        }
        if !isTyping, box.stringValue != text {
            box.stringValue = text
        }
    }

    @MainActor
    final class Coordinator: NSObject, NSComboBoxDelegate {
        var parent: ModelComboBox?
        /// Between the first keystroke and the end of editing the field owns the text.
        var isTyping = false

        func controlTextDidChange(_ notification: Notification) {
            guard let box = notification.object as? NSComboBox else { return }
            isTyping = true
            parent?.text = box.currentEditor()?.string ?? box.stringValue
        }

        func controlTextDidEndEditing(_ notification: Notification) {
            guard let box = notification.object as? NSComboBox else { return }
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
