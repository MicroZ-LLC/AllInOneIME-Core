import Foundation
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

@Suite(.serialized)
struct TeamsAtUnknownBeforeRunAcceptanceTests {
    typealias Magic = TeamsAt.Magic
    typealias Backspace = TeamsAt.Backspace
    typealias Typist = TeamsAt.Typist
    typealias Shows = TeamsAt.Shows

    enum Host: String, CaseIterable, Sendable, CustomTestStringConvertible {
        case chrome, slack, held
        var testDescription: String { rawValue }
    }

    static func unknown(_ field: Magic.Field, _ shows: Shows, trigger: String, input: Language, app: String,
                        wakesTree: Bool = false, held: Bool = false, there: String = "") throws -> Typist {
        let typist = Typist(field, shows, trigger: trigger, input: input)
        let host = typist.host
        if held { host.fieldReadsWait = true } else { host.cannotTellPasswordField = true }
        host.app = app
        host.session.services.wakesTree = { _ in wakesTree }
        host.focus()
        if shows != .truthful { TeamsAt.markStale(typist) }
        try Magic.check(typist.rig, types: input)
        host.document = there
        return typist
    }

    static func truthfulHost(_ kind: Host, _ field: Magic.Field, trigger: String, input: Language, there: String) throws -> Typist {
        switch kind {
        case .chrome: return try unknown(field, .truthful, trigger: trigger, input: input, app: "com.google.Chrome", there: there)
        case .slack: return try unknown(field, .truthful, trigger: trigger, input: input, app: "com.tinyspeck.slackmacgap",
                                        wakesTree: true, there: there)
        case .held: return try unknown(field, .truthful, trigger: trigger, input: input, app: "com.example.editor", held: true, there: there)
        }
    }

    @Test(arguments: Backspace.reads, Host.allCases)
    func aTruthfulHostKeepsTheCharacterThere(field: Magic.Field, host: Host) throws {
        for (name, pick) in TeamsAt.picks {
            for trigger in Magic.allTriggers {
                let typist = try Self.truthfulHost(host, field, trigger: trigger, input: .chinese, there: "谢")
                typist.type("xiexie")
                typist.rig.press(pick)
                try #require(typist.host.document == "谢谢谢" && typist.rig.idle, "\(field), \(host): \(typist.state)")
                TeamsAt.backspace(2, in: typist)
                try #require(typist.host.document == "谢", "\(field), \(host): \(typist.state)")
                typist.magicKey()
                #expect(!typist.listOpen && typist.host.document == "谢" + Magic.character(trigger, in: .chinese),
                        "\(field), \(host), 谢 there: xiexie \(name) ⌫ ⌫ \(trigger): \(typist.state)")
            }
        }
    }

    @Test(arguments: [Magic.Field.readable], Host.allCases)
    func aTypedRunKeepsItsBehaviour(field: Magic.Field, host: Host) throws {
        for trigger in Magic.allTriggers {
            let typist = try Self.truthfulHost(host, field, trigger: trigger, input: .english, there: "a")
            typist.type("aa")
            TeamsAt.backspace(2, in: typist)
            typist.magicKey()
            #expect(!typist.listOpen && typist.host.document == "a" + trigger,
                    "\(field), \(host): a there, a a ⌫ ⌫ \(trigger): \(typist.state)")
        }
    }

    @Test(arguments: Backspace.reads, Shows.behind)
    func teamsWithNoReadTheRecordWins(field: Magic.Field, shows: Shows) throws {
        for (name, pick) in TeamsAt.picks {
            for trigger in Magic.allTriggers {
                for (count, opens) in [(2, true), (3, true), (1, false)] {
                    let typist = try Self.unknown(field, shows, trigger: trigger, input: .chinese, app: "com.microsoft.teams2")
                    typist.type("nihao")
                    typist.rig.press(pick)
                    try #require(typist.host.document == "你好", "\(field), \(shows): \(typist.state)")
                    TeamsAt.backspace(count, in: typist)
                    typist.magicKey()
                    let said = "\(field), \(shows), the check unknown: nihao \(name) ⌫×\(count) \(trigger): \(typist.state)"
                    if opens {
                        #expect(typist.listOpen, "\(said)")
                    } else {
                        #expect(TeamsAt.typedItsOwn(typist, trigger, .chinese), "\(said)")
                    }
                }
            }
        }
    }
}
