import AppKit
import os

/// The app shell: lifecycle, main menu, status item and the glue between services.
/// Startup order follows spec 02 §1.2.
@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private let log = Logger.rekey("app")
    private var services: AppServices!
    private var runner: ActionRunner!
    private var statusItem: StatusItemController?
    /// The bindings last handed to the hotkey manager; settings changes re-register only when they differ.
    private var registeredBindings: [HotkeyBinding]?
    // TODO(Stage 4): remove when Settings exists
    private var apiKeyDialog: TemporaryAPIKeyDialog?
    private var settingsObservation: ObservationToken?
    private var handOffObserver: NSObjectProtocol?

    // MARK: Lifecycle

    func applicationWillFinishLaunching(_ notification: Notification) {
        if SingleInstance.handOffToRunningInstance() {
            log.info("Another Rekey instance is running; handing off and quitting")
            exit(0)
        }
        NSApp.mainMenu = MainMenu.make(target: self)
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        services = AppServices.live(openSettings: { [unowned self] tab in self.showSettings(tab) })
        runner = services.makeActionRunner(hooks: ActionRunnerHooks(
            playDoneSound: { NSSound(named: "Glass")?.play() },
            openSettings: { [unowned self] tab in self.showSettings(tab) },
            busyChanged: { [unowned self] busy in self.statusItem?.setBusy(busy) }
        ))
        handOffObserver = SingleInstance.observeHandOffs { [weak self] in
            self?.showSettings(.general)
        }

        // 1–2. Settings (first launch imports the Electron config), onboarding check.
        services.settings.load()
        let needsOnboarding = !services.settings.settings.onboardingDone

        // 3. Outside onboarding, ask for Accessibility right away (onboarding asks on its own page).
        // TODO(Stage 4): restore `!needsOnboarding &&` once the onboarding window exists; until then
        // nothing else would ask.
        if !services.permissions.isAccessibilityTrusted {
            services.permissions.requestAccessibility()
        }

        // 4. Menu-bar item.
        statusItem = StatusItemController(stateProvider: { [unowned self] in self.statusMenuState() }, handlers: .init(
            openSettings: { [unowned self] tab in self.showSettings(tab) },
            runAction: { [unowned self] id in self.runAction(id) },
            openTranslation: { [unowned self] in self.openTranslation(grabSelection: false) },
            togglePause: { [unowned self] in self.togglePause() },
            quit: { NSApp.terminate(nil) },
            setAPIKey: { [unowned self] in self.showAPIKeyDialog() } // TODO(Stage 4): remove when Settings exists
        ))

        // 5. Global hotkeys; report failures once at startup.
        services.hotkeys.onHotkey = { [unowned self] id in self.hotkeyPressed(id) }
        let failures = registerHotkeys()
        if !failures.isEmpty {
            showRegistrationFailures(failures)
        }

        // 6. Onboarding.
        if needsOnboarding {
            showOnboarding()
        }

        // `settings-changed`: re-register the hotkeys when actions, the translator shortcut or the paused
        // state changed (failures after startup are not alerted, spec 02 §2.2), refresh the icon/tooltip.
        settingsObservation = services.settings.observe { [unowned self] settings in
            if Self.hotkeyBindings(for: settings) != self.registeredBindings {
                self.registerHotkeys()
            }
            self.statusItem?.refresh()
        }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }

    /// `open` on the running app (or a click in Finder) opens Settings, like a second launch.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        showSettings(.general)
        return false
    }

    func applicationWillTerminate(_ notification: Notification) {
        services?.hotkeys.unregisterAll()
    }

    // MARK: Main menu actions

    @objc func showAbout(_ sender: Any?) {
        NSApp.activate()
        NSApp.orderFrontStandardAboutPanel(sender)
    }

    @objc func openSettings(_ sender: Any?) {
        showSettings(.general)
    }

    // MARK: Hotkeys

    /// Registers the enabled actions' shortcuts and the translator shortcut (none while paused).
    @discardableResult
    private func registerHotkeys() -> [HotkeyFailure] {
        let bindings = Self.hotkeyBindings(for: services.settings.settings)
        registeredBindings = bindings
        let failures = services.hotkeys.register(bindings)
        for failure in failures {
            log.error("Shortcut \(failure.shortcut, privacy: .public) for \(failure.name, privacy: .public) couldn't be registered")
        }
        return failures
    }

    /// `registerShortcuts()` semantics: nothing while paused; enabled actions with a shortcut, then the
    /// translator. Spec 02 §2.2.
    static func hotkeyBindings(for settings: AppSettings) -> [HotkeyBinding] {
        guard !settings.paused else { return [] }
        var bindings = settings.actions
            .filter { $0.enabled && !$0.shortcut.isEmpty }
            .map { HotkeyBinding(id: $0.id.uuidString, name: $0.name, accelerator: $0.shortcut) }
        if !settings.translator.shortcut.isEmpty {
            bindings.append(HotkeyBinding(
                id: HotkeyBinding.translatorID,
                name: HotkeyBinding.translatorName,
                accelerator: settings.translator.shortcut))
        }
        return bindings
    }

    private func hotkeyPressed(_ id: String) {
        if id == HotkeyBinding.translatorID {
            openTranslation(grabSelection: true)
        } else if let uuid = UUID(uuidString: id) {
            runAction(uuid)
        }
    }

    /// Startup alert for shortcuts that couldn't be registered. Spec 02 §1.2 step 5.
    private func showRegistrationFailures(_ failures: [HotkeyFailure]) {
        let alert = NSAlert()
        alert.alertStyle = .critical
        alert.messageText = "Some shortcuts couldn’t be registered"
        alert.informativeText = failures.map { "\($0.name): \($0.shortcut)" }.joined(separator: "\n")
            + "\n\nAnother app may be using them. Pick different ones in Rekey Settings."
        NSApp.activate()
        alert.runModal()
    }

    // MARK: Menu-bar item

    private func statusMenuState() -> StatusItemController.State {
        let settings = services.settings.settings
        return StatusItemController.State(
            paused: settings.paused,
            hasAPIKey: services.secrets.hint(for: settings.general.provider).hasKey,
            activeModel: settings.general.activeModel,
            actions: settings.actions.filter(\.enabled).map {
                .init(id: $0.id, name: $0.name, shortcut: Self.menuShortcut($0.shortcut))
            },
            translatorShortcut: Self.menuShortcut(settings.translator.shortcut),
            windowsAvailable: false // TODO(Stage 4): Settings and translation windows
        )
    }

    /// The accelerator as a menu key equivalent (display only), or nil when empty or not showable.
    private static func menuShortcut(_ accelerator: String) -> StatusItemController.MenuShortcut? {
        guard let combo = KeyCombo(accelerator: accelerator), let key = combo.menuKeyEquivalent else { return nil }
        return .init(keyEquivalent: key, modifiers: combo.modifiers.eventFlags)
    }

    private func togglePause() {
        do {
            try services.settings.update { $0.paused.toggle() }
        } catch {
            log.error("Could not save the paused state: \(error.localizedDescription, privacy: .public)")
        }
        // The settings observer re-registers (an empty list while paused); make sure even if saving failed.
        if Self.hotkeyBindings(for: services.settings.settings) != registeredBindings {
            registerHotkeys()
        }
        statusItem?.refresh()
    }

    // MARK: Action flow

    private func runAction(_ id: UUID) {
        runner.run(id)
    }

    private func openTranslation(grabSelection: Bool) {
        runner.openTranslator(grabSelection: grabSelection)
    }

    // MARK: Features of later stages

    /// TODO(Stage 4): Settings window (spec 03 §3). Until then Settings › General (the menu header, the error
    /// pill's "Settings" button, the alert's "Open Settings") opens the temporary API key dialog.
    private func showSettings(_ tab: SettingsTab) {
        guard tab == .general else {
            log.info("Settings window (\(tab.rawValue, privacy: .public)) is not implemented yet")
            return
        }
        showAPIKeyDialog()
    }

    // TODO(Stage 4): remove when Settings exists
    private func showAPIKeyDialog() {
        let dialog = apiKeyDialog ?? TemporaryAPIKeyDialog(settings: services.settings, secrets: services.secrets)
        apiKeyDialog = dialog
        dialog.run()
        statusItem?.refresh()
    }

    /// TODO(Stage 4): onboarding window (spec 02 §6.5).
    private func showOnboarding() {
        log.debug("Onboarding is not implemented yet")
    }
}
