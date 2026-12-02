import Testing


struct SavedKeyMaskTests {
    let mask = SavedKeyMask.mask(last4: "3LoA")

    @Test func maskIsBulletsPlusLastFour() {
        #expect(mask == "••••••••••••3LoA")
    }

    @Test func selectAllThenPasteKeepsTheWholeKey() {
        #expect(SavedKeyMask.typedText(afterEditing: "sk-proj-newKeyA", mask: mask) == "sk-proj-newKeyA")
    }

    @Test func selectAllThenTypeKeepsTheCharacter() {
        #expect(SavedKeyMask.typedText(afterEditing: "s", mask: mask) == "s")
    }

    @Test func deletingClearsTheKey() {
        #expect(SavedKeyMask.typedText(afterEditing: "••••••••••••3Lo", mask: mask) == "") // backspace at the end
        #expect(SavedKeyMask.typedText(afterEditing: "", mask: mask) == "")                // select all + delete
        #expect(SavedKeyMask.typedText(afterEditing: "•••••••••••3LoA", mask: mask) == "") // forward delete at the start
        #expect(SavedKeyMask.typedText(afterEditing: "••••••", mask: mask) == "")          // deleted a tail selection
    }

    @Test func typingAfterOrBeforeTheMaskKeepsOnlyTheTypedPart() {
        #expect(SavedKeyMask.typedText(afterEditing: mask + "s", mask: mask) == "s")
        #expect(SavedKeyMask.typedText(afterEditing: "s" + mask, mask: mask) == "s")
    }

    @Test func replacingTheLastFourKeepsThePastedKey() {
        #expect(SavedKeyMask.typedText(afterEditing: "••••••••••••sk-ant-xyz", mask: mask) == "sk-ant-xyz")
    }
}
