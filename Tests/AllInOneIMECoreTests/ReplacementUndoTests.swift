import Testing
@testable import AllInOneIMECore

@Suite struct ReplacementUndoTests {
    static let undo = ReplacementUndo(original: "ieve it?", put: "eive it? Yes.", start: 11)

    static func reads(_ text: String) -> (Range<Int>) -> String? {
        { range in
            let units = Array(text.utf16)
            return range.upperBound <= units.count ? String(decoding: units[range], as: UTF16.self) : nil
        }
    }

    @Test func onlyAnUndoRightBehindWhatWasPutIsFollowed() {
        let put = Self.reads("Did you receive it? Yes.")
        #expect(Self.undo.isJustPut(selected: 24..<24, read: put))
        #expect(!Self.undo.isJustPut(selected: 19..<19, read: put) && !Self.undo.isJustPut(selected: 11..<24, read: put))
        #expect(!Self.undo.isJustPut(selected: nil, read: put) && !Self.undo.isJustPut(selected: 24..<24, read: Self.reads("Did you recieve it? No!!!")))
        #expect(!ReplacementUndo(original: "", put: "a", start: 0).isJustPut(selected: 1..<1, read: Self.reads("a")))
    }

    @Test(arguments: [("Did you receive it? Yes.", true), ("Did you receive it? Yes. Ok", false), ("Did you receive it? Yes.\n", false)])
    func textBehindWhatWasPutIsSeen(_ text: String, _ isAtTheEnd: Bool) { #expect(Self.undo.isAtTheEnd(read: Self.reads(text)) == isAtTheEnd) }

    @Test(arguments: [
        (11..<19, .selected), (14..<19, .selected), (11..<11, .short(by: 8)), (14..<14, .short(by: 5)), (19..<19, .elsewhere), (3..<3, .elsewhere),
        (11..<14, .elsewhere), (11..<24, .elsewhere), (24..<24, .untold),
    ] as [(Range<Int>, ReplacementUndo.Seen)])
    func whereTheCaretIsInWhatCameBack(_ selected: Range<Int>, _ seen: ReplacementUndo.Seen) {
        #expect(Self.undo.seen(selected: selected, read: Self.reads("Did you recieve it?")) == seen)
    }

    @Test func theOldCaretIsNoNews() {
        #expect(Self.undo.seen(selected: 24..<24, read: Self.reads("Did you receive it? Yes.")) == .untold)
        #expect(Self.undo.seen(selected: 19..<19, read: Self.reads("Did you receive it? Yes.")) == .elsewhere)
        let asLong = ReplacementUndo(original: "ieve it?", put: "eive it?", start: 11)
        #expect(asLong.seen(selected: 19..<19, read: Self.reads("Did you recieve it?")) == .untold)
    }

    @Test(arguments: ["", "Did you recx"]) func anotherTextKeepsItsCaret(_ text: String) {
        #expect(Self.undo.seen(selected: 11..<11, read: Self.reads(text)) == .elsewhere)
    }

    @Test func whatOnlyBeginsLikeTheOriginalIsNotUndoneYet() {
        let longer = ReplacementUndo(original: "con", put: "console", start: 0)
        #expect(longer.seen(selected: 7..<7, read: Self.reads("console")) == .untold && longer.seen(selected: 0..<3, read: Self.reads("con")) == .selected)
        let shorter = ReplacementUndo(original: "console", put: "con", start: 0)
        #expect(shorter.seen(selected: 3..<3, read: Self.reads("con")) == .untold && shorter.seen(selected: 0..<7, read: Self.reads("console")) == .selected)
    }

    @Test func aFieldThatTellsNothingKeepsItsCaret() {
        #expect(Self.undo.seen(selected: nil, read: { _ in "ieve it?" }) == .elsewhere && Self.undo.seen(selected: 11..<19, read: { _ in nil }) == .elsewhere)
    }
}
