import Foundation
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

@Suite(.serialized)
struct TeamsAtInsertedTextAcceptanceTests {
    typealias Magic = TeamsAt.Magic
    typealias Backspace = TeamsAt.Backspace
    typealias Typist = TeamsAt.Typist
    typealias Shows = TeamsAt.Shows

    static let copied = "hello world"

    static func clipboardTypist(_ field: Magic.Field, _ shows: Shows, trigger: String, input: Language, there: String = "")
        throws -> Typist {
        let typist = try TeamsAt.typist(field, shows, trigger: trigger, input: input, there: there)
        let host = typist.host
        host.clipboardNow = Date(timeIntervalSince1970: 1_000_000)
        host.clipboard = .text(copied)
        host.clipboardHistory = [ClipboardHistoryItem(text: "older", copiedAt: host.clipboardNow.addingTimeInterval(-60))]
        host.keepClipboardHistory()
        typist.rig.press(FakeHost.controlV)
        try #require(host.panel?.rows.first?.text == copied, "the premise, \(field), \(shows): \(typist.state)")
        typist.rig.press(FakeHost.enter)
        try #require(host.document == there + copied && typist.rig.idle, "the premise, \(field), \(shows): \(typist.state)")
        return typist
    }

    @Test(arguments: Backspace.reads, Shows.behind)
    func clipboardTextBackspacedOutTheListOpens(field: Magic.Field, shows: Shows) throws {
        for input in Magic.inputs {
            for trigger in Magic.allTriggers {
                let typist = try Self.clipboardTypist(field, shows, trigger: trigger, input: input)
                TeamsAt.backspace(Self.copied.count, in: typist)
                typist.magicKey()
                #expect(typist.listOpen, "\(field), \(shows), \(input): ⌃V ⏎ ⌫×\(Self.copied.count) \(trigger): \(typist.state)")
            }
        }
    }

    @Test(arguments: Backspace.reads, Shows.behind)
    func clipboardTextPartlyBackspacedOutNoList(field: Magic.Field, shows: Shows) throws {
        for input in Magic.inputs {
            for trigger in Magic.allTriggers {
                for count in [1, 4, 10] {
                    let typist = try Self.clipboardTypist(field, shows, trigger: trigger, input: input)
                    TeamsAt.backspace(count, in: typist)
                    typist.magicKey()
                    #expect(TeamsAt.typedItsOwn(typist, trigger, input),
                            "\(field), \(shows), \(input): ⌃V ⏎ ⌫×\(count) \(trigger): \(typist.state)")
                }
            }
        }
    }

    @Test(arguments: Backspace.reads, Shows.behind)
    func clipboardTextBackspacedBackToASpaceTheListOpens(field: Magic.Field, shows: Shows) throws {
        for input in Magic.inputs {
            for trigger in Magic.allTriggers {
                let typist = try Self.clipboardTypist(field, shows, trigger: trigger, input: input)
                TeamsAt.backspace(5, in: typist)
                typist.magicKey()
                #expect(typist.listOpen, "\(field), \(shows), \(input): ⌃V ⏎ ⌫×5 \(trigger): \(typist.state)")
            }
        }
    }

    @Test(arguments: Backspace.reads)
    func aTruthfulFieldDecidesAfterClipboardText(field: Magic.Field) throws {
        for input in Magic.inputs {
            for trigger in Magic.allTriggers {
                let own = Magic.character(trigger, in: input)
                let before = try Self.clipboardTypist(field, .truthful, trigger: trigger, input: input, there: "abc")
                TeamsAt.backspace(Self.copied.count, in: before)
                try #require(before.host.document == "abc", "\(field): \(before.state)")
                before.magicKey()
                #expect(before.host.document == "abc" + own && before.typedItsOwn(own),
                        "\(field), truthful, \(input): abc there, ⌃V ⏎ ⌫×\(Self.copied.count) \(trigger): \(before.state)")

                let empty = try Self.clipboardTypist(field, .truthful, trigger: trigger, input: input)
                TeamsAt.backspace(Self.copied.count, in: empty)
                empty.magicKey()
                #expect(empty.listOpen, "\(field), truthful, \(input): ⌃V ⏎ ⌫×\(Self.copied.count) \(trigger): \(empty.state)")
            }
        }
    }
}
