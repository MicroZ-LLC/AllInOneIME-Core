import Foundation
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

@Suite(.serialized)
struct WebViewApps079BeforeRunKeptAcceptanceTests {
    typealias Magic = MagicKeyAtStartAcceptanceTests
    typealias Backspace = WebViewApps079BackspaceAcceptanceTests
    typealias Before = WebViewApps079TextBeforeTheRunAcceptanceTests
    typealias Read = WebViewApps079RunStartReadAcceptanceTests

    static let marks: [(ascii: String, chinese: String)] = Before.marks.map { (ascii: $0.0, chinese: $0.1) }

    static func rig(_ field: Magic.Field, trigger: String = "@", input: Language, there: String = "",
                    sourceLocation: SourceLocation = #_sourceLocation) throws -> Magic.Rig {
        let rig = Magic.Rig(field, trigger: trigger, input: input)
        try Magic.check(rig, types: input, sourceLocation: sourceLocation)
        rig.host.send(.passwordField(false, focus: rig.host.session.fieldSession))
        rig.host.document = there
        return rig
    }

    static func run(_ keys: [String], in rig: Magic.Rig) {
        for key in keys {
            if key == "⌫" { Read.backspace(rig) } else { rig.type(key) }
        }
    }

    @Test(arguments: Backspace.reads)
    func punctuationPutInAfterABackspaceComesAfterWhatTheMemoryResolved(field: Magic.Field) throws {
        for mark in Self.marks {
            let rig = try Self.rig(field, input: .chinese)
            rig.type("1 ")
            rig.press(Backspace.backspace)
            try #require(rig.document == "1 ", "the premise, \(field): the field still tells 1␣: \(rig.state)")
            rig.type(mark.ascii)
            try #require(rig.idle && rig.document == "1 " + mark.ascii,
                         "the premise, \(field): 1 ␣ ⌫ \(mark.ascii) is the ASCII mark after the 1: \(rig.state)")
            rig.host.document = "1" + mark.ascii
            rig.press(Backspace.backspace)
            rig.type(mark.ascii)
            #expect(rig.idle && rig.document == "1" + mark.ascii + mark.ascii,
                    "\(field), behind the ⌫: 1 ␣ ⌫ \(mark.ascii) ⌫ \(mark.ascii), the ASCII mark after the 1 wanted: \(rig.state)")
        }
    }

    @Test(arguments: Backspace.reads)
    func theSameKeysInATruthfulField(field: Magic.Field) throws {
        for mark in Self.marks {
            let rig = try Self.rig(field, input: .chinese)
            Self.run(["1", " ", "⌫", mark.ascii, "⌫"], in: rig)
            try #require(rig.idle && rig.document == "1", "the premise, \(field): \(rig.state)")
            rig.type(mark.ascii)
            #expect(rig.idle && rig.document == "1" + mark.ascii,
                    "\(field), truthful: 1 ␣ ⌫ \(mark.ascii) ⌫ \(mark.ascii), the ASCII mark wanted: \(rig.state)")
        }
    }

    enum Failed: String, CaseIterable, Sendable, CustomTestStringConvertible {
        case toldUnknown
        case notRead
        var testDescription: String { rawValue }

        func context(in rig: Magic.Rig) -> FieldContext {
            switch self {
            case .toldUnknown:
                return FieldContext(read: [.secure, .selectedRange, .beforeCaret], secure: false,
                                    selectedRange: rig.host.caret..<rig.host.caret, beforeCaret: .unknown, text: nil)
            case .notRead:
                return FieldContext(read: [.secure], secure: false, beforeCaret: .unknown, text: nil)
            }
        }
    }

    static func press(_ key: KeyEvent, in rig: Magic.Rig, failed: Failed) {
        rig.host.press(key, with: failed.context(in: rig))
    }

    static func said(_ field: Magic.Field, _ failed: Failed, _ there: String, _ keys: [String], _ then: String) -> String {
        "\(field), the read \(failed): \(String(reflecting: there)) there, \(keys.joined(separator: " ")) \(then)"
    }

    @Test(arguments: Backspace.reads, Failed.allCases)
    func theMagicKeyGoesByWhatWasBeforeTheRunWhenItsReadFails(field: Magic.Field, failed: Failed) throws {
        let cases: [(input: Language, there: String, keys: [String])] = [
            (.english, "100", ["0", "⌫"]), (.english, "hello", ["o", "⌫"]), (.english, "hi ", [" ", "⌫"]),
            (.chinese, "100", ["0", "⌫"]),
        ]
        for trigger in Magic.allTriggers {
            for (input, there, keys) in cases {
                let rig = try Self.rig(field, trigger: trigger, input: input, there: there)
                Self.run(keys, in: rig)
                try #require(rig.document == there && rig.idle, "the premise, \(field): \(rig.state)")
                Self.press(Magic.Base.key(trigger), in: rig, failed: failed)
                let typed = Magic.character(trigger, in: input)
                #expect(!rig.listOpen && rig.idle && rig.document == there + typed,
                        "\(Self.said(field, failed, there, keys, trigger)), \(input): \(String(reflecting: typed)) after the text wanted: \(rig.state)")
            }
        }
    }

    @Test(arguments: Backspace.reads, Failed.allCases)
    func theMagicKeyControlsWhenItsReadFails(field: Magic.Field, failed: Failed) throws {
        for trigger in Magic.allTriggers {
            for (there, keys) in [("", ["1", "⌫"]), ("hello\n", ["1", "⌫"])] {
                let rig = try Self.rig(field, trigger: trigger, input: .english, there: there)
                Self.run(keys, in: rig)
                Self.press(Magic.Base.key(trigger), in: rig, failed: failed)
                #expect(rig.listOpen, "\(Self.said(field, failed, there, keys, trigger)): the list wanted: \(rig.state)")
            }
            let clicked = try Self.rig(field, trigger: trigger, input: .english, there: "100")
            Self.run(["0", "⌫"], in: clicked)
            clicked.clickInTheField()
            Self.press(Magic.Base.key(trigger), in: clicked, failed: failed)
            #expect(clicked.listOpen, "\(Self.said(field, failed, "100", ["0", "⌫", "a click"], trigger)): the list wanted: \(clicked.state)")

            let left = try Self.rig(field, trigger: trigger, input: .english, there: "100")
            Self.run(["0", "1", "⌫"], in: left)
            Self.press(Magic.Base.key(trigger), in: left, failed: failed)
            #expect(!left.listOpen && left.idle && left.document == "1000" + trigger,
                    "\(Self.said(field, failed, "100", ["0", "1", "⌫"], trigger)): its own character wanted: \(left.state)")
        }
    }

    @Test(arguments: Backspace.reads, Failed.allCases)
    func digitPunctuationGoesByWhatWasBeforeTheRunWhenItsReadFails(field: Magic.Field, failed: Failed) throws {
        for mark in Self.marks {
            for (there, keys) in [("100", ["0", "⌫"]), ("1", ["1", "⌫"])] {
                let rig = try Self.rig(field, input: .chinese, there: there)
                Self.run(keys, in: rig)
                try #require(rig.document == there && rig.idle, "the premise, \(field): \(rig.state)")
                Self.press(KeyEvent(keyCode: 0, characters: mark.ascii), in: rig, failed: failed)
                #expect(rig.idle && rig.document == there + mark.ascii,
                        "\(Self.said(field, failed, there, keys, mark.ascii)): the ASCII mark wanted: \(rig.state)")
            }
        }
    }

    @Test(arguments: Backspace.reads, Failed.allCases)
    func digitPunctuationControlsWhenItsReadFails(field: Magic.Field, failed: Failed) throws {
        for mark in Self.marks {
            let cases: [(there: String, keys: [String], click: Bool, ascii: Bool)] = [
                ("", ["1", "⌫"], false, false), ("好", ["1", "⌫"], false, false), ("100", ["0", "⌫"], true, false),
                ("", ["1", "2", "⌫"], false, true),
            ]
            for (there, keys, click, ascii) in cases {
                let rig = try Self.rig(field, input: .chinese, there: there)
                Self.run(keys, in: rig)
                if click { rig.clickInTheField() }
                let before = rig.document
                Self.press(KeyEvent(keyCode: 0, characters: mark.ascii), in: rig, failed: failed)
                let wanted = ascii ? mark.ascii : mark.chinese
                #expect(rig.idle && rig.document == before + wanted,
                        "\(Self.said(field, failed, there, keys + (click ? ["a click"] : []), mark.ascii)): \(String(reflecting: wanted)) wanted: \(rig.state)")
            }
        }
    }
}
