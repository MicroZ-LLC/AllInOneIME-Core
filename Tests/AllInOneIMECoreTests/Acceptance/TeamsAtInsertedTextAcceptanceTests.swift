import Foundation
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

// Maintainer decision c of round 2 (AGENTS.md rule 1, one behaviour): text the input method inserts from clipboard history
// (⌃V, a row put in) and from a suggestion row is remembered like a pinyin pick: ⌫ goes back through it, and the magic key in a
// Microsoft Teams box emptied that way opens the list. Acceptance tests written by an author other than the fix's (rule 11).
//
// The spec: R7 a (⌫ takes the last one out, one at a time), rule 1 (the same text-putting-in behaves the same, in every
// input and panel), R7 d/e (a field behind the ⌫ is not believed where it tells a character ⌫ took out), decision d
// (truthful hosts unchanged).
//
// Rigs: clipboard history is `ClipboardHistoryAcceptanceTests`' (`FakeHost.keepClipboardHistory`, `clipboard`,
// `clipboardHistory`, ⌃V, Return puts the first row in) on the magic-key rig's host (`Typist`); suggestions are
// `SuggestionsAcceptanceTests`' (TeamsAtSuggestionRowAcceptanceTests, its own file).
//
// Assumptions where the spec leaves room:
//   - Clipboard: one line, "hello world" (11 characters), Return puts the first row in, in English and in pinyin input. ⌫×11
//     empties the box. The magic key of every choosable kind is tried here; for suggestions only @ (their token is "#").
//   - Suggestions: the row's text after the token typed so far goes in ("#70" typed, "01" put in), the whole of "#7001" is
//     before the caret; "⌫ through all of it" is five ⌫ (the typed run and what the row put in are one run, as a pick
//     after typed characters is: TeamsAtMixedRunsAcceptanceTests). The field is behind the ⌫ in the `stale` and `lagging`
//     kinds.
//   - Where the field has text of its own before (truthful control), the clipboard text goes in after it: "abc" there,
//     ⌫ through "hello world": "c" is before the caret: the key's own character, no list.
//   - Teams with text of its own before the insert is not asserted (what was there can only be known from the field's tell
//     with ⌃V, not specified): a known limit.
@Suite(.serialized)
struct TeamsAtInsertedTextAcceptanceTests {
    typealias Magic = TeamsAt.Magic
    typealias Backspace = TeamsAt.Backspace
    typealias Typist = TeamsAt.Typist
    typealias Shows = TeamsAt.Shows

    static let copied = "hello world"

    /// A field with clipboard history on, `copied` the text on the clipboard, then ⌃V and Return: it is put in.
    static func clipboardTypist(_ field: Magic.Field, _ shows: Shows, trigger: String, input: Language, there: String = "")
        throws -> Typist {
        let typist = try TeamsAt.typist(field, shows, trigger: trigger, input: input, there: there)
        let host = typist.host
        host.clipboardNow = Date(timeIntervalSince1970: 1_000_000)
        host.clipboard = .text(copied)
        host.clipboardHistory = [ClipboardHistoryItem(text: "older", copiedAt: host.clipboardNow.addingTimeInterval(-60))]
        host.keepClipboardHistory()
        typist.rig.press(FakeHost.controlV)
        try #require(host.panel?.rows.first?.text == copied, "the premise, \(field), \(shows): \(typist.state)")
        typist.rig.press(FakeHost.enter)
        try #require(host.document == there + copied && typist.rig.idle, "the premise, \(field), \(shows): \(typist.state)")
        return typist
    }

    // MARK: - Clipboard history

    /// ⌃V, a row inserted, ⌫ through all of it, the magic key in a field behind the ⌫: the list opens. Fails today: the
    /// insertion forgets the memory, the stale last character is believed.
    @Test(arguments: Backspace.reads, Shows.behind)
    func clipboardTextBackspacedOutTheListOpens(field: Magic.Field, shows: Shows) throws {
        for input in Magic.inputs {
            for trigger in Magic.allTriggers {
                let typist = try Self.clipboardTypist(field, shows, trigger: trigger, input: input)
                TeamsAt.backspace(Self.copied.count, in: typist)
                typist.magicKey()
                #expect(typist.listOpen, "\(field), \(shows), \(input): ⌃V ⏎ ⌫×\(Self.copied.count) \(trigger): \(typist.state)")
            }
        }
    }

    /// One ⌫ short (and a few): the key's own character after what is left, no list. Control: passes today (the stale
    /// character is believed), and after (the memory is).
    @Test(arguments: Backspace.reads, Shows.behind)
    func clipboardTextPartlyBackspacedOutNoList(field: Magic.Field, shows: Shows) throws {
        for input in Magic.inputs {
            for trigger in Magic.allTriggers {
                for count in [1, 5, 10] {
                    let typist = try Self.clipboardTypist(field, shows, trigger: trigger, input: input)
                    TeamsAt.backspace(count, in: typist)
                    typist.magicKey()
                    #expect(TeamsAt.typedItsOwn(typist, trigger, input),
                            "\(field), \(shows), \(input): ⌃V ⏎ ⌫×\(count) \(trigger): \(typist.state)")
                }
            }
        }
    }

    /// Control, passes today and after: truthful hosts decide: text of its own before ("abc"), ⌫ through the inserted text:
    /// "c" is before the caret: no list; with nothing before, ⌫ through it empties the box: the list opens.
    @Test(arguments: Backspace.reads)
    func aTruthfulFieldDecidesAfterClipboardText(field: Magic.Field) throws {
        for input in Magic.inputs {
            for trigger in Magic.allTriggers {
                let own = Magic.character(trigger, in: input)
                let before = try Self.clipboardTypist(field, .truthful, trigger: trigger, input: input, there: "abc")
                TeamsAt.backspace(Self.copied.count, in: before)
                try #require(before.host.document == "abc", "\(field): \(before.state)")
                before.magicKey()
                #expect(before.host.document == "abc" + own && before.typedItsOwn(own),
                        "\(field), truthful, \(input): abc there, ⌃V ⏎ ⌫×\(Self.copied.count) \(trigger): \(before.state)")

                let empty = try Self.clipboardTypist(field, .truthful, trigger: trigger, input: input)
                TeamsAt.backspace(Self.copied.count, in: empty)
                empty.magicKey()
                #expect(empty.listOpen, "\(field), truthful, \(input): ⌃V ⏎ ⌫×\(Self.copied.count) \(trigger): \(empty.state)")
            }
        }
    }
}
