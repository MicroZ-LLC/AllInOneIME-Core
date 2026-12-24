import Foundation
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

@Suite(.serialized)
struct TeamsAtPinyinKeysAcceptanceTests {
    typealias Magic = TeamsAt.Magic
    typealias Backspace = TeamsAt.Backspace
    typealias Shows = TeamsAt.Shows

    static let sequence = ["nihao", "↓", "␣", "xiexie", "⎋", "nihao", "↑", "1", "hao", "⇥", "␣", "hao", "⏎", "xiexie", "↓", "↓", "↑", "1"]
    static let put = "你好你好好hao谢谢"

    static func typed(_ field: Magic.Field, _ shows: Shows, trigger: String) throws -> TeamsAt.Typist {
        let typist = try TeamsAt.typist(field, shows, trigger: trigger, input: .chinese)
        TeamsAt.play(sequence, in: typist)
        try #require(typist.host.document == put && typist.rig.idle, "\(field), \(shows): \(typist.state)")
        return typist
    }

    @Test(arguments: Backspace.reads, Shows.behind)
    func backspacedThroughAllOfItTheListOpens(field: Magic.Field, shows: Shows) throws {
        for trigger in Magic.allTriggers {
            let typist = try Self.typed(field, shows, trigger: trigger)
            TeamsAt.backspace(10, in: typist)
            typist.magicKey()
            #expect(typist.listOpen, "\(field), \(shows): \(TeamsAt.said(Self.sequence + ["⌫×10"], trigger)): \(typist.state)")
        }
    }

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

    static let single: [(keys: [String], put: String)] = [
        (["nihao", "␣", "hao", "↓", "␣"], "你好好"), (["nihao", "␣", "hao", "↑", "␣"], "你好好"),
        (["nihao", "␣", "hao", "⇥", "␣"], "你好好"), (["nihao", "␣", "hao", "⎋", "hao", "␣"], "你好好"),
        (["nihao", "␣", "hao", "⏎", "hao", "␣"], "你好hao好"),
    ]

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
