import Foundation
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

@Suite(.serialized)
struct TeamsAtPastesAcceptanceTests {
    typealias Magic = TeamsAt.Magic
    typealias Backspace = TeamsAt.Backspace
    typealias Typist = TeamsAt.Typist
    typealias Shows = TeamsAt.Shows

    enum Paste: String, CaseIterable, Sendable, CustomTestStringConvertible {
        case controlVTwice, imageRow, passedThrough
        var testDescription: String { rawValue }
    }

    static func pasted(_ paste: Paste, _ field: Magic.Field, trigger: String) throws -> Typist {
        let typist = Typist(field, .truthful, trigger: trigger, input: .english)
        try Magic.check(typist.rig, types: .english)
        let host = typist.host
        host.send(.passwordField(false, focus: host.session.fieldSession))
        host.clipboardNow = Date(timeIntervalSince1970: 1_000_000)
        host.clipboard = paste == .imageRow ? .image(Data([1, 2, 3])) : .text("cd")
        host.clipboardHistory = [ClipboardHistoryItem(text: "older", copiedAt: host.clipboardNow.addingTimeInterval(-60))]
        if paste != .passedThrough { host.keepClipboardHistory() }
        typist.type("ab")
        typist.rig.press(FakeHost.controlV)
        switch paste {
        case .controlVTwice:
            try #require(host.panel?.rows.first?.text == "cd", "\(field): \(typist.state)")
            typist.rig.press(FakeHost.controlV)
            try #require(host.pasteKeysPassed == 1, "\(field): \(typist.state)")
            host.document += "cd"
        case .imageRow:
            try #require(host.panel != nil, "\(field): \(typist.state)")
            typist.rig.press(FakeHost.enter)
            try #require(host.pasteKeysPassed == 1, "\(field): \(typist.state)")
            host.document += "ef"
        case .passedThrough:
            host.document += "cd"
        }
        return typist
    }

    @Test(arguments: Backspace.reads, Paste.allCases)
    func afterAPasteTheFieldDecides(field: Magic.Field, paste: Paste) throws {
        for trigger in Magic.allTriggers {
            let typist = try Self.pasted(paste, field, trigger: trigger)
            TeamsAt.backspace(2, in: typist)
            try #require(typist.host.document == "ab", "\(field), \(paste): \(typist.state)")
            typist.magicKey()
            #expect(!typist.listOpen && typist.host.document == "ab" + trigger,
                    "\(field), \(paste): a b [paste] ⌫ ⌫ \(trigger): \(typist.state)")
        }
    }

    @Test(arguments: [Magic.Field.unreadable, .caretOnly, .terminal], [Language.english, .chinese])
    func aCommitThenTheKeyGoingOnWhereTheFieldTellsNothing(field: Magic.Field, input: Language) throws {
        let typist = Typist(field, .truthful, trigger: "@", input: input)
        try Magic.check(typist.rig, types: input)
        typist.rig.magicKey()
        try #require(typist.rig.listOpen, "\(field), \(input): \(typist.state)")
        typist.type(" ")
        try #require(typist.host.document.hasPrefix("@") && typist.host.document.hasSuffix(" "), "\(field), \(input): \(typist.state)")
        typist.backspace()
        try #require(typist.host.document == "@", "\(field), \(input): \(typist.state)")
        typist.magicKey()
        #expect(!typist.listOpen && typist.host.document == "@@", "\(field), \(input): @ ␣ ⌫ @: \(typist.state)")
    }

    @Test(arguments: Backspace.reads, Shows.behind)
    func aCommitThenTheKeyGoingOnInTeams(field: Magic.Field, shows: Shows) throws {
        for input in Magic.inputs {
            let typist = try TeamsAt.typist(field, shows, trigger: "@", input: input)
            typist.rig.magicKey()
            try #require(typist.rig.listOpen, "\(field), \(shows), \(input): \(typist.state)")
            typist.type(" ")
            typist.backspace()
            typist.magicKey()
            #expect(!typist.listOpen && typist.host.document.hasSuffix("@"), "\(field), \(shows), \(input): @ ␣ ⌫ @: \(typist.state)")
        }
    }

    @Test(arguments: [Magic.Field.macReads])
    func aClickSinceTheReadWasAskedDropsItsAnswer(field: Magic.Field) throws {
        for trigger in Magic.allTriggers {
            let typist = Typist(field, .truthful, trigger: trigger, input: .chinese)
            try Magic.check(typist.rig, types: .chinese)
            let host = typist.host
            host.send(.passwordField(false, focus: host.session.fieldSession))
            host.document = "好"
            host.caretOffset = 0
            typist.type("n")
            host.caretOffset = nil
            typist.rig.world.button()
            typist.type("ihao")
            typist.rig.press(FakeHost.space)
            try #require(host.document == "好你好", "\(field): \(typist.state)")
            TeamsAt.backspace(2, in: typist)
            try #require(host.document == "好", "\(field): \(typist.state)")
            typist.magicKey()
            #expect(!typist.listOpen && host.document == "好" + Magic.character(trigger, in: .chinese),
                    "\(field), 好 there, caret before it: n, a click, ihao ␣ ⌫ ⌫ \(trigger): \(typist.state)")
        }
    }
}
