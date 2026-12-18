import Foundation
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

// REGRESSION GUARD (the reviewer's point 2 of round 1): text already in the field that the input method never saw, then a
// pick, then ⌫ back through the pick: the magic key must not open the list in the middle of the line. Round 2's
// acceptance tests, written by an author other than the fix's (AGENTS.md rule 11). Every test here passes today; they
// must pass after the fix too (round 1's fix broke them in truthful hosts: "哈" there, "haha ␣ ⌫ ⌫ @" opened the list).
//
// The spec: the magic key opens the list ONLY at the start (owner, 2026-12-03); R7 d (the field is not believed only where
// it tells a character ⌫ took out and the memory knows better), decision d (maintainer): truthful hosts keep today's
// behaviour; the record may override the field only where the host is known to report stale text after a deletion.
// Text the input method never saw is before the run: ⌫ through the run leaves it before the caret.
//
// The stand-in engine knows "xiexie" (谢谢), "nihao" (你好); "haha" is a word it doesn't know (put in as typed), so the
// spec's "哈 there, haha ␣" is tried as "谢 there, xiexie ␣" (the picked text holds the very character that was there:
// the case that broke) and "哈 there, xiexie ␣" (a different character), each picked with Space and with 1.
//
// Assumptions where the spec leaves room:
//   - "Text of its own": put in the field before the input method saw anything of it, the caret at its end; the shell is
//     told the field is no password field, so the read of what is before a run may be made, as on the Mac.
//   - The Teams model ("the core can know what was before the run"): a field behind the ⌫ (`stale`, `lagging`), read with
//     each key (the field tells the character before the caret with the key, TextEdit's way) and as the Mac reads it (what
//     the session asks for; the read of what is before a run is answered once the key is answered, `readBeforeRun`).
//     Where neither tells the session what was there, the field is believed (decision d): no list. The tests assert
//     only that: no list, the key's own character after the pre-existing character.
//   - "⌫ ⌫" takes out the two characters 谢谢 of the pick; the pre-existing character is what is left.
@Suite(.serialized)
struct TeamsAtTextBeforeAcceptanceTests {
    typealias Magic = TeamsAt.Magic
    typealias Backspace = TeamsAt.Backspace
    typealias Shows = TeamsAt.Shows

    /// What is already in the field: the character the pick holds too, and another.
    static let there = ["谢", "哈"]

    /// Truthful hosts (TextEdit, Chrome, Slack), read both ways: "谢 there, xiexie ␣ ⌫ ⌫ @" is "@" after "谢", no list.
    @Test(arguments: Backspace.reads)
    func aTruthfulFieldKeepsTheCharacterThereAfterAPick(field: Magic.Field) throws {
        try expectNoList(field, [.truthful])
    }

    /// The Teams model (a field behind the ⌫, the core can know what was before the run): the same, no list.
    @Test(arguments: Backspace.reads)
    func aFieldBehindTheBackspaceKeepsTheCharacterThereAfterAPick(field: Magic.Field) throws {
        try expectNoList(field, Shows.behind)
    }

    private func expectNoList(_ field: Magic.Field, _ kinds: [Shows]) throws {
        for shows in kinds {
            for old in Self.there {
                for (name, pick) in TeamsAt.picks {
                    for trigger in Magic.allTriggers {
                        let typist = try TeamsAt.typist(field, shows, trigger: trigger, input: .chinese, there: old)
                        typist.type("xiexie")
                        typist.rig.press(pick)
                        try #require(typist.host.document == old + "谢谢" && typist.rig.idle, "\(field), \(shows): \(typist.state)")
                        TeamsAt.backspace(2, in: typist)
                        typist.magicKey()
                        #expect(!typist.listOpen && typist.typedItsOwn(Magic.character(trigger, in: .chinese)),
                                "\(field), \(shows), \(old) there: xiexie \(name) ⌫ ⌫ \(trigger): \(typist.state)")
                        if shows == .truthful {
                            #expect(typist.host.document == old + Magic.character(trigger, in: .chinese),
                                    "\(field), \(shows), \(old) there: xiexie \(name) ⌫ ⌫ \(trigger): \(typist.state)")
                        }
                    }
                }
            }
        }
    }

    /// Control, truthful field: the pick's whole text taken out and one more, a ⌫ that takes one of the field's own
    /// characters out too: the field tells what is then before the caret ("好" there: nothing, the list opens; "好好"
    /// there: "好", no list).
    @Test(arguments: Backspace.reads)
    func aTruthfulFieldDecidesWhereBackspaceReachesItsOwnText(field: Magic.Field) throws {
        for trigger in Magic.allTriggers {
            let alone = try TeamsAt.typist(field, .truthful, trigger: trigger, input: .chinese, there: "好")
            alone.type("nihao")
            alone.rig.press(FakeHost.space)
            TeamsAt.backspace(3, in: alone)
            try #require(alone.host.document.isEmpty, "\(field): \(alone.state)")
            alone.magicKey()
            #expect(alone.listOpen, "\(field): 好 there, nihao ␣ ⌫×3 \(trigger): \(alone.state)")

            let two = try TeamsAt.typist(field, .truthful, trigger: trigger, input: .chinese, there: "好好")
            two.type("nihao")
            two.rig.press(FakeHost.space)
            TeamsAt.backspace(3, in: two)
            try #require(two.host.document == "好", "\(field): \(two.state)")
            two.magicKey()
            #expect(TeamsAt.typedItsOwn(two, trigger, .chinese), "\(field): 好好 there, nihao ␣ ⌫×3 \(trigger): \(two.state)")
        }
    }

    // MARK: - Typed straight in (English input): the control

    /// Control: "a" there, "aa" typed (English input), ⌫ ⌫, the magic key: "@" after the "a" there, no list: in a truthful
    /// field and in the Teams model (a field behind the ⌫).
    @Test(arguments: Backspace.reads, Shows.allCases)
    func typedStraightInAfterTheCharacterThere(field: Magic.Field, shows: Shows) throws {
        for trigger in Magic.allTriggers {
            let typist = try TeamsAt.typist(field, shows, trigger: trigger, input: .english, there: "a")
            typist.type("aa")
            try #require(typist.host.document == "aaa", "\(field), \(shows): \(typist.state)")
            TeamsAt.backspace(2, in: typist)
            typist.magicKey()
            #expect(typist.typedItsOwn(trigger) && !typist.listOpen, "\(field), \(shows): a there, a a ⌫ ⌫ \(trigger): \(typist.state)")
        }
    }
}
