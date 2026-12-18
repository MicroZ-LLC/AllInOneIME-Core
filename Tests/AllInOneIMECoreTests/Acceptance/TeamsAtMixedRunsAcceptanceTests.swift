import Foundation
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

// Runs of mixed text: a pick followed by characters typed straight in, and the reverse (the reviewer's point 3 of round 1:
// the text the input method put in and the run of typed characters must stay in step), then ⌫ back through part and all
// of it. Round 2's acceptance tests, written by an author other than the fix's (AGENTS.md rule 11).
//
// The spec: R7 a (⌫ takes out the last one typed, one at a time), rule 1 (what pinyin put in is text before the caret as
// text typed is), R7 d/e (in a field behind the ⌫, the memory decides where the field tells a character ⌫ took out).
// So with "你好" picked and "1" typed ("你好1"), ⌫ ⌫ ⌫ empties the box: the list opens in Teams; ⌫ ⌫ leaves "你": the key's
// own character after it; ⌫ leaves "你好". Same in the reverse order ("1" typed, then 你好 picked).
//
// What passes straight through in Chinese input (measured 2026-12-18 with this rig): digits ("1", "5") and "-" are typed by
// the app as they are; "." "," become "。" "，" put in by the input method (digit punctuation: not used here).
//
// Assumptions where the spec leaves room:
//   - The sequences: A "nihao ␣ 1" (你好1), B "1 nihao ␣" (1你好), C "nihao ␣ 1 hao ␣" (你好1好), D "5 nihao ␣ -"
//     (5你好-). For each, ⌫ through all of it (n = length): the list opens in a field behind the ⌫; through part of it
//     (n < length): the key's own character, no list. Truthful fields decide for themselves (controls).
//   - Silent fields follow the owner's 2026-12-02 rule (see `whereTheFieldTellsNothingTheOwnersRuleHolds`), not rule 1.
//   - A partial ⌫ passes today in Teams's model where the field is believed by chance (its stale character is the very
//     key's own-character answer); those are controls that must keep passing. 
@Suite(.serialized)
struct TeamsAtMixedRunsAcceptanceTests {
    typealias Magic = TeamsAt.Magic
    typealias Backspace = TeamsAt.Backspace
    typealias Shows = TeamsAt.Shows

    /// The keys and the text they put in.
    static let sequences: [(keys: [String], put: String)] = [
        (["nihao", "␣", "1"], "你好1"), (["1", "nihao", "␣"], "1你好"), (["nihao", "␣", "1", "hao", "␣"], "你好1好"),
        (["5", "nihao", "␣", "-"], "5你好-"),
    ]

    /// All of it taken out (n = length), the field behind the ⌫: the list opens. Fails today: the pick leaves the memory
    /// with nothing (a pick followed by a typed character) or the typed run is wiped by the pick (the reverse).
    @Test(arguments: Backspace.reads, Shows.behind)
    func allOfItBackspacedOutTheListOpens(field: Magic.Field, shows: Shows) throws {
        for (keys, put) in Self.sequences {
            for (name, pick) in TeamsAt.picks {
                for trigger in Magic.allTriggers {
                    let typist = try TeamsAt.typist(field, shows, trigger: trigger, input: .chinese)
                    // The pick key in the sequence: Space, or the digit 1 as the first row.
                    TeamsAt.play(Self.with(pick: name, keys), in: typist)
                    try #require(typist.host.document == put && typist.rig.idle,
                                 "\(field), \(shows): \(TeamsAt.said(keys, trigger)): \(typist.state)")
                    TeamsAt.backspace(put.count, in: typist)
                    typist.magicKey()
                    #expect(typist.listOpen,
                            "\(field), \(shows): \(TeamsAt.said(Self.with(pick: name, keys) + ["⌫×\(put.count)"], trigger)): \(typist.state)")
                }
            }
        }
    }

    /// Part of it taken out (every n from 1 to length - 1): the key's own character after what is left, no list. Control:
    /// some of these pass today by chance (the field is believed), all must pass after the fix.
    @Test(arguments: Backspace.reads, Shows.behind)
    func partOfItBackspacedOutTheKeyTypesItsOwnCharacter(field: Magic.Field, shows: Shows) throws {
        for (keys, put) in Self.sequences {
            for count in 1..<put.count {
                for trigger in Magic.allTriggers {
                    let typist = try TeamsAt.typist(field, shows, trigger: trigger, input: .chinese)
                    TeamsAt.play(keys, in: typist)
                    TeamsAt.backspace(count, in: typist)
                    typist.magicKey()
                    #expect(TeamsAt.typedItsOwn(typist, trigger, .chinese),
                            "\(field), \(shows): \(TeamsAt.said(keys + ["⌫×\(count)"], trigger)) (\(put) put in): \(typist.state)")
                }
            }
        }
    }

    /// Controls, pass today and after: the same in a field that tells the truth: all of it out, the list opens; part of it,
    /// the key's own character after what is left.
    @Test(arguments: Backspace.reads)
    func aTruthfulFieldDecides(field: Magic.Field) throws {
        for (keys, put) in Self.sequences {
            for count in 1...put.count {
                for trigger in Magic.allTriggers {
                    let typist = try TeamsAt.typist(field, .truthful, trigger: trigger, input: .chinese)
                    TeamsAt.play(keys, in: typist)
                    TeamsAt.backspace(count, in: typist)
                    try #require(typist.host.document == String(put.dropLast(count)), "\(field): \(typist.state)")
                    typist.magicKey()
                    let said = "\(field), truthful: \(TeamsAt.said(keys + ["⌫×\(count)"], trigger)): \(typist.state)"
                    if count == put.count {
                        #expect(typist.listOpen, "\(said)")
                    } else {
                        #expect(TeamsAt.typedItsOwn(typist, trigger, .chinese), "\(said)")
                    }
                }
            }
        }
    }

    /// Characters typed straight in after the last pick, per sequence: all a ⌫ may take before it reaches text the input
    /// method put in.
    static let typedAfterTheLastPick = [1, 0, 0, 1]

    /// Where the field tells nothing (WeChat's, a terminal), the owner's 2026-12-02 rule holds (`Since.backspace` in
    /// TriggerPunctuationAfterOwnCommitAcceptanceTests): the input method's own last text counts only if nothing happened
    /// since, a ⌫ included. So all of it out opens the list; a ⌫ that only takes characters typed straight in after the
    /// last pick leaves "the key's own character" (the typed run's memory, as today); a ⌫ that reaches into what a pick put
    /// in opens the list, as today. Controls: every assertion passes at d92d11a6 and agrees with the 12-02 test.
    @Test(arguments: Magic.Field.silent)
    func whereTheFieldTellsNothingTheOwnersRuleHolds(field: Magic.Field) throws {
        for (index, (keys, put)) in Self.sequences.enumerated() {
            for count in 1...put.count {
                let rig = Magic.Rig(field, trigger: "@")
                try Magic.check(rig, types: .chinese)
                for step in keys {
                    switch step {
                    case "␣": rig.press(FakeHost.space)
                    default: rig.type(step)
                    }
                }
                for _ in 0..<count { rig.press(Backspace.backspace) }
                rig.magicKey()
                let said = "\(field): \(TeamsAt.said(keys + ["⌫×\(count)"], "@")) (\(put) put in): \(rig.state)"
                if count <= Self.typedAfterTheLastPick[index] && count < put.count {
                    #expect(!rig.listOpen && rig.idle && rig.document.hasSuffix("@"), "\(said)")
                } else {
                    #expect(rig.listOpen, "\(said)")
                }
            }
        }
    }

    /// `keys` with its picks made with Space ("␣") or the digit 1.
    static func with(pick name: String, _ keys: [String]) -> [String] {
        name == "␣" ? keys : keys.map { $0 == "␣" ? "1" : $0 }
    }
}
