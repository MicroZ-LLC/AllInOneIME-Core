import Foundation
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

// Keys the input method takes while pinyin is composed must not wipe what the session remembers of the text it put in
// (the reviewer's point 1 of round 1; Teams's box emptied with ⌫, 0.7.9). Acceptance tests of round 2, written by an
// author other than the fix's (AGENTS.md rule 11).
//
// The spec: R7 c (a key the input method takes itself and puts nothing in for leaves the memory as it was: "the field
// did not change") and rule 1 (what pinyin put in is before the caret as text typed is). So ↓ ↑ (moving in the candidate
// list), Esc (cancelling a composition: nothing put in), Tab (see below) and Return (committing the composition as typed:
// the letters ARE put in) do not make the session forget what an earlier pick put in: ⌫ goes back through all of it.
//
// What the stand-in engine and composer do with these keys while "nihao" or "hao" is composed (measured 2026-12-18 with
// this rig): ↓ and ↑ are taken (the composition goes on, the panel's rows are as they were); Tab is taken and does nothing
// else (the composition goes on, nothing put in: it is not a candidate key here); Esc is taken and ends the composition,
// nothing put in; Return is taken and puts the letters in as typed ("hao"); Space and 1 pick the first row whatever ↓ ↑
// moved over (the stand-in engine has no highlight of its own).
//
// The sequence of picks: "nihao ↓ ␣" (你好), "xiexie ⎋" (nothing in), "nihao ↑ 1" (你好), "hao ⇥ ␣" (好), "hao ⏎" (hao as
// typed), "xiexie ↓ ↓ ↑ 1" (谢谢): "你好你好好hao谢谢", ten characters.
//
// Assumptions: ⌫×10 then the magic key in a field that still tells the last character (stale) or one behind (lagging)
// opens the list; ⌫×9 (the field tells "谢" or "谢" one behind: a character ⌫ took out) is the key's own character after
// "你". Truthful fields (TextEdit's) decide as they do today (controls).
@Suite(.serialized)
struct TeamsAtPinyinKeysAcceptanceTests {
    typealias Magic = TeamsAt.Magic
    typealias Backspace = TeamsAt.Backspace
    typealias Shows = TeamsAt.Shows

    static let sequence = ["nihao", "↓", "␣", "xiexie", "⎋", "nihao", "↑", "1", "hao", "⇥", "␣", "hao", "⏎", "xiexie", "↓", "↓", "↑", "1"]
    static let put = "你好你好好hao谢谢"

    /// The premise: what the keys put in, so a failure below is the session's and not the rig's.
    static func typed(_ field: Magic.Field, _ shows: Shows, trigger: String) throws -> TeamsAt.Typist {
        let typist = try TeamsAt.typist(field, shows, trigger: trigger, input: .chinese)
        TeamsAt.play(sequence, in: typist)
        try #require(typist.host.document == put && typist.rig.idle, "\(field), \(shows): \(typist.state)")
        return typist
    }

    /// ⌫ through everything put in (ten), then the magic key in a field behind the ⌫: the list opens. Fails today: each pick
    /// leaves the memory with nothing to go back through.
    @Test(arguments: Backspace.reads, Shows.behind)
    func backspacedThroughAllOfItTheListOpens(field: Magic.Field, shows: Shows) throws {
        for trigger in Magic.allTriggers {
            let typist = try Self.typed(field, shows, trigger: trigger)
            TeamsAt.backspace(10, in: typist)
            typist.magicKey()
            #expect(typist.listOpen, "\(field), \(shows): \(TeamsAt.said(Self.sequence + ["⌫×10"], trigger)): \(typist.state)")
        }
    }

    /// One ⌫ short: the key's own character after "你" (the field tells a character ⌫ took out; the memory knows "你" is
    /// before the caret). Control: passes today (the field is believed) and after (the memory is).
    @Test(arguments: Backspace.reads, Shows.behind)
    func oneBackspaceShortTheKeyTypesItsOwnCharacter(field: Magic.Field, shows: Shows) throws {
        for trigger in Magic.allTriggers {
            let typist = try Self.typed(field, shows, trigger: trigger)
            TeamsAt.backspace(9, in: typist)
            typist.magicKey()
            #expect(TeamsAt.typedItsOwn(typist, trigger, .chinese),
                    "\(field), \(shows): \(TeamsAt.said(Self.sequence + ["⌫×9"], trigger)): \(typist.state)")
        }
    }

    /// Each key on its own, between two picks (not only in one long sequence): the sequences and what they put in.
    static let single: [(keys: [String], put: String)] = [
        (["nihao", "␣", "hao", "↓", "␣"], "你好好"), (["nihao", "␣", "hao", "↑", "␣"], "你好好"),
        (["nihao", "␣", "hao", "⇥", "␣"], "你好好"), (["nihao", "␣", "hao", "⎋", "hao", "␣"], "你好好"),
        (["nihao", "␣", "hao", "⏎", "hao", "␣"], "你好hao好"),
    ]

    /// ↓ ↑ ⇥ ⎋ or Return during a composition after a pick, another pick, then ⌫ through what was put in and the magic key
    /// in a field behind the ⌫: the list opens. Fails today for all of them (the pick alone is forgotten).
    @Test(arguments: Backspace.reads, Shows.behind)
    func eachKeyTheInputMethodTakesLeavesWhatWasPutIn(field: Magic.Field, shows: Shows) throws {
        for (keys, put) in Self.single {
            for trigger in Magic.allTriggers {
                let typist = try TeamsAt.typist(field, shows, trigger: trigger, input: .chinese)
                TeamsAt.play(keys, in: typist)
                try #require(typist.host.document == put && typist.rig.idle,
                             "\(field), \(shows): \(TeamsAt.said(keys, trigger)): \(typist.state)")
                TeamsAt.backspace(put.count, in: typist)
                typist.magicKey()
                #expect(typist.listOpen, "\(field), \(shows): \(TeamsAt.said(keys + ["⌫×\(put.count)"], trigger)): \(typist.state)")
            }
        }
    }

    /// Controls, pass today and after: the same sequence in a field that tells the truth: ⌫×10 empties it (it tells
    /// nothing: the list opens), ⌫×9 leaves "你" (the key's own character).
    @Test(arguments: Backspace.reads)
    func aTruthfulFieldDecides(field: Magic.Field) throws {
        for trigger in Magic.allTriggers {
            let emptied = try Self.typed(field, .truthful, trigger: trigger)
            TeamsAt.backspace(10, in: emptied)
            try #require(emptied.host.document.isEmpty, "\(field): \(emptied.state)")
            emptied.magicKey()
            #expect(emptied.listOpen, "\(field), truthful: \(TeamsAt.said(Self.sequence + ["⌫×10"], trigger)): \(emptied.state)")

            let one = try Self.typed(field, .truthful, trigger: trigger)
            TeamsAt.backspace(9, in: one)
            one.magicKey()
            #expect(one.host.document == "你" + Magic.character(trigger, in: .chinese) && TeamsAt.typedItsOwn(one, trigger, .chinese),
                    "\(field), truthful: \(TeamsAt.said(Self.sequence + ["⌫×9"], trigger)): \(one.state)")
        }
    }
}
