import Foundation

/// The result window for actions in `window` mode. Implemented in `UI/Result`. Spec 02 §6.4, spec 03 §5.
///
/// A single reusable window (560×400, min 380×240): a second `show` replaces the content and brings
/// the existing window forward. Selectable text, Copy (label → "Copied"), Speak via `SpeechSpeaking`
/// (tag `.result`), Esc closes, speech stops when the window closes.
@MainActor
protocol ResultPresenting: AnyObject {
    /// Shows `text` under the title `title` (the action name; "Result" when empty) and activates Rekey.
    func show(title: String, text: String)

    /// Closes the window if open.
    func close()
}
