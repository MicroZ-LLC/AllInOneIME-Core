import AllInOneIMETestSupport
import Foundation
import Testing
@testable import AllInOneIMECore

@Suite(.serialized)
struct EmptiedUnseenAfterReturnEndedAcceptanceTests {
    typealias Box = EmptiedUnseen
    typealias Magic = TeamsAt.Magic
    typealias Between = (name: String, happens: (Box.Typist) throws -> Void)

    static let notEmpty: [Int?] = [nil, Box.sent.count, 1]
    static var between: [Between] {
        let keys: [Between] = AfterReturn.kept.map { key in (key.name, { typist in try AfterReturn.press(key, in: typist) }) }
        return keys + [
            ("the focus went and came back", { try AfterReturn.handOn(.focus, in: $0) }),
            ("another app", { AfterReturn.anotherAppAndBack($0) }),
            ("⌫, another app, ⎋", {
                try AfterReturn.press(AfterReturn.kept[0], in: $0)
                AfterReturn.anotherAppAndBack($0)
                try AfterReturn.press(AfterReturn.kept[3], in: $0)
            }),
        ]
    }

    @Test(arguments: Box.reads, Box.Way.keys)
    func anUpOrDownArrowEndsIt(field: Magic.Field, way: Box.Way) throws {
        for key in AfterReturn.ending {
            for input in Magic.inputs {
                for trigger in Magic.allTriggers {
                    let typist = try AfterReturn.returned(field, trigger: trigger, input: input, by: way)
                    try AfterReturn.press(key, in: typist)
                    AfterReturn.typesItself(typist, trigger, input, said: "\(field), \(input): \(way.rawValue), \(key.name)")
                }
            }
            for (name, happens) in Self.between {
                let after = try AfterReturn.returned(field, by: way)
                try AfterReturn.press(key, in: after)
                try happens(after)
                AfterReturn.typesItself(after, said: "\(field): \(way.rawValue), \(key.name), \(name)")

                let before = try AfterReturn.returned(field, by: way)
                try happens(before)
                try AfterReturn.press(key, in: before)
                AfterReturn.typesItself(before, said: "\(field): \(way.rawValue), \(name), \(key.name)")
            }
        }
    }

    @Test(arguments: Box.reads, Box.Way.keys)
    func theNextReturnAfterAnArrowCountsAnew(field: Magic.Field, way: Box.Way) throws {
        for key in AfterReturn.ending {
            let typist = try AfterReturn.returned(field, by: way)
            try AfterReturn.press(key, in: typist)
            try AfterReturn.handOn(way, in: typist)
            AfterReturn.opens(typist, over: Box.sent, "\(field): \(way.rawValue), \(key.name), \(way.rawValue), no answer")
        }
    }

    @Test(arguments: Box.reads, Box.Way.keys)
    func textThatEndsTheSameAtAnotherPlaceDecides(field: Magic.Field, way: Box.Way) throws {
        for (text, others) in [("好。", ["你说好。", "好的。", "。"]), ("hi there", ["hi there, me", "hi there e", "the", "hi theree"])] {
            for typed in [true, false] where !typed || text == Box.sent {
                for other in others {
                    for focusMoved in [true, false] {
                        let typist = try Box.typist(field, there: typed ? "" : text)
                        if typed { typist.type(text) }
                        try AfterReturn.handOn(way, in: typist)
                        if focusMoved { typist.host.send(.blur) }
                        typist.host.document = other
                        if focusMoved { typist.host.focus() }
                        AfterReturn.typesItself(typist, said: "\(field): \(text), typed \(typed), \(way.rawValue), another field \(focusMoved), \(other)")
                    }
                }
            }
        }
    }

    @Test(arguments: Box.reads, Box.Way.keys)
    func aFieldThatWasBehindMayTellAtMostEightPlacesFurther(field: Magic.Field, way: Box.Way) throws {
        for (typed, atReturn, opens) in [("abcdefghijk", "abc", true), ("abcdefghijk", "ab", false), ("abcdefgh", "", true), ("abcdefghi", "", false)] {
            let typist = try Box.typist(field)
            typist.type(typed)
            typist.host.document = atReturn
            try AfterReturn.handOn(way, in: typist)
            typist.host.document = typed
            typist.magicKey()
            Box.expect(opens: opens, typist, "@", over: typed, "\(field): \(typed), \(way.rawValue) while \(String(reflecting: atReturn)) is told")
        }
    }

    @Test(arguments: Box.reads, Box.Way.keys)
    func onceAKeyFoundTheWholeTextItsPlaceIsExact(field: Magic.Field, way: Box.Way) throws {
        for key in AfterReturn.kept {
            let typist = try Box.typist(field)
            typist.type("ok")
            typist.host.document = ""
            try AfterReturn.handOn(way, in: typist)
            typist.host.document = "ok"
            try AfterReturn.press(key, in: typist)
            typist.host.document = "look"
            AfterReturn.typesItself(typist, said: "\(field): ok, \(way.rawValue) while nothing is told, \(key.name) while ok is told, then look")
        }
    }

    @Test(arguments: Box.reads, Box.Way.keys)
    func anAnswerThatIsNotZeroEndsItForGoodUntilOneSaysZero(field: Magic.Field, way: Box.Way) throws {
        for offset in Self.notEmpty {
            for (name, happens) in Self.between {
                let said = "\(field): \(way.rawValue), the answer \(String(describing: offset)), \(name)"
                func after() throws -> Box.Typist {
                    let typist = try Box.written(field, before: way)
                    Box.answer(offset, try Box.asked(by: way, in: typist), in: typist)
                    try happens(typist)
                    return typist
                }
                AfterReturn.typesItself(try after(), said: "\(said), no answer to that")

                let zero = try after()
                Box.answer(0, try #require(zero.host.caretOffsetReads.last), in: zero)
                AfterReturn.opens(zero, over: Box.sent, "\(said), the answer 0 to that")
            }
        }
    }

    @Test(arguments: Box.reads, Box.Way.keys)
    func anAnswerThatIsNotZeroToALaterQuestionEndsItToo(field: Magic.Field, way: Box.Way) throws {
        for offset in Self.notEmpty {
            for (first, happens) in Self.between {
                for (second, then) in Self.between {
                    let typist = try AfterReturn.returned(field, by: way)
                    try happens(typist)
                    Box.answer(offset, try #require(typist.host.caretOffsetReads.last), in: typist)
                    try then(typist)
                    AfterReturn.typesItself(typist, said: "\(field): \(way.rawValue), \(first), the answer \(String(describing: offset)), \(second)")
                }
            }
        }
    }

    private func inAnotherBrowser(_ typist: Box.Typist) -> Box.Typist {
        let host = typist.host
        host.session.services.emptiedUnseen = { _ in true }
        host.send(.blur)
        (host.app, host.document) = ("com.example.otherbrowser", "a note")
        host.focus()
        return typist
    }

    @Test(arguments: Box.reads, Magic.inputs)
    func anotherBrowserIsReadNoMoreForAMessageSentBefore(field: Magic.Field, input: Language) throws {
        let sent = inAnotherBrowser(try AfterReturn.returned(field, input: input))
        let written = inAnotherBrowser(try Box.written(field, input: input, before: .enter))
        let others: [Box.Named] = [("a", KeyEvent(keyCode: 0, characters: "a")), ("3", k("3")), (",", k(",")), ("␣", FakeHost.space),
                                   ("⇥", FakeHost.tab), ("⏎", FakeHost.enter), ("@", FakeHost.at)]
        for (name, key) in AfterReturn.kept + AfterReturn.ending + others {
            let (after, before) = (sent.host.context(wantedFor: key).read, written.host.context(wantedFor: key).read)
            for (what, part) in EmptiedUnseenAfterReturnReadsAcceptanceTests.ofTheText where !before.contains(part) {
                #expect(!after.contains(part), "\(field), \(input): a message sent in one browser, \(name) in another reads \(what)")
            }
        }
    }
}
