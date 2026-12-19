import Foundation
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

// Round 2 finding of the review of PR #25 (InputSession+CaretCharacter.swift, `clipboardTakesKey`): in a Microsoft Teams box
// (the field keeps telling the character a ⌫ took out), clipboard history's ↓/↑ and its filter letters must not drop what
// the memory knows. "hi" typed, ⌃V, ↓ (or a filter letter), ⏎ puts the row "older" in, ⌫×5 takes it out again, the magic key:
// the record says "i" is before the caret ("hi@"), no list: as with ⏎ on the first row, and as with a suggestion row after ↓.
// Controls: ⌃V twice (the paste goes to the app) forgets, as on release-0.7.9: the field decides.
@Suite(.serialized)
struct Round2TeamsAtClipboardKeysTests {
    typealias Magic = TeamsAt.Magic
    typealias Backspace = TeamsAt.Backspace
    typealias Typist = TeamsAt.Typist

    /// "hi" typed in the Teams model, clipboard history on with the clipboard "cd" (row 1) and "older" (row 2), ⌃V.
    static func opened(_ field: Magic.Field, shows: TeamsAt.Shows = .stale) throws -> Typist {
        let typist = try TeamsAt.typist(field, shows, trigger: "@", input: .english)
        let host = typist.host
        host.send(.passwordField(false, focus: host.session.fieldSession))
        host.clipboardNow = Date(timeIntervalSince1970: 1_000_000)
        host.clipboard = .text("cd")
        host.clipboardHistory = [ClipboardHistoryItem(text: "older", copiedAt: host.clipboardNow.addingTimeInterval(-60))]
        host.keepClipboardHistory()
        typist.type("hi")
        typist.rig.press(FakeHost.controlV)
        try #require(host.panel?.rows.map(\.text) == ["cd", "older"], "\(field): \(typist.state)")
        return typist
    }

    /// `keys` pressed or typed (TeamsAt.play), ⏎ after them: the row in; ⌫×`count`; the magic key.
    static func run(_ field: Magic.Field, _ steps: [String], puts text: String) throws -> Typist {
        let typist = try opened(field)
        TeamsAt.play(steps, in: typist)
        try #require(typist.host.document.hasSuffix(text) && !typist.listOpen, "\(field): \(steps): \(typist.state)")
        TeamsAt.backspace(text.count, in: typist)
        typist.magicKey()
        return typist
    }

    /// ↓ then ⏎ (row 2) and a filter letter then ⏎ ("o" leaves "older"): fail today, the list opens after "hi".
    @Test(arguments: Backspace.reads, [(["↓", "⏎"], "older"), (["o", "⏎"], "older"), (["↓", "↑", "↓", "⏎"], "older")])
    func aRowPutInAfterMovingBackspacedOutTheKeyIsItsOwn(field: Magic.Field, case steps: ([String], String)) throws {
        let typist = try Self.run(field, steps.0, puts: steps.1)
        #expect(!typist.listOpen && typist.rig.idle, "\(field), ⌃V \(steps.0): ⌫×\(steps.1.count) @ must not open the list: \(typist.state)")
    }

    /// Control, passes today: ⏎ on the first row, no ↓. The row "cd" is out again: "hi" before the caret.
    @Test(arguments: Backspace.reads)
    func theFirstRowBackspacedOutTheKeyIsItsOwn(field: Magic.Field) throws {
        let typist = try Self.run(field, ["⏎"], puts: "cd")
        #expect(!typist.listOpen && typist.rig.idle, "\(field): ⌃V ⏎ ⌫⌫ @: \(typist.state)")
    }

    /// Control, passes today: ⌃V ⌃V passes the paste to the app: the record is forgotten, the (truthful) field decides.
    @Test(arguments: Backspace.reads)
    func aPasteGoingToTheAppForgetsAsToday(field: Magic.Field) throws {
        let typist = try TeamsAt.typist(field, .truthful, trigger: "@", input: .english)
        let host = typist.host
        host.send(.passwordField(false, focus: host.session.fieldSession))
        host.clipboardNow = Date(timeIntervalSince1970: 1_000_000)
        host.clipboard = .text("cd")
        host.keepClipboardHistory()
        typist.type("ab")
        typist.rig.press(FakeHost.controlV)
        typist.rig.press(FakeHost.controlV)
        try #require(host.pasteKeysPassed == 1, "\(field): \(typist.state)")
        host.document += "cd"
        TeamsAt.backspace(2, in: typist)
        try #require(host.document == "ab", "\(field): \(typist.state)")
        typist.magicKey()
        #expect(!typist.listOpen && host.document == "ab@", "\(field): a b ⌃V ⌃V ⌫ ⌫ @: \(typist.state)")
    }
}

// The suggestion-row control of the same finding: ↓ keeps the record (passes today): the whole run "#7002" is ⌫ed out, the field is empty, the list opens. Rig of TeamsAtSuggestionRowAcceptanceTests.
@Suite(.serialized, SuggestionsOneAtATime())
struct Round2TeamsAtSuggestionKeysTests {
    @Test
    func aSuggestionRowAfterDownBackspacedOutTheKeyIsItsOwn() async throws {
        try await withInterfaceLanguage("en") {
            let world = SuggestionsWorld()
            try world.github()
            let field = world.field()
            let app = field.host.app
            field.host.session.services.staleAfterBackspace = { $0 == app }
            field.type("#70")
            try #require(field.waitForIssues(["#7001", "#7002", "#7090"]), "\(field.issuesShown)")
            try #require(field.press(SuggestionKeys.down) && field.press(SuggestionKeys.tab) && field.document == "#7002", "\(field.document)")
            for _ in 0..<5 { field.host.press(SuggestionKeys.backspace) }
            field.idle()
            field.press(SuggestionKeys.key("@"))
            #expect(field.host.composer.draft == "@" && !field.rows.isEmpty,
                    "#70 ↓ Tab ⌫×5 @: document \(String(reflecting: field.document)), rows \(field.rows.map(\.text))")
        }
    }
}
