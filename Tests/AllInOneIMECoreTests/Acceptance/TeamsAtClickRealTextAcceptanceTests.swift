import Foundation
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

@Suite(.serialized)
struct TeamsAtClickRealTextAcceptanceTests {
    typealias Magic = TeamsAt.Magic
    typealias Backspace = TeamsAt.Backspace
    typealias Typist = TeamsAt.Typist
    typealias Shows = TeamsAt.Shows
    typealias Way = TeamsAtClickReturnAcceptanceTests.Way
    typealias Order = TeamsAtClickReturnAcceptanceTests.Order
    typealias Click = TeamsAtClickReturnAcceptanceTests.Click

    static func backspaceInTheMiddle(_ count: Int, shows: Shows, in typist: Typist) {
        let host = typist.host
        for _ in 0..<count { typist.rig.press(Backspace.backspace) }
        let shown = shows == .lagging ? max(count - 1, 0) : 0
        let caret = host.caret
        let text = host.document as NSString
        host.document = text.replacingCharacters(in: NSRange(location: caret - shown, length: shown), with: "")
        host.caretOffset = caret - shown
    }

    static func clickAtStart(_ typist: Typist) {
        typist.host.caretOffset = 0
        typist.rig.clickInTheField()
    }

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

    enum Silent: String, CaseIterable, Sendable, CustomTestStringConvertible {
        case wechat, terminal
        var testDescription: String { rawValue }
    }

    static let toldNothing = FieldContext(read: [.secure], secure: false, beforeCaret: .unknown, text: nil)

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
