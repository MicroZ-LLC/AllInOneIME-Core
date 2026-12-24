import Foundation
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

@Suite(.serialized)
struct TeamsAtFocusRoundTripAcceptanceTests {
    typealias Magic = TeamsAt.Magic
    typealias Backspace = TeamsAt.Backspace
    typealias Typist = TeamsAt.Typist
    typealias Shows = TeamsAt.Shows

    static func blurAndBack(_ typist: Typist) {
        typist.host.send(.blur)
        typist.host.focus()
    }

    @Test(arguments: Backspace.reads, Shows.behind)
    func inTeamsTheRecordSurvivesEitherWay(field: Magic.Field, shows: Shows) throws {
        for trigger in Magic.allTriggers {
            for input in Magic.inputs {
                for direct in [true, false] {
                    let typist = try TeamsAt.typist(field, shows, trigger: trigger, input: input)
                    if input == .chinese {
                        typist.type("nihao")
                        typist.rig.press(FakeHost.space)
                        TeamsAt.backspace(2, in: typist)
                    } else {
                        typist.type("hello")
                        TeamsAt.backspace(5, in: typist)
                    }
                    if direct {
                        Self.blurAndBack(typist)
                    } else {
                        TeamsAtFocusAndExtraBackspaceAcceptanceTests.switchAndBack(typist, returning: typist.host.document)
                    }
                    typist.magicKey()
                    #expect(typist.listOpen, "\(field), \(shows), \(input), \(direct ? "blur and back" : "via another app"): \(trigger): \(typist.state)")
                }
            }
        }
    }

    @Test(arguments: Backspace.reads)
    func aTruthfulHostForgetsAndTheFieldDecides(field: Magic.Field) throws {
        for trigger in Magic.allTriggers {
            for (returning, direct) in [("你", false), ("好", false), ("你", true)] {
                let typist = try TeamsAt.typist(field, .truthful, trigger: trigger, input: .chinese)
                typist.type("nihao")
                typist.rig.press(FakeHost.space)
                TeamsAt.backspace(2, in: typist)
                if direct {
                    typist.host.send(.blur)
                    typist.host.document = returning
                    typist.host.focus()
                } else {
                    TeamsAtFocusAndExtraBackspaceAcceptanceTests.switchAndBack(typist, returning: returning)
                }
                try Magic.check(typist.rig, types: .chinese)
                typist.magicKey()
                #expect(!typist.listOpen && typist.host.document == returning + Magic.character(trigger, in: .chinese),
                        "\(field), truthful: nihao ␣ ⌫ ⌫ [\(direct ? "blur, another field" : "away") and back, it tells \(returning)] \(trigger): \(typist.state)")
            }
        }
    }

    @Test(arguments: [Magic.Field.unreadable, .caretOnly, .terminal, .terminalMacReads])
    func aSilentFieldForgetsOnEveryFocusChange(field: Magic.Field) throws {
        for direct in [true, false] {
            let typist = Typist(field, .truthful, trigger: "@", input: .chinese)
            try Magic.check(typist.rig, types: .chinese)
            typist.type("nihao")
            typist.rig.press(FakeHost.space)
            try #require(typist.host.document == "你好", "\(field): \(typist.state)")
            if direct {
                Self.blurAndBack(typist)
            } else {
                TeamsAtFocusAndExtraBackspaceAcceptanceTests.switchAndBack(typist, returning: typist.host.document)
            }
            typist.magicKey()
            #expect(typist.listOpen, "\(field), \(direct ? "blur and back" : "via another app"): nihao ␣ [away and back] @: \(typist.state)")
        }
    }
}
