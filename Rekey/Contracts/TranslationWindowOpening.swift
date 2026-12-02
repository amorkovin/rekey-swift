import Foundation

/// The translation window as seen by the translator hotkey. Implemented in `UI/Translation`, used by the
/// action flow (`Flow/ActionRunner`). Spec 02 §6.3.
@MainActor
protocol TranslationWindowOpening: AnyObject {
    /// The window exists and is key: the hotkey then does nothing ("it just keeps it there",
    /// spec 02 §6.3 step 2) — no new grab.
    var isKeyWindow: Bool { get }

    /// Shows the window (creating it if needed) and brings it to the front. A non-nil `text` replaces
    /// the source text and is translated right away (`translator-fill {text, translate: true}`).
    func open(text: String?)
}
