import Foundation
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

// Controls of the click round (decision d and the narrow side of decisions a and b): they PASS TODAY and must keep passing
// after the fix. The reproductions are in TeamsAtClickReturnAcceptanceTests (same rig: `comeBackByClick`, `Order`, `Click`).
//
// Decision d: hosts that tell the truth (TextEdit `readable`, Chrome and Slack web views `truthful` + `macReads`, WeChat
// `unreadable`, terminals `terminal`; `staleAfterBackspace` off) behave exactly as release-0.7.9: a ⌫-emptied box, away, a click
// back; when the field then truly tells the very characters ⌫ took out (the user undid), the FIELD decides ("你好@", no list);
// when it tells nothing, the list opens. Core #19: the pick key asks the field for nothing more than before, also in the new
// click flow (`fieldWants`, as TeamsAtNoReadWithTheKeyAcceptanceTests).
// Teams, narrow side: a partly ⌫ed run, or a character that is not one ⌫ took out, is the field's to tell: no list.
//
// Assumptions: the truthful fields are `readable`, `macReads`, `unreadable`, `terminal` (the unreadable and terminal ones tell no text; what they do
// after a click is what they do today, measured: the list opens in an emptied box as in a fresh one, which is what
// release-0.7.9's `characterBeforeTrigger` says for a field that tells nothing); Space and 1 pick, no clock gap.
@Suite(.serialized)
struct TeamsAtClickControlsAcceptanceTests {
    typealias Magic = TeamsAt.Magic
    typealias Backspace = TeamsAt.Backspace
    typealias Typist = TeamsAt.Typist
    typealias Shows = TeamsAt.Shows
    typealias Order = TeamsAtClickReturnAcceptanceTests.Order
    typealias Click = TeamsAtClickReturnAcceptanceTests.Click

    static let aRead: FieldContext.Parts = [.beforeCaret, .text]

    /// "nihao ␣ ⌫ ⌫" typed in a truthful host (the box is empty), back by a click, the field telling `returning`.
    static func emptiedAndBack(_ field: Magic.Field, trigger: String, returning: String, order: Order, click: Click) throws -> Typist {
        let typist = try TeamsAt.typist(field, .truthful, trigger: trigger, input: .chinese)
        TeamsAt.play(["nihao", "␣", "⌫", "⌫"], in: typist)
        TeamsAtClickReturnAcceptanceTests.comeBackByClick(typist, returning: returning, order: order, click: click)
        typist.magicKey()
        return typist
    }

    /// The distinguishing control: a truthful host, ⌫-emptied, away, a click back, and the field truly tells "你好" (the user
    /// undid): the field decides, the key's own character after it, no list.
    @Test(arguments: [Magic.Field.readable, .macReads], Order.allCases)
    func aTruthfulFieldTellingTheDeletedTextDecides(field: Magic.Field, order: Order) throws {
        for click in Click.allCases {
            for trigger in Magic.allTriggers {
                let typist = try Self.emptiedAndBack(field, trigger: trigger, returning: "你好", order: order, click: click)
                let own = Magic.character(trigger, in: .chinese)
                #expect(typist.host.document == "你好" + own && TeamsAt.typedItsOwn(typist, trigger, .chinese),
                        "\(field), truthful, \(order), \(click): nihao ␣ ⌫ ⌫ [click back, the field tells 你好] \(trigger): \(typist.state)")
            }
        }
    }

    /// A truthful host, the field tells nothing (it is empty) after the click back: the list opens.
    @Test(arguments: [Magic.Field.readable, .macReads, .unreadable, .terminal], Order.allCases)
    func aTruthfulEmptyFieldTheListOpens(field: Magic.Field, order: Order) throws {
        for click in Click.allCases {
            for trigger in Magic.allTriggers {
                let typist = try Self.emptiedAndBack(field, trigger: trigger, returning: "", order: order, click: click)
                #expect(typist.listOpen, "\(field), truthful, \(order), \(click): nihao ␣ ⌫ ⌫ [click back, empty] \(trigger): \(typist.state)")
            }
        }
    }

    /// Teams: a run ⌫ed only in part ("nihao ␣ ⌫": 你 is left), away, a click back: the field tells "你好" (好 is stale): the
    /// key's own character, no list (the click must not make the core forget that something is left).
    @Test(arguments: Backspace.reads, Shows.behind)
    func aPartTakenOutThenClickBackTheKeyIsItsOwn(field: Magic.Field, shows: Shows) throws {
        for (order, click) in Self.ways {
            for trigger in Magic.allTriggers {
                let typist = try TeamsAt.typist(field, shows, trigger: trigger, input: .chinese)
                TeamsAt.play(["nihao", "␣", "⌫"], in: typist)
                TeamsAtClickReturnAcceptanceTests.comeBackByClick(typist, returning: typist.host.document, order: order, click: click)
                typist.magicKey()
                #expect(TeamsAt.typedItsOwn(typist, trigger, .chinese), "\(field), \(shows), \(order), \(click): nihao ␣ ⌫ [click back] \(trigger): \(typist.state)")
            }
        }
    }

    /// Teams: after the click the field tells a character no ⌫ took out ("x", "hi x"): the key's own character, no list.
    @Test(arguments: Backspace.reads, Shows.behind)
    func aCharacterNoBackspaceTookOutTheFieldDecides(field: Magic.Field, shows: Shows) throws {
        for (order, click) in Self.ways {
            for told in ["x", "hi x"] {
                for trigger in Magic.allTriggers {
                    let typist = try TeamsAt.typist(field, shows, trigger: trigger, input: .chinese)
                    TeamsAt.play(["nihao", "␣", "⌫", "⌫"], in: typist)
                    TeamsAtClickReturnAcceptanceTests.comeBackByClick(typist, returning: told, order: order, click: click)
                    typist.magicKey()
                    #expect(TeamsAt.typedItsOwn(typist, trigger, .chinese),
                            "\(field), \(shows), \(order), \(click): nihao ␣ ⌫ ⌫ [click back, the field tells \(String(reflecting: told))] \(trigger): \(typist.state)")
                }
            }
        }
    }

    /// Teams model or truthful: "nihao ␣ ⌫ ⌫", away and back (`comeBack`), a field that tells what it told, "nihao" composed:
    /// what the key `key` asks the field for (`fieldWants`, in the end), and how many reads it costs.
    static func theKey(_ key: KeyEvent, _ shows: Shows, comeBack: (Typist) -> Void) throws -> (wants: FieldContext.Parts, reads: Int) {
        let typist = try TeamsAt.typist(.macReads, shows, trigger: "@", input: .chinese)
        TeamsAt.play(["nihao", "␣", "⌫", "⌫"], in: typist)
        comeBack(typist)
        let host = typist.host
        host.send(.passwordField(false, focus: host.session.fieldSession))
        typist.rig.type("nihao")
        try #require(host.composer.isComposing, "the premise: nihao composed: \(typist.state)")
        let wants = host.context(wantedFor: key).read
        let before = host.fieldReads
        typist.rig.press(key)
        return (wants, host.fieldReads - before)
    }

    /// Core #19: after the click back, with "nihao" composed, Space, 1 and Return ask for neither `.beforeCaret` nor `.text`
    /// and cost no more field reads than after the switch without the mouse (⌘Tab, as today).
    @Test(arguments: [Shows.stale, .lagging, .truthful], Order.allCases)
    func thePickKeyReadsNoMoreAfterAClick(shows: Shows, order: Order) throws {
        for click in Click.allCases {
            for (name, key) in [("␣", FakeHost.space), ("1", k("1")), ("⏎", FakeHost.enter)] {
                let clicked = try Self.theKey(key, shows) {
                    TeamsAtClickReturnAcceptanceTests.comeBackByClick($0, returning: $0.host.document, order: order, click: click)
                }
                let switched = try Self.theKey(key, shows) {
                    TeamsAtClickReturnAcceptanceTests.comeBackBySwitch($0, returning: $0.host.document)
                }
                #expect(clicked.wants.isDisjoint(with: Self.aRead), "\(shows), \(order), \(click): nihao \(name): asked \(clicked.wants)")
                #expect(clicked.reads <= switched.reads, "\(shows), \(order), \(click): nihao \(name): \(clicked.reads) reads, \(switched.reads) after the switch")
            }
        }
    }

    static let ways: [(Order, Click)] = Order.allCases.flatMap { order in Click.allCases.map { (order, $0) } }
}
