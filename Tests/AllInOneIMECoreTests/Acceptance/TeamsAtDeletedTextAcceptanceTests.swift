import AllInOneIMETestSupport
import Foundation
import Testing
@testable import AllInOneIMECore

@Suite(.serialized)
struct TeamsAtDeletedTextAcceptanceTests {
    typealias Rig = TeamsAtDeletedTextRig
    typealias Magic = TeamsAt.Magic
    typealias Backspace = TeamsAt.Backspace

    enum Emptied: CaseIterable, Sendable {
        case commandA, threeBackspaces

        func empty(_ rig: Rig) throws {
            switch self {
            case .commandA: try rig.emptiedByCommandA()
            case .threeBackspaces: try rig.emptiedByThreeBackspaces()
            }
        }
    }

    @Test(arguments: Rig.MagicKey.allCases, Rig.Answer.allCases)
    func theListIsThatOfAnEmptyBox(_ key: Rig.MagicKey, _ answer: Rig.Answer) async throws {
        try await withInterfaceLanguage("en") {
            for field in Backspace.reads {
                for trigger in Magic.allTriggers {
                    let rig = try Rig(field, key, trigger: trigger), empty = try Rig(field, key, trigger: trigger)
                    try rig.emptiedByCommandA(answer)
                    rig.pressMagicKey()
                    empty.pressMagicKey()
                    let said = "\(field), \(trigger): \(rig.typist.state)"
                    #expect(rig.typist.listOpen && rig.selected == nil && !rig.composer.selectionPending, "\(said)")
                    #expect(rig.host.comparablePanel == empty.host.comparablePanel, "\(said)\n\(String(describing: rig.host.panel))\n\(String(describing: empty.host.panel))")
                }
            }
        }
    }

    @Test(arguments: Rig.MagicKey.allCases, Rig.Answer.allCases)
    func aRequestIsThatOfAnEmptyBox(_ key: Rig.MagicKey, _ answer: Rig.Answer) async throws {
        try await withInterfaceLanguage("en") {
            for field in Backspace.reads {
                for request in ["make it shorter", "question what is it", "improve good morning"] {
                    let rig = try Rig(field, key), empty = try Rig(field, key)
                    try rig.emptiedByCommandA(answer)
                    rig.pressMagicKey()
                    empty.pressMagicKey()
                    let (sent, wanted) = (rig.ask(request), empty.ask(request))
                    #expect(!wanted.isEmpty && !wanted.contains { $0.contains("abc") }, "the premise: \(wanted)")
                    #expect(sent == wanted, "\(field), \(request): \(rig.typist.state)")
                }
            }
        }
    }

    @Test(arguments: Rig.MagicKey.allCases, Emptied.allCases)
    func aReplyGetsNoDeletedText(_ key: Rig.MagicKey, _ emptied: Emptied) async throws {
        try await withInterfaceLanguage("en") {
            for field in Backspace.reads {
                let rig = try Rig(field, key)
                try emptied.empty(rig)
                rig.pressMagicKey()
                let sent = rig.ask("reply say yes")
                #expect(sent.contains { $0.contains("say yes") }, "\(field): \(rig.typist.state)")
                #expect(!sent.contains { $0.contains("abc") || $0.contains("<field_before_caret>") }, "\(field): \(sent)")
            }
        }
    }

    @Test(arguments: Emptied.allCases)
    func aReplyStartedWithTheOptionKeyGetsNoDeletedText(_ emptied: Emptied) async throws {
        try await withInterfaceLanguage("en") {
            for field in Backspace.reads {
                let rig = try Rig(field, .character, actionKey: .optionTap)
                try emptied.empty(rig)
                rig.pressMagicKey()
                rig.type("reply say yes")
                rig.host.modifiers(ModifierChange(key: .modifier(.option, .left), modifiers: [.option, .leftOption], timestamp: 100))
                rig.host.modifiers(ModifierChange(key: .modifier(.option, .left), modifiers: [], timestamp: 100.1))
                let sent = rig.firstRequest()
                #expect(sent.contains { $0.contains("say yes") }, "\(field): \(rig.typist.state)")
                #expect(!sent.contains { $0.contains("abc") || $0.contains("<field_before_caret>") }, "\(field): \(sent)")
            }
        }
    }

    @Test(arguments: Rig.MagicKey.allCases)
    func aReplyGetsTheTextThatIsThere(_ key: Rig.MagicKey) async throws {
        try await withInterfaceLanguage("en") {
            for field in Backspace.reads {
                let rig = try Rig(field, key, there: "abc\n")
                rig.pressMagicKey()
                let sent = rig.ask("reply say yes")
                #expect(sent.contains { $0.contains("<field_before_caret>\nabc") }, "\(field): \(sent), \(rig.typist.state)")
            }
        }
    }
}
