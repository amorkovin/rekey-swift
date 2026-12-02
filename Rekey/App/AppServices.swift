import Foundation

/// Composition root: owns one instance of every service and hands them out as contract types.
///
/// Modules depend only on `Contracts/`, never on each other; this is the one place that knows the
/// concrete types.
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
    /// Used by the action flow's translator hotkey (`Flow/`).
    let translationWindow: any TranslationWindowOpening
    /// Error alerts of the action flow (`Flow/`).
    let alerts: any AlertPresenting
    /// The Settings window (`UI/Settings`).
    let settingsWindow: any SettingsWindowPresenting
    /// The first-run wizard.
    let onboarding: any OnboardingPresenting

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
        speech: any SpeechSpeaking,
        translationWindow: any TranslationWindowOpening,
        alerts: any AlertPresenting,
        settingsWindow: any SettingsWindowPresenting,
        onboarding: any OnboardingPresenting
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
        self.translationWindow = translationWindow
        self.alerts = alerts
        self.settingsWindow = settingsWindow
        self.onboarding = onboarding
    }

    /// The services the app runs with.
    static func live(openSettings: @escaping @MainActor (SettingsTab) -> Void = { _ in }) -> AppServices {
        let settings = SettingsStore()
        let speech = SystemSpeech()
        let secrets = KeychainSecretsStore()
        let llm = HTTPLLMClient()
        let clipboard = PasteboardClipboard()
        let hotkeys = CarbonHotkeyManager()
        let permissions = AccessibilityPermissions()
        let resultWindow = ResultWindowController(speech: speech)
        let settingsWindow = SettingsWindowController(services: SettingsServices(
            settings: settings,
            secrets: secrets,
            llm: llm,
            hotkeys: hotkeys,
            permissions: permissions,
            launchAtLogin: MainAppLoginItem()
        ))
        return AppServices(
            settings: settings,
            secrets: secrets,
            llm: llm,
            hotkeys: hotkeys,
            keystrokes: CGEventKeystrokeSender(),
            clipboard: clipboard,
            permissions: permissions,
            indicator: IndicatorPanelController(isEnabled: { settings.settings.general.showIndicator }),
            resultWindow: resultWindow,
            speech: speech,
            translationWindow: TranslationWindowController(
                llm: llm, settings: settings, secrets: secrets, speech: speech, clipboard: clipboard,
                openSettings: openSettings
            ),
            alerts: ModalAlertPresenter(),
            settingsWindow: settingsWindow,
            onboarding: OnboardingWindowController(settings: settings, secrets: secrets, llm: llm, permissions: permissions)
        )
    }

    /// The action flow wired to these services.
    func makeActionRunner(hooks: ActionRunnerHooks) -> ActionRunner {
        ActionRunner(
            settings: settings,
            secrets: secrets,
            llm: llm,
            hotkeys: hotkeys,
            keystrokes: keystrokes,
            clipboard: clipboard,
            permissions: permissions,
            indicator: indicator,
            resultWindow: resultWindow,
            translationWindow: translationWindow,
            alerts: alerts,
            hooks: hooks
        )
    }
}
