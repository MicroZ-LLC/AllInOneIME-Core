import Foundation
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

// Round 3, finding S5 of the independent review of eff34839 (rule 1, one behaviour; the owner's 2026-12-03 rule: a
// candidate picked with the mouse counts as one picked with a key): a pinyin candidate row clicked, a clipboard-history
// row clicked and a suggestion row clicked (the last in TeamsAtClickedSuggestionAcceptanceTests) are remembered exactly as
// the same row put in with a key: ⌫ goes back through all of it, and the magic key in a Teams box (stale, lagging: the
// flag `staleAfterBackspace` true) emptied that way opens the list, as "nihao ␣ ⌫ ⌫ @" does. Fail on eff34839: a click's
// text is only the last one put in (`LastTyped.forget(after:)`), ⌫ has nothing to go back through, the stale character
// is believed. Truthful controls (the field decides) pass on release-0.7.9 and eff34839.
//
// A click as the Mac makes it (`Magic.Rig.clickRow`): the button down, the panel picks then (`SessionEvent.pick`), the button
// up; the system tells when a button was last used. Clipboard: "hello world", ⌃V, the first row clicked, English input.
// Assumption: "all of it" is ⌫ through everything put in; one ⌫ short is the key's own character, no list.
@Suite(.serialized)
struct TeamsAtClickedRowsAcceptanceTests {
    typealias Magic = TeamsAt.Magic
    typealias Backspace = TeamsAt.Backspace
    typealias Typist = TeamsAt.Typist
    typealias Shows = TeamsAt.Shows

    /// "nihao" typed, the row showing `word` clicked.
    static func clickedPinyin(_ field: Magic.Field, _ shows: Shows, trigger: String) throws -> Typist {
        let typist = try TeamsAt.typist(field, shows, trigger: trigger, input: .chinese)
        typist.type("nihao")
        try typist.rig.clickRow(showing: "你好")
        try #require(typist.host.document == "你好" && typist.rig.idle, "\(field), \(shows): \(typist.state)")
        return typist
    }

    /// ⌃V, the first row clicked: "hello world" goes in.
    static func clickedClipboard(_ field: Magic.Field, _ shows: Shows, trigger: String, input: Language) throws -> Typist {
        let typist = try TeamsAt.typist(field, shows, trigger: trigger, input: input)
        let host = typist.host
        host.clipboardNow = Date(timeIntervalSince1970: 1_000_000)
        host.clipboard = .text(TeamsAtInsertedTextAcceptanceTests.copied)
        host.clipboardHistory = [ClipboardHistoryItem(text: "older", copiedAt: host.clipboardNow.addingTimeInterval(-60))]
        host.keepClipboardHistory()
        typist.rig.press(FakeHost.controlV)
        try #require(host.panel?.rows.first?.text == TeamsAtInsertedTextAcceptanceTests.copied, "\(field), \(shows): \(typist.state)")
        typist.rig.world.button()
        host.send(.pick(0))
        typist.rig.world.button()
        try #require(host.document == TeamsAtInsertedTextAcceptanceTests.copied, "\(field), \(shows): \(typist.state)")
        return typist
    }

    /// Teams: "nihao", row 1 clicked, ⌫ ⌫, the magic key: the list opens (as with ␣). One ⌫: the key's own character.
    @Test(arguments: Backspace.reads, Shows.behind)
    func aClickedCandidateIsRememberedAsAPickedOne(field: Magic.Field, shows: Shows) throws {
        for trigger in Magic.allTriggers {
            for (count, opens) in [(2, true), (1, false)] {
                let typist = try Self.clickedPinyin(field, shows, trigger: trigger)
                TeamsAt.backspace(count, in: typist)
                typist.magicKey()
                let said = "\(field), \(shows): nihao [click 你好] ⌫×\(count) \(trigger): \(typist.state)"
                if opens { #expect(typist.listOpen, "\(said)") } else { #expect(TeamsAt.typedItsOwn(typist, trigger, .chinese), "\(said)") }
            }
        }
    }

    /// Control: a truthful field decides: ⌫ ⌫ empties it (opens), ⌫ leaves "你".
    @Test(arguments: Backspace.reads)
    func aTruthfulFieldDecidesAfterAClickedCandidate(field: Magic.Field) throws {
        for trigger in Magic.allTriggers {
            let emptied = try Self.clickedPinyin(field, .truthful, trigger: trigger)
            TeamsAt.backspace(2, in: emptied)
            emptied.magicKey()
            #expect(emptied.listOpen, "\(field), truthful: nihao [click 你好] ⌫ ⌫ \(trigger): \(emptied.state)")
            let one = try Self.clickedPinyin(field, .truthful, trigger: trigger)
            TeamsAt.backspace(1, in: one)
            one.magicKey()
            #expect(one.host.document == "你" + Magic.character(trigger, in: .chinese) && TeamsAt.typedItsOwn(one, trigger, .chinese),
                    "\(field), truthful: nihao [click 你好] ⌫ \(trigger): \(one.state)")
        }
    }

    /// Teams: ⌃V, the first row clicked, ⌫ through all of it, the magic key: the list opens; one ⌫ short: its own character.
    @Test(arguments: Backspace.reads, Shows.behind)
    func aClickedClipboardRowIsRememberedAsAnInsertedOne(field: Magic.Field, shows: Shows) throws {
        let size = TeamsAtInsertedTextAcceptanceTests.copied.count
        for input in Magic.inputs {
            for trigger in Magic.allTriggers {
                for (count, opens) in [(size, true), (size - 1, false)] {
                    let typist = try Self.clickedClipboard(field, shows, trigger: trigger, input: input)
                    TeamsAt.backspace(count, in: typist)
                    typist.magicKey()
                    let said = "\(field), \(shows), \(input): ⌃V [click row] ⌫×\(count) \(trigger): \(typist.state)"
                    if opens { #expect(typist.listOpen, "\(said)") } else { #expect(TeamsAt.typedItsOwn(typist, trigger, input), "\(said)") }
                }
            }
        }
    }

    /// Control: a truthful field decides after a clicked clipboard row ("abc" there: "c"; nothing there: opens).
    @Test(arguments: Backspace.reads)
    func aTruthfulFieldDecidesAfterAClickedClipboardRow(field: Magic.Field) throws {
        let size = TeamsAtInsertedTextAcceptanceTests.copied.count
        for trigger in Magic.allTriggers {
            let empty = try Self.clickedClipboard(field, .truthful, trigger: trigger, input: .english)
            TeamsAt.backspace(size, in: empty)
            empty.magicKey()
            #expect(empty.listOpen, "\(field), truthful: ⌃V [click row] ⌫×\(size) \(trigger): \(empty.state)")
            let one = try Self.clickedClipboard(field, .truthful, trigger: trigger, input: .english)
            TeamsAt.backspace(size - 1, in: one)
            one.magicKey()
            #expect(one.host.document == "h" + trigger && TeamsAt.typedItsOwn(one, trigger, .english),
                    "\(field), truthful: ⌃V [click row] ⌫×\(size - 1) \(trigger): \(one.state)")
        }
    }
}
