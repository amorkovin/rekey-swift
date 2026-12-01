import AppKit

/// `AlertPresenting` with `NSAlert`. Spec 02 §3.3 "Error UI natively": `type: 'error'` → `.critical`,
/// buttons in order with the first as default; Rekey is activated first or the alert can appear behind
/// other apps (LSUIElement app, cooperative activation).
@MainActor
final class ModalAlertPresenter: AlertPresenting {
    init() {}

    @discardableResult
    func present(_ alert: ErrorAlert) -> Bool {
        let panel = NSAlert()
        panel.alertStyle = .critical
        panel.messageText = alert.title
        panel.informativeText = alert.detail
        for title in alert.buttons {
            panel.addButton(withTitle: title)
        }
        NSApp.activate()
        let response = panel.runModal()
        return alert.remedy != nil && response == .alertFirstButtonReturn
    }
}
