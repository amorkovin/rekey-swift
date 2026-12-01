import AVFoundation
import Foundation
import NaturalLanguage

/// `SpeechSpeaking` on one shared `AVSpeechSynthesizer`. Spec 02 §7.
///
/// Only our own speech is ever stopped (no `killall say`). Delegate callbacks are matched to the
/// current utterance, so the late "cancelled" callback of a replaced utterance can't clear the state
/// of the new one.
@MainActor
final class SystemSpeech: SpeechSpeaking {
    private let synthesizer = AVSpeechSynthesizer()
    private let delegate = Delegate()
    private let observers = ObserverList<SpeechTag?>()
    private var current: (id: ObjectIdentifier, utterance: AVSpeechUtterance)?

    private(set) var speakingTag: SpeechTag? {
        didSet { if oldValue != speakingTag { observers.notify(speakingTag) } }
    }

    init() {
        delegate.owner = self
        synthesizer.delegate = delegate
    }

    func speak(_ text: String, tag: SpeechTag) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        stopSynthesizer()

        let utterance = AVSpeechUtterance(string: text)
        if let voice = Self.voice(for: trimmed) {
            utterance.voice = voice
        }
        current = (ObjectIdentifier(utterance), utterance)
        speakingTag = tag
        synthesizer.speak(utterance)
    }

    func stop() {
        stopSynthesizer()
        speakingTag = nil
    }

    func observe(_ handler: @escaping @MainActor (SpeechTag?) -> Void) -> ObservationToken {
        observers.add(handler)
    }

    private func stopSynthesizer() {
        current = nil
        if synthesizer.isSpeaking || synthesizer.isPaused {
            synthesizer.stopSpeaking(at: .immediate)
        }
    }

    fileprivate func utteranceEnded(_ id: ObjectIdentifier) {
        guard current?.id == id else { return }
        current = nil
        speakingTag = nil
    }

    /// A voice matching the detected language of the text, or nil to use the default voice
    /// (Cyrillic text read by an English voice sounds bad).
    private static func voice(for text: String) -> AVSpeechSynthesisVoice? {
        let recognizer = NLLanguageRecognizer()
        recognizer.processString(String(text.prefix(500)))
        guard let language = recognizer.dominantLanguage, language != .undetermined else { return nil }
        return AVSpeechSynthesisVoice(language: language.rawValue)
    }

    private final class Delegate: NSObject, AVSpeechSynthesizerDelegate, @unchecked Sendable {
        /// Only touched on the main actor.
        nonisolated(unsafe) weak var owner: SystemSpeech?

        nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
            ended(utterance)
        }

        nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didCancel utterance: AVSpeechUtterance) {
            ended(utterance)
        }

        private nonisolated func ended(_ utterance: AVSpeechUtterance) {
            let id = ObjectIdentifier(utterance)
            Task { @MainActor [weak self] in
                self?.owner?.utteranceEnded(id)
            }
        }
    }
}
