import Foundation
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

// What is before a run of characters typed straight in (`LastTyped.beforeRun`) is what the caret is really after: two
// findings of Core PR #19's independent review at aae8717 (2026-12-18), in scope by the maintainer's decision. The
// acceptance tests, written by an author other than the implementation's (AGENTS.md rule 11), from the spec and the
// review's findings. Reproductions: each named test fails at aae8717 for the reason given with it.
//
// The spec (the same as WebViewApps079TextBeforeTheRunAcceptanceTests' and WebViewApps079RunStartAnswerAcceptanceTests'):
//   - The magic key opens the command list ONLY at the start (owner, 2026-12-03); digit punctuation (`.` `,` in pinyin)
//     is ASCII after an ASCII digit, else the Chinese mark.
//   - R7 d / f: where the field tells a character ⌫ took out since the last one typed, the memory decides, for the magic
//     key and digit punctuation alike; where ⌫ took the whole run out, what was before the run decides where it is known.
//   - Where the field tells nothing before the caret, what the session knows decides (the key typed last, the last text
//     the input method put in); a mouse button used since makes it unknown (the caret may be anywhere).
//   - The tenet: one unified experience, the same keys give the same result in every field, truthful or behind the ⌫.
//
// Finding A ("Committing punctuation can save the character just deleted", InputSession.swift:980): in pinyin, "1", a
// space, ⌫, then `.` while a field behind the ⌫ still tells the space: the ASCII "." goes in after the "1" (right), but
// the "." starts a run whose predecessor is taken from what the field told (the space ⌫ took out), not from what the
// memory resolved (the "1"): the input method's commit forgets what ⌫ took out before the key is answered. Should the
// field then lag on deleting that ".", another `.` is "。" after the "1".
//
// Finding B ("A failed trigger read discards a known run predecessor", InputSession+CaretCharacter.swift:107): "100"
// there, "0" typed (what is before the run, "0", known: told with the key, or read after it), ⌫; then the magic key or
// `.`, and the field's read for that key tells nothing before the caret (it failed): the list opens and `.` is "。",
// though the caret is after "100" and hasn't moved. The fallback where the field tells nothing goes by the key typed last
// and the last text put in, never by what was before the run ⌫ took out.
//
// The rig is MagicKeyAtStartAcceptanceTests' (`Magic.Rig`, `FakeHost`, the app typing what the session lets through), the
// field told no password field (the read after a run's first key may be made: WebViewApps079RunStartReadAcceptanceTests),
// read with each key (TextEdit's) or as the Mac reads it, the read after the key answered at once.
//
// Assumptions where the findings leave room:
//   - Finding A's "field that lags": a field behind the ⌫ (Microsoft Teams's web view) catches up when a character goes
//     in, here the "." the input method put in, and is behind the next ⌫ again (the `stale` and `lagging` fields of
//     WebViewApps079BackspaceAcceptanceTests both do so); written out key by key below, the field's text set as it tells it.
//   - Finding B's "failed read": the shell asked for the character before the caret and could tell nothing
//     (`toldUnknown`: `.beforeCaret` read, `.unknown`), or its read of it didn't come back at all (`notRead`: only whether
//     secure input is on). Both are a field that tells nothing before the caret for the key: the same fallback.
//   - "The caret has stayed put": no mouse button used since the ⌫. After a click in the field nothing is known, as
//     before the pull request (the list opens, the Chinese mark): controls.
@Suite(.serialized)
struct WebViewApps079BeforeRunKeptAcceptanceTests {
    typealias Magic = MagicKeyAtStartAcceptanceTests
    typealias Backspace = WebViewApps079BackspaceAcceptanceTests
    typealias Before = WebViewApps079TextBeforeTheRunAcceptanceTests
    typealias Read = WebViewApps079RunStartReadAcceptanceTests

    /// Digit punctuation's marks (`Before.marks`): `.` `,` and the Chinese mark pinyin puts in for each.
    static let marks: [(ascii: String, chinese: String)] = Before.marks.map { (ascii: $0.0, chinese: $0.1) }

    /// A field told no password field, `field` its kind, typing in `input`, `trigger` the magic key, `there` already in
    /// it (the caret at its end).
    static func rig(_ field: Magic.Field, trigger: String = "@", input: Language, there: String = "",
                    sourceLocation: SourceLocation = #_sourceLocation) throws -> Magic.Rig {
        let rig = Magic.Rig(field, trigger: trigger, input: input)
        try Magic.check(rig, types: input, sourceLocation: sourceLocation)
        rig.host.send(.passwordField(false, focus: rig.host.session.fieldSession))
        rig.host.document = there
        return rig
    }

    /// `keys` in `rig`, the field telling the truth: "⌫" is ⌫ alone and the app's ⌫ in the field, any other a character
    /// typed.
    static func run(_ keys: [String], in rig: Magic.Rig) {
        for key in keys {
            if key == "⌫" { Read.backspace(rig) } else { rig.type(key) }
        }
    }

    // MARK: - Finding A: what the input method put in after a ⌫ starts a run after what the memory resolved

    /// Finding A, the review's case: Chinese input, an empty field, "1" and a space typed, ⌫ (the field, behind the ⌫,
    /// still tells "1␣"), then `.` (or `,`): the ASCII mark after the "1" (the premise: the memory decides, as
    /// `Before.digitPunctuationBehindTheBackspaceFollowsTheMemory` has it). The field catches up as the mark goes in
    /// ("1."); ⌫ takes the mark out, the field behind it still tells "1."; the same mark again: the "1" is before the
    /// caret, the ASCII mark again ("1.."), as a field that tells the truth gives it (`theSameKeysInATruthfulField`).
    /// Fails at aae8717: the first mark's run is taken to come after the space the field told with it (one ⌫ took out),
    /// so the second mark goes by that space: "1.。".
    @Test(arguments: Backspace.reads)
    func punctuationPutInAfterABackspaceComesAfterWhatTheMemoryResolved(field: Magic.Field) throws {
        for mark in Self.marks {
            let rig = try Self.rig(field, input: .chinese)
            rig.type("1 ")
            rig.press(Backspace.backspace)  // the app takes the space out; the field doesn't show it yet
            try #require(rig.document == "1 ", "the premise, \(field): the field still tells 1␣: \(rig.state)")
            rig.type(mark.ascii)  // the field tells "1␣" with the key
            try #require(rig.idle && rig.document == "1 " + mark.ascii,
                         "the premise, \(field): 1 ␣ ⌫ \(mark.ascii) is the ASCII mark after the 1: \(rig.state)")
            rig.host.document = "1" + mark.ascii  // caught up with the ⌫ as the mark went in
            rig.press(Backspace.backspace)  // the app takes the mark out; the field doesn't show it yet
            rig.type(mark.ascii)  // the field tells "1" + the mark with the key
            #expect(rig.idle && rig.document == "1" + mark.ascii + mark.ascii,
                    "\(field), behind the ⌫: 1 ␣ ⌫ \(mark.ascii) ⌫ \(mark.ascii), the ASCII mark after the 1 wanted: \(rig.state)")
        }
    }

    /// Control (passes before the fix and after it): the same keys in a field that tells the truth ("1", "1.", "1"):
    /// the second mark is ASCII too ("1.").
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

    // MARK: - Finding B: a read that fails for the key, what was before the emptied run known

    /// How the field's read for the magic key or `.` fails.
    enum Failed: String, CaseIterable, Sendable, CustomTestStringConvertible {
        /// The character before the caret asked for, and the shell could tell nothing (`.beforeCaret` read, `.unknown`).
        case toldUnknown
        /// The read of it didn't come back: only whether secure input is on.
        case notRead
        var testDescription: String { rawValue }

        /// What the field tells for a key in `rig` so.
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

    /// `key` in `rig`, the field's read for it failing as `failed` says.
    static func press(_ key: KeyEvent, in rig: Magic.Rig, failed: Failed) {
        rig.host.press(key, with: failed.context(in: rig))
    }

    static func said(_ field: Magic.Field, _ failed: Failed, _ there: String, _ keys: [String], _ then: String) -> String {
        "\(field), the read \(failed): \(String(reflecting: there)) there, \(keys.joined(separator: " ")) \(then)"
    }

    /// Finding B, the magic key: "100" there, "0 ⌫" (English and Chinese input); "hello" there, "o ⌫"; "hi " there,
    /// "␣ ⌫" (English); then each magic key, the field's read for it failing: what was before the run, known and the
    /// caret not moved since, is before the caret: the key's own character ("100@", "100！"), no list, as where the read
    /// tells it (`Before.aTruthfulFieldIsBelievedAfterTextAlreadyThere`). Fails at aae8717: the list opens.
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

    /// Controls for the magic key (pass before the fix and after it), the read failing: what was before the run is the
    /// start ("" there, "1 ⌫"; "hello⏎" there, "1 ⌫"): the list opens; a click in the field after "100" there, "0 ⌫"
    /// (the caret may be anywhere: nothing known): the list opens; a character typed left in the run ("100" there,
    /// "0 1 ⌫"): the key's own character.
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

    /// Finding B, digit punctuation: Chinese input, "100" there, "0 ⌫"; "1" there, "1 ⌫"; then `.` or `,`, the field's
    /// read for it failing: a digit is before the caret (what was before the run, the caret not moved since), the ASCII
    /// mark ("100.", "1,"), as where the read tells it (`Before.digitPunctuationInATruthfulField`). Fails at aae8717: the
    /// Chinese mark (the field's last digit the session knows is forgotten with the ⌫ that emptied the run).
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

    /// Controls for digit punctuation (pass before the fix and after it), the read failing: no digit before the run ("" there,
    /// "1 ⌫"; "好" there, "1 ⌫"): the Chinese mark; a click in the field after "100" there, "0 ⌫": the Chinese mark
    /// (nothing known); a digit left in the run ("" there, "1 2 ⌫"): the ASCII mark.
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
