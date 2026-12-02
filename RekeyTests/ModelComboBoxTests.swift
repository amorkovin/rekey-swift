import AppKit
import SwiftUI
import Testing

/// `ModelComboBox`'s coordinator driving a real `NSComboBox` in a window that is never shown.
@MainActor
struct ModelComboBoxTests {
    @Test func typingThenLeavingCommits() throws {
        let h = try ComboHarness(text: "gpt-4o-mini", owner: ProviderID.openai)
        h.type("gpt-typed")
        #expect(h.text == "gpt-typed")
        h.endEditing()
        #expect(h.commits == ["gpt-typed"])
    }

    @Test func anotherOwnerReplacesAnEditInProgressAndNeverCommitsIt() throws {
        let h = try ComboHarness(text: "gpt-4o-mini", owner: ProviderID.openai)
        h.type("gpt-typed")
        // The model committed "gpt-typed" for OpenAI and switched to Anthropic.
        h.update(text: "claude-haiku-5-5", owner: ProviderID.anthropic)
        #expect(h.box.stringValue == "claude-haiku-5-5")
        h.endEditing()
        #expect(h.commits.isEmpty)
        #expect(h.text == "claude-haiku-5-5")
    }

    @Test func whileTypingTheSameOwnerKeepsTheTypedText() throws {
        let h = try ComboHarness(text: "gpt-4o-mini", owner: ProviderID.openai)
        h.type("gpt-typed")
        h.update(text: "gpt-4o-mini", owner: ProviderID.openai, suggestions: ["gpt-4.1"])
        #expect(h.box.currentEditor()?.string == "gpt-typed")
        h.endEditing()
        #expect(h.commits == ["gpt-typed"])
    }
}

@MainActor
private final class ComboHarness {
    let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 260, height: 40), styleMask: [.titled],
                          backing: .buffered, defer: false)
    let box = NSComboBox(frame: NSRect(x: 0, y: 0, width: 220, height: 24))
    let coordinator = ModelComboBox.Coordinator()
    var text: String
    private(set) var commits: [String] = []

    init(text: String, owner: AnyHashable) throws {
        self.text = text
        window.isReleasedWhenClosed = false
        window.contentView?.addSubview(box)
        box.delegate = coordinator
        update(text: text, owner: owner)
        #expect(box.stringValue == text)
        try #require(window.makeFirstResponder(box))
        #expect(!window.isVisible)
    }

    /// What SwiftUI does when the view's inputs change.
    func update(text: String, owner: AnyHashable, suggestions: [String] = []) {
        self.text = text
        coordinator.parent = ModelComboBox(
            text: Binding(get: { [unowned self] in self.text }, set: { [unowned self] in self.text = $0 }),
            placeholder: "",
            suggestions: suggestions,
            owner: owner,
            onCommit: { [unowned self] in commits.append($0) }
        )
        coordinator.update(box)
    }

    func type(_ value: String) {
        guard let editor = box.currentEditor() as? NSTextView else { return }
        editor.selectAll(nil)
        editor.insertText(value, replacementRange: NSRange(location: NSNotFound, length: 0))
    }

    func endEditing() {
        window.makeFirstResponder(nil)
    }
}
