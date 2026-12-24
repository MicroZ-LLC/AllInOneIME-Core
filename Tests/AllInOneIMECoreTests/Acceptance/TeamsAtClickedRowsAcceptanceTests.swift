import Foundation
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

@Suite(.serialized)
struct TeamsAtClickedRowsAcceptanceTests {
    typealias Magic = TeamsAt.Magic
    typealias Backspace = TeamsAt.Backspace
    typealias Typist = TeamsAt.Typist
    typealias Shows = TeamsAt.Shows

    static func clickedPinyin(_ field: Magic.Field, _ shows: Shows, trigger: String) throws -> Typist {
        let typist = try TeamsAt.typist(field, shows, trigger: trigger, input: .chinese)
        typist.type("nihao")
        try typist.rig.clickRow(showing: "你好")
        try #require(typist.host.document == "你好" && typist.rig.idle, "\(field), \(shows): \(typist.state)")
        return typist
    }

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
