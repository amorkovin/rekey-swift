import AppKit
import SwiftUI

/// The write-only API key field shared by Settings › General and onboarding. Spec 03 §3.1 "API key",
/// with the owner's 2026-12 change: a saved key is shown as editable text, not as a placeholder.
///
/// - No key saved: an empty secure field with the provider's placeholder (`sk-proj-…`).
/// - Key saved: plain text `••••••••••••` + last four characters (`SavedKeyMask`). Untouched, it keeps
///   the saved key (`newKey` stays ""). The first edit swaps to the secure field holding only what that edit
///   typed or pasted, wherever the caret or selection was (⌘A + paste replaces the key; deleting any part
///   clears the field). See `SavedKeyMaskField`.
/// - The placeholder is drawn by an own label that hides as soon as there is text: the native
///   `NSSecureTextField.placeholderString` stayed drawn under the bullets while typing on macOS 27.
/// - The stored key is never read back: the field only knows `hint`.
///
/// When `hint` changes (another provider, a key was saved) or the caller sets `newKey` to "" after
/// saving, the field resets to the mask (or to empty). A key the user is typing survives a `hint`
/// change.
struct APIKeyField: View {
    private let hint: KeyHint
    private let placeholder: String
    @Binding private var newKey: String
    private let onSubmit: () -> Void
    private let onEndEditing: () -> Void
    private let accessibilityLabel: String

    /// - Parameters:
    ///   - hint: the saved-key hint of the selected provider.
    ///   - placeholder: the provider's `keyPlaceholder`, shown when the field is empty.
    ///   - newKey: what the user typed or pasted; "" while the saved key is untouched or the field is empty.
    ///   - onSubmit: Return.
    ///   - onEndEditing: the field lost focus without Return (Settings commits the key then too).
    ///   - accessibilityLabel: VoiceOver label of the field.
    init(
        hint: KeyHint,
        placeholder: String,
        newKey: Binding<String>,
        onSubmit: @escaping () -> Void = {},
        onEndEditing: @escaping () -> Void = {},
        accessibilityLabel: String = "API key"
    ) {
        self.hint = hint
        self.placeholder = placeholder
        _newKey = newKey
        self.onSubmit = onSubmit
        self.onEndEditing = onEndEditing
        self.accessibilityLabel = accessibilityLabel
    }

    var body: some View {
        APIKeyFieldRepresentable(
            hint: hint,
            placeholder: placeholder,
            newKey: $newKey,
            onSubmit: onSubmit,
            onEndEditing: onEndEditing,
            accessibilityLabel: accessibilityLabel
        )
    }
}

/// The editable stand-in for a saved key.
enum SavedKeyMask {
    static let bullets = "••••••••••••"

    static func mask(last4: String) -> String { bullets + last4 }

    /// The new key after the user's first edit of the mask: the edit's replacement string (what was typed or
    /// pasted, wherever the caret or selection was), "" for a deletion. Nothing of the mask is kept, so the
    /// old last four characters can't leak into the new key. Nil (no edit was recorded) also gives "".
    static func newKey(replacement: String?) -> String {
        replacement ?? ""
    }
}

/// The mask's text field. It records the replacement string of each user edit from its field editor:
/// `NSTextField` is the field editor's delegate, and every user edit (typing, `paste:`, drag and drop,
/// Backspace/Delete, undo) asks `textView(_:shouldChangeTextIn:replacementString:)` before changing the
/// text; `controlTextDidChange` follows. Diffing the text before and after can't tell where a paste went.
final class SavedKeyMaskField: NSTextField {
    /// The replacement string of the last user edit; nil until the user edits.
    private(set) var lastReplacement: String?

    /// Returns the last edit's replacement and forgets it.
    func takeLastReplacement() -> String? {
        defer { lastReplacement = nil }
        return lastReplacement
    }

    private typealias ShouldChange = @convention(c) (AnyObject, Selector, NSTextView, NSRange, NSString?) -> Bool

    /// `NSTextField` implements this privately (it is not in the SDK headers), so it is not a Swift `override`;
    /// the superclass implementation still runs when it exists.
    @objc(textView:shouldChangeTextInRange:replacementString:)
    func fieldEditor(_ textView: NSTextView, shouldChangeTextIn range: NSRange, replacementString: String?) -> Bool {
        if let replacementString { lastReplacement = replacementString } // nil: attributes only
        let selector = #selector(fieldEditor(_:shouldChangeTextIn:replacementString:))
        guard NSTextField.instancesRespond(to: selector),
              let implementation = class_getMethodImplementation(NSTextField.self, selector) else { return true }
        let superShouldChange = unsafeBitCast(implementation, to: ShouldChange.self)
        return superShouldChange(self, selector, textView, range, replacementString as NSString?)
    }
}

// MARK: - AppKit implementation

private struct APIKeyFieldRepresentable: NSViewRepresentable {
    let hint: KeyHint
    let placeholder: String
    @Binding var newKey: String
    let onSubmit: () -> Void
    let onEndEditing: () -> Void
    let accessibilityLabel: String

    func makeCoordinator() -> APIKeyFieldCoordinator { APIKeyFieldCoordinator() }

    func makeNSView(context: Context) -> APIKeyFieldView {
        let view = APIKeyFieldView()
        let coordinator = context.coordinator
        coordinator.attach(to: view)
        coordinator.onTypedChange = { [weak coordinator] typed in coordinator?.binding?.wrappedValue = typed }
        coordinator.update(from: self)
        coordinator.reset(hint: hint)
        return view
    }

    func updateNSView(_ view: APIKeyFieldView, context: Context) {
        context.coordinator.update(from: self)
    }

    func sizeThatFits(_ proposal: ProposedViewSize, nsView: APIKeyFieldView, context: Context) -> CGSize? {
        CGSize(width: proposal.width ?? 220, height: proposal.height ?? nsView.intrinsicContentSize.height)
    }
}

/// Not private so tests can drive the field in an off-screen window.
@MainActor
final class APIKeyFieldCoordinator: NSObject, NSTextFieldDelegate {
    weak var view: APIKeyFieldView?
    var binding: Binding<String>?
    var onTypedChange: (String) -> Void = { _ in }
    private var onSubmit: () -> Void = {}
    private var onEndEditing: () -> Void = {}
    private var hint = KeyHint.none
    /// The mask as shown before the edit (`maskField.stringValue` already holds the edited text while editing).
    private var mask = ""
    /// Delegate callbacks caused by our own field swaps and resets are not user actions.
    private var suppressCallbacks = false

    func attach(to view: APIKeyFieldView) {
        self.view = view
        view.maskField.delegate = self
        view.secureField.delegate = self
    }

    fileprivate func update(from config: APIKeyFieldRepresentable) {
        binding = config.$newKey
        onSubmit = config.onSubmit
        onEndEditing = config.onEndEditing
        guard let view else { return }
        view.placeholderLabel.stringValue = config.placeholder
        view.secureField.setAccessibilityPlaceholderValue(config.placeholder)
        view.maskField.setAccessibilityLabel(config.accessibilityLabel)
        view.secureField.setAccessibilityLabel(config.accessibilityLabel)

        let hintChanged = config.hint != hint
        let clearedByCaller = config.newKey.isEmpty && !typedText.isEmpty
        if (hintChanged || clearedByCaller) && config.newKey.isEmpty {
            reset(hint: config.hint)
        } else if hintChanged {
            hint = config.hint // keep the key being typed
        }
        updatePlaceholderVisibility()
    }

    /// Shows the saved key as the mask, or an empty secure field when there is none.
    func reset(hint: KeyHint) {
        guard let view else { return }
        self.hint = hint
        suppressCallbacks = true
        defer { suppressCallbacks = false }
        if view.secureField.currentEditor() != nil { view.secureField.abortEditing() }
        if view.maskField.currentEditor() != nil { view.maskField.abortEditing() }
        _ = view.maskField.takeLastReplacement()
        view.secureField.stringValue = ""
        mask = hint.hasKey ? SavedKeyMask.mask(last4: hint.last4) : ""
        view.maskField.stringValue = mask
        view.maskField.setAccessibilityValueDescription(
            hint.hasKey ? "A key ending in \(hint.last4) is saved. Type a new key to replace it." : "No key saved")
        view.showMask(hint.hasKey)
        updatePlaceholderVisibility()
    }

    /// While editing, the typed text lives in the field editor.
    private var typedText: String {
        guard let field = view?.secureField, !field.isHidden else { return "" }
        return field.currentEditor()?.string ?? field.stringValue
    }

    private func updatePlaceholderVisibility() {
        guard let view else { return }
        view.placeholderLabel.isHidden = !view.maskField.isHidden || !typedText.isEmpty
    }

    // MARK: NSTextFieldDelegate

    func controlTextDidChange(_ notification: Notification) {
        guard let view, !suppressCallbacks else { return }
        if (notification.object as? NSTextField) === view.maskField {
            // The user edited the mask: the saved key is being replaced. Move what they typed or pasted into the
            // secure field.
            let typed = SavedKeyMask.newKey(replacement: view.maskField.takeLastReplacement())
            suppressCallbacks = true
            view.showMask(false)
            view.secureField.stringValue = typed
            view.window?.makeFirstResponder(view.secureField)
            view.secureField.currentEditor()?.selectedRange = NSRange(location: (typed as NSString).length, length: 0)
            view.maskField.stringValue = mask
            suppressCallbacks = false
            onTypedChange(typed)
        } else {
            onTypedChange(typedText)
        }
        updatePlaceholderVisibility()
    }

    func controlTextDidEndEditing(_ notification: Notification) {
        guard !suppressCallbacks else { return }
        let movement = (notification.userInfo?["NSTextMovement"] as? Int).flatMap(NSTextMovement.init(rawValue:))
        if movement == .return {
            onSubmit()
        } else if (notification.object as? NSTextField) === view?.secureField {
            onEndEditing()
        }
    }
}

/// Mask field + secure field (one visible at a time) + own placeholder label.
final class APIKeyFieldView: NSView {
    let maskField = SavedKeyMaskField()
    let secureField = NSSecureTextField()
    let placeholderLabel = PassThroughLabel(labelWithString: "")

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        for field in [maskField, secureField] as [NSTextField] {
            field.bezelStyle = .roundedBezel
            field.isBezeled = true
            field.isEditable = true
            field.isSelectable = true
            field.usesSingleLineMode = true
            field.lineBreakMode = .byClipping
            field.cell?.isScrollable = true
            field.font = .systemFont(ofSize: NSFont.systemFontSize)
            field.focusRingType = .default
            addSubview(field)
        }
        secureField.placeholderString = nil
        maskField.contentType = nil
        placeholderLabel.font = maskField.font
        placeholderLabel.textColor = .placeholderTextColor
        placeholderLabel.lineBreakMode = .byTruncatingTail
        placeholderLabel.setAccessibilityElement(false)
        addSubview(placeholderLabel)
        showMask(false)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    func showMask(_ show: Bool) {
        maskField.isHidden = !show
        secureField.isHidden = show
    }

    override var intrinsicContentSize: NSSize {
        NSSize(width: NSView.noIntrinsicMetric, height: secureField.intrinsicContentSize.height)
    }

    override func layout() {
        super.layout()
        let height = secureField.intrinsicContentSize.height
        let frame = NSRect(x: 0, y: ((bounds.height - height) / 2).rounded(), width: bounds.width, height: height)
        maskField.frame = frame
        secureField.frame = frame
        // Align the placeholder with where the secure field draws its text.
        let textRect = secureField.cell?.drawingRect(forBounds: secureField.bounds) ?? secureField.bounds.insetBy(dx: 4, dy: 3)
        let labelHeight = placeholderLabel.intrinsicContentSize.height
        placeholderLabel.frame = NSRect(
            x: frame.minX + textRect.minX + 2,
            y: frame.minY + (frame.height - labelHeight) / 2,
            width: max(0, textRect.width - 4),
            height: labelHeight
        )
    }
}

/// A label that lets clicks through to the field under it.
final class PassThroughLabel: NSTextField {
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
}
