import Foundation
import Testing

/// `ActionRunner` with a fake for every collaborator: no real keystrokes, hotkeys, pasteboard, network or
/// waiting. The fakes write into one ordered log so the exact sequence of spec 02 §3.2 can be checked.
@MainActor
struct ActionRunnerTests {
    // MARK: - Replace mode

    @Test func replaceHappyPath() async throws {
        let h = Harness(mode: .replace)
        try await h.run()

        #expect(h.log.events == [
            "snapshot", "clear", "sleep(800)", "⌘X", "wait(500)", "read",
            "llm(Fix: hello)",
            "write(ANSWER, transient)", "⌘V(ANSWER)", "sleep(600)", "restore",
        ])
        #expect(h.llm.requests == [.init(prompt: "Fix: hello", provider: .openai, model: "gpt-4o-mini", apiKey: Harness.testKey)])
        #expect(h.indicator.events == [.show(.working("Fix")), .show(.replaced)])
        #expect(h.hotkeys.escapeEvents.first == "enable")
        #expect(h.hotkeys.escapeEvents.last == "disable")
        #expect(!h.hotkeys.escapeEnabled)
        #expect(h.busy == [true, false])
        #expect(h.clipboard.items == Harness.originalClipboard)
        #expect(!h.runner.isBusy)
    }

    @Test func replaceWithoutClipboardRestoreKeepsTheAnswer() async throws {
        var general = GeneralSettings()
        general.restoreClipboard = false
        let h = Harness(mode: .replace, general: general)
        try await h.run()

        #expect(h.log.events == [
            "snapshot", "clear", "sleep(800)", "⌘X", "wait(500)", "read",
            "llm(Fix: hello)", "write(ANSWER)", "⌘V(ANSWER)",
        ])
        #expect(h.clipboard.plainText == "ANSWER")
    }

    @Test func playsTheDoneSoundAfterTheRestore() async throws {
        var general = GeneralSettings()
        general.playSound = true
        let h = Harness(mode: .replace, general: general)
        try await h.run()

        #expect(Array(h.log.events.suffix(3)) == ["sleep(600)", "restore", "sound"])
    }

    @Test func usesTheActiveProviderModelAndKey() async throws {
        var general = GeneralSettings(provider: .anthropic)
        general.setModel("claude-test", for: .anthropic)
        let h = Harness(mode: .replace, general: general, keys: [.anthropic: "anthropic-test-key"])
        try await h.run()

        #expect(h.llm.requests.map(\.provider) == [.anthropic])
        #expect(h.llm.requests.map(\.model) == ["claude-test"])
        #expect(h.llm.requests.map(\.apiKey) == ["anthropic-test-key"])
    }

    // MARK: - Copy and window modes

    @Test func copyModeRestoresBeforeAskingAndCopiesTheAnswer() async throws {
        let h = Harness(mode: .copy)
        try await h.run()

        #expect(h.log.events == [
            "snapshot", "clear", "sleep(800)", "⌘C", "wait(500)", "read", "restore",
            "llm(Fix: hello)", "write(ANSWER)",
        ])
        #expect(h.indicator.events == [.show(.working("Fix")), .show(.copied)])
        #expect(h.clipboard.plainText == "ANSWER")
        #expect(h.keystrokes.pasted.isEmpty)
    }

    @Test func windowModeShowsTheResultAndLeavesTheClipboardAlone() async throws {
        let h = Harness(mode: .window)
        try await h.run()

        #expect(h.log.events == [
            "snapshot", "clear", "sleep(800)", "⌘C", "wait(500)", "read", "restore", "llm(Fix: hello)",
        ])
        #expect(h.resultWindow.shown == [.init(title: "Fix", text: "ANSWER")])
        #expect(h.indicator.events == [.show(.working("Fix")), .hide])
        #expect(h.clipboard.items == Harness.originalClipboard)
    }

    // MARK: - Nothing selected

    @Test(arguments: [ResultMode.replace, .copy, .window])
    func noSelectionShowsTheHintAndRestoresTheClipboard(mode: ResultMode) async throws {
        let h = Harness(mode: mode)
        h.keystrokes.selection = .none
        try await h.run()

        let key = mode == .replace ? "⌘X" : "⌘C"
        #expect(h.log.events == ["snapshot", "clear", "sleep(800)", key, "wait(500)", "restore"])
        #expect(h.indicator.events == [.show(.working("Fix")), .show(.empty)])
        #expect(h.llm.requests.isEmpty)
        #expect(h.clipboard.items == Harness.originalClipboard)
        #expect(h.busy == [true, false])
        #expect(!h.hotkeys.escapeEnabled)
    }

    @Test func aCutWithoutTextIsPastedBack() async throws {
        let h = Harness(mode: .replace)
        h.keystrokes.selection = .image
        try await h.run()

        #expect(h.log.events == [
            "snapshot", "clear", "sleep(800)", "⌘X", "wait(500)", "read", "wait(200)",
            "⌘V(<image>)", "sleep(600)", "restore",
        ])
        #expect(h.indicator.events.last == .show(.empty))
        #expect(h.llm.requests.isEmpty)
        #expect(h.clipboard.items == Harness.originalClipboard)
    }

    // MARK: - Checks before any keystroke

    @Test func missingAccessibilityPostsNoKeystrokesAndOffersFix() async throws {
        let h = Harness(mode: .replace)
        h.permissions.trusted = false
        #expect(h.runner.run(h.action.id) == nil)

        #expect(h.log.events.isEmpty)
        #expect(h.keystrokes.sent.isEmpty)
        #expect(h.busy.isEmpty)
        #expect(h.indicator.events == [.show(.error("Needs Accessibility access", button: .fix))])

        try #require(h.indicator.onClick != nil)
        h.indicator.onClick?()
        #expect(h.permissions.events == ["request", "open"])
    }

    @Test func noAPIKeyReportsBeforeTouchingTheClipboard() async throws {
        let h = Harness(mode: .replace, keys: [:])
        #expect(h.runner.run(h.action.id) == nil)

        #expect(h.log.events.isEmpty)
        #expect(h.llm.requests.isEmpty)
        #expect(h.indicator.events == [.show(.error("Add your OpenAI API key", button: .settings))])
        h.indicator.onClick?()
        #expect(h.openedSettings == [.general])
    }

    // MARK: - Errors and cancel after the cut

    @Test func llmErrorAfterCutPastesTheSelectionBack() async throws {
        let h = Harness(mode: .replace)
        h.llm.behavior = { _ throws(LLMError) in
            throw .api(provider: .openai, status: 500, apiCode: nil, message: "500: Internal error")
        }
        try await h.run()

        #expect(h.log.events == [
            "snapshot", "clear", "sleep(800)", "⌘X", "wait(500)", "read",
            "llm(Fix: hello)", "⌘V(hello)", "sleep(600)", "restore",
        ])
        #expect(h.keystrokes.pasted == ["hello"])
        #expect(!h.clipboard.writes.contains { $0.contains("500") })
        #expect(h.indicator.events.last == .show(.error("Request failed", button: .details)))
        #expect(h.busy == [true, false])

        h.indicator.onClick?()
        #expect(h.alerts.presented.map(\.title) == ["Rekey request failed"])
        #expect(h.alerts.presented.first?.detail == "500: Internal error")
    }

    @Test func pasteBackRewritesTheCutTextIfTheClipboardChanged() async throws {
        let h = Harness(mode: .replace)
        h.llm.behavior = { [clipboard = h.clipboard] _ throws(LLMError) in
            clipboard.appWrites(text: "copied meanwhile")
            throw .network(provider: .openai, message: "offline")
        }
        try await h.run()

        #expect(Array(h.log.events.suffix(4)) == ["write(hello, transient)", "⌘V(hello)", "sleep(600)", "restore"])
        #expect(h.indicator.events.last == .show(.error("No connection to OpenAI", button: .details)))
    }

    @Test func escDuringTheRequestCancelsAndPastesBack() async throws {
        let h = Harness(mode: .replace)
        h.llm.behavior = { [hotkeys = h.hotkeys] _ throws(LLMError) in
            hotkeys.pressEscape()
            if Task.isCancelled { throw .canceled }
            return "TOO LATE"
        }
        try await h.run()

        #expect(h.llm.sawCancellation)
        #expect(h.keystrokes.pasted == ["hello"])
        #expect(Array(h.log.events.suffix(3)) == ["⌘V(hello)", "sleep(600)", "restore"])
        #expect(h.indicator.events == [.show(.working("Fix")), .hide])
        #expect(h.alerts.presented.isEmpty)
        #expect(!h.hotkeys.escapeEnabled)
        #expect(h.clipboard.items == Harness.originalClipboard)
    }

    @Test func escWinsOverALateAnswer() async throws {
        let h = Harness(mode: .copy)
        h.llm.behavior = { [hotkeys = h.hotkeys] _ throws(LLMError) in
            hotkeys.pressEscape()
            return "LATE"
        }
        try await h.run()

        #expect(h.clipboard.writes.isEmpty)
        #expect(h.indicator.events.last == .hide)
    }

    @Test func escDuringTheModifierWaitSkipsTheKeystroke() async throws {
        let h = Harness(mode: .replace)
        h.log.onSleep = { [hotkeys = h.hotkeys] duration in
            if duration == ActionRunner.Timing.modifierRelease { hotkeys.pressEscape() }
        }
        try await h.run()

        #expect(h.log.events == ["snapshot", "clear", "sleep(800)", "restore"])
        #expect(h.keystrokes.sent.isEmpty)
        #expect(h.indicator.events == [.show(.working("Fix")), .hide])
        #expect(h.clipboard.items == Harness.originalClipboard)
    }

    @Test func aFailedKeystrokeRestoresTheClipboardAndReports() async throws {
        let h = Harness(mode: .replace)
        h.keystrokes.error = .accessibilityNotTrusted
        try await h.run()

        #expect(h.log.events == ["snapshot", "clear", "sleep(800)", "⌘X failed", "restore"])
        #expect(h.indicator.events.last == .show(.error("Needs Accessibility access", button: .fix)))
        #expect(h.llm.requests.isEmpty)
    }

    // MARK: - Indicator off → alert

    @Test func withTheIndicatorOffErrorsShowAnAlert() async throws {
        let h = Harness(mode: .replace)
        h.indicator.enabled = false
        h.alerts.clickRemedy = true
        h.llm.behavior = { _ throws(LLMError) in
            throw .api(provider: .openai, status: 401, apiCode: "invalid_api_key", message: "401 (invalid_api_key): Incorrect API key")
        }
        try await h.run()

        #expect(h.keystrokes.pasted == ["hello"])
        let alert = try #require(h.alerts.presented.first)
        #expect(alert.title == "OpenAI rejected the API key")
        #expect(alert.buttons == ["Open Settings", "OK"])
        #expect(h.openedSettings == [.general])
    }

    @Test func withTheIndicatorOffMissingAccessibilityShowsTheSystemSettingsAlert() async throws {
        let h = Harness(mode: .copy)
        h.indicator.enabled = false
        h.permissions.trusted = false
        h.alerts.clickRemedy = true
        h.runner.run(h.action.id)

        let alert = try #require(h.alerts.presented.first)
        #expect(alert.title == "Rekey needs Accessibility access")
        #expect(alert.buttons == ["Open System Settings", "OK"])
        #expect(h.permissions.events == ["request", "open"])
        #expect(h.log.events.isEmpty)
    }

    // MARK: - One at a time

    @Test func aSecondHotkeyWhileRunningIsIgnored() async throws {
        let h = Harness(mode: .replace)
        let first = try #require(h.runner.run(h.action.id))
        #expect(h.runner.isBusy)
        #expect(h.runner.run(h.action.id) == nil)
        #expect(h.runner.run(h.settings.settings.actions[1].id) == nil)
        await first.value

        #expect(h.llm.requests.count == 1)
        #expect(h.log.events.filter { $0 == "⌘X" }.count == 1)
        #expect(h.busy == [true, false])

        // Free again afterwards.
        try await h.run()
        #expect(h.llm.requests.count == 2)
    }

    @Test func unknownActionDoesNothing() {
        let h = Harness(mode: .replace)
        #expect(h.runner.run(UUID()) == nil)
        #expect(h.log.events.isEmpty)
        #expect(h.busy.isEmpty)
    }

    // MARK: - Translator

    @Test func translatorGrabsWithCopyRestoresAndOpensTheWindow() async throws {
        let h = Harness(mode: .replace)
        let task = try #require(h.runner.openTranslator(grabSelection: true))
        await task.value

        #expect(h.log.events == ["snapshot", "clear", "sleep(800)", "⌘C", "wait(500)", "read", "restore"])
        #expect(h.translation.opened == ["hello"])
        #expect(h.clipboard.items == Harness.originalClipboard)
        #expect(h.indicator.events.isEmpty)
        #expect(h.busy.isEmpty)
        #expect(!h.runner.isBusy)
    }

    @Test func translatorDoesNotOverlapARunningAction() async throws {
        let h = Harness(mode: .replace)
        let action = try #require(h.runner.run(h.action.id))
        #expect(h.runner.openTranslator(grabSelection: true) == nil)
        #expect(h.runner.openTranslator(grabSelection: false) == nil)
        await action.value

        #expect(h.translation.opened.isEmpty)
        #expect(h.log.events.filter { $0 == "⌘C" }.isEmpty)
    }

    @Test func anActionDoesNotOverlapTheTranslatorGrab() async throws {
        let h = Harness(mode: .replace)
        let grab = try #require(h.runner.openTranslator(grabSelection: true))
        #expect(h.runner.run(h.action.id) == nil)
        await grab.value

        #expect(h.llm.requests.isEmpty)
        #expect(h.translation.opened == ["hello"])
    }

    @Test func translatorWithoutSelectionOpensEmpty() async throws {
        let h = Harness(mode: .replace)
        h.keystrokes.selection = .none
        await h.runner.openTranslator(grabSelection: true)?.value

        #expect(h.translation.opened == [nil])
        #expect(h.clipboard.items == Harness.originalClipboard)
    }

    @Test func translatorWithoutAccessibilityOpensEmptyWithoutKeystrokes() {
        let h = Harness(mode: .replace)
        h.permissions.trusted = false
        #expect(h.runner.openTranslator(grabSelection: true) == nil)

        #expect(h.translation.opened == [nil])
        #expect(h.log.events.isEmpty)
    }

    @Test func translatorHotkeyIsIgnoredWhileTheWindowIsKey() {
        let h = Harness(mode: .replace)
        h.translation.isKeyWindow = true
        #expect(h.runner.openTranslator(grabSelection: true) == nil)

        #expect(h.translation.opened.isEmpty)
        #expect(h.log.events.isEmpty)
    }

    // MARK: - Error presentation

    @Test func errorMapping() {
        #expect(ActionError.llm(.noAPIKey(.google)).alert.title == "Add your Google API key")
        #expect(ActionError.llm(.noAPIKey(.google)).alert.buttons == ["Open Settings", "OK"])
        let modelError = ActionError.llm(.api(provider: .anthropic, status: 404, apiCode: "not_found_error", message: "404: model"))
        #expect(modelError.indicatorButton == .settings)
        #expect(modelError.shortText == "Model not available")
        #expect(modelError.alert.buttons == ["OK"])
        #expect(ActionError(KeystrokeError.accessibilityNotTrusted) == .accessibilityNotTrusted)
        #expect(ActionError.keystrokeFailed.indicatorButton == .details)
        #expect(ActionError.canceled.isCanceled)
    }
}

// MARK: - Harness

@MainActor
private final class Harness {
    static let testKey = "test-key-not-real"
    /// An RTF + plain text item and an image item: restore must bring back exactly these.
    static let originalClipboard: [ClipboardSnapshot.Item] = [
        .init(entries: [
            .init(type: "public.rtf", data: Data("{\\rtf1 old}".utf8)),
            .init(type: FakeClipboard.plainTextType, data: Data("old".utf8)),
        ]),
        .init(entries: [.init(type: "public.png", data: Data([0x89, 0x50, 0x4E, 0x47]))]),
    ]

    let log = FlowLog()
    let settings: InMemorySettingsStore
    let secrets = InMemorySecretsStore()
    let clipboard: FakeClipboard
    let keystrokes: FakeKeystrokes
    let hotkeys = FakeHotkeys()
    let llm: FakeLLM
    let permissions = FakePermissions()
    let indicator = FakeIndicator()
    let resultWindow = FakeResultWindow()
    let translation = FakeTranslationWindow()
    let alerts = FakeAlerts()
    var busy: [Bool] = []
    var openedSettings: [SettingsTab] = []
    private(set) var runner: ActionRunner!

    init(mode: ResultMode, general: GeneralSettings = GeneralSettings(), keys: [ProviderID: String] = [.openai: Harness.testKey]) {
        var settings = AppSettings.defaults()
        settings.general = general
        settings.actions[0].name = "Fix"
        settings.actions[0].prompt = "Fix: %text%"
        settings.actions[0].mode = mode
        self.settings = InMemorySettingsStore(settings: settings)
        clipboard = FakeClipboard(log: log, items: Self.originalClipboard)
        keystrokes = FakeKeystrokes(log: log, clipboard: clipboard)
        llm = FakeLLM(log: log)
        for (provider, key) in keys {
            try? secrets.setAPIKey(key, for: provider)
        }

        runner = ActionRunner(
            settings: self.settings,
            secrets: secrets,
            llm: llm,
            hotkeys: hotkeys,
            keystrokes: keystrokes,
            clipboard: clipboard,
            permissions: permissions,
            indicator: indicator,
            resultWindow: resultWindow,
            translationWindow: translation,
            alerts: alerts,
            hooks: ActionRunnerHooks(
                sleep: { [log] duration in
                    log.append("sleep(\(milliseconds(duration)))")
                    log.onSleep?(duration)
                },
                playDoneSound: { [log] in log.append("sound") },
                openSettings: { [unowned self] tab in self.openedSettings.append(tab) },
                busyChanged: { [unowned self] busy in self.busy.append(busy) }
            )
        )
    }

    var action: Action { settings.settings.actions[0] }

    /// Runs the first action to the end.
    func run() async throws {
        let task = try #require(runner.run(action.id))
        await task.value
    }
}

private func milliseconds(_ duration: Duration) -> Int {
    let (seconds, attoseconds) = duration.components
    return Int(seconds) * 1000 + Int(attoseconds / 1_000_000_000_000_000)
}

/// The ordered log of clipboard, keystroke, LLM, wait and sound events.
@MainActor
private final class FlowLog {
    private(set) var events: [String] = []
    /// Called on every wait (e.g. to press Esc during the modifier wait).
    var onSleep: (@MainActor (Duration) -> Void)?

    func append(_ event: String) { events.append(event) }
}

// MARK: - Fakes

@MainActor
private final class FakeClipboard: ClipboardManaging {
    static let plainTextType = "public.utf8-plain-text"

    private let log: FlowLog
    private(set) var items: [ClipboardSnapshot.Item]
    private(set) var changeCount = 100
    /// Texts Rekey wrote (never error messages).
    private(set) var writes: [String] = []

    init(log: FlowLog, items: [ClipboardSnapshot.Item]) {
        self.log = log
        self.items = items
    }

    var plainText: String? {
        let data = items.first?.entries.first { $0.type == Self.plainTextType }?.data
        return data.flatMap { String(data: $0, encoding: .utf8) }.flatMap { $0.isEmpty ? nil : $0 }
    }

    func snapshot() -> ClipboardSnapshot {
        log.append("snapshot")
        return ClipboardSnapshot(items: items, changeCount: changeCount)
    }

    func restore(_ snapshot: ClipboardSnapshot) {
        log.append("restore")
        items = snapshot.items
        changeCount += 1
    }

    func clear() -> Int {
        log.append("clear")
        items = []
        changeCount += 1
        return changeCount
    }

    func readText() -> String? {
        log.append("read")
        return plainText
    }

    func writeText(_ text: String, transient: Bool) -> Int {
        log.append(transient ? "write(\(text), transient)" : "write(\(text))")
        writes.append(text)
        setText(text)
        return changeCount
    }

    func waitForChange(from baseline: Int, timeout: Duration) async -> Bool {
        log.append("wait(\(milliseconds(timeout)))")
        return changeCount != baseline
    }

    /// The target app (or the user) writes the pasteboard; not logged.
    func appWrites(text: String) { setText(text) }

    func appWritesImage() {
        items = [.init(entries: [.init(type: "public.png", data: Data([1, 2, 3]))])]
        changeCount += 1
    }

    private func setText(_ text: String) {
        items = [.init(entries: [.init(type: Self.plainTextType, data: Data(text.utf8))])]
        changeCount += 1
    }
}

@MainActor
private final class FakeKeystrokes: KeystrokeSending {
    enum Selection { case none, text(String), image }

    private let log: FlowLog
    private let clipboard: FakeClipboard
    /// What the frontmost app has selected; ⌘X/⌘C put it on the clipboard.
    var selection: Selection = .text("hello")
    var error: KeystrokeError?
    private(set) var sent: [EditCommand] = []
    /// The clipboard's plain text at each ⌘V.
    private(set) var pasted: [String] = []

    init(log: FlowLog, clipboard: FakeClipboard) {
        self.log = log
        self.clipboard = clipboard
    }

    func send(_ command: EditCommand) async throws(KeystrokeError) {
        let name = switch command {
        case .cut: "⌘X"
        case .copy: "⌘C"
        case .paste: "⌘V"
        }
        if let error {
            log.append("\(name) failed")
            throw error
        }
        sent.append(command)
        switch command {
        case .cut, .copy:
            log.append(name)
            switch selection {
            case .none: break
            case .text(let text): clipboard.appWrites(text: text)
            case .image: clipboard.appWritesImage()
            }
        case .paste:
            let text = clipboard.plainText
            log.append("⌘V(\(text ?? "<image>"))")
            if let text { pasted.append(text) }
        }
    }
}

@MainActor
private final class FakeHotkeys: HotkeyRegistering {
    var onHotkey: (@MainActor (String) -> Void)?
    let failures: [HotkeyFailure] = []
    let isSuspended = false
    private var escapeHandler: (@MainActor () -> Void)?
    private(set) var escapeEvents: [String] = []

    var escapeEnabled: Bool { escapeHandler != nil }

    func register(_ bindings: [HotkeyBinding]) -> [HotkeyFailure] { [] }
    func suspend() {}
    func resume() -> [HotkeyFailure] { [] }

    func enableEscape(_ handler: @escaping @MainActor () -> Void) -> Bool {
        escapeEvents.append("enable")
        escapeHandler = handler
        return true
    }

    func disableEscape() {
        if escapeHandler != nil { escapeEvents.append("disable") }
        escapeHandler = nil
    }

    func unregisterAll() { disableEscape() }

    /// The user presses Esc (only does something while registered).
    func pressEscape() { escapeHandler?() }
}

@MainActor
private final class FakeLLM: LLMClient {
    struct Request: Equatable {
        var prompt: String
        var provider: ProviderID
        var model: String
        var apiKey: String
    }

    private let log: FlowLog
    var behavior: @MainActor (String) async throws(LLMError) -> String = { _ in "ANSWER" }
    private(set) var requests: [Request] = []
    private(set) var sawCancellation = false

    init(log: FlowLog) {
        self.log = log
    }

    nonisolated func complete(prompt: String, provider: ProviderID, model: String, apiKey: String) async throws(LLMError) -> String {
        try await answer(Request(prompt: prompt, provider: provider, model: model, apiKey: apiKey))
    }

    nonisolated func listModels(provider: ProviderID, apiKey: String) async throws(LLMError) -> [String] { [] }

    private func answer(_ request: Request) async throws(LLMError) -> String {
        log.append("llm(\(request.prompt))")
        requests.append(request)
        defer { sawCancellation = sawCancellation || Task.isCancelled }
        return try await behavior(request.prompt)
    }
}

@MainActor
private final class FakePermissions: PermissionsChecking {
    var trusted = true
    private(set) var events: [String] = []

    var isAccessibilityTrusted: Bool { trusted }

    func requestAccessibility() -> Bool {
        events.append("request")
        return trusted
    }

    func openAccessibilitySettings() { events.append("open") }
}

@MainActor
private final class FakeIndicator: IndicatorPresenting {
    enum Event: Equatable {
        case show(IndicatorState)
        case hide
    }

    var enabled = true
    private(set) var events: [Event] = []
    private(set) var onClick: (@MainActor () -> Void)?

    func show(_ state: IndicatorState, onClick: (@MainActor () -> Void)?) -> Bool {
        guard enabled else { return false }
        events.append(.show(state))
        self.onClick = onClick
        return true
    }

    func hide() { events.append(.hide) }
}

@MainActor
private final class FakeResultWindow: ResultPresenting {
    struct Shown: Equatable {
        var title: String
        var text: String
    }

    private(set) var shown: [Shown] = []

    func show(title: String, text: String) { shown.append(Shown(title: title, text: text)) }
    func close() {}
}

@MainActor
private final class FakeTranslationWindow: TranslationWindowOpening {
    var isKeyWindow = false
    private(set) var opened: [String?] = []

    func open(text: String?) { opened.append(text) }
}

@MainActor
private final class FakeAlerts: AlertPresenting {
    var clickRemedy = false
    private(set) var presented: [ErrorAlert] = []

    func present(_ alert: ErrorAlert) -> Bool {
        presented.append(alert)
        return clickRemedy && alert.remedy != nil
    }
}
