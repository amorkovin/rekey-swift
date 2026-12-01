import Carbon.HIToolbox
import os

/// The OS layer under `CarbonHotkeyManager`: registers one hotkey per id and reports presses.
/// `CarbonHotkeySystem` in the app; a fake in tests, so the manager's logic is tested without global hotkeys.
@MainActor
protocol HotkeySystem: AnyObject {
    /// Called on the main actor, outside the Carbon event callback, with the id of a pressed hotkey.
    var onPressed: (@MainActor (UInt32) -> Void)? { get set }

    /// `RegisterEventHotKey`; returns its `OSStatus` (`noErr` on success). `exclusive` passes
    /// `kEventHotKeyExclusive`: without it macOS lets another process register the same combo (both then
    /// fire), so a conflict with another app or the Electron Rekey would go unreported.
    func register(keyCode: UInt32, modifiers: UInt32, id: UInt32, exclusive: Bool) -> OSStatus

    /// `UnregisterEventHotKey`; a no-op for an unknown id.
    func unregister(id: UInt32)
}

/// Carbon `RegisterEventHotKey` + one `kEventHotKeyPressed` handler on the application event target.
/// No permission needed; key codes are physical, so hotkeys fire on any input source. Spec 02 §2.4.
///
/// Concurrency: Carbon calls the handler on the main thread from the main event loop. The C callback can't
/// capture context, so it receives this object as an unretained `userData` pointer (valid because the handler
/// is removed in the isolated `deinit`), checks synchronously on the main actor that the id is one of ours
/// (otherwise the event passes on to other handlers), and defers `onPressed` with a main-actor `Task` so
/// clients never re-enter Carbon (e.g. re-register hotkeys) from inside the event dispatch.
@MainActor
final class CarbonHotkeySystem: HotkeySystem {
    var onPressed: (@MainActor (UInt32) -> Void)?

    private var refs: [UInt32: EventHotKeyRef] = [:]
    private var handlerRef: EventHandlerRef?
    private let log = Logger.rekey("hotkeys")

    init() {}

    isolated deinit {
        for ref in refs.values {
            UnregisterEventHotKey(ref)
        }
        if let handlerRef {
            RemoveEventHandler(handlerRef)
        }
    }

    func register(keyCode: UInt32, modifiers: UInt32, id: UInt32, exclusive: Bool) -> OSStatus {
        let installStatus = installHandlerIfNeeded()
        guard installStatus == noErr else { return installStatus }
        unregister(id: id)

        var ref: EventHotKeyRef?
        let hotKeyID = EventHotKeyID(signature: carbonHotKeySignature, id: id)
        let options = exclusive ? OptionBits(kEventHotKeyExclusive) : 0
        let status = RegisterEventHotKey(keyCode, modifiers, hotKeyID, GetApplicationEventTarget(), options, &ref)
        guard status == noErr, let ref else {
            return status == noErr ? OSStatus(eventHotKeyInvalidErr) : status
        }
        refs[id] = ref
        return noErr
    }

    func unregister(id: UInt32) {
        guard let ref = refs.removeValue(forKey: id) else { return }
        let status = UnregisterEventHotKey(ref)
        if status != noErr {
            log.error("UnregisterEventHotKey failed: \(status, privacy: .public)")
        }
    }

    /// Called from the C callback on the main thread. Returns false for ids that aren't ours.
    fileprivate func handlePressed(_ id: UInt32) -> Bool {
        guard refs[id] != nil else { return false }
        Task { @MainActor [weak self] in
            self?.onPressed?(id)
        }
        return true
    }

    private func installHandlerIfNeeded() -> OSStatus {
        guard handlerRef == nil else { return noErr }
        var eventType = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        let userData = Unmanaged.passUnretained(self).toOpaque()
        let status = InstallEventHandler(GetApplicationEventTarget(), carbonHotKeyHandler, 1, &eventType, userData, &handlerRef)
        if status != noErr {
            log.error("InstallEventHandler failed: \(status, privacy: .public)")
            handlerRef = nil
        }
        return status
    }
}

/// `'RKEY'`: tags Rekey's hotkeys so presses of other components' Carbon hotkeys pass through.
private let carbonHotKeySignature: OSType = 0x524B_4559

/// The `kEventHotKeyPressed` handler (a C function pointer: no captures, nonisolated).
private func carbonHotKeyHandler(_ next: EventHandlerCallRef?, _ event: EventRef?, _ userData: UnsafeMutableRawPointer?) -> OSStatus {
    guard let event, let userData else { return OSStatus(eventNotHandledErr) }
    var hotKeyID = EventHotKeyID()
    let status = GetEventParameter(
        event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
        nil, MemoryLayout<EventHotKeyID>.size, nil, &hotKeyID)
    guard status == noErr, hotKeyID.signature == carbonHotKeySignature else { return OSStatus(eventNotHandledErr) }

    let system = Unmanaged<CarbonHotkeySystem>.fromOpaque(userData).takeUnretainedValue()
    let id = hotKeyID.id
    guard Thread.isMainThread else {
        // Not expected (Carbon dispatches on the main event loop); hop without the ownership check.
        Task { @MainActor in _ = system.handlePressed(id) }
        return noErr
    }
    return MainActor.assumeIsolated {
        system.handlePressed(id) ? noErr : OSStatus(eventNotHandledErr)
    }
}
