import AppKit
import Testing

/// The saved-key mask of `APIKeyField`. The field tests drive the real mask field's field editor in a window
/// that is never ordered on screen. Paste goes through `readSelection(from:)` with a private pasteboard (what
/// `paste:` calls), so the user's clipboard is never touched.
@MainActor
struct SavedKeyMaskTests {
    static let mask = SavedKeyMask.mask(last4: "3LoA")
    static let maskLength = (mask as NSString).length

    @Test func maskIsBulletsPlusLastFour() {
        #expect(Self.mask == "••••••••••••3LoA")
    }

    @Test func newKeyIsTheReplacementOrEmpty() {
        #expect(SavedKeyMask.newKey(replacement: "sk-NEW") == "sk-NEW")
        #expect(SavedKeyMask.newKey(replacement: "") == "")
        #expect(SavedKeyMask.newKey(replacement: nil) == "")
    }

    // MARK: The field

    @Test func pasteInsideTheMaskKeepsOnlyThePastedKey() throws {
        // The old text diff returned "sk-NEW3LoA" here (the saved key's last four leaked into the new key).
        for caret in [0, 5, 12, Self.maskLength] {
            let field = try MaskFieldHarness()
            field.select(NSRange(location: caret, length: 0))
            field.paste("sk-NEW")
            #expect(field.typed == ["sk-NEW"], "caret at \(caret)")
            #expect(field.secureText == "sk-NEW")
            #expect(field.showsSecureField)
        }
    }

    @Test func selectAllThenPasteOrTypeReplacesTheKey() throws {
        let pasted = try MaskFieldHarness()
        pasted.select(NSRange(location: 0, length: Self.maskLength))
        pasted.paste("sk-proj-newKeyA")
        #expect(pasted.typed == ["sk-proj-newKeyA"])

        let typed = try MaskFieldHarness()
        typed.select(NSRange(location: 0, length: Self.maskLength))
        typed.type("s")
        #expect(typed.typed == ["s"])
        #expect(typed.secureText == "s")
    }

    @Test func typingAnywhereKeepsOnlyTheTypedCharacter() throws {
        for caret in [0, 7, Self.maskLength] {
            let field = try MaskFieldHarness()
            field.select(NSRange(location: caret, length: 0))
            field.type("s")
            #expect(field.typed == ["s"], "caret at \(caret)")
        }
    }

    @Test func aPastedKeyEndingInTheMaskCharactersStaysWhole() throws {
        let field = try MaskFieldHarness()
        field.select(NSRange(location: 0, length: Self.maskLength))
        field.paste("sk-ant-abc3LoA")
        #expect(field.typed == ["sk-ant-abc3LoA"])

        let atEnd = try MaskFieldHarness()
        atEnd.select(NSRange(location: Self.maskLength, length: 0))
        atEnd.paste("sk-ant-abc3LoA")
        #expect(atEnd.typed == ["sk-ant-abc3LoA"])
    }

    @Test func deletingAnyPartClearsTheKey() throws {
        let cases: [(String, NSRange, Bool)] = [
            ("backspace at the end", NSRange(location: Self.maskLength, length: 0), true),
            ("backspace inside", NSRange(location: 6, length: 0), true),
            ("forward delete at the start", NSRange(location: 0, length: 0), false),
            ("select all + delete", NSRange(location: 0, length: Self.maskLength), true),
            ("tail selection + delete", NSRange(location: 6, length: Self.maskLength - 6), false),
        ]
        for (name, selection, backward) in cases {
            let field = try MaskFieldHarness()
            field.select(selection)
            if backward { field.deleteBackward() } else { field.deleteForward() }
            #expect(field.typed == [""], "\(name)")
            #expect(field.secureText == "", "\(name)")
            #expect(field.showsSecureField, "\(name)")
        }
    }

    @Test func typingAfterTheSwapEditsTheNewKey() throws {
        let field = try MaskFieldHarness()
        field.select(NSRange(location: 3, length: 0))
        field.paste("sk-NEW")
        field.type("X")
        #expect(field.typed == ["sk-NEW", "sk-NEWX"])
    }

    @Test func untouchedKeepsTheSavedKey() throws {
        let field = try MaskFieldHarness()
        #expect(field.typed.isEmpty)
        #expect(!field.showsSecureField)
        #expect(field.view.maskField.stringValue == Self.mask)
    }
}

/// An `APIKeyFieldView` with its coordinator in a window that is never shown, editing the mask.
@MainActor
private final class MaskFieldHarness {
    let window: NSWindow
    let view = APIKeyFieldView(frame: NSRect(x: 0, y: 0, width: 220, height: 24))
    let coordinator = APIKeyFieldCoordinator()
    /// Every value the field reported for `newKey`.
    private(set) var typed: [String] = []

    init() throws {
        window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 240, height: 40), styleMask: [.titled],
                          backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView?.addSubview(view)
        coordinator.attach(to: view)
        coordinator.onTypedChange = { [unowned self] in typed.append($0) }
        coordinator.reset(hint: KeyHint(hasKey: true, last4: "3LoA"))
        try #require(window.makeFirstResponder(view.maskField))
        try #require(editor != nil)
        #expect(!window.isVisible)
    }

    /// The field editor of whichever field is being edited.
    var editor: NSTextView? { window.firstResponder as? NSTextView }
    var showsSecureField: Bool { view.maskField.isHidden && !view.secureField.isHidden }
    var secureText: String { view.secureField.currentEditor()?.string ?? view.secureField.stringValue }

    func select(_ range: NSRange) { editor?.selectedRange = range }

    func type(_ text: String) {
        editor?.insertText(text, replacementRange: NSRange(location: NSNotFound, length: 0))
    }

    /// What `paste:` does, from a private pasteboard.
    func paste(_ text: String) {
        let pasteboard = NSPasteboard(name: NSPasteboard.Name("com.andreymorkovin.rekey.tests.\(UUID().uuidString)"))
        defer { pasteboard.releaseGlobally() }
        pasteboard.clearContents()
        pasteboard.setString(text, forType: .string)
        _ = editor?.readSelection(from: pasteboard)
    }

    func deleteBackward() { editor?.deleteBackward(nil) }
    func deleteForward() { editor?.deleteForward(nil) }
}
