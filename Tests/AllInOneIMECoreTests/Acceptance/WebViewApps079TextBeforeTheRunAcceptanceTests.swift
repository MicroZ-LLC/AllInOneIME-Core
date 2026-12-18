import Foundation
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

// What the session remembers after ⌫ (0.7.9, SPEC "Addendum", R7), where the field already had text the input method
// never saw before the characters typed (Core PR #2's review, 2026-12-17). The acceptance tests, written by an author
// other than the implementation's (AGENTS.md rule 11), from the spec and the review's finding.
//
// The spec:
//   - The magic key opens the command list ONLY at the start: an empty field, or nothing before the caret on its line;
//     what is before the caret is what the field reports (owner, 2026-12-03; MagicKeyAtStartAcceptanceTests).
//   - R7 d: "where the field tells a character a ⌫ took out since the last one typed, and it is not the one the memory
//     now ends with, the memory's last character decides (none: the list opens). Any other character the field tells
//     decides." R7 e: "A field that tells the truth: 'a b ⌫ @' and 'a a ⌫ @' are '@' after 'a'."
//   - R7 f: "Digit punctuation follows the same memory."
//   - The tenet: one unified experience, the same keys give the same result in every app and field.
//
// The finding: "100" already in a field that tells the truth, "0" typed, ⌫, then "@": the field tells "100" (a "0"
// before the caret), but "0" is a character ⌫ took out and nothing typed is left in the memory, so the list opens
// instead of "100@". And digit punctuation (`.` `,` after a digit) takes what a field behind the ⌫ tells as it is.
//
// The rig is WebViewApps079BackspaceAcceptanceTests' (`Typist`: a field that tells its text, truthful or behind the ⌫,
// read with each key or as the Mac reads it). "Text already there" is the field's own text before anything is typed,
// as in `anyOtherCharacterTheFieldTellsDecides`.
//
// Assumptions where the spec leaves room:
//   - R7 d's "(none: the list opens)" was written for, and measured in, an empty message box (Microsoft Teams). Where
//     text the input method never saw is before what was typed, "none" is not the start: what is before the caret is
//     that text's last character, as the start rule says. These tests follow the start rule; the owner may read R7 d
//     otherwise (then `aTruthfulFieldIsBelievedAfterTextAlreadyThere` and `behindTheBackspaceTheTextAlreadyThereCounts`
//     go, and the review's finding is no bug).
//   - A field behind the ⌫ with the same text and the same keys gives what a truthful field gives (the tenet).
//   - "Digit punctuation follows the same memory" (R7 f) includes R7 d: where the field tells a character a ⌫ took out
//     since the last one typed, digit punctuation goes by the same character the magic key would.
//   - `.` `,` are read with the key before the field catches up with a ⌫, as the magic key is (`Typist.type` lets the
//     field catch up first, as for a character typed between the ⌫s).
@Suite(.serialized)
struct WebViewApps079TextBeforeTheRunAcceptanceTests {
    typealias Magic = MagicKeyAtStartAcceptanceTests
    typealias Backspace = WebViewApps079BackspaceAcceptanceTests
    typealias Typist = Backspace.Typist
    typealias Shows = Backspace.Shows

    /// A field that tells its text (`field`, `shows`), `there` already in it, then `keys` ("⌫" is ⌫ alone, any other
    /// a character typed).
    static func typist(_ field: Magic.Field, _ shows: Shows, there: String, keys: [String], trigger: String = "@",
                       input: Language = .english, sourceLocation: SourceLocation = #_sourceLocation) throws -> Typist {
        let typist = Typist(field, shows, trigger: trigger, input: input)
        try Magic.check(typist.rig, types: input, sourceLocation: sourceLocation)
        typist.host.document = there
        Backspace.run(keys, in: typist)
        return typist
    }

    static func said(_ field: Magic.Field, _ shows: Shows, _ there: String, _ keys: [String], _ then: String) -> String {
        "\(field), \(shows): \(String(reflecting: there)) there, \(keys.joined(separator: " ")) \(then)"
    }

    /// Text already there that ends with a character a ⌫ then took out of what was typed: a digit, a letter, the second
    /// of two ⌫s, a space; and text that is nothing but that character ("1" there, "1 ⌫": the field tells what a field
    /// behind the ⌫ tells after "1 ⌫" in an empty field).
    static let endsWithWhatWasTakenOut: [(there: String, keys: [String])] = [
        ("100", ["0", "⌫"]), ("hello", ["o", "⌫"]), ("ab", ["b", "c", "⌫", "⌫"]), ("hi ", [" ", "⌫"]), ("1", ["1", "⌫"]),
    ]

    // MARK: - The magic key: the review's finding (fails before the fix)

    /// "100" there, "0 ⌫ @" in a field that tells the truth (it tells "100"): the key's own character after "0", no
    /// list; the same after "hello" (o ⌫), "ab" (b c ⌫ ⌫), "hi " (␣ ⌫), "1" (1 ⌫), every magic key, English input; and
    /// "100", "0 ⌫" in Chinese input (`100！`, `100@`).
    @Test(arguments: Backspace.reads)
    func aTruthfulFieldIsBelievedAfterTextAlreadyThere(field: Magic.Field) throws {
        for trigger in Magic.allTriggers {
            for (there, keys) in Self.endsWithWhatWasTakenOut {
                let typist = try Self.typist(field, .truthful, there: there, keys: keys, trigger: trigger)
                try #require(typist.host.document == there, "the premise, the field tells \(typist.state)")
                typist.magicKey()
                #expect(typist.host.document == there + trigger && typist.typedItsOwn(trigger),
                        "\(Self.said(field, .truthful, there, keys, trigger)): \(typist.state)")
            }
            let typed = Magic.character(trigger, in: .chinese)
            let chinese = try Self.typist(field, .truthful, there: "100", keys: ["0", "⌫"], trigger: trigger, input: .chinese)
            chinese.magicKey()
            #expect(chinese.host.document == "100" + typed && chinese.typedItsOwn(typed),
                    "\(Self.said(field, .truthful, "100", ["0", "⌫"], trigger)), Chinese: \(chinese.state)")
        }
    }

    /// The same keys after the same text in a field behind the ⌫ (it still tells "1000"): the key's own character, as in
    /// a truthful field; so after "x" there, "1 ⌫" (the field tells "x1", the caret after "x").
    @Test(arguments: Backspace.reads, Shows.behind)
    func behindTheBackspaceTheTextAlreadyThereCounts(field: Magic.Field, shows: Shows) throws {
        for trigger in Magic.allTriggers {
            for (there, keys) in Self.endsWithWhatWasTakenOut + [("x", ["1", "⌫"])] {
                let typist = try Self.typist(field, shows, there: there, keys: keys, trigger: trigger)
                typist.magicKey()
                #expect(typist.typedItsOwn(trigger), "\(Self.said(field, shows, there, keys, trigger)): \(typist.state)")
            }
            let typed = Magic.character(trigger, in: .chinese)
            let chinese = try Self.typist(field, shows, there: "100", keys: ["0", "⌫"], trigger: trigger, input: .chinese)
            chinese.magicKey()
            #expect(chinese.typedItsOwn(typed), "\(Self.said(field, shows, "100", ["0", "⌫"], trigger)), Chinese: \(chinese.state)")
        }
    }

    // MARK: - The magic key: controls (pass before the fix and after it)

    /// The same keys in an empty field, in every field that tells its text (truthful and behind the ⌫, the Teams case):
    /// "0 ⌫ @", "1 2 ⌫ ⌫ @", "␣ ⌫ @" open the list; "1 2 ⌫ @" (the field behind it tells "2", the memory "1") is the
    /// key's own character.
    @Test(arguments: Backspace.reads, Shows.allCases)
    func inAnEmptyFieldTheMemoryStillDecides(field: Magic.Field, shows: Shows) throws {
        for trigger in Magic.allTriggers {
            for keys in [["0", "⌫"], ["1", "2", "⌫", "⌫"], [" ", "⌫"]] {
                let typist = try Self.typist(field, shows, there: "", keys: keys, trigger: trigger)
                typist.magicKey()
                #expect(typist.listOpen, "\(Self.said(field, shows, "", keys, trigger)): \(typist.state)")
            }
            let kept = try Self.typist(field, shows, there: "", keys: ["1", "2", "⌫"], trigger: trigger)
            kept.magicKey()
            #expect(kept.typedItsOwn(trigger), "\(Self.said(field, shows, "", ["1", "2", "⌫"], trigger)): \(kept.state)")
        }
    }

    /// A line's start already there ("hello⏎"), then "1 ⌫" or "a b ⌫ ⌫", in every field that tells its text: the caret
    /// is at the start of a line again, the list opens (the field behind the ⌫ tells "1" or "b", which ⌫ took out).
    @Test(arguments: Backspace.reads, Shows.allCases)
    func atALineStartAlreadyThereTheListOpens(field: Magic.Field, shows: Shows) throws {
        for keys in [["1", "⌫"], ["a", "b", "⌫", "⌫"]] {
            let typist = try Self.typist(field, shows, there: "hello\n", keys: keys)
            typist.magicKey()
            #expect(typist.listOpen, "\(Self.said(field, shows, "hello\n", keys, "@")): \(typist.state)")
        }
    }

    // MARK: - Digit punctuation (R7 f)

    /// Chinese input, `there` and `keys`, then `.` or `,`: whether the ASCII mark goes in (`ascii`), else the Chinese one,
    /// as a field that tells the truth gives it. These a field behind the ⌫ gets wrong before the fix: it tells "1" after
    /// "1 ⌫" and "1 2 ⌫ ⌫", "1" after "␣ 1 ⌫" (a space before the caret), "␣" after "1 ␣ ⌫" (a "1"), "1" after "好" there.
    static let behindGetsWrong: [(there: String, keys: [String], ascii: Bool)] = [
        ("", ["1", "⌫"], false), ("", ["1", "2", "⌫", "⌫"], false), ("", [" ", "1", "⌫"], false),
        ("", ["1", " ", "⌫"], true), ("好", ["1", "⌫"], false),
    ]
    /// These it gets right: "100" or "1" there, then "0 ⌫" or "1 ⌫" (the digit before the caret is the text's own);
    /// "1 2 ⌫" (a "1" left).
    static let behindGetsRight: [(there: String, keys: [String], ascii: Bool)] = [
        ("100", ["0", "⌫"], true), ("1", ["1", "⌫"], true), ("", ["1", "2", "⌫"], true),
    ]
    static let marks = [(".", "。"), (",", "，")]

    /// `mark` typed after `typist`'s keys, read before the field catches up with a ⌫; whether what went in is
    /// `ascii` ASCII (else the Chinese mark) and nothing is pending.
    static func punctuate(_ typist: Typist, _ mark: (ascii: String, chinese: String), ascii: Bool) -> Bool {
        typist.rig.type(mark.ascii)
        return typist.rig.idle && typist.host.document.hasSuffix(ascii ? mark.ascii : mark.chinese)
    }

    /// Control: in a field that tells the truth, every case of `behindGetsWrong` and `behindGetsRight` gives its mark.
    @Test(arguments: Backspace.reads)
    func digitPunctuationInATruthfulField(field: Magic.Field) throws {
        for mark in Self.marks {
            for (there, keys, ascii) in Self.behindGetsWrong + Self.behindGetsRight {
                let typist = try Self.typist(field, .truthful, there: there, keys: keys, input: .chinese)
                #expect(Self.punctuate(typist, mark, ascii: ascii),
                        "\(Self.said(field, .truthful, there, keys, mark.0)), \(ascii ? "ASCII" : "Chinese") wanted: \(typist.state)")
            }
        }
    }

    /// The finding: behind the ⌫ the same keys give what the truthful field gives: "1 ⌫ ." is "。" (nothing before the
    /// caret), "1 ␣ ⌫ ." is "." (the "1" left), "好" there then "1 ⌫ ." is "。" (fails before the fix).
    @Test(arguments: Backspace.reads, Shows.behind)
    func digitPunctuationBehindTheBackspaceFollowsTheMemory(field: Magic.Field, shows: Shows) throws {
        for mark in Self.marks {
            for (there, keys, ascii) in Self.behindGetsWrong {
                let typist = try Self.typist(field, shows, there: there, keys: keys, input: .chinese)
                #expect(Self.punctuate(typist, mark, ascii: ascii),
                        "\(Self.said(field, shows, there, keys, mark.0)), \(ascii ? "ASCII" : "Chinese") wanted: \(typist.state)")
            }
        }
    }

    /// Control: behind the ⌫, the cases it gets right stay right ("100" there, "0 ⌫ ." is "100."; "1" there, "1 ⌫ .";
    /// "1 2 ⌫ ." ASCII).
    @Test(arguments: Backspace.reads, Shows.behind)
    func digitPunctuationBehindTheBackspaceKeepsWhatIsRight(field: Magic.Field, shows: Shows) throws {
        for mark in Self.marks {
            for (there, keys, ascii) in Self.behindGetsRight {
                let typist = try Self.typist(field, shows, there: there, keys: keys, input: .chinese)
                #expect(Self.punctuate(typist, mark, ascii: ascii),
                        "\(Self.said(field, shows, there, keys, mark.0)), ASCII wanted: \(typist.state)")
            }
        }
    }

    /// Control (R7 d, clarified): "1 ⌫", then a click in the field, then `.`: the caret may be anywhere, the field
    /// decides; it tells "1", the ASCII mark, as the magic key is the key's own character there.
    @Test(arguments: Backspace.reads, Shows.behind)
    func digitPunctuationAfterAClickTheFieldDecides(field: Magic.Field, shows: Shows) throws {
        for mark in Self.marks {
            let typist = try Self.typist(field, shows, there: "", keys: ["1", "⌫"], input: .chinese)
            typist.rig.clickInTheField()
            try #require(typist.host.document == "1", "the premise: the field still tells 1")
            #expect(Self.punctuate(typist, mark, ascii: true), "\(field), \(shows): 1 ⌫, a click, \(mark.0): \(typist.state)")
        }
    }
}
