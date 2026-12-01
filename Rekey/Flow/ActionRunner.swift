import Foundation
import os

/// The action flow: take the selection, ask the LLM with the action's prompt, then replace the
/// selection, copy the answer or show it in the result window. Also grabs the selection for the
/// translator hotkey. Spec 02 §3 (Electron `shortcut-prompt.js` + `utils.getHighlightedText`).
///
/// One clipboard round-trip at a time: while an action runs or the translator grabs, further action
/// and translator hotkeys are ignored (spec 02 §3.3 "Concurrency model"; Electron let the translator
/// grab overlap an action).
///
/// Esc doesn't cancel the flow's task; like Electron's `AbortController` it sets a flag and cancels only
/// the LLM request. So the waits around the keystrokes always run their full length and a cut is never
/// mistaken for "nothing selected".
///
/// Deviations from Electron, all on purpose:
/// - Accessibility and the API key are checked before anything touches the clipboard or posts a key:
///   `CGEvent` posting fails silently without Accessibility, and with no key Electron would cut the
///   selection only to paste it back.
/// - The 200 ms after ⌘X/⌘C is replaced by waiting for the pasteboard's change count (spec 02 §3.3).
/// - Esc during the 800 ms wait skips the keystroke instead of cutting and pasting back.
/// - Paste-back re-writes the cut text first if something else wrote the clipboard since the cut.
/// - A replace-mode cut that put no text on the clipboard (e.g. an image) is pasted back too instead of
///   being lost.
/// - Errors are reported after the busy state ends (the status icon isn't stuck on "busy" behind a modal alert).
@MainActor
final class ActionRunner {
    /// Timing constants. Spec 02 §3.1 and the "Which timing constants are still needed natively" table.
    /// Don't change them without manual tests in TextEdit, Notes, Safari, Slack and VS Code (CLAUDE.md).
    enum Timing {
        /// Before ⌘X/⌘C: lets the user release the hotkey's modifiers (and a status menu close).
        static let modifierRelease: Duration = .milliseconds(800)
        /// Replaces Electron's fixed 200 ms after ⌘X/⌘C: how long to wait for the target app to write the
        /// pasteboard. Spec 02 §3.3 suggests 300–500 ms; reaching it means "nothing selected", so it only
        /// delays that message.
        static let copyTimeout: Duration = .milliseconds(500)
        /// Some apps clear the pasteboard and write it in two steps; if the first change has no text yet,
        /// wait this much longer for the second one.
        static let copySettleTimeout: Duration = .milliseconds(200)
        /// `RESTORE_CLIPBOARD_DELAY_MS`: after ⌘V, the target app reads the pasteboard asynchronously.
        static let restoreClipboardDelay: Duration = .milliseconds(600)
    }

    private let settings: any SettingsStoring
    private let secrets: any SecretsStoring
    private let llm: any LLMClient
    private let hotkeys: any HotkeyRegistering
    private let keystrokes: any KeystrokeSending
    private let clipboard: any ClipboardManaging
    private let permissions: any PermissionsChecking
    private let indicator: any IndicatorPresenting
    private let resultWindow: any ResultPresenting
    private let translationWindow: any TranslationWindowOpening
    private let alerts: any AlertPresenting
    private let hooks: ActionRunnerHooks
    private let log = Logger.rekey("flow")

    /// An action runs or the translator grabs the selection (Electron `running`, plus the translator).
    private(set) var isBusy = false
    /// Esc was pressed during the current action (`controller.signal.aborted`).
    private var canceled = false
    /// The LLM request of the current action; Esc cancels it.
    private var request: Task<Result<String, LLMError>, Never>?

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
        translationWindow: any TranslationWindowOpening,
        alerts: any AlertPresenting,
        hooks: ActionRunnerHooks = ActionRunnerHooks()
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
        self.translationWindow = translationWindow
        self.alerts = alerts
        self.hooks = hooks
    }

    // MARK: - Actions

    /// `runAction(actionId)`: from the action's hotkey or its status-menu item. Returns the task doing the
    /// work (tests await it), or nil when nothing was started: busy, unknown action, or an error reported
    /// right away (no Accessibility, no API key).
    @discardableResult
    func run(_ actionID: UUID) -> Task<Void, Never>? {
        // 1. One at a time: a second hotkey press while working is ignored.
        guard !isBusy else {
            log.info("Ignoring an action: another one is running")
            return nil
        }
        // 2. Fresh from the store.
        guard let action = settings.settings.actions.first(where: { $0.id == actionID }) else { return nil }
        let general = settings.settings.general

        // Before any keystroke: without Accessibility `CGEvent.post` drops events silently, and the user
        // would see "Select some text first" instead of the real problem (spec 02 §3.3, §8.2).
        guard permissions.isAccessibilityTrusted else {
            report(.accessibilityNotTrusted)
            return nil
        }
        guard let apiKey = apiKey(for: general.provider) else {
            report(.llm(.noAPIKey(general.provider)))
            return nil
        }

        // 3. Busy (status icon).
        isBusy = true
        canceled = false
        hooks.busyChanged(true)
        return Task { await perform(action, general: general, apiKey: apiKey) }
    }

    private func perform(_ action: Action, general: GeneralSettings, apiKey: String) async {
        let replace = action.mode == .replace

        // 4–5. Pill and Esc.
        indicator.show(.working(action.name), onClick: nil)
        hotkeys.enableEscape { [weak self] in self?.cancel() }

        // 6. Grab: ⌘X in replace mode (the paste then replaces the cut region), ⌘C otherwise.
        let grab: Grab
        do {
            guard let grabbed = try await grabSelection(replace ? .cut : .copy, cancellable: true) else {
                // Esc during the 800 ms wait: nothing was cut or copied, the clipboard is restored.
                indicator.hide()
                finish()
                return
            }
            grab = grabbed
        } catch {
            // The keystroke failed; nothing was cut and the clipboard is restored.
            finish()
            report(error)
            return
        }

        // 7. Nothing selected.
        guard let text = grab.text else {
            hotkeys.disableEscape()
            if replace && grab.clipboardChanged {
                // ⌘X cut something that isn't text: put it back rather than lose it.
                await pasteBack(cutText: nil, grab: grab, restoreClipboard: true)
            } else {
                clipboard.restore(grab.previous)
            }
            if canceled {
                indicator.hide()
            } else {
                indicator.show(.empty, onClick: nil)
            }
            finish()
            return
        }

        // 8. In replace mode the selection is now cut out of the document until the answer is pasted.
        var cut = replace
        if !replace {
            // The copied selection isn't needed on the clipboard any more.
            clipboard.restore(grab.previous)
        }

        // 9–10. Ask (unless Esc was pressed during the grab), then release Esc.
        let answer: Result<String, ActionError>
        if canceled {
            answer = .failure(.canceled)
        } else {
            let prompt = PromptTemplate.fill(action.prompt, text: text)
            answer = await ask(prompt, provider: general.provider, model: general.activeModel, apiKey: apiKey)
        }
        hotkeys.disableEscape()

        // 11. Result by mode.
        do throws(ActionError) {
            let result = try answer.get()
            switch action.mode {
            case .replace:
                // Transient: clipboard managers shouldn't record it when the old clipboard comes back.
                clipboard.writeText(result, transient: general.restoreClipboard)
                do {
                    try await keystrokes.send(.paste)
                } catch {
                    throw ActionError(error)
                }
                cut = false
                indicator.show(.replaced, onClick: nil)
                if general.restoreClipboard {
                    await hooks.sleep(Timing.restoreClipboardDelay)
                    clipboard.restore(grab.previous)
                }
            case .copy:
                // Intentionally replaces the user's clipboard.
                clipboard.writeText(result, transient: false)
                indicator.show(.copied, onClick: nil)
            case .window:
                indicator.hide()
                resultWindow.show(title: action.name, text: result)
            }
            if general.playSound {
                hooks.playDoneSound()
            }
            finish()
        } catch {
            // 12. Never paste error text: if the selection was cut, paste the original back.
            if cut {
                await pasteBack(cutText: text, grab: grab, restoreClipboard: general.restoreClipboard)
            }
            finish()
            if error.isCanceled {
                indicator.hide()
                return
            }
            log.error("Action \(action.name, privacy: .public) failed: \(error.message, privacy: .public)")
            report(error)
        }
    }

    /// Esc while an action runs (`controller.abort()`).
    private func cancel() {
        canceled = true
        request?.cancel()
    }

    /// 13. `finally`: release Esc, not busy any more.
    private func finish() {
        hotkeys.disableEscape()
        request = nil
        isBusy = false
        hooks.busyChanged(false)
    }

    /// The stored key, or nil when there is none. A Keychain error reads as "no key" (spec 01 §6 item 10).
    private func apiKey(for provider: ProviderID) -> String? {
        do {
            guard let key = try secrets.apiKey(for: provider), !key.isEmpty else { return nil }
            return key
        } catch {
            log.error("Couldn't read the \(provider.rawValue, privacy: .public) API key: Keychain status \(String(describing: error), privacy: .public)")
            return nil
        }
    }

    /// The LLM call in its own task so Esc can cancel it (the URLSession request is cancelled with it).
    private func ask(_ prompt: String, provider: ProviderID, model: String, apiKey: String) async -> Result<String, ActionError> {
        let llm = self.llm
        let task = Task { () async -> Result<String, LLMError> in
            do throws(LLMError) {
                return .success(try await llm.complete(prompt: prompt, provider: provider, model: model, apiKey: apiKey))
            } catch {
                return .failure(error)
            }
        }
        request = task
        let result = await task.value
        request = nil
        // Esc wins even if the answer arrived at the same moment.
        if canceled { return .failure(.canceled) }
        return result.mapError { ActionError.llm($0) }
    }

    // MARK: - Clipboard round-trip

    /// The selection as read from the clipboard, plus what's needed to undo the round-trip.
    private struct Grab {
        /// The selected text, or nil when nothing (or no text) was selected.
        var text: String?
        /// The clipboard before the grab.
        var previous: ClipboardSnapshot
        /// The target app wrote the clipboard after ⌘X/⌘C.
        var clipboardChanged: Bool
        /// Change count after the grab; a different value later means someone else wrote the clipboard.
        var changeCount: Int
    }

    /// `getHighlightedText`: snapshot, clear (so "nothing selected" is detectable), wait for the modifiers to
    /// be released, ⌘X/⌘C, wait for the target app to write the pasteboard, read the text. The clipboard
    /// still holds the selection afterwards; the caller decides when to restore `previous`.
    ///
    /// Returns nil when `cancellable` and Esc was pressed during the wait (the keystroke is skipped and the
    /// clipboard restored). Throws if the keystroke can't be posted (the clipboard is restored).
    private func grabSelection(_ command: EditCommand, cancellable: Bool) async throws(ActionError) -> Grab? {
        let previous = clipboard.snapshot()
        let baseline = clipboard.clear()
        await hooks.sleep(Timing.modifierRelease)
        if cancellable && canceled {
            clipboard.restore(previous)
            return nil
        }
        do {
            try await keystrokes.send(command)
        } catch {
            clipboard.restore(previous)
            throw ActionError(error)
        }

        var text: String?
        if await clipboard.waitForChange(from: baseline, timeout: Timing.copyTimeout) {
            text = clipboard.readText()
            if text == nil {
                let interim = clipboard.changeCount
                if await clipboard.waitForChange(from: interim, timeout: Timing.copySettleTimeout) {
                    text = clipboard.readText()
                }
            }
        }
        let changeCount = clipboard.changeCount
        return Grab(text: text, previous: previous, clipboardChanged: changeCount != baseline, changeCount: changeCount)
    }

    /// Pastes the cut selection back so the document is unchanged, then (optionally) restores the clipboard
    /// after the paste delay. If something else wrote the clipboard since the cut, `cutText` is written
    /// first; without it (a non-text cut) the paste is skipped. Failures are only logged.
    private func pasteBack(cutText: String?, grab: Grab, restoreClipboard: Bool) async {
        if clipboard.changeCount != grab.changeCount {
            guard let cutText else {
                log.error("Could not paste the original back: the clipboard changed since the cut")
                return
            }
            clipboard.writeText(cutText, transient: true)
        }
        do {
            try await keystrokes.send(.paste)
        } catch {
            log.error("Could not paste the original text back: \(ActionError(error).message, privacy: .public)")
            return
        }
        if restoreClipboard {
            await hooks.sleep(Timing.restoreClipboardDelay)
            clipboard.restore(grab.previous)
        }
    }

    // MARK: - Errors

    /// `reportError`: the error pill with its button, or the alert when the indicator is off.
    private func report(_ error: ActionError) {
        let shown = indicator.show(.error(error.shortText, button: error.indicatorButton)) { [weak self] in
            self?.errorButtonClicked(error)
        }
        if !shown {
            showAlert(error)
        }
    }

    private func errorButtonClicked(_ error: ActionError) {
        switch error.indicatorButton {
        case .settings: hooks.openSettings(.general)
        case .fix: openAccessibility()
        case .details: showAlert(error)
        }
    }

    /// `showHotkeyError`.
    private func showAlert(_ error: ActionError) {
        let alert = error.alert
        guard alerts.present(alert) else { return }
        switch alert.remedy {
        case .openAccessibilitySettings: openAccessibility()
        case .openRekeySettings: hooks.openSettings(.general)
        case nil: break
        }
    }

    /// `settings:open-accessibility`: adds Rekey to the list (macOS prompt) and opens the pane.
    private func openAccessibility() {
        permissions.requestAccessibility()
        permissions.openAccessibilitySettings()
    }

    // MARK: - Translator

    /// The translator hotkey (`grabSelection: true`) or menu item (`false`). Spec 02 §6.3 steps 1–4: with a
    /// grab, ⌘C the selection, restore the clipboard and open the window with the text. Ignored while an
    /// action runs (no overlapping clipboard round-trips) and when the window is already key. Without
    /// Accessibility the window opens empty. Returns the grab task for tests, or nil.
    @discardableResult
    func openTranslator(grabSelection: Bool) -> Task<Void, Never>? {
        guard !isBusy else {
            log.info("Ignoring the translator: an action is running")
            return nil
        }
        guard grabSelection else {
            translationWindow.open(text: nil)
            return nil
        }
        guard !translationWindow.isKeyWindow else { return nil }
        guard permissions.isAccessibilityTrusted else {
            translationWindow.open(text: nil)
            return nil
        }
        isBusy = true
        return Task { await grabForTranslator() }
    }

    private func grabForTranslator() async {
        var text: String?
        do {
            if let grab = try await grabSelection(.copy, cancellable: false) {
                text = grab.text
                clipboard.restore(grab.previous)
            }
        } catch {
            log.error("Could not copy the selection for the translation window: \(error.message, privacy: .public)")
        }
        isBusy = false
        translationWindow.open(text: text)
    }
}
