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

    @Test func onlyAnUndoOfWhatIsStillThereIsFollowed() {
        #expect(Self.undo.isStillPut(read: Self.reads("Did you receive it? Yes.")))
        #expect(!Self.undo.isStillPut(read: Self.reads("Did you recieve it?")))
        #expect(!ReplacementUndo(original: "", put: "a", start: 0).isStillPut(read: Self.reads("a")))
    }

    @Test(arguments: [(11..<19, 19), (11..<11, 19), (14..<14, 19), (19..<19, nil), (3..<3, nil), (11..<24, nil), (24..<24, nil)] as [(Range<Int>, Int?)])
    func theCaretGoesBehindWhatCameBack(_ selected: Range<Int>, _ caret: Int?) {
        #expect(Self.undo.caret(selected: selected, read: Self.reads("Did you recieve it?")) == caret)
    }

    @Test(arguments: ["Did you receive it? Yes.", "", "Did you recx"]) func anotherTextKeepsItsCaret(_ text: String) {
        #expect(Self.undo.caret(selected: 11..<11, read: Self.reads(text)) == nil)
    }

    @Test func aFieldThatTellsNothingKeepsItsCaret() {
        #expect(Self.undo.caret(selected: nil, read: { _ in "ieve it?" }) == nil && Self.undo.caret(selected: 11..<19, read: { _ in nil }) == nil)
    }
}
