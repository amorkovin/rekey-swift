import AppKit

/// `ClipboardManaging` on an `NSPasteboard` (the general pasteboard in the app; tests pass a uniquely named
/// private pasteboard). Spec 01 §4.3, spec 02 §3.3 "Clipboard".
@MainActor
final class PasteboardClipboard: ClipboardManaging {
    /// Marker type that tells clipboard managers (Maccy, Paste, Raycast…) not to record a write. nspasteboard.org.
    static let transientType = NSPasteboard.PasteboardType("org.nspasteboard.TransientType")

    private let pasteboard: NSPasteboard
    private let pollInterval: Duration

    init(pasteboard: NSPasteboard = .general, pollInterval: Duration = .milliseconds(15)) {
        self.pasteboard = pasteboard
        self.pollInterval = pollInterval
    }

    var changeCount: Int { pasteboard.changeCount }

    func snapshot() -> ClipboardSnapshot {
        let items = (pasteboard.pasteboardItems ?? []).compactMap { item -> ClipboardSnapshot.Item? in
            // `data(forType:)` is nil for promised data that can't be produced now; such types are skipped,
            // and an item with nothing readable is dropped (Electron `snapshotClipboard` parity).
            let entries = item.types.compactMap { type in
                item.data(forType: type).map { ClipboardSnapshot.Entry(type: type.rawValue, data: $0) }
            }
            return entries.isEmpty ? nil : ClipboardSnapshot.Item(entries: entries)
        }
        return ClipboardSnapshot(items: items, changeCount: pasteboard.changeCount)
    }

    func restore(_ snapshot: ClipboardSnapshot) {
        pasteboard.clearContents()
        guard !snapshot.items.isEmpty else { return }
        let items = snapshot.items.map { saved in
            let item = NSPasteboardItem()
            for entry in saved.entries {
                item.setData(entry.data, forType: NSPasteboard.PasteboardType(entry.type))
            }
            return item
        }
        pasteboard.writeObjects(items)
    }

    @discardableResult
    func clear() -> Int {
        pasteboard.clearContents()
    }

    func readText() -> String? {
        guard let text = pasteboard.string(forType: .string), !text.isEmpty else { return nil }
        return text
    }

    @discardableResult
    func writeText(_ text: String, transient: Bool) -> Int {
        pasteboard.clearContents()
        let item = NSPasteboardItem()
        item.setString(text, forType: .string)
        if transient {
            item.setData(Data(), forType: Self.transientType)
        }
        pasteboard.writeObjects([item])
        return pasteboard.changeCount
    }

    func waitForChange(from baseline: Int, timeout: Duration) async -> Bool {
        let clock = ContinuousClock()
        let deadline = clock.now.advanced(by: timeout)
        while pasteboard.changeCount == baseline {
            guard clock.now < deadline, !Task.isCancelled else { return false }
            try? await Task.sleep(for: min(pollInterval, clock.now.duration(to: deadline)))
        }
        return true
    }
}
