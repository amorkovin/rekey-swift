import AppKit
import os

// TODO(Stage 4): remove when Settings exists

/// Stop-gap until the Settings window (stage 4): the status-menu item "Set API Key…" opens this alert to pick
/// the active provider and store its API key in the Keychain. The key is never read back, logged or shown: a saved
/// key appears as the editable mask `••••••••••••` + last four characters (`KeyHint`), which the user can select,
/// delete or overwrite like text. "Settings…" opens the dialog too until stage 4.
@MainActor
final class TemporaryAPIKeyDialog: NSObject, NSTextFieldDelegate {
    private let settings: any SettingsStoring
    private let secrets: any SecretsStoring
    private let log = Logger.rekey("app")

    private let popup = NSPopUpButton(frame: NSRect(x: 0, y: 58, width: 320, height: 26), pullsDown: false)
    private let field = NSSecureTextField(frame: NSRect(x: 0, y: 28, width: 320, height: 22))
    /// Our own placeholder over the field's text area (the field's text inset is 4×3 pt). The secure field's own
    /// `placeholderString` stayed visible under the bullets while the user typed in this alert, so the field has
    /// none and this label hides as soon as the field has text (`controlTextDidChange`).
    private let placeholder = PassThroughLabel(labelWithString: "")
    /// Shown instead of `field` while a saved key is untouched: plain text `••••••••••••1234`. The first edit swaps
    /// to `field` holding only what the user typed or pasted (`SavedKeyMask.typedText`).
    private let maskField = NSTextField(frame: NSRect(x: 0, y: 28, width: 320, height: 22))
    /// The mask as shown before the edit (`maskField.stringValue` already holds the edited text while editing).
    private var mask = ""
    private let status = NSTextField(labelWithString: "")

    init(settings: any SettingsStoring, secrets: any SecretsStoring) {
        self.settings = settings
        self.secrets = secrets
        super.init()
    }

    /// Shows the dialog modally and saves on "Save".
    func run() {
        popup.removeAllItems()
        popup.addItems(withTitles: ProviderID.allCases.map(\.displayName))
        popup.selectItem(at: ProviderID.allCases.firstIndex(of: settings.settings.general.provider) ?? 0)
        popup.target = self
        popup.action = #selector(providerChanged(_:))
        field.stringValue = ""
        field.placeholderString = nil
        field.delegate = self
        maskField.delegate = self
        maskField.isEditable = true
        maskField.isSelectable = true
        maskField.font = field.font
        maskField.setAccessibilityLabel("API key")
        placeholder.frame = NSRect(x: 4, y: 31, width: 312, height: 16)
        placeholder.font = field.font
        placeholder.textColor = .placeholderTextColor
        placeholder.lineBreakMode = .byTruncatingTail
        status.frame = NSRect(x: 0, y: 0, width: 320, height: 20)
        status.textColor = .secondaryLabelColor
        status.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
        status.lineBreakMode = .byTruncatingTail
        updateHint(resetField: true)

        let accessory = NSView(frame: NSRect(x: 0, y: 0, width: 320, height: 84))
        accessory.addSubview(popup)
        accessory.addSubview(field)
        accessory.addSubview(maskField)
        accessory.addSubview(placeholder)
        accessory.addSubview(status)

        let alert = NSAlert()
        alert.messageText = "Set API Key"
        alert.informativeText = "Pick the AI provider Rekey uses and paste its API key. "
            + "Leave the field empty to keep the saved key. (Temporary until the Settings window exists.)"
        alert.addButton(withTitle: "Save")
        alert.addButton(withTitle: "Cancel")
        alert.accessoryView = accessory
        alert.layout()
        alert.window.initialFirstResponder = maskField.isHidden ? field : maskField

        NSApp.activate()
        guard alert.runModal() == .alertFirstButtonReturn else { return }

        let provider = selectedProvider
        let key = maskField.isHidden ? field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines) : ""
        field.stringValue = ""
        maskField.stringValue = ""
        do {
            if !key.isEmpty {
                try secrets.setAPIKey(key, for: provider)
            }
        } catch {
            log.error("Couldn't save the \(provider.rawValue, privacy: .public) API key: \(String(describing: error), privacy: .public)")
            showFailure("Couldn’t save the API key in the Keychain.")
            return
        }
        guard settings.settings.general.provider != provider else { return }
        do {
            try settings.update { $0.general.provider = provider }
        } catch {
            log.error("Couldn't save the provider: \(error.localizedDescription, privacy: .public)")
            showFailure("Couldn’t save the settings.")
        }
    }

    private var selectedProvider: ProviderID {
        let index = popup.indexOfSelectedItem
        return ProviderID.allCases.indices.contains(index) ? ProviderID.allCases[index] : .default
    }

    @objc private func providerChanged(_ sender: Any?) {
        // Keep a key the user already typed; otherwise show the newly selected provider's saved key.
        updateHint(resetField: !maskField.isHidden || fieldText.isEmpty)
    }

    /// Updates the placeholder and status for the selected provider; with `resetField`, also shows its saved key
    /// as the mask (or an empty field when it has none).
    private func updateHint(resetField: Bool) {
        let provider = selectedProvider
        let hint = secrets.hint(for: provider)
        if resetField {
            field.stringValue = ""
            mask = hint.hasKey ? SavedKeyMask.mask(last4: hint.last4) : ""
            maskField.stringValue = mask
            maskField.setAccessibilityValueDescription(
                hint.hasKey ? "A key ending in \(hint.last4) is saved. Type a new key to replace it." : "No key saved")
            showMask(hint.hasKey)
        }
        placeholder.stringValue = provider.info.keyPlaceholder
        field.setAccessibilityPlaceholderValue(placeholder.stringValue)
        updatePlaceholderVisibility()
        let model = settings.settings.general.model(for: provider)
        status.stringValue = hint.hasKey
            ? "Saved key ends in \(hint.last4) · model \(model)"
            : "No \(provider.shortName) key saved · model \(model)"
    }

    func controlTextDidChange(_ notification: Notification) {
        guard (notification.object as? NSTextField) === maskField else {
            updatePlaceholderVisibility()
            return
        }
        // The user edited the mask: the saved key is being replaced. Move what they typed into the secure field.
        let typed = SavedKeyMask.typedText(afterEditing: maskField.currentEditor()?.string ?? maskField.stringValue,
                                           mask: mask)
        showMask(false)
        field.stringValue = typed
        field.window?.makeFirstResponder(field)
        field.currentEditor()?.selectedRange = NSRange(location: (typed as NSString).length, length: 0)
        updatePlaceholderVisibility()
    }

    private func showMask(_ show: Bool) {
        maskField.isHidden = !show
        field.isHidden = show
    }

    /// While editing, the typed text lives in the field editor.
    private var fieldText: String { field.currentEditor()?.string ?? field.stringValue }

    private func updatePlaceholderVisibility() {
        placeholder.isHidden = !maskField.isHidden || !fieldText.isEmpty
    }

    private func showFailure(_ message: String) {
        let alert = NSAlert()
        alert.alertStyle = .critical
        alert.messageText = message
        NSApp.activate()
        alert.runModal()
    }
}

/// A label that lets clicks through to the field under it.
private final class PassThroughLabel: NSTextField {
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
}

/// The editable stand-in for a saved key in the temporary API key dialog.
enum SavedKeyMask {
    static let bullets = "••••••••••••"

    static func mask(last4: String) -> String { bullets + last4 }

    /// What the user typed or pasted, given the mask field's text after their first edit of `mask`.
    /// Deleting any part of the mask clears the key; typing after (or before) the whole mask keeps only the
    /// typed part; replacing a selection keeps the text without the mask's bullets (keys never contain "•").
    static func typedText(afterEditing text: String, mask: String) -> String {
        if text.count < mask.count, isDeletion(of: mask, giving: text) { return "" }
        if text.hasPrefix(mask) { return String(text.dropFirst(mask.count)) }
        if text.hasSuffix(mask) { return String(text.dropLast(mask.count)) }
        return text.replacingOccurrences(of: "•", with: "")
    }

    /// Whether `text` is `mask` with one contiguous range removed.
    private static func isDeletion(of mask: String, giving text: String) -> Bool {
        let prefix = zip(mask, text).prefix { $0 == $1 }.count
        return mask.hasSuffix(text.dropFirst(prefix))
    }
}
