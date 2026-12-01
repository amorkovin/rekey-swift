import Foundation

/// The general pasteboard: full snapshots, plain-text read/write, change detection.
/// Implemented in `System/Clipboard`. Spec 01 §4.3, spec 02 §3.3 "Clipboard".
@MainActor
protocol ClipboardManaging: AnyObject {
    /// `NSPasteboard.general.changeCount`.
    var changeCount: Int { get }

    /// Every `NSPasteboardItem` with every type's data, in order (RTF, images, file URLs… not just
    /// text). Types whose data can't be read (lazy promises) are skipped.
    func snapshot() -> ClipboardSnapshot

    /// `clearContents()` and writes the snapshot's items back; an empty snapshot leaves the
    /// pasteboard empty.
    func restore(_ snapshot: ClipboardSnapshot)

    /// Empties the pasteboard (so "nothing selected" is detectable) and returns the new change count.
    @discardableResult
    func clear() -> Int

    /// The plain-text flavor, or nil when there is none or it is empty.
    func readText() -> String?

    /// Replaces the contents with `text`. `transient` adds `org.nspasteboard.TransientType` so
    /// clipboard managers skip it (used for Rekey's intermediate writes). Returns the new change count.
    @discardableResult
    func writeText(_ text: String, transient: Bool) -> Int

    /// Polls `changeCount` (every ~10–20 ms) until it differs from `baseline` or `timeout` passes.
    /// Returns true if it changed. Replaces Electron's fixed 200 ms wait after ⌘X/⌘C.
    func waitForChange(from baseline: Int, timeout: Duration) async -> Bool
}

/// A copy of the pasteboard contents. Value type, safe to keep across awaits.
struct ClipboardSnapshot: Equatable, Sendable {
    struct Item: Equatable, Sendable {
        /// (pasteboard type raw value, data), in the item's type order.
        var entries: [Entry]

        init(entries: [Entry]) { self.entries = entries }
    }

    struct Entry: Equatable, Sendable {
        /// `NSPasteboard.PasteboardType.rawValue`, e.g. `public.utf8-plain-text`.
        var type: String
        var data: Data

        init(type: String, data: Data) {
            self.type = type
            self.data = data
        }
    }

    var items: [Item]
    /// Change count right after the snapshot was taken.
    var changeCount: Int

    init(items: [Item], changeCount: Int) {
        self.items = items
        self.changeCount = changeCount
    }

    var isEmpty: Bool { items.isEmpty }
}
