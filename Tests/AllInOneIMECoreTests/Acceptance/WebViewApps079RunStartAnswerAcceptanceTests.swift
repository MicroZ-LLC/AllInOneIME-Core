import Foundation
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

@Suite(.serialized)
struct WebViewApps079RunStartAnswerAcceptanceTests {
    typealias Magic = MagicKeyAtStartAcceptanceTests
    typealias Backspace = WebViewApps079BackspaceAcceptanceTests
    typealias Before = WebViewApps079TextBeforeTheRunAcceptanceTests
    typealias Typist = Backspace.Typist
    typealias Shows = Backspace.Shows

    static let left = KeyEvent(keyCode: VirtualKey.left, characters: "\u{F702}")

    enum Arrival: String, CaseIterable, Sendable, CustomTestStringConvertible {
        case inTime
        case afterTheNextKey
        case never
        var testDescription: String { rawValue }

        var after: Int? {
            switch self {
            case .inTime: 0
            case .afterTheNextKey: 1
            case .never: nil
            }
        }
    }

    static func known(_ field: Magic.Field, _ arrival: Arrival) -> Bool { field == .readable || arrival == .inTime }

    static func typist(_ field: Magic.Field, _ shows: Shows, there: String, keys: [String], arrival: Arrival,
                       trigger: String = "@", input: Language = .english,
                       sourceLocation: SourceLocation = #_sourceLocation) throws -> Typist {
        let typist = Typist(field, shows, trigger: trigger, input: input)
        try Magic.check(typist.rig, types: input, sourceLocation: sourceLocation)
        typist.host.send(.passwordField(false, focus: typist.host.session.fieldSession))
        typist.host.fieldReadsWait = true
        typist.host.document = there
        for (index, key) in keys.enumerated() {
            Backspace.run([key], in: typist)
            if index == arrival.after { typist.host.answerFieldReads() }
        }
        return typist
    }

    @Test(arguments: Backspace.reads, Shows.allCases)
    func theMagicKeyGoesByTheAnswerOnlyWhenItCameInTime(field: Magic.Field, shows: Shows) throws {
        let cases = Before.endsWithWhatWasTakenOut + (shows == .truthful ? [] : [("x", ["1", "⌫"])])
        for arrival in Arrival.allCases {
            try Self.magicKey(field, shows, arrival, cases: cases)
        }
    }

    static func magicKey(_ field: Magic.Field, _ shows: Shows, _ arrival: Arrival, cases: [(there: String, keys: [String])]) throws {
        let known = Self.known(field, arrival)
        for trigger in Magic.allTriggers {
            for (there, keys) in cases {
                let typist = try Self.typist(field, shows, there: there, keys: keys, arrival: arrival, trigger: trigger)
                typist.magicKey()
                let said = "\(Before.said(field, shows, there, keys, trigger)), the answer \(arrival): \(typist.state)"
                #expect(known ? typist.typedItsOwn(trigger) : typist.listOpen, "\(said); \(known ? "its own character" : "the list") wanted")
            }
            let typed = Magic.character(trigger, in: .chinese)
            let chinese = try Self.typist(field, shows, there: "100", keys: ["0", "⌫"], arrival: arrival, trigger: trigger,
                                          input: .chinese)
            chinese.magicKey()
            #expect(known ? chinese.typedItsOwn(typed) : chinese.listOpen,
                    "\(Before.said(field, shows, "100", ["0", "⌫"], trigger)), Chinese, the answer \(arrival): \(chinese.state)")
        }
    }

    @Test(arguments: Backspace.reads, Shows.allCases)
    func digitPunctuationWithoutTheAnswerIsAsBefore(field: Magic.Field, shows: Shows) throws {
        for arrival in Arrival.allCases {
            try Self.digitPunctuation(field, shows, arrival)
        }
    }

    static func digitPunctuation(_ field: Magic.Field, _ shows: Shows, _ arrival: Arrival) throws {
        let always: [(there: String, keys: [String], ascii: Bool)] = [
            ("100", ["0", "⌫"], true), ("1", ["1", "⌫"], true), ("", ["1", "2", "⌫"], true), ("", [" ", "1", "⌫"], false),
            ("", ["1", " ", "⌫"], true),
        ]
        let whenKnown: [(there: String, keys: [String], ascii: Bool)] = [
            ("", ["1", "⌫"], false), ("", ["1", "2", "⌫", "⌫"], false), ("好", ["1", "⌫"], false),
        ]
        for mark in Before.marks {
            for (there, keys, ascii) in always + (Self.known(field, arrival) ? whenKnown : []) {
                let typist = try Self.typist(field, shows, there: there, keys: keys, arrival: arrival, input: .chinese)
                #expect(Before.punctuate(typist, mark, ascii: ascii),
                        "\(Before.said(field, shows, there, keys, mark.0)), the answer \(arrival), \(ascii ? "ASCII" : "Chinese") wanted: \(typist.state)")
            }
        }
    }

    @Test(arguments: Backspace.reads)
    func anAnswerForAnEarlierRunOrAnotherFieldIsIgnored(field: Magic.Field) throws {
        let earlier = try Self.typist(field, .stale, there: "100", keys: ["0"], arrival: .never)
        earlier.rig.press(FakeHost.enter)
        earlier.host.document += "\n"
        earlier.type("0")
        earlier.host.answerFieldReads()
        earlier.backspace()
        earlier.magicKey()
        #expect(earlier.listOpen && earlier.host.document == "1000\n0",
                "\(field): 100 there, 0 (answered late), ⏎, 0, both answers, ⌫ @: \(earlier.state)")

        for toldNone in [false, true] {
            let other = try Self.typist(field, .stale, there: "100", keys: ["0"], arrival: .never)
            other.rig.newField("hello\n")
            if toldNone { other.host.send(.passwordField(false, focus: other.host.session.fieldSession)) }
            other.type("0")
            other.host.answerFieldReads()
            other.backspace()
            other.magicKey()
            #expect(other.listOpen && other.host.document == "hello\n0",
                    "\(field): 100 there, 0, another field (told no password field: \(toldNone)), 0, the answers, ⌫ @: \(other.state)")
        }
    }

    @Test(arguments: Backspace.reads)
    func aFieldBehindAnEarlierBackspaceDoesNotOutvoteTheStart(field: Magic.Field) throws {
        for (name, forgetting) in [("←", Self.left), ("⌫", Backspace.backspace)] {
            for trigger in Magic.allTriggers {
                let typist = try Self.typist(field, .stale, there: "", keys: ["1", "⌫"], arrival: .inTime, trigger: trigger)
                typist.rig.press(forgetting)
                try #require(typist.host.document == "1", "the premise, \(field): the field still tells 1: \(typist.state)")
                typist.rig.type("x")
                typist.host.answerFieldReads()
                typist.host.document = "x"
                typist.backspace()
                typist.magicKey()
                #expect(typist.listOpen, "\(field), stale: 1 ⌫ \(name) x (read: 1x) ⌫ \(trigger), the field telling x: \(typist.state)")
            }
        }
    }

    @Test(arguments: Backspace.reads, Shows.allCases)
    func aRunStartedByWhatTheInputMethodPutsInKeepsWhatWasBeforeIt(field: Magic.Field, shows: Shows) throws {
        for arrival in Arrival.allCases {
            for trigger in Magic.allTriggers {
                try Self.afterTheDigitsPoint(field, shows, arrival, trigger: trigger)
            }
        }
    }

    static func afterTheDigitsPoint(_ field: Magic.Field, _ shows: Shows, _ arrival: Arrival, trigger: String) throws {
        let typed = Magic.character(trigger, in: .chinese)
        for (there, keys) in [("", ["1", "."]), ("100", ["."]), ("好1", ["."])] {
            let typist = try Self.typist(field, shows, there: there, keys: keys, arrival: arrival, trigger: trigger,
                                         input: .chinese)
            try #require(typist.host.document == there + keys.joined() && typist.rig.idle,
                         "the premise, \(field), \(shows): \".\" put in after the digit: \(typist.state)")
            typist.backspace()
            if arrival == .afterTheNextKey, keys.count == 1 { typist.host.answerFieldReads() }
            typist.magicKey()
            #expect(typist.typedItsOwn(typed), "\(Before.said(field, shows, there, keys + ["⌫"], trigger)), the answer \(arrival): \(typist.state)")
        }
    }
}
