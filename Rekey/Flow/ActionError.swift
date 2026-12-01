import Foundation

/// Everything that can stop an action, with its indicator text, button and alert. Spec 02 §3.2
/// (`reportError`, `showHotkeyError`) with the native typed errors of spec 02 §3.3 instead of
/// regex-matching osascript messages.
enum ActionError: Error, Equatable, Sendable {
    /// Rekey isn't trusted for Accessibility, so `CGEvent` posting would be dropped silently.
    /// The native equivalent of osascript's `1002`.
    case accessibilityNotTrusted
    /// A `CGEvent` couldn't be created (should not happen in practice).
    case keystrokeFailed
    /// The LLM request failed or was canceled (Esc → `.llm(.canceled)`).
    case llm(LLMError)

    init(_ error: KeystrokeError) {
        switch error {
        case .accessibilityNotTrusted: self = .accessibilityNotTrusted
        case .eventCreationFailed: self = .keystrokeFailed
        }
    }

    static let canceled = ActionError.llm(.canceled)

    var isCanceled: Bool { self == .canceled }

    /// Full message for the "Details" alert and the log. Never contains a key.
    var message: String {
        switch self {
        case .accessibilityNotTrusted: "Accessibility access is off for this build of Rekey."
        case .keystrokeFailed: "Couldn't create a keyboard event."
        case .llm(let error): error.message
        }
    }

    /// The error pill's label (`shortErrorText`, spec 01 §3.6).
    var shortText: String {
        switch self {
        case .accessibilityNotTrusted: "Needs Accessibility access"
        case .keystrokeFailed: "Request failed"
        case .llm(let error): error.shortText
        }
    }

    /// Key or model problem → Settings; permission → Fix; else → Details. Spec 02 §3.2 `reportError`.
    var indicatorButton: IndicatorButton {
        switch self {
        case .accessibilityNotTrusted: .fix
        case .keystrokeFailed: .details
        case .llm(let error): error.isKeyError || error.isModelError ? .settings : .details
        }
    }

    /// `showHotkeyError(error)`: the modal alert (the "Details" button, and the fallback when the
    /// indicator is off). Spec 02 §3.2 table; the Automation row is gone with CGEvent posting.
    var alert: ErrorAlert {
        switch self {
        case .accessibilityNotTrusted:
            return ErrorAlert(
                title: "Rekey needs Accessibility access",
                detail: "To read the selected text and paste the result, Rekey must be allowed in "
                    + "System Settings → Privacy & Security → Accessibility.\n\n"
                    + "If it is already listed, turn it off and on again (or remove it with \"−\" and add it back) — "
                    + "macOS ties the permission to a specific build.\n\n" + message,
                remedy: .openAccessibilitySettings
            )
        case .llm(let error) where error.isKeyError:
            let name = (error.provider ?? .default).shortName
            let title: String
            if case .noAPIKey = error {
                title = "Add your \(name) API key"
            } else {
                title = "\(name) rejected the API key"
            }
            return ErrorAlert(title: title, detail: message, remedy: .openRekeySettings)
        case .llm, .keystrokeFailed:
            return ErrorAlert(title: "Rekey request failed", detail: message, remedy: nil)
        }
    }
}

/// Content of an error alert (`dialog.showMessageBox({type: 'error', …})`): critical style, the
/// remedy button first (default), then "OK".
struct ErrorAlert: Equatable, Sendable {
    enum Remedy: Equatable, Sendable {
        /// "Open System Settings" → Privacy & Security › Accessibility.
        case openAccessibilitySettings
        /// "Open Settings" → Rekey Settings › General.
        case openRekeySettings

        var buttonTitle: String {
            switch self {
            case .openAccessibilitySettings: "Open System Settings"
            case .openRekeySettings: "Open Settings"
            }
        }
    }

    var title: String
    var detail: String
    var remedy: Remedy?

    /// Button titles in order; the first is the default (Return).
    var buttons: [String] {
        (remedy.map { [$0.buttonTitle] } ?? []) + ["OK"]
    }
}
