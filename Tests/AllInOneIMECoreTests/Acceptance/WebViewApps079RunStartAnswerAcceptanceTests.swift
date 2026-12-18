import Foundation
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

// WHAT the answer does: the character before a run of characters typed straight in, read after the run's first key and
// told later (Core PR #19, round 2). The acceptance tests, written by an author other than the implementation's
// (AGENTS.md rule 11), from the lead's binding decision on the PR's independent review (2026-12-17) and the review's
// findings 2 and 3. When the read is asked: WebViewApps079RunStartReadAcceptanceTests.
//
// The decision:
//   - The character before a run (`LastTyped.beforeRun`) is read off the key's path, after the run's first key was
//     answered, asking for the two characters before the caret (the run's own first one is in the field by then); its
//     answer comes later, as whether the field is a password field does (`InputSession.askPasswordField`).
//   - "If the answer has not arrived when it is needed, or cannot be trusted, the behaviour is today's behaviour before
//     this pull request (no regression), never a wait."
//   - Finding 2: what a field still behind an earlier ⌫ tells for a run's start must not outvote the start (the session
//     remembers, across what forgets the memory, that the field was last seen behind a ⌫, and distrusts the read then).
//   - Finding 3: a run started by a character the input method itself puts in: what the field told with that key is what
//     was before it.
//   - The review's cases (WebViewApps079TextBeforeTheRunAcceptanceTests): "100" there, "0 ⌫ @" is "100@".
//
// The rig is WebViewApps079TextBeforeTheRunAcceptanceTests' (`Typist`: a field that tells its text, truthfully or behind
// the ⌫, read with each key or as the Mac reads it; text already there). The shell answers the read as `FakeHost` answers
// what a key has it read after the key (`SessionOutput.readPasswordField` asked during a key): once the key is answered,
// the key's own character in the field (the app typed it), with what the field then tells before its caret, by default
// at once; held back while `fieldReadsWait` says, until `answerFieldReads()` hands the answers over, in order (the test
// says when: `Arrival`). These tests name nothing of the read itself (its output and its answer are the implementation's
// to name): they go by what the keys do.
//
// Assumptions where the decision leaves room:
//   - "In time" is before the field's next key. An answer that comes after another key (a ⌫, a character typed) may
//     tell the field after that key, which the session can't tell apart: it is not in time (`Arrival`). An answer for an
//     earlier run, or for a field that has lost the focus since, is no answer for this run.
//   - "Today's behaviour before this pull request": what origin/release-0.7.9 does with the same keys. The magic key: the
//     list opens where the field tells a character ⌫ took out and nothing typed is left. Digit punctuation: the field's
//     character before the caret as it tells it (so "100" there, "0 ⌫ ." stays "100." without the answer).
//   - A field read with each key (`readable`, TextEdit's: everything goes with every key) tells the character before the
//     run with the run's first key itself: nothing is waited for there, and what it tells counts as the answer in time.
//     Only a field read as the Mac reads it (`macReads`: what the session asks for) depends on the answer after the key.
//   - What the memory knows without the answer (a character typed left in the run) needs no answer: R7 f's "digit
//     punctuation follows the same memory" holds whenever it comes.
@Suite(.serialized)
struct WebViewApps079RunStartAnswerAcceptanceTests {
    typealias Magic = MagicKeyAtStartAcceptanceTests
    typealias Backspace = WebViewApps079BackspaceAcceptanceTests
    typealias Before = WebViewApps079TextBeforeTheRunAcceptanceTests
    typealias Typist = Backspace.Typist
    typealias Shows = Backspace.Shows

    static let left = KeyEvent(keyCode: VirtualKey.left, characters: "\u{F702}")

    /// When the answer to the read after the run's first key comes to the session.
    enum Arrival: String, CaseIterable, Sendable, CustomTestStringConvertible {
        /// Once the first key is answered, before the next key.
        case inTime
        /// After the run's next key: a ⌫ ("0 ⌫"), or a character typed ("b c ⌫ ⌫").
        case afterTheNextKey
        /// Never: the shell couldn't read it, or is still reading it.
        case never
        var testDescription: String { rawValue }

        /// After which of the keys it comes (their index); nil: never.
        var after: Int? {
            switch self {
            case .inTime: 0
            case .afterTheNextKey: 1
            case .never: nil
            }
        }
    }

    /// Whether the session knows what is before the run when the magic key or `.` comes: told with the key itself (a
    /// field read with each key), or the answer in time.
    static func known(_ field: Magic.Field, _ arrival: Arrival) -> Bool { field == .readable || arrival == .inTime }

    /// A field that tells its text (`field`, `shows`), told no password field (the read may be made there), `there`
    /// already in it, then `keys` ("⌫" is ⌫ alone, any other a character typed), the answers to its reads coming as
    /// `arrival` says.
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

    // MARK: - (b) The answer in time, late, never

    /// The pull request's own cases (`Before.endsWithWhatWasTakenOut`: "100" there, "0 ⌫"; "hello", "o ⌫"; "ab",
    /// "b c ⌫ ⌫"; "hi ", "␣ ⌫"; "1", "1 ⌫"; and behind the ⌫ "x", "1 ⌫"), then each magic key, English input; "100",
    /// "0 ⌫" in Chinese input. Where what is before the run is known (`known`: the answer in time, or told with the key),
    /// the key's own character, as the pull request gives it ("100@"); where it is not (read as the Mac reads it, the
    /// answer after the next key or never), the list opens, as before the pull request. (08db4e3 reads it with the key:
    /// the key's own character whenever the answer comes.)
    @Test(arguments: Backspace.reads, Shows.allCases)
    func theMagicKeyGoesByTheAnswerOnlyWhenItCameInTime(field: Magic.Field, shows: Shows) throws {
        let cases = Before.endsWithWhatWasTakenOut + (shows == .truthful ? [] : [("x", ["1", "⌫"])])
        for arrival in Arrival.allCases {
            try Self.magicKey(field, shows, arrival, cases: cases)
        }
    }

    /// `cases` in `field` (`shows`), then each magic key, the answer coming as `arrival` says.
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

    /// Digit punctuation, Chinese input, `.` and `,`. Whenever the answer comes, or never: "100" there, "0 ⌫" and "1"
    /// there, "1 ⌫" (the field tells the text's own digit) give the ASCII mark, as before the pull request and with it
    /// (no regression where the answer is missing); what the memory knows without it decides ("1 2 ⌫": ASCII; "␣ 1 ⌫":
    /// the Chinese mark; "1 ␣ ⌫": ASCII). Where what is before the run is known (`known`), an emptied run is what the
    /// pull request gives ("1 ⌫", "1 2 ⌫ ⌫", "好" there "1 ⌫": the Chinese mark).
    @Test(arguments: Backspace.reads, Shows.allCases)
    func digitPunctuationWithoutTheAnswerIsAsBefore(field: Magic.Field, shows: Shows) throws {
        for arrival in Arrival.allCases {
            try Self.digitPunctuation(field, shows, arrival)
        }
    }

    /// Each case of `digitPunctuationWithoutTheAnswerIsAsBefore`, the answer coming as `arrival` says.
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

    /// Answers that aren't this run's, in a field behind the ⌫ (`stale`), read as the Mac reads it or with each key:
    ///   - An earlier run's: "100" there, "0" typed (its answer held), Return (a line's start), "0" again, both answers
    ///     coming then, the earlier run's first; ⌫, the magic key: the caret is at a line's start, the list opens.
    ///   - Another field's: "100" there, "0" typed (its answer held), then another app's field ("hello⏎" there) takes the
    ///     focus and "0" is typed there before it is told no password field (no read for that run); the first field's
    ///     answer comes; ⌫, the magic key: the list opens, as before the pull request.
    ///   - The same, the other field told no password field first: its own answer comes after the first field's; the list
    ///     opens.
    /// (Each passes at 08db4e3, which reads with the key; the first field's answer, "0" before its run, would type the key.)
    @Test(arguments: Backspace.reads)
    func anAnswerForAnEarlierRunOrAnotherFieldIsIgnored(field: Magic.Field) throws {
        let earlier = try Self.typist(field, .stale, there: "100", keys: ["0"], arrival: .never)
        earlier.rig.press(FakeHost.enter)
        earlier.host.document += "\n"  // the app's new line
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

    // MARK: - (c) Finding 2: a field still behind an earlier ⌫

    /// Finding 2, in a field behind the ⌫ (`stale`: it shows no ⌫ until a character is typed), told no password field:
    /// "1" typed (answered in time), ⌫ (it still tells "1"), then a key that forgets what was typed (← or ⌫ again: nothing
    /// typed is left), then "x" typed while the field still tells "1" before the caret; the read after the key, answered in
    /// time, finds it still behind ("1x"); then it catches up ("x"), ⌫ (it tells "x" again), the magic key: nothing is
    /// before the caret, the list opens, as before the pull request. What the field told behind the earlier ⌫, with the key
    /// or after it, doesn't outvote the start (08db4e3 types the key: it takes "1" for what is before the run).
    @Test(arguments: Backspace.reads)
    func aFieldBehindAnEarlierBackspaceDoesNotOutvoteTheStart(field: Magic.Field) throws {
        for (name, forgetting) in [("←", Self.left), ("⌫", Backspace.backspace)] {
            for trigger in Magic.allTriggers {
                let typist = try Self.typist(field, .stale, there: "", keys: ["1", "⌫"], arrival: .inTime, trigger: trigger)
                typist.rig.press(forgetting)
                try #require(typist.host.document == "1", "the premise, \(field): the field still tells 1: \(typist.state)")
                typist.rig.type("x")  // the field tells "1" before the caret with the key; "1x" once x is in
                typist.host.answerFieldReads()
                typist.host.document = "x"  // caught up with the ⌫ now that a character went in
                typist.backspace()
                typist.magicKey()
                #expect(typist.listOpen, "\(field), stale: 1 ⌫ \(name) x (read: 1x) ⌫ \(trigger), the field telling x: \(typist.state)")
            }
        }
    }

    // MARK: - (d) Finding 3: a run started by what the input method puts in

    /// Finding 3: a run started by a character the input method puts in itself, digit punctuation's "." after a digit
    /// (Chinese input: "1" typed, "." → "1."; "100" there, "." → "100."; "好1" there, "."), then ⌫, then each magic key:
    /// the caret is after the digit, the key's own character ("1@", "100！"), in every field that tells its text, whenever
    /// the answer to the run's read comes. A field behind the ⌫ tells ".", which ⌫ took out: what the field told with the
    /// "." key (the digit before it) is what was before that run (08db4e3 and the release before it open the list).
    @Test(arguments: Backspace.reads, Shows.allCases)
    func aRunStartedByWhatTheInputMethodPutsInKeepsWhatWasBeforeIt(field: Magic.Field, shows: Shows) throws {
        for arrival in Arrival.allCases {
            for trigger in Magic.allTriggers {
                try Self.afterTheDigitsPoint(field, shows, arrival, trigger: trigger)
            }
        }
    }

    /// Each case of `aRunStartedByWhatTheInputMethodPutsInKeepsWhatWasBeforeIt` with `trigger` the magic key.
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
