import AppKit
import SwiftUI

/// The shortcut recorder field. Spec 03 §2.3 (states, interaction), §2.2 (key rules), spec 02 §2.4.
///
/// Click to listen, click again (or click elsewhere, Tab, Esc, or switch away from the window) to cancel,
/// Backspace/Delete to clear. While it listens, global shortcuts are suspended through `HotkeyStatusModel`
/// (otherwise the OS hands an already registered combo to Rekey's hotkey handler) and every key press is
/// swallowed, so ⌘W, ⌘Q or ⌘, can be recorded instead of acting. The stored format is the Electron
/// accelerator (`Control+Alt+Shift+G`).
struct ShortcutRecorder: View {
    let accelerator: String
    /// The row label, for VoiceOver.
    let label: String
    /// 260 for an action shortcut; nil = "narrow" (auto width, min 120).
    var width: CGFloat?
    /// Registered system-wide (rejects ⌥-only combos) rather than matched inside the translation window.
    var isGlobal = true
    /// The shortcut failed to register: warn border.
    var hasProblem = false
    @ObservedObject var hotkeyStatus: HotkeyStatusModel
    /// Returns false to reject the change (the display reverts).
    let onChange: (String) -> Bool

    @State private var recording = false
    @State private var heldModifiers: KeyModifiers = []
    @State private var error: String?

    var body: some View {
        ShortcutRecorderField(
            accelerator: accelerator,
            recording: recording,
            heldModifiers: heldModifiers,
            error: error,
            hasProblem: hasProblem,
            width: width,
            onToggle: { recording ? stop() : start() },
            onClear: { _ = onChange("") }
        )
        .background(
            RecorderKeyCapture(
                isActive: recording,
                onKey: handleKey,
                onModifiers: { heldModifiers = $0 },
                onCancel: { stop() }
            )
        )
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(label)
        .accessibilityValue(accessibilityValue)
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { recording ? stop() : start() }
        .onChange(of: recording) { _, isRecording in
            if isRecording { hotkeyStatus.beginRecording() } else { hotkeyStatus.endRecording() }
        }
        .onChange(of: hotkeyStatus.cancelRecordingsSignal) { _, _ in stop() }
        .onDisappear { stop() }
    }

    private var accessibilityValue: String {
        if recording { return "Recording. Press a key combination, or Escape to cancel" }
        return "Shortcut: \(KeyCombo(accelerator: accelerator)?.spokenLabel ?? "None")"
    }

    private func start() {
        heldModifiers = []
        error = nil
        recording = true
    }

    private func stop() {
        guard recording else { return }
        recording = false
        heldModifiers = []
        error = nil
    }

    private func handleKey(_ keyCode: UInt16, _ modifiers: KeyModifiers) {
        switch RecorderKeyMapping.result(keyCode: keyCode, modifiers: modifiers, isGlobal: isGlobal) {
        case .cancel:
            stop()
        case .clear:
            _ = onChange("")
            stop()
        case .accept(let newAccelerator):
            _ = onChange(newAccelerator) // a rejected change keeps the old value; the caller shows why
            stop()
        case .reject(let message):
            error = message
        case .ignore:
            break
        }
    }
}

/// The visible part: a 26 pt rounded field with key caps / text and a round clear button.
struct ShortcutRecorderField: View {
    let accelerator: String
    let recording: Bool
    let heldModifiers: KeyModifiers
    let error: String?
    let hasProblem: Bool
    let width: CGFloat?
    let onToggle: () -> Void
    let onClear: () -> Void

    private var symbols: [String] { KeyCombo(accelerator: accelerator)?.displaySymbols ?? [] }

    var body: some View {
        HStack(spacing: 4) {
            Button(action: onToggle) {
                content
                    .frame(maxWidth: .infinity, minHeight: 26, alignment: .leading)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            if !symbols.isEmpty && !recording {
                Button(action: onClear) {
                    Image(systemName: "xmark")
                        .font(.system(size: 8, weight: .bold))
                        .foregroundStyle(Color.white)
                        .frame(width: 18, height: 18)
                        .background(Circle().fill(Tokens.Palette.switchOff))
                }
                .buttonStyle(.plain)
                .help("Clear shortcut")
                .accessibilityLabel("Clear shortcut")
            }
        }
        .padding(.leading, 6)
        .padding(.trailing, 4)
        .frame(width: width, height: 26)
        .frame(minWidth: width == nil ? 120 : nil)
        .background(RoundedRectangle(cornerRadius: Tokens.Radius.field).fill(Tokens.Palette.surface))
        .overlay(
            RoundedRectangle(cornerRadius: Tokens.Radius.field)
                .strokeBorder(borderColor, lineWidth: 1)
        )
        .background(
            RoundedRectangle(cornerRadius: Tokens.Radius.field + 2)
                .stroke(Tokens.Palette.accent.opacity(0.45), lineWidth: 3)
                .padding(-2)
                .opacity(recording ? 1 : 0)
        )
        .overlay(alignment: .bottomLeading) {
            if recording, let error {
                Text(error)
                    .font(Tokens.Fonts.small)
                    .foregroundStyle(Tokens.Palette.warn)
                    .fixedSize()
                    .padding(.horizontal, 6)
                    .padding(.vertical, 3)
                    .background(RoundedRectangle(cornerRadius: 5).fill(Tokens.Palette.surface))
                    .overlay(RoundedRectangle(cornerRadius: 5).strokeBorder(Tokens.Palette.border, lineWidth: 1))
                    .shadow(color: .black.opacity(0.12), radius: 3, y: 1)
                    .offset(y: -30)
                    .allowsHitTesting(false)
            }
        }
    }

    @ViewBuilder private var content: some View {
        if recording {
            if heldModifiers.isEmpty {
                Text("Type shortcut…")
                    .font(.system(size: 12))
                    .foregroundStyle(Tokens.Palette.text3)
            } else {
                HStack(spacing: 4) {
                    SettingsKeyCaps(symbols: RecorderKeyMapping.partialSymbols(heldModifiers), small: true)
                    Text("…").foregroundStyle(Tokens.Palette.text3)
                }
            }
        } else if symbols.isEmpty {
            Text("Click to record shortcut")
                .font(.system(size: 12))
                .foregroundStyle(Tokens.Palette.text3)
        } else {
            SettingsKeyCaps(symbols: symbols, small: true)
        }
    }

    private var borderColor: Color {
        if recording { return Tokens.Palette.accent }
        if hasProblem { return Tokens.Palette.warn }
        return Tokens.Palette.borderStrong
    }
}

// MARK: - Key capture

/// While active: becomes first responder and swallows key presses through a local event monitor (which runs
/// before menu key equivalents), reports held modifiers, and cancels on a click outside the recorder, on
/// losing first responder, or when the window resigns key or closes.
private struct RecorderKeyCapture: NSViewRepresentable {
    let isActive: Bool
    let onKey: (UInt16, KeyModifiers) -> Void
    let onModifiers: (KeyModifiers) -> Void
    let onCancel: () -> Void

    func makeNSView(context: Context) -> KeyCaptureView { KeyCaptureView() }

    func updateNSView(_ view: KeyCaptureView, context: Context) {
        view.onKey = onKey
        view.onModifiers = onModifiers
        view.onCancel = onCancel
        view.setActive(isActive)
    }

    static func dismantleNSView(_ view: KeyCaptureView, coordinator: ()) {
        view.setActive(false)
    }
}

private final class KeyCaptureView: NSView {
    var onKey: (UInt16, KeyModifiers) -> Void = { _, _ in }
    var onModifiers: (KeyModifiers) -> Void = { _ in }
    var onCancel: () -> Void = {}

    private var active = false
    private var monitor: Any?
    private var windowObservers: [NSObjectProtocol] = []

    override var acceptsFirstResponder: Bool { active }

    func setActive(_ newValue: Bool) {
        guard newValue != active else { return }
        active = newValue
        if newValue {
            install()
        } else {
            uninstall()
        }
    }

    private func install() {
        // Defer: the view may not be in its window yet during the SwiftUI update that activates it.
        DispatchQueue.main.async { [weak self] in
            guard let self, self.active, let window = self.window else { return }
            window.makeFirstResponder(self)
            self.monitor = NSEvent.addLocalMonitorForEvents(
                matching: [.keyDown, .flagsChanged, .leftMouseDown, .rightMouseDown]
            ) { [weak self] event in
                self?.handle(event) ?? event
            }
            let center = NotificationCenter.default
            for name in [NSWindow.didResignKeyNotification, NSWindow.willCloseNotification] {
                self.windowObservers.append(center.addObserver(forName: name, object: window, queue: .main) { [weak self] _ in
                    MainActor.assumeIsolated { self?.cancel() }
                })
            }
        }
    }

    private func uninstall() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
        windowObservers.forEach(NotificationCenter.default.removeObserver)
        windowObservers = []
        if window?.firstResponder === self { window?.makeFirstResponder(nil) }
    }

    private func handle(_ event: NSEvent) -> NSEvent? {
        guard active, event.window === window else { return event }
        switch event.type {
        case .keyDown:
            onKey(event.keyCode, KeyModifiers(event.modifierFlags))
            return nil
        case .flagsChanged:
            onModifiers(KeyModifiers(event.modifierFlags))
            return event
        case .leftMouseDown, .rightMouseDown:
            // A click on the recorder itself toggles it through its button; anywhere else cancels (blur).
            if !bounds.contains(convert(event.locationInWindow, from: nil)) { cancel() }
            return event
        default:
            return event
        }
    }

    private func cancel() {
        guard active else { return }
        onCancel()
    }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        active // swallow ⌘W & co. even if the monitor missed them
    }

    override func resignFirstResponder() -> Bool {
        if active {
            DispatchQueue.main.async { [weak self] in self?.cancel() }
        }
        return true
    }
}
