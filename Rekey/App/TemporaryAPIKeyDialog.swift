import AppKit
import os

// TODO(Stage 4): remove when Settings exists

/// Stop-gap until the Settings window (stage 4): the status-menu item "Set API Key…" opens this alert to pick
/// the active provider and store its API key in the Keychain. The key is never logged or shown; the status line
/// shows only the last four characters of a saved key (`KeyHint`). "Settings…" opens it too until stage 4.
@MainActor
final class TemporaryAPIKeyDialog: NSObject {
    private let settings: any SettingsStoring
    private let secrets: any SecretsStoring
    private let log = Logger.rekey("app")

    private let popup = NSPopUpButton(frame: NSRect(x: 0, y: 58, width: 320, height: 26), pullsDown: false)
    private let field = NSSecureTextField(frame: NSRect(x: 0, y: 28, width: 320, height: 22))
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
        status.frame = NSRect(x: 0, y: 0, width: 320, height: 20)
        status.textColor = .secondaryLabelColor
        status.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
        status.lineBreakMode = .byTruncatingTail
        updateHint()

        let accessory = NSView(frame: NSRect(x: 0, y: 0, width: 320, height: 84))
        accessory.addSubview(popup)
        accessory.addSubview(field)
        accessory.addSubview(status)

        let alert = NSAlert()
        alert.messageText = "Set API Key"
        alert.informativeText = "Pick the AI provider Rekey uses and paste its API key. "
            + "Leave the field empty to keep the saved key. (Temporary until the Settings window exists.)"
        alert.addButton(withTitle: "Save")
        alert.addButton(withTitle: "Cancel")
        alert.accessoryView = accessory
        alert.layout()
        alert.window.initialFirstResponder = field

        NSApp.activate()
        guard alert.runModal() == .alertFirstButtonReturn else { return }

        let provider = selectedProvider
        let key = field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        field.stringValue = ""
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
        updateHint()
    }

    /// The hint goes to the status line, not the field: an `NSSecureTextField` in an alert accessory view kept
    /// drawing its placeholder under the bullets while the user typed, so the field has none.
    private func updateHint() {
        let provider = selectedProvider
        let hint = secrets.hint(for: provider)
        field.placeholderString = nil
        let model = settings.settings.general.model(for: provider)
        status.stringValue = hint.hasKey
            ? "Saved key ends in \(hint.last4) · model \(model)"
            : "No \(provider.shortName) key saved · model \(model)"
    }

    private func showFailure(_ message: String) {
        let alert = NSAlert()
        alert.alertStyle = .critical
        alert.messageText = message
        NSApp.activate()
        alert.runModal()
    }
}
