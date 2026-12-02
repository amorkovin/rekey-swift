import Foundation
import os

/// The services the Settings window works with, as contract types (`AppServices.live()` passes the live
/// ones, tests pass fakes).
@MainActor
struct SettingsServices {
    let settings: any SettingsStoring
    let secrets: any SecretsStoring
    let llm: any LLMClient
    let hotkeys: any HotkeyRegistering
    let permissions: any PermissionsChecking
    let launchAtLogin: any LaunchAtLoginManaging

    /// Read-modify-write of the settings; a failed write is logged (observers are notified either way, so
    /// hotkeys are still re-registered from the in-memory settings).
    func update(_ change: (inout AppSettings) -> Void) {
        do {
            try settings.update(change)
        } catch {
            Logger.rekey("settings-window").error("Couldn't save the settings: \(error.localizedDescription, privacy: .public)")
        }
    }
}

/// Global shortcut registration state shared by the Actions and Translator tabs: the failures of the last
/// registration (spec 03 §2.5) and suspension while a shortcut recorder listens (spec 03 §2.3).
@MainActor
final class HotkeyStatusModel: ObservableObject {
    @Published private(set) var failures: [HotkeyFailure] = []
    /// Incremented to make every listening recorder stop (window closed or hidden).
    @Published private(set) var cancelRecordingsSignal = 0

    private let hotkeys: any HotkeyRegistering
    private var recordingCount = 0

    init(hotkeys: any HotkeyRegistering) {
        self.hotkeys = hotkeys
        failures = hotkeys.failures
    }

    var isRecording: Bool { recordingCount > 0 }

    /// Re-reads `HotkeyRegistering.failures`. The app's settings observer re-registers synchronously inside
    /// `SettingsStoring.update`, so this is current right after a save.
    func refresh() {
        let current = hotkeys.failures
        if current != failures { failures = current }
    }

    /// The failure of the binding with this id (`Action.id.uuidString` or `HotkeyBinding.translatorID`).
    func failure(id: String) -> HotkeyFailure? {
        failures.first { $0.id == id }
    }

    /// A recorder starts listening: global shortcuts are unregistered so the OS delivers the combo to the
    /// recorder instead of Rekey's hotkey handler.
    func beginRecording() {
        recordingCount += 1
        if recordingCount == 1 { hotkeys.suspend() }
    }

    /// A recorder stopped: re-registers (including a just-saved change) and refreshes the failures.
    func endRecording() {
        guard recordingCount > 0 else { return }
        recordingCount -= 1
        if recordingCount == 0 {
            hotkeys.resume()
            refresh()
        }
    }

    /// Stops every recorder (they call `endRecording`), and makes sure shortcuts are back.
    func cancelAllRecordings() {
        cancelRecordingsSignal += 1
        if recordingCount > 0 {
            recordingCount = 0
            hotkeys.resume()
            refresh()
        }
    }
}
