import Foundation
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

@Suite(.serialized)
struct TeamsAtMixedRunsAcceptanceTests {
    typealias Magic = TeamsAt.Magic
    typealias Backspace = TeamsAt.Backspace
    typealias Shows = TeamsAt.Shows

    static let sequences: [(keys: [String], put: String)] = [
        (["nihao", "␣", "1"], "你好1"), (["1", "nihao", "␣"], "1你好"), (["nihao", "␣", "1", "hao", "␣"], "你好1好"),
        (["5", "nihao", "␣", "-"], "5你好-"),
    ]

    @Test(arguments: Backspace.reads, Shows.behind)
    func allOfItBackspacedOutTheListOpens(field: Magic.Field, shows: Shows) throws {
        for (keys, put) in Self.sequences {
            for (name, pick) in TeamsAt.picks {
                for trigger in Magic.allTriggers {
                    let typist = try TeamsAt.typist(field, shows, trigger: trigger, input: .chinese)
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

    static let typedAfterTheLastPick = [1, 0, 0, 1]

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

    static func with(pick name: String, _ keys: [String]) -> [String] {
        name == "␣" ? keys : keys.map { $0 == "␣" ? "1" : $0 }
    }
}
