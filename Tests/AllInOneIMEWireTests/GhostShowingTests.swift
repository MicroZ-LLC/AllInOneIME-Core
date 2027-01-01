@testable import AllInOneIMEWire
import Testing

struct GhostShowingTests {
    private func shown(before: String, typing text: String, after: String? = "") -> GhostShowing {
        var showing = GhostShowing()
        showing.keyComes(in: FieldStanding(before: before, after: after), token: "")
        showing.keyCame(inserting: text, escapes: false)
        return showing
    }

    @Test func theFieldHasItOnceTheLastCharacterIsIn() {
        let showing = shown(before: "3+5", typing: "=")
        #expect(showing.place(in: FieldStanding(before: "3+5=", after: "")) == .here)
        #expect(showing.place(in: FieldStanding(before: "3+5", after: "")) == .notYet)
    }

    @Test(arguments: [("3+", "5="), ("Dear all", ""), ("3+5=", "more"), ("3+5=8", "")])
    func otherTextIsElsewhere(_ before: String, _ after: String) {
        #expect(shown(before: "3+5", typing: "=").place(in: FieldStanding(before: before, after: after)) == .elsewhere)
    }

    @Test func aSelectionIsElsewhere() {
        let selects = FieldStanding(WireContext(sel: [3, 4], before: "3+5", after: "", selText: "="))
        #expect(shown(before: "3+5", typing: "=").place(in: selects) == .elsewhere)
    }

    @Test func aCaretThatMovedIsElsewhereThoughTheTextIsTheSame() {
        var showing = GhostShowing()
        showing.stands(at: FieldStanding(WireContext(sel: [4, 4], before: "3+5=", after: "")))
        #expect(showing.place(in: FieldStanding(WireContext(sel: [4, 4], before: "3+5=", after: ""))) == .here)
        #expect(showing.place(in: FieldStanding(WireContext(sel: [9, 9], before: "3+5=", after: ""))) == .elsewhere)
    }

    @Test(arguments: [("one\r\n3+5=", ""), ("one\r3+5=", ""), ("one\n3+5=", "\r\nnext line"), ("one\n3+5=", nil)])
    func lineBreaksAndWhatTheFieldDoesNotTellAreNoDifference(_ before: String, _ after: String?) {
        #expect(shown(before: "one\n3+5", typing: "=").place(in: FieldStanding(before: before, after: after)) == .here)
    }

    @Test func aSpaceThatDoesNotBreakIsASpace() {
        #expect(shown(before: "3 +", typing: " ").place(in: FieldStanding(before: "3\u{A0}+\u{A0}", after: "")) == .here)
    }

    @Test(arguments: [(200, true), (199, false)])
    func aFieldThatTellsLessIsComparedByItsEnd(_ told: Int, _ isSame: Bool) {
        let text = String((0..<300).map { Character(UnicodeScalar(UInt8(97 + $0 % 23))) })
        let place = shown(before: text, typing: "=").place(in: FieldStanding(before: String((text + "=").suffix(told)), after: ""))
        #expect((place == .here) == isSame)
    }
}
