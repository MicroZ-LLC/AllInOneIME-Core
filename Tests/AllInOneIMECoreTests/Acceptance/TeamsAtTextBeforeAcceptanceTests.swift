import Foundation
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

@Suite(.serialized)
struct TeamsAtTextBeforeAcceptanceTests {
    typealias Magic = TeamsAt.Magic
    typealias Backspace = TeamsAt.Backspace
    typealias Shows = TeamsAt.Shows

    static let there = ["谢", "哈"]

    @Test(arguments: Backspace.reads)
    func aTruthfulFieldKeepsTheCharacterThereAfterAPick(field: Magic.Field) throws {
        try expectNoList(field, [.truthful])
    }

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
