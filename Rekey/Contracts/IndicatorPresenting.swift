import Foundation

/// The progress pill next to the cursor. Implemented in `UI/Indicator`. Spec 02 §4, spec 03 §7.
///
/// A non-activating `NSPanel` that never becomes key or main (otherwise ⌘V lands in it), shown with
/// `orderFrontRegardless()`, always dark. Timers: non-`working` states auto-hide after 1.5 s,
/// `error` after 12 s; `hide()` fades over 0.18 s. Each new state cancels the previous timer.
@MainActor
protocol IndicatorPresenting: AnyObject {
    /// Shows or updates the pill. A `working` state (or a hidden pill) re-anchors at the mouse
    /// position; later states stay put. `onClick` runs (after hiding the pill) when the user clicks a
    /// pill that has a button; without a button the pill ignores mouse events.
    /// Returns false, showing nothing, when "Show progress next to the cursor" is off — the caller
    /// then falls back to an alert for errors.
    @discardableResult
    func show(_ state: IndicatorState, onClick: (@MainActor () -> Void)?) -> Bool

    /// Fades out and orders out. No-op when hidden.
    func hide()
}

/// What the pill shows: `{kind, label, hint, button}`. Spec 02 §3.1 (strings verbatim).
struct IndicatorState: Equatable, Sendable {
    enum Kind: String, Sendable {
        /// Spinner; stays until the next state.
        case working
        /// Green check.
        case done
        /// Copy glyph.
        case copied
        /// Orange triangle; 12 s auto-hide.
        case error
        /// Grey lines ("Select some text first").
        case empty
    }

    var kind: Kind
    var label: String
    var hint: String?
    var button: IndicatorButton?

    init(kind: Kind, label: String, hint: String? = nil, button: IndicatorButton? = nil) {
        self.kind = kind
        self.label = label
        self.hint = hint
        self.button = button
    }

    static func working(_ actionName: String) -> IndicatorState {
        IndicatorState(kind: .working, label: actionName, hint: "esc to cancel")
    }

    static let empty = IndicatorState(kind: .empty, label: "Select some text first")
    static let replaced = IndicatorState(kind: .done, label: "Replaced", hint: "⌘Z to undo")
    static let copied = IndicatorState(kind: .copied, label: "Copied to clipboard")

    static func error(_ text: String, button: IndicatorButton) -> IndicatorState {
        IndicatorState(kind: .error, label: text, button: button)
    }
}

/// The error pill's button. Spec 02 §3.2 `reportError`.
enum IndicatorButton: String, Sendable {
    /// Key or model problem → Settings › General.
    case settings = "Settings"
    /// Permission problem → Accessibility pane.
    case fix = "Fix"
    /// Anything else → alert with the full message.
    case details = "Details"

    var title: String { rawValue }
}
