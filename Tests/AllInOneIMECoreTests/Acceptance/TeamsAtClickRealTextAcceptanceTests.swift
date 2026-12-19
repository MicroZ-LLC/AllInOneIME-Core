import Foundation
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

// Loop 2 of the click round (the magic key in a Microsoft Teams box emptied with ⌫, 0.7.9): the independent reviewer's findings
// S1, S2, S4, S5 and W on the loop-1 fix (5d0b9c39). Acceptance tests written by an author other than the fix's (AGENTS.md
// rule 11); the rig is TeamsAtRig and TeamsAtClickReturnAcceptanceTests (`Way`, `comeBackByClick`, `comeBackBySwitch`).
//
// The spec (maintainer decisions of the click round): a, in a stale-after-backspace host only, a click must not make the core
// believe what its own record says ⌫ took out: the magic key in the emptied box opens the list. b, narrow: a click into REAL
// text still goes by the field; the click keeps only the record of what ⌫ took out (NOT the run, NOT the caret position).
// d, hosts that tell the truth (`staleAfterBackspace` off) behave exactly as release-0.7.9.
//
// Reproductions (fail at 5d0b9c39, pass with release-0.7.9 Sources), `Teams stale, lagging` x `readable, macReads`:
//   S1  "ab" of its own, caret at the end, "n" typed, a click at the box's START (caret 0), "nihao ␣" is "你好ab", ⌫ ⌫ (the
//       field still tells 好 / 你), @: the list opens. HEAD kept the run and so the caret, and typed "你好@ab".
//   S2  "ab", "nihao ␣ ⌫ ⌫", the field catches up to "ab", a click at offset 0, "hao ␣" is "好ab", ⌫, @: the list opens.
//       HEAD: "好@ab" (the old record of 你 好 is still kept and the new run goes on it).
//   W   decision d, WeChat: CONTROL, not a reproduction (see below): it passes at HEAD and with release Sources.
// Guards (pass at HEAD, fail with release Sources: the click forgot the parked record):
//   S4  a click inside Teams, then away (blur, another app's field) and back by ⌘Tab (no click), @: the list opens.
//   S5  away, a click inside the other app, a click back into Teams, @: the list opens.
//
// W (the reviewer's note: Teams emptied and parked, focus to a WeChat-like B, a click in B, text put in WITHOUT a key, the magic
// key in B; HEAD would drop B's record at B's next key because the click no longer clears Teams' `away`). Verified: there is
// no way to put text into B without a key that the rig supports: `lastTypedPutIn` is called only for a clipboard-history or
// suggestions row (`InputSession.clipboardPut`, `suggestionsInsert`), and both rows are on screen only after a key of B (⌃V, the
// typed token), which already forgets Teams' `away` record (`LastTyped.keyCame`) at HEAD as in release. The test therefore puts
// text in with a CLICK on the clipboard row (the closest to "without a key": the row is picked by the mouse) after ⌃V, in B =
// `wechat` (no text, no caret) or `terminal`; it passes both at HEAD and with release Sources: a control for decision d.
//
// S3 (a click into REAL text that ends with a character ⌫ took out, "Joe" after "hello ⌫×5", "很好" after 你好) is NOT asserted:
// the magic key reads ONE character before the caret in both kinds of field (`InputSession.fieldWants` asks `.beforeCaret`
// alone, `FieldContext.BeforeCaret.text` "the character there"; `.text` is read only for @reply and digit punctuation), for
// `readable` (`FakeHost.context` has the text, but `characterBeforeTrigger` takes `beforeCaret`) as for `macReads`
// (`readsWhatIsWanted`, `fieldWants`). A lone "e" or "好" cannot be told from the stale field's report of the deleted text
// (decision b: "while the reported characters equal what ⌫ took out"), so release-0.7.9 ("Joe@") and HEAD (list) are both
// readings of the same one-character read. The matching control (the main reproduction still opens when the field tells only
// the last character of the stale text) is every loop-1 reproduction: the read is one character there.
//
// Assumptions: the rig puts the caret at the end (`caretOffset` nil) unless a test sets `host.caretOffset`; a click at the
// start is `host.caretOffset = 0` and `rig.clickInTheField()`; the ⌫ the field shows is modelled by hand where text follows
// the caret (`TeamsAt.Typist` removes from the END of the document): `stale` shows nothing of the two ⌫, `lagging` one of
// them (one behind); no wall-clock gap between the click and the key; every choosable magic key; Space picks.
@Suite(.serialized)
struct TeamsAtClickRealTextAcceptanceTests {
    typealias Magic = TeamsAt.Magic
    typealias Backspace = TeamsAt.Backspace
    typealias Typist = TeamsAt.Typist
    typealias Shows = TeamsAt.Shows
    typealias Way = TeamsAtClickReturnAcceptanceTests.Way
    typealias Order = TeamsAtClickReturnAcceptanceTests.Order
    typealias Click = TeamsAtClickReturnAcceptanceTests.Click

    /// ⌫ `count` times with the caret inside the text (text after it): the app takes them, the field shows `shown` of them
    /// (`stale`: none, `lagging`: all but the last), the caret where the field says.
    static func backspaceInTheMiddle(_ count: Int, shows: Shows, in typist: Typist) {
        let host = typist.host
        for _ in 0..<count { typist.rig.press(Backspace.backspace) }
        let shown = shows == .lagging ? max(count - 1, 0) : 0
        let caret = host.caret
        let text = host.document as NSString
        host.document = text.replacingCharacters(in: NSRange(location: caret - shown, length: shown), with: "")
        host.caretOffset = caret - shown
    }

    /// A click at the start of the box (the caret at offset 0), the button heard as an event.
    static func clickAtStart(_ typist: Typist) {
        typist.host.caretOffset = 0
        typist.rig.clickInTheField()
    }

    // MARK: - S1, S2

    /// S1: "ab" there, "n" typed (the read before the run tells "b"), a click at the box's start, "nihao ␣" (你好ab), ⌫ ⌫,
    /// the key: the list opens (release-0.7.9), the key is not "你好@ab".
    @Test(arguments: Backspace.reads, Shows.behind)
    func aClickAtTheStartKeepsNoCaretPositionOfTheRun(field: Magic.Field, shows: Shows) throws {
        for trigger in Magic.allTriggers {
            let typist = try TeamsAt.typist(field, shows, trigger: trigger, input: .chinese, there: "ab")
            typist.type("n")
            Self.clickAtStart(typist)
            typist.rig.type("nihao")
            typist.rig.press(FakeHost.space)
            try #require(typist.host.document == "你好ab", "the premise: \(field), \(shows): \(typist.state)")
            Self.backspaceInTheMiddle(2, shows: shows, in: typist)
            typist.magicKey()
            #expect(typist.listOpen, "\(field), \(shows): ab there, n, [click at the start], nihao ␣ ⌫ ⌫ \(trigger): \(typist.state)")
        }
    }

    /// S2: "ab" there, "nihao ␣ ⌫ ⌫", the field catches up to "ab", a click at offset 0, "hao ␣" (好ab), ⌫, the key: the list
    /// opens (release-0.7.9), the key is not "好@ab".
    @Test(arguments: Backspace.reads, Shows.behind)
    func aClickAtTheStartAfterAnEmptiedRunTheNewRunIsItsOwn(field: Magic.Field, shows: Shows) throws {
        for trigger in Magic.allTriggers {
            let typist = try TeamsAt.typist(field, shows, trigger: trigger, input: .chinese, there: "ab")
            TeamsAt.play(["nihao", "␣", "⌫", "⌫"], in: typist)
            typist.host.document = "ab"
            Self.clickAtStart(typist)
            typist.rig.type("hao")
            typist.rig.press(FakeHost.space)
            try #require(typist.host.document == "好ab", "the premise: \(field), \(shows): \(typist.state)")
            Self.backspaceInTheMiddle(1, shows: shows, in: typist)
            typist.magicKey()
            #expect(typist.listOpen, "\(field), \(shows): ab there, nihao ␣ ⌫ ⌫, [click at 0], hao ␣ ⌫ \(trigger): \(typist.state)")
        }
    }

    // MARK: - S4, S5: the parked record is not the click's to forget

    /// Away from Teams to another app's field, a click inside that app, then back to Teams' field (what the stale box tells
    /// as it was) with a click as `order` and `click` say (`TeamsAtClickReturnAcceptanceTests.comeBackByClick`'s).
    static func awayClickedAndBack(_ typist: Typist, order: Order, click: Click) {
        let host = typist.host
        let (app, returning) = (host.app, host.document)
        func press() {
            if click == .event { typist.rig.clickInTheField() } else { typist.rig.world.button() }
        }
        host.send(.blur)
        host.app = "com.example.other"
        host.document = "other app's text"
        host.caretOffset = nil
        host.focus()
        typist.rig.clickInTheField()
        if order == .pointerFirst { press() }
        host.send(.blur)
        host.app = app
        host.document = returning
        host.focus()
        if order == .focusFirst { press() }
    }

    /// S4: "nihao ␣ ⌫ ⌫" (Teams emptied), a click inside Teams, away to another app's field and back with ⌘Tab (no click): the
    /// list opens. A click that lands while Teams is current must leave the record the blur parks.
    @Test(arguments: Backspace.reads, Shows.behind)
    func clickedThenLeftAndBackBySwitchTheListOpens(field: Magic.Field, shows: Shows) throws {
        for click in Click.allCases {
            for trigger in Magic.allTriggers {
                let typist = try TeamsAt.typist(field, shows, trigger: trigger, input: .chinese)
                TeamsAt.play(["nihao", "␣", "⌫", "⌫"], in: typist)
                if click == .event { typist.rig.clickInTheField() } else { typist.rig.world.button() }
                TeamsAtClickReturnAcceptanceTests.comeBackBySwitch(typist, returning: typist.host.document)
                try Magic.check(typist.rig, types: .chinese)
                typist.magicKey()
                #expect(typist.listOpen, "\(field), \(shows), \(click): nihao ␣ ⌫ ⌫ [click in Teams, ⌘Tab away and back] \(trigger): \(typist.state)")
            }
        }
    }

    /// S5: "nihao ␣ ⌫ ⌫", away to another app, a click inside it, a click back into Teams (both orders, event and system
    /// click): the list opens. The click in the other app must not forget Teams' parked record.
    @Test(arguments: Way.all)
    func aClickInTheOtherAppOnTheWayBackTheListOpens(way: Way) throws {
        for trigger in Magic.allTriggers {
            let typist = try TeamsAt.typist(way.field, way.shows, trigger: trigger, input: .chinese)
            TeamsAt.play(["nihao", "␣", "⌫", "⌫"], in: typist)
            Self.awayClickedAndBack(typist, order: way.order, click: way.click)
            try Magic.check(typist.rig, types: .chinese)
            typist.magicKey()
            #expect(typist.listOpen, "\(way): nihao ␣ ⌫ ⌫ [away, a click there, a click back] \(trigger): \(typist.state)")
        }
    }

    // MARK: - W: decision d, a host that tells nothing (WeChat, a terminal) next to Teams' parked record

    enum Silent: String, CaseIterable, Sendable, CustomTestStringConvertible {
        case wechat, terminal
        var testDescription: String { rawValue }
    }

    /// What a field that tells nothing of its text says with a key (`MagicKeyAtStartAcceptanceTests.Rig.told`).
    static let toldNothing = FieldContext(read: [.secure], secure: false, beforeCaret: .unknown, text: nil)

    /// Teams emptied ("nihao ␣ ⌫ ⌫"), the focus to app B whose field tells nothing and is no stale host (`staleAfterBackspace`
    /// is Teams' only), a click in B before or after its focus, then ⌃V and a click on the clipboard row "好" (text the input
    /// method puts in with the mouse), then the magic key, told as B's field tells it.
    static func inAppB(_ typist: Typist, _ kind: Silent, order: Order, trigger: String) throws {
        let host = typist.host
        TeamsAt.play(["nihao", "␣", "⌫", "⌫"], in: typist)
        if order == .pointerFirst { typist.rig.clickInTheField() }
        host.send(.blur)
        host.app = "com.example.b"
        host.terminal = kind == .terminal
        host.tellsNoText = true
        host.document = ""
        host.caretOffset = nil
        host.focus()
        if order == .focusFirst { typist.rig.clickInTheField() }
        host.send(.passwordField(false, focus: host.session.fieldSession))
        host.clipboardNow = Date(timeIntervalSince1970: 1_000_000)
        host.clipboard = .text("好")
        host.clipboardHistory = [ClipboardHistoryItem(text: "older", copiedAt: host.clipboardNow.addingTimeInterval(-60))]
        host.keepClipboardHistory()
        host.press(FakeHost.controlV, with: Self.toldNothing)
        try typist.rig.clickRow(showing: "好")
        try #require(host.document == "好", "the premise: the row put in: \(typist.state)")
        host.press(TriggerPunctuationAcceptanceTests.key(trigger), with: Self.toldNothing)
    }

    /// W (control): B's own text put in with the mouse after the click in B, then the magic key: what release-0.7.9 does, the
    /// key's own character after it, no list.
    @Test(arguments: [Magic.Field.readable, .macReads], Shows.behind)
    func wControlTextClickedInIntoAnAppThatTellsNothingKeepsItsOwnRecord(field: Magic.Field, shows: Shows) throws {
        for kind in Silent.allCases {
            for order in Order.allCases {
                for trigger in Magic.allTriggers {
                    let typist = try TeamsAt.typist(field, shows, trigger: trigger, input: .chinese)
                    try Self.inAppB(typist, kind, order: order, trigger: trigger)
                    let own = Magic.character(trigger, in: .chinese)
                    #expect(typist.host.document == "好" + own && TeamsAt.typedItsOwn(typist, trigger, .chinese),
                            "\(field), \(shows), B \(kind), \(order): [Teams nihao ␣ ⌫ ⌫] [click in B] [row 好 clicked] \(trigger): \(typist.state)")
                }
            }
        }
    }
}
