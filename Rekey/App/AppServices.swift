import Foundation

/// Composition root: owns one instance of every service and hands them out as contract types.
///
/// Modules depend only on `Contracts/`, never on each other; this is the one place that knows the
/// concrete types. Stage 1 wires placeholders (`PlaceholderServices.swift`); as modules land, replace
/// the corresponding line in `live()` with the real implementation.
@MainActor
final class AppServices {
    let settings: any SettingsStoring
    let secrets: any SecretsStoring
    let llm: any LLMClient
    let hotkeys: any HotkeyRegistering
    let keystrokes: any KeystrokeSending
    let clipboard: any ClipboardManaging
    let permissions: any PermissionsChecking
    let indicator: any IndicatorPresenting
    let resultWindow: any ResultPresenting
    let speech: any SpeechSpeaking

    init(
        settings: any SettingsStoring,
        secrets: any SecretsStoring,
        llm: any LLMClient,
        hotkeys: any HotkeyRegistering,
        keystrokes: any KeystrokeSending,
        clipboard: any ClipboardManaging,
        permissions: any PermissionsChecking,
        indicator: any IndicatorPresenting,
        resultWindow: any ResultPresenting,
        speech: any SpeechSpeaking
    ) {
        self.settings = settings
        self.secrets = secrets
        self.llm = llm
        self.hotkeys = hotkeys
        self.keystrokes = keystrokes
        self.clipboard = clipboard
        self.permissions = permissions
        self.indicator = indicator
        self.resultWindow = resultWindow
        self.speech = speech
    }

    /// The services the app runs with.
    static func live() -> AppServices {
        AppServices(
            settings: InMemorySettingsStore(),           // stage 2 A: Core/Settings
            secrets: InMemorySecretsStore(),             // stage 2 A: Core/Secrets
            llm: UnavailableLLMClient(),                 // stage 2 B: Core/LLM
            hotkeys: InactiveHotkeys(),                  // stage 2 C: System/Hotkeys
            keystrokes: UnavailableKeystrokes(),         // stage 2 C: System/Keystrokes
            clipboard: InMemoryClipboard(),              // stage 2 C: System/Clipboard
            permissions: PlaceholderPermissions(),       // stage 2 C: System/Permissions
            indicator: DisabledIndicator(),              // stage 2 D: UI/Indicator
            resultWindow: PlaceholderResultWindow(),     // stage 2 D: UI/Result
            speech: SilentSpeech()                       // stage 2 D: speech
        )
    }
}
