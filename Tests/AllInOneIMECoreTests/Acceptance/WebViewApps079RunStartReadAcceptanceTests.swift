import Foundation
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

@Suite(.serialized)
struct WebViewApps079RunStartReadAcceptanceTests {
    typealias Magic = MagicKeyAtStartAcceptanceTests
    typealias Backspace = WebViewApps079BackspaceAcceptanceTests

    static let left = KeyEvent(keyCode: VirtualKey.left, characters: "\u{F702}")

    static let firstKeys: [(name: String, key: KeyEvent)] = [
        ("a", KeyEvent(keyCode: 0, characters: "a")), ("1", KeyEvent(keyCode: 0, characters: "1")), ("␣", FakeHost.space),
        ("⇪A", KeyEvent(keyCode: 0, characters: "A", modifiers: .capsLock)),
    ]

    static func befores(_ input: Language) -> [(name: String, keys: (Magic.Rig) -> Void, document: String)] {
        let typed = input == .english ? "hello" : "12", one = input == .english ? "a" : "1"
        let commit: (name: String, keys: (Magic.Rig) -> Void, document: String) = input == .english
            ? ("a commit (@x, Esc)", { rig in rig.magicKey(); rig.type("x"); rig.press(FakeHost.escape) }, "@x")
            : ("a commit (你好)", { rig in rig.pinyin("nihao") }, "你好")
        return [
            ("nothing", { _ in }, ""),
            ("Return", { rig in rig.type(typed); rig.press(FakeHost.enter); rig.host.document += "\n" }, typed + "\n"),
            ("←", { rig in rig.type(typed); rig.press(Self.left) }, typed),
            ("Tab", { rig in rig.type(typed); rig.press(FakeHost.tab) }, typed),
            commit,
            ("an emptied run", { rig in rig.type(one); Self.backspace(rig); Self.backspace(rig) }, ""),
            ("a run ⌫ took out", { rig in rig.type(one); Self.backspace(rig) }, ""),
            ("a character typed", { rig in rig.type(one) }, one),
        ]
    }

    static func backspace(_ rig: Magic.Rig) {
        rig.press(Backspace.backspace)
        if !rig.host.document.isEmpty { rig.host.document.removeLast() }
    }

    static func toldNone(_ field: Magic.Field, input: Language, sourceLocation: SourceLocation = #_sourceLocation) throws -> Magic.Rig {
        let rig = Magic.Rig(field, trigger: "@", input: input)
        try Magic.check(rig, types: input, sourceLocation: sourceLocation)
        rig.host.send(.passwordField(false, focus: rig.host.session.fieldSession))
        return rig
    }

    static func asked(_ key: KeyEvent, in rig: Magic.Rig) -> FieldContext.Parts { rig.host.context(wantedFor: key).read }

    static func describe(_ parts: FieldContext.Parts) -> String {
        let names: [(FieldContext.Parts, String)] = [(.secure, "secure"), (.selectedRange, "selectedRange"),
                                                     (.selection, "selection"), (.beforeCaret, "beforeCaret"),
                                                     (.text, "text"), (.passwordField, "passwordField")]
        return "[" + names.filter { parts.contains($0.0) }.map(\.1).joined(separator: ", ") + "]"
    }

    static func asksTheShell(_ output: SessionOutput) -> Bool {
        switch output {
        case .commit, .commitAfterKey, .replace, .checkNextReplace, .rowByKey, .rowsTookKey, .typeOut, .moveCaret, .panel,
             .notice, .noticeElsewhere, .startTimer, .keyboardLayout, .ghost, .readPasswordField, .readConversation:
            return false
        default:
            return true
        }
    }

    @Test(arguments: Backspace.reads, Magic.inputs)
    func theFirstKeyOfARunAsksWhatItAskedBefore(field: Magic.Field, input: Language) throws {
        for (before, keys, document) in Self.befores(input) {
            for (name, key) in Self.firstKeys {
                let rig = try Self.toldNone(field, input: input)
                keys(rig)
                try #require(rig.document == document && rig.host.composer.draft.isEmpty,
                             "the premise, \(field), \(input), after \(before): \(rig.state)")
                let asked = Self.asked(key, in: rig)
                #expect(asked == [.secure], "\(field), \(input): \(name) after \(before) asks \(Self.describe(asked)), [secure] wanted")
            }
        }
    }

    @Test(arguments: Backspace.reads, Magic.inputs)
    func noKeyOfARunAsksMore(field: Magic.Field, input: Language) throws {
        let rig = try Self.toldNone(field, input: input)
        rig.host.document = "100"
        let keys: [String] = input == .english ? ["0", "a", "⌫", "⌫", "⏎", "b", " ", "⌫"] : ["0", " ", "⌫", "⌫", "⏎", "2", "3", "⌫"]
        for key in keys {
            let event = key == "⌫" ? Backspace.backspace : key == "⏎" ? FakeHost.enter : key == " " ? FakeHost.space
                : KeyEvent(keyCode: 0, characters: key)
            let asked = Self.asked(event, in: rig)
            #expect(asked == [.secure], "\(field), \(input): \(key) in \(String(reflecting: rig.document)) asks \(Self.describe(asked))")
            rig.press(event)
        }
    }

    enum Unreadable: String, CaseIterable, Sendable, CustomTestStringConvertible {
        case notToldYet, couldNotTell, passwordField, secureInput, terminal, passwordManager
        var testDescription: String { rawValue }

        func rig(_ field: Magic.Field, input: Language) -> Magic.Rig {
            let kind: Magic.Field = self == .terminal ? (field == .macReads ? .terminalMacReads : .terminal) : field
            let rig = Magic.Rig(kind, trigger: "@", input: input, secure: self == .secureInput)
            switch self {
            case .notToldYet: rig.host.fieldReadsWait = true
            case .couldNotTell: rig.host.cannotTellPasswordField = true
            case .passwordField: rig.host.passwordField = true
            case .passwordManager:
                rig.host.send(.blur)
                rig.host.app = "com.1password.1password"
                rig.host.focus()
            case .secureInput, .terminal: break
            }
            return rig
        }
    }

    @Test(arguments: Unreadable.allCases, Backspace.reads)
    func noReadWhereTheFieldMayNotBeRead(unreadable: Unreadable, field: Magic.Field) throws {
        for input in Magic.inputs {
            let rig = unreadable.rig(field, input: input)
            try Magic.check(rig, types: input)
            rig.host.document = "100"
            let keys: [String] = input == .english ? ["0", "x", "⌫", "⌫", "⌫", "⏎", "a"] : ["0", "1", "⌫", "⌫", "⌫", "⏎", " "]
            for key in keys {
                let event = key == "⌫" ? Backspace.backspace : key == "⏎" ? FakeHost.enter : key == " " ? FakeHost.space
                    : KeyEvent(keyCode: 0, characters: key)
                let asked = Self.asked(event, in: rig)
                #expect(asked == [.secure], "\(unreadable), \(field), \(input): \(key) asks \(Self.describe(asked))")
                let start = rig.host.outputs.count
                rig.press(event)
                let reads = rig.host.outputs[start...].filter(Self.asksTheShell)
                #expect(reads.isEmpty, "\(unreadable), \(field), \(input): \(key) asks the shell \(reads)")
            }
        }
    }

    @Test(arguments: Backspace.reads, Magic.inputs)
    func theRunsFirstKeyAsksOnceAfterItIsAnswered(field: Magic.Field, input: Language) throws {
        let rig = try Self.toldNone(field, input: input)
        rig.host.document = "100"
        let keys: [(key: String, reads: Int, exactly: Bool)] = [
            ("0", 1, true), (input == .english ? "x" : "1", 0, true), ("⏎", 0, true), (input == .english ? "a" : " ", 1, true),
            ("⌫", 0, true), ("2", 0, true), ("⌫", 0, true), ("⌫", 0, true), ("⌫", 0, true), ("3", 1, false),
        ]
        for (key, count, exactly) in keys {
            let event = key == "⌫" ? Backspace.backspace : key == "⏎" ? FakeHost.enter : key == " " ? FakeHost.space
                : KeyEvent(keyCode: 0, characters: key)
            let start = rig.host.outputs.count
            rig.press(event)
            let reads = rig.host.outputs[start...].filter(Self.asksTheShell)
            if field == .macReads, exactly {
                #expect(reads.count == count, "\(field), \(input): \(key) asks the shell \(reads), \(count) wanted")
            } else {
                #expect(reads.count <= count, "\(field), \(input): \(key) asks the shell \(reads), \(count) at most")
            }
        }
    }
}
