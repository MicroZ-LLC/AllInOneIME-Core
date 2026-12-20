import Foundation
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

@Suite(.serialized)
struct TeamsAtClickControlsAcceptanceTests {
    typealias Magic = TeamsAt.Magic
    typealias Backspace = TeamsAt.Backspace
    typealias Typist = TeamsAt.Typist
    typealias Shows = TeamsAt.Shows
    typealias Order = TeamsAtClickReturnAcceptanceTests.Order
    typealias Click = TeamsAtClickReturnAcceptanceTests.Click

    static let aRead: FieldContext.Parts = [.beforeCaret, .text]

    static func emptiedAndBack(_ field: Magic.Field, trigger: String, returning: String, order: Order, click: Click) throws -> Typist {
        let typist = try TeamsAt.typist(field, .truthful, trigger: trigger, input: .chinese)
        TeamsAt.play(["nihao", "␣", "⌫", "⌫"], in: typist)
        TeamsAtClickReturnAcceptanceTests.comeBackByClick(typist, returning: returning, order: order, click: click)
        typist.magicKey()
        return typist
    }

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

    @Test(arguments: [Magic.Field.readable, .macReads, .unreadable, .terminal], Order.allCases)
    func aTruthfulEmptyFieldTheListOpens(field: Magic.Field, order: Order) throws {
        for click in Click.allCases {
            for trigger in Magic.allTriggers {
                let typist = try Self.emptiedAndBack(field, trigger: trigger, returning: "", order: order, click: click)
                #expect(typist.listOpen, "\(field), truthful, \(order), \(click): nihao ␣ ⌫ ⌫ [click back, empty] \(trigger): \(typist.state)")
            }
        }
    }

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
