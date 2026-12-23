import Foundation
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

@Suite(.serialized)
struct EmptiedUnseenPanelsBetweenAcceptanceTests {
    typealias Box = EmptiedUnseen
    typealias Magic = TeamsAt.Magic
    typealias Between = EmptiedUnseenKeysBetweenAcceptanceTests

    enum Closed: String, CaseIterable, Sendable, CustomTestStringConvertible {
        case list = "the magic key, ⎋"
        case pinyin = "ni ⎋"
        case clipboardHistory = "⌃V ⎋"

        var testDescription: String { rawValue }
        var input: Language { self == .pinyin ? .chinese : .english }

        func happens(in typist: Box.Typist) throws {
            switch self {
            case .list:
                typist.magicKey()
                try #require(typist.listOpen, "the premise (the list opens): \(typist.state)")
            case .pinyin: typist.type("ni")
            case .clipboardHistory: try EmptiedUnseenPanelsBetweenAcceptanceTests.openTheHistory(in: typist)
            }
            let handled = typist.rig.press(FakeHost.escape)
            try #require(handled && typist.rig.idle && typist.host.document == Box.text(in: input) && typist.host.caretOffsetReads.count == 1,
                         "the premise (\(rawValue): a panel took the keys, nothing went in): \(typist.state)")
        }
    }

    enum PutIn: String, CaseIterable, Sendable, CustomTestStringConvertible {
        case byKey = "⌃V ⏎"
        case byClick = "⌃V, a click on the row"
        case filter = "⌃V bo →"

        var testDescription: String { rawValue }
        var text: String { self == .filter ? "bo" : EmptiedUnseenPanelsBetweenAcceptanceTests.copied }

        func happens(in typist: Box.Typist) throws {
            try EmptiedUnseenPanelsBetweenAcceptanceTests.openTheHistory(in: typist)
            switch self {
            case .byKey: typist.rig.press(FakeHost.enter)
            case .byClick: try typist.rig.clickRow(showing: text)
            case .filter:
                typist.type(text)
                typist.rig.press(FakeHost.right)
            }
            try #require(typist.host.document == Box.sent + text && typist.rig.idle && typist.host.caretOffsetReads.count == 1,
                         "the premise (\(rawValue) puts \(text) in): \(typist.state)")
        }
    }

    static let copied = "bob"

    static func openTheHistory(in typist: Box.Typist) throws {
        let host = typist.host
        host.clipboardNow = Date(timeIntervalSince1970: 1_000_000)
        host.clipboard = .text(copied)
        host.keepClipboardHistory()
        typist.rig.press(FakeHost.controlV)
        try #require(host.panel?.rows.map(\.text) == [copied], "the premise (the clipboard history shows \(copied)): \(typist.state)")
    }

    @Test(arguments: Box.reads, Closed.allCases)
    func aPanelThatOnlyTookKeysLeavesTheAnswerAsItWas(field: Magic.Field, closed: Closed) throws {
        for way in Box.Way.kinds {
            let typist = try Box.emptied(field, input: closed.input, by: way)
            try closed.happens(in: typist)
            typist.magicKey()
            #expect(Box.opened(typist, over: Box.text(in: closed.input)),
                    "\(field): \(way.rawValue), the answer 0, \(closed.rawValue), @: \(typist.state)")
        }
    }

    @Test(arguments: Box.reads, [Closed.pinyin, .clipboardHistory])
    func anAnswerThatComesAfterOnlyAPanelTookKeysCounts(field: Magic.Field, closed: Closed) throws {
        for way in Box.Way.kinds {
            for (offset, opens) in [(0, true), (Box.text(in: closed.input).count, false)] {
                let typist = try Box.written(field, input: closed.input, before: way)
                let ask = try Box.asked(by: way, in: typist)
                try closed.happens(in: typist)
                Box.answer(offset, ask, in: typist)
                typist.magicKey()
                #expect(opens ? Box.opened(typist, over: Box.text(in: closed.input))
                            : Box.typedItself(typist, "@", closed.input, after: Box.text(in: closed.input)),
                        "\(field): \(way.rawValue), \(closed.rawValue), the answer \(offset), @, the list wanted \(opens): \(typist.state)")
            }
        }
    }

    @Test(arguments: Box.reads, PutIn.allCases)
    func afterTextFromTheClipboardHistoryTheKeysAskNothing(field: Magic.Field, putIn: PutIn) throws {
        for way in Box.Way.kinds {
            for key in Between.between {
                let typist = try Box.emptied(field, by: way)
                try putIn.happens(in: typist)
                Box.asksNothing([key, key], in: typist, "\(field): \(way.rawValue), the answer 0, \(putIn.rawValue)")
            }
        }
    }

    @Test(arguments: Box.reads, PutIn.allCases)
    func rightAfterTextFromTheClipboardHistoryTheMagicKeyIsItsOwnCharacter(field: Magic.Field, putIn: PutIn) throws {
        for way in Box.Way.kinds {
            let typist = try Box.emptied(field, by: way)
            try putIn.happens(in: typist)
            typist.magicKey()
            #expect(Box.typedItself(typist, "@", after: Box.sent + putIn.text),
                    "\(field): \(way.rawValue), the answer 0, \(putIn.rawValue), @: \(typist.state)")
        }
    }
}
