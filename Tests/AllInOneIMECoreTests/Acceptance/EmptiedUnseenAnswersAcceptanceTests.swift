import Foundation
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

@Suite(.serialized)
struct EmptiedUnseenAnswersAcceptanceTests {
    typealias Box = EmptiedUnseen
    typealias Magic = TeamsAt.Magic
    typealias Voice = TeamsAtAccessibilityCaretPutInTests.Voice
    typealias Pastes = TeamsAtPasteGuardAcceptanceTests

    static let orders: [(answers: [Int?], opens: Bool)] = [
        ([nil, 0], true), ([nil, nil, 0], true), ([0, nil, 0], true), ([0, 0, 0], true), ([8, 0], true),
        ([0, nil], false), ([nil, 0, nil], false), ([0, 8], false), ([nil, nil, nil], false),
    ]
    static let pasted = "bob"
    static let pasteWindowPassed: TimeInterval = 0.6
    static let waysAndTriggers: [(way: Box.Way, trigger: String)] = Box.Way.allCases.map { (way: $0, trigger: "@") }
        + Magic.allTriggers.filter { $0 != "@" }.map { (way: Box.Way.enter, trigger: $0) }

    enum AppKey: String, CaseIterable, Sendable, CustomTestStringConvertible {
        case arrow = "←"
        case tab = "⇥"
        case escape = "⎋"

        var testDescription: String { rawValue }

        var event: KeyEvent {
            switch self {
            case .arrow: TeamsAtPasteWindowLaterEventAcceptanceTests.leftArrow
            case .tab: FakeHost.tab
            case .escape: FakeHost.escape
            }
        }
    }

    @Test(arguments: Box.reads, Box.Way.allCases)
    func ofSeveralAnswersToOneQuestionTheLastCounts(field: Magic.Field, way: Box.Way) throws {
        for (answers, opens) in Self.orders {
            for trigger in Magic.allTriggers {
                let typist = try Box.written(field, trigger: trigger, before: way)
                let ask = try Box.asked(by: way, in: typist)
                for offset in answers { Box.answer(offset, ask, in: typist) }
                typist.magicKey()
                #expect(opens ? Box.opened(typist, over: Box.sent) : Box.typedItself(typist, trigger, after: Box.sent),
                        "\(field): \(way.rawValue), the answers \(answers), \(trigger), the list wanted \(opens): \(typist.state)")
            }
        }
    }

    @Test(arguments: Box.reads, [true, false])
    func aLetterTypedAndTakenOutAgainMakesTheAnswerCountForNothing(field: Magic.Field, answerFirst: Bool) throws {
        for (way, trigger) in Self.waysAndTriggers {
            let typist = try Box.written(field, trigger: trigger, before: way)
            let ask = try Box.asked(by: way, in: typist)
            if answerFirst { Box.answer(0, ask, in: typist) }
            typist.type("a")
            typist.backspace()
            try #require(typist.host.document == Box.sent && typist.rig.idle && typist.host.caretOffsetReads.count == 1,
                         "the premise (the text is as it was, nothing more asked): \(field), \(way.rawValue): \(typist.state)")
            if !answerFirst { Box.answer(0, ask, in: typist) }
            typist.magicKey()
            #expect(Box.typedItself(typist, trigger, after: Box.sent),
                    "\(field): \(way.rawValue), \(answerFirst ? "the answer 0, a ⌫" : "a ⌫, the answer 0"), \(trigger): \(typist.state)")
        }
    }

    @Test(arguments: Box.reads, AppKey.allCases)
    func aKeyThatGoesToTheAppAsksAnewAndTheOlderAnswerCountsForNothing(field: Magic.Field, key: AppKey) throws {
        for (way, trigger) in Self.waysAndTriggers {
            for answerFirst in [true, false] {
                func pressed() throws -> (typist: Box.Typist, ask: Box.Ask) {
                    let typist = try Box.written(field, trigger: trigger, before: way)
                    let older = try Box.asked(by: way, in: typist)
                    if answerFirst { Box.answer(0, older, in: typist) }
                    let handled = typist.rig.press(key.event)
                    let asks = typist.host.caretOffsetReads
                    try #require(!handled && typist.host.document == Box.sent && typist.rig.idle && asks.count == 2,
                                 "the premise (the app's key, one more asked): \(field), \(way.rawValue), \(key.rawValue): \(asks), \(typist.state)")
                    if !answerFirst { Box.answer(0, older, in: typist) }
                    return (typist, asks[1])
                }
                let order = answerFirst ? "the answer 0, \(key.rawValue)" : "\(key.rawValue), the answer 0 to the question before it"
                let said = "\(field): \(way.rawValue), \(order)"
                let (older, _) = try pressed()
                older.magicKey()
                Box.expect(opens: way.isReturn && key != .tab, older, trigger, over: Box.sent, said)

                let (newer, ask) = try pressed()
                Box.answer(0, ask, in: newer)
                newer.magicKey()
                #expect(Box.opened(newer, over: Box.sent), "\(said), the answer 0 to the new one, \(trigger): \(newer.state)")
            }
        }
    }

    @Test(arguments: Box.reads, Box.Way.allCases)
    func anAnswerAfterTheMagicKeyChangesNothing(field: Magic.Field, way: Box.Way) throws {
        for trigger in Magic.allTriggers {
            let typist = try Box.written(field, trigger: trigger, before: way)
            let ask = try Box.asked(by: way, in: typist)
            typist.magicKey()
            try #require(way.isReturn ? Box.opened(typist, over: Box.sent) : Box.typedItself(typist, trigger, after: Box.sent),
                         "the premise (no answer yet): \(field): \(typist.state)")
            let (state, outputs) = (typist.state, typist.host.outputs.count)
            Box.answer(0, ask, in: typist)
            #expect(typist.state == state && typist.host.outputs.count == outputs,
                    "\(field): \(way.rawValue), \(trigger), then the answer 0: \(typist.state)")
        }
    }

    @Test(arguments: Box.reads, Box.Way.allCases)
    func anAnswerForAnotherFocusOrAnEarlierQuestionCountsForNothing(field: Magic.Field, way: Box.Way) throws {
        for trigger in Magic.allTriggers {
            func afterAnswer(_ wrong: (_ first: Box.Ask, _ last: Box.Ask) -> Box.Ask) throws -> Box.Typist {
                let typist = try Box.written(field, trigger: trigger, before: way)
                let first = try Box.asked(by: way, in: typist)
                let last = try Box.asked(by: .focus, in: typist)
                try #require(first.id != last.id && first.focus != last.focus, "the premise (two questions, two focuses): \(first), \(last)")
                Box.answer(0, wrong(first, last), in: typist)
                typist.magicKey()
                return typist
            }
            for (what, wrong) in [("the question before the app came back", { first, _ in first }),
                                  ("the focus that is gone", { first, last in (last.id, first.focus) }),
                                  ("a focus that never was", { _, last in (last.id, last.focus + 1) })]
                as [(String, (Box.Ask, Box.Ask) -> Box.Ask)] {
                let typist = try afterAnswer(wrong)
                Box.expect(opens: way.isReturn, typist, trigger, over: Box.sent,
                           "\(field): \(way.rawValue), the app came back, the answer 0 for \(what)")
            }
            let right = try afterAnswer { _, last in last }
            #expect(Box.opened(right, over: Box.sent),
                    "\(field): \(way.rawValue), the app came back, the answer 0 for the last question, \(trigger): \(right.state)")
        }
    }

    private func afterAPaste(_ paste: KeyEvent, _ field: Magic.Field, trigger: String) throws -> (typist: Box.Typist, at: TimeInterval) {
        let typist = try Box.typist(field, trigger: trigger)
        let host = typist.host
        host.send(.passwordField(false, focus: host.session.fieldSession))
        host.clipboardNow = Date(timeIntervalSince1970: 1_000_000)
        host.clipboard = .text(Self.pasted)
        let at = ProcessInfo.processInfo.systemUptime
        let handled = typist.rig.press(paste)
        try #require(!handled && host.panel == nil && typist.rig.idle && host.caretOffsetReads.isEmpty,
                     "the premise (the paste is the app's and asks nothing): \(field): \(typist.state)")
        host.document += Self.pasted
        return (typist, at)
    }

    @Test(arguments: Box.reads, Box.Way.allCases)
    func withinHalfASecondAfterAPasteTheAnswerZeroIsNotBelievedAndOnlyAReturnOpensTheList(field: Magic.Field, way: Box.Way) throws {
        for (name, paste) in Pastes.pastes {
            for trigger in Magic.allTriggers {
                let (typist, at) = try afterAPaste(paste, field, trigger: trigger)
                let ask = try Box.asked(by: way, in: typist)
                try #require(ProcessInfo.processInfo.systemUptime - at < LastTyped.pasteWindow, "the premise: the machine was held up")
                Box.answer(0, ask, in: typist)
                typist.magicKey()
                Box.expect(opens: way.isReturn, typist, trigger, over: Self.pasted,
                           "\(field): \(name), \(way.rawValue) at once, the answer 0")
            }
        }
    }

    @Test(arguments: Box.reads, Box.Way.allCases)
    func whatWasAskedRightAfterThePasteStaysUnbelievedAndALaterQuestionCounts(field: Magic.Field, way: Box.Way) throws {
        let (typist, at) = try afterAPaste(Pastes.commandV, field, trigger: "@")
        let ask = try Box.asked(by: way, in: typist)
        try #require(ProcessInfo.processInfo.systemUptime - at < LastTyped.pasteWindow, "the premise: the machine was held up")
        let (later, _) = try afterAPaste(Pastes.commandV, field, trigger: "@")
        Thread.sleep(forTimeInterval: Self.pasteWindowPassed)

        Box.answer(0, ask, in: typist)
        typist.magicKey()
        Box.expect(opens: way.isReturn, typist, "@", over: Self.pasted,
                   "\(field): ⌘V, \(way.rawValue) at once, the answer 0 after \(Self.pasteWindowPassed) s")

        Box.answer(0, try Box.asked(by: way, in: later), in: later)
        later.magicKey()
        #expect(Box.opened(later, over: Self.pasted),
                "\(field): ⌘V, \(Self.pasteWindowPassed) s, \(way.rawValue), the answer 0: \(later.state)")
    }

    @Test(arguments: Box.reads, Box.Way.allCases)
    func anAnswerFromBeforeAPasteCountsForNothing(field: Magic.Field, way: Box.Way) throws {
        for (name, paste) in Pastes.pastes {
            for trigger in Magic.allTriggers {
                let typist = try Box.written(field, trigger: trigger, before: way)
                Box.answer(0, try Box.asked(by: way, in: typist), in: typist)
                let handled = typist.rig.press(paste)
                try #require(!handled && typist.rig.idle, "the premise (\(name) is the app's): \(field): \(typist.state)")
                typist.host.document = Self.pasted
                typist.magicKey()
                #expect(Box.typedItself(typist, trigger, after: Self.pasted),
                        "\(field): \(way.rawValue), the answer 0, \(name), \(trigger): \(typist.state)")
            }
        }
    }

    private func voiceOn<T>(_ body: () throws -> T) async rethrows -> T {
        try await Features.$voiceInputInTests.withValue(true) { try await withInterfaceLanguage("en") { try body() } }
    }

    @Test(arguments: Box.reads, [Box.Way.enter, .click, .focus])
    func textThatTheSessionJustPutInIsNotTakenForGone(field: Magic.Field, way: Box.Way) async throws {
        try await voiceOn {
            for early in [true, false] {
                for trigger in Magic.allTriggers {
                    let typist = try Box.written(field, trigger: trigger, before: way)
                    var voice = Voice(typist)
                    let ask = try Box.asked(by: way, in: typist)
                    typist.host.document = ""
                    if early { Box.answer(0, ask, in: typist) }
                    Box.aSecondPasses(in: typist)
                    voice.tapPair()
                    let id = try #require(voice.starts.last, "no dictation started: \(typist.host.platformActions)")
                    typist.host.send(.voice(.text("hello", id: id)))
                    voice.tapPair()
                    typist.host.send(.voice(.finished("hello", id: id)))
                    try #require(typist.host.document == "hello", "the premise (hello is dictated): \(field), \(trigger): \(typist.state)")
                    if !early { Box.answer(0, ask, in: typist) }
                    typist.magicKey()
                    #expect(Box.typedItself(typist, trigger, after: "hello"),
                            "\(field): \(way.rawValue), hello dictated, the answer 0 \(early ? "before" : "after") it, \(trigger): \(typist.state)")
                }
            }
        }
    }
}
