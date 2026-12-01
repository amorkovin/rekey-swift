import AppKit
import Testing

/// `PasteboardClipboard` on a uniquely named private pasteboard, released after each test.
/// Never touches `NSPasteboard.general`. Spec 01 §4.3.
@MainActor
struct ClipboardTests {
    private static let customType = NSPasteboard.PasteboardType("com.andreymorkovin.rekey.tests.custom")

    private func withPasteboard(_ body: (NSPasteboard, PasteboardClipboard) throws -> Void) rethrows {
        let pasteboard = NSPasteboard(name: NSPasteboard.Name("com.andreymorkovin.rekey.tests.\(UUID().uuidString)"))
        defer { pasteboard.releaseGlobally() }
        try body(pasteboard, PasteboardClipboard(pasteboard: pasteboard))
    }

    private func withPasteboard(_ body: @MainActor (NSPasteboard, PasteboardClipboard) async throws -> Void) async rethrows {
        let pasteboard = NSPasteboard(name: NSPasteboard.Name("com.andreymorkovin.rekey.tests.\(UUID().uuidString)"))
        defer { pasteboard.releaseGlobally() }
        try await body(pasteboard, PasteboardClipboard(pasteboard: pasteboard))
    }

    @Test func writesAndReadsText() {
        withPasteboard { pasteboard, clipboard in
            let before = clipboard.changeCount
            let count = clipboard.writeText("Привет, world", transient: false)
            #expect(count == pasteboard.changeCount)
            #expect(count != before)
            #expect(clipboard.readText() == "Привет, world")
            #expect(pasteboard.types?.contains(PasteboardClipboard.transientType) == false)
        }
    }

    @Test func transientWritesCarryTheMarker() throws {
        try withPasteboard { pasteboard, clipboard in
            clipboard.writeText("result", transient: true)
            let item = try #require(pasteboard.pasteboardItems?.first)
            #expect(item.types.contains(PasteboardClipboard.transientType))
            #expect(item.string(forType: .string) == "result")
            #expect(pasteboard.pasteboardItems?.count == 1)
        }
    }

    @Test func readTextIsNilWhenEmptyOrMissing() {
        withPasteboard { pasteboard, clipboard in
            #expect(clipboard.readText() == nil)
            clipboard.writeText("", transient: false)
            #expect(clipboard.readText() == nil)
            pasteboard.clearContents()
            pasteboard.setData(Data([1, 2, 3]), forType: Self.customType)
            #expect(clipboard.readText() == nil)
        }
    }

    @Test func clearEmptiesAndReturnsTheNewChangeCount() {
        withPasteboard { pasteboard, clipboard in
            clipboard.writeText("something", transient: false)
            let before = clipboard.changeCount
            let count = clipboard.clear()
            #expect(count != before)
            #expect(count == pasteboard.changeCount)
            #expect(clipboard.readText() == nil)
            #expect(pasteboard.pasteboardItems?.isEmpty ?? true)
        }
    }

    @Test func snapshotPreservesEveryItemAndType() throws {
        try withPasteboard { pasteboard, clipboard in
            let rtf = Data(#"{\rtf1\ansi {\b bold} text}"#.utf8)
            let png = Data([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 0x00, 0xFF])
            let fileURL = URL(fileURLWithPath: "/tmp/rekey-test.txt")

            let first = NSPasteboardItem()
            first.setString("bold text", forType: .string)
            first.setData(rtf, forType: .rtf)
            first.setString("<b>bold</b> text", forType: .html)
            let second = NSPasteboardItem()
            second.setData(png, forType: .png)
            second.setData(Data([0, 1, 2, 255]), forType: Self.customType)
            let third = NSPasteboardItem()
            third.setString(fileURL.absoluteString, forType: .fileURL)
            pasteboard.clearContents()
            #expect(pasteboard.writeObjects([first, second, third]))

            let snapshot = clipboard.snapshot()
            #expect(snapshot.changeCount == pasteboard.changeCount)
            try #require(snapshot.items.count == 3)
            func data(_ item: Int, _ type: NSPasteboard.PasteboardType) -> Data? {
                snapshot.items[item].entries.first { $0.type == type.rawValue }?.data
            }
            #expect(data(0, .rtf) == rtf)
            #expect(data(0, .string) == Data("bold text".utf8))
            #expect(data(0, .html) == Data("<b>bold</b> text".utf8))
            #expect(data(1, .png) == png)
            #expect(data(1, Self.customType) == Data([0, 1, 2, 255]))
            #expect(data(2, .fileURL) == Data(fileURL.absoluteString.utf8))

            // Overwrite, then restore: every item and type comes back in order.
            clipboard.writeText("temporary", transient: true)
            clipboard.restore(snapshot)
            #expect(clipboard.snapshot().items == snapshot.items)
            #expect(clipboard.readText() == "bold text")
            #expect(pasteboard.pasteboardItems?[2].string(forType: .fileURL) == fileURL.absoluteString)
            #expect(pasteboard.types?.contains(PasteboardClipboard.transientType) == false)
        }
    }

    @Test func emptySnapshotRestoresAnEmptyPasteboard() {
        withPasteboard { pasteboard, clipboard in
            let empty = clipboard.snapshot()
            #expect(empty.isEmpty)
            clipboard.writeText("selection", transient: false)
            clipboard.restore(empty)
            #expect(clipboard.readText() == nil)
            #expect(pasteboard.pasteboardItems?.isEmpty ?? true)
        }
    }

    @Test func waitForChangeTimesOutWhenNothingWrites() async {
        await withPasteboard { _, clipboard in
            let baseline = clipboard.changeCount
            let clock = ContinuousClock()
            let start = clock.now
            let changed = await clipboard.waitForChange(from: baseline, timeout: .milliseconds(80))
            #expect(!changed)
            #expect(clock.now - start >= .milliseconds(80))
        }
    }

    @Test func waitForChangeSeesALaterWrite() async {
        await withPasteboard { _, clipboard in
            let baseline = clipboard.clear()
            let writer = Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(40))
                clipboard.writeText("copied", transient: false)
            }
            let changed = await clipboard.waitForChange(from: baseline, timeout: .seconds(2))
            await writer.value
            #expect(changed)
            #expect(clipboard.readText() == "copied")
        }
    }

    @Test func waitForChangeReturnsAtOnceWhenAlreadyChanged() async {
        await withPasteboard { _, clipboard in
            let baseline = clipboard.changeCount
            clipboard.writeText("x", transient: false)
            #expect(await clipboard.waitForChange(from: baseline, timeout: .zero))
        }
    }
}
