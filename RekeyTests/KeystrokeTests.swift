import Carbon.HIToolbox
import CoreGraphics
import Testing

/// `CGEventKeystrokeSender` with a recording poster: events are built but never posted. Spec 02 §3.3.
@MainActor
struct KeystrokeTests {
    private static let modifierMask: CGEventFlags = [.maskCommand, .maskControl, .maskAlternate, .maskShift]

    @Test func throwsWithoutAccessibilityAndPostsNothing() async {
        var posted: [CGEvent] = []
        let sender = CGEventKeystrokeSender(isTrusted: { false }, gap: .zero, post: { posted.append($0) })
        await #expect(throws: KeystrokeError.accessibilityNotTrusted) {
            try await sender.send(.paste)
        }
        #expect(posted.isEmpty)
    }

    @Test(arguments: [(EditCommand.cut, kVK_ANSI_X), (.copy, kVK_ANSI_C), (.paste, kVK_ANSI_V)])
    func postsCommandDownKeyDownKeyUpCommandUp(command: EditCommand, keyCode: Int) async throws {
        var posted: [CGEvent] = []
        let sender = CGEventKeystrokeSender(isTrusted: { true }, gap: .milliseconds(1), post: { posted.append($0) })
        try await sender.send(command)

        try #require(posted.count == 4)
        let codes = posted.map { $0.getIntegerValueField(.keyboardEventKeycode) }
        #expect(codes == [Int64(kVK_Command), Int64(keyCode), Int64(keyCode), Int64(kVK_Command)])
        #expect(posted[1].type == .keyDown)
        #expect(posted[2].type == .keyUp)
        let modifiers = posted.map { $0.flags.intersection(Self.modifierMask) }
        #expect(modifiers == [.maskCommand, .maskCommand, .maskCommand, []])
    }

    @Test func physicalKeyCodes() {
        #expect(CGEventKeystrokeSender.keyCode(for: .cut) == 7)
        #expect(CGEventKeystrokeSender.keyCode(for: .copy) == 8)
        #expect(CGEventKeystrokeSender.keyCode(for: .paste) == 9)
    }
}
