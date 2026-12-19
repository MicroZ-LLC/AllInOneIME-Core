import Foundation
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

// Round 3, findings B2 (BLOCKER), S3 and S4 of the independent review of eff34839. Tests only.
//
// B2: paths that change the field without telling the record forget it, as on release-0.7.9: ⌃V ⌃V (the app's own paste),
//   an image row put in from clipboard history (the paste key passed to the app) and ⌃V passed through to the app
//   (clipboard history off). Spec: TextEdit (truthful), English input, "a b" typed, then the paste (the app pastes "cd":
//   the test types it into the document, as the shell's paste key would), "⌫ ⌫ @" is "ab@", no list. Passes on
//   release-0.7.9; on eff34839 the record still holds "ab", so ⌫ ⌫ goes back through "cd" in the memory's eyes.
// S3: a commit followed by the key itself going on to the app: both are before the caret, the commit then the key's
//   character. "@ ␣ ⌫ @" in a field that tells nothing (WeChat's, a caret-only one) is "@@": the "@" the list's Space put in is
//   before the caret (as on release-0.7.9). The same in the Teams model (flag true, `staleAfterBackspace`): the record
//   knows the commit "@" was put in before the space, so the rule gives "@@" there too (no list), in English and Chinese.
// S4: the off-path read made at a composition's first letter is dropped if a mouse button was used since it was asked
//   (`caretMayHaveMoved`, a click only the system reports too): truthful field with "好" there, caret before it, "n"
//   typed, a system-told click (the caret now after 好), "ihao ␣ ⌫ ⌫ @" is "好@".
//
// Assumptions: the pasted text is "cd"; an image paste is modelled as the app typing "ef" (an attachment's placeholder in
// the real app); S3's Teams model uses the same stale document the rig gives (the field behind each ⌫).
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

    /// "a b" typed in TextEdit, English input, then the paste of `paste`; the app's paste put in the document.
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

    /// B2: the paste, ⌫ ⌫ (the field tells the truth), the magic key: "ab@", no list.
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

    // MARK: - S3

    /// "@ ␣ ⌫ @" where the field tells nothing: "@" is before the caret, no list, "@@" (English and Chinese input).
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

    /// The same in the Teams model (the flag true): the record knows the "@" the commit put in is before the caret: "@@",
    /// no list: the stale field tells the space the ⌫ took out, which the memory does not believe.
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

    // MARK: - S4

    /// "好" there, the caret before it; "n" typed (the off-path read is asked: nothing before the caret); a click only the
    /// system tells of, the caret now after "好"; "ihao ␣ ⌫ ⌫ @" is "好@". The read's answer (the start) is dropped.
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
