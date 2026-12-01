import Foundation

/// Text-to-speech with one voice at a time. Implemented with `AVSpeechSynthesizer` (one shared,
/// strongly held instance). Spec 02 §7, spec 01 §4.8.
///
/// Replaces Electron's `say` / `killall say` (which also killed other apps' speech).
@MainActor
protocol SpeechSpeaking: AnyObject {
    /// Which speak button is active, or nil when silent (Electron `speech-started` / `-finished` / `-stopped`).
    var speakingTag: SpeechTag? { get }

    /// Stops current speech immediately, then speaks `text` and sets `speakingTag` until it ends.
    /// Blank text is ignored.
    func speak(_ text: String, tag: SpeechTag)

    /// Stops immediately; `speakingTag` becomes nil.
    func stop()

    /// Calls `handler` with the new `speakingTag` whenever it changes. Keep the token to stay subscribed.
    func observe(_ handler: @escaping @MainActor (SpeechTag?) -> Void) -> ObservationToken
}

/// Which text is being spoken; drives the speak/stop toggle of the matching button.
enum SpeechTag: String, Sendable {
    /// Translation window source text.
    case input
    /// Translation window result.
    case translated
    /// Result window text.
    case result
}
