import Foundation
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

@Suite(.serialized)
struct CoreGapsTypedRunReviewAcceptanceTests {
    typealias Magic = MagicKeyAtStartAcceptanceTests
    typealias Backspace = WebViewApps079BackspaceAcceptanceTests

    enum AwayClick: String, CaseIterable, Sendable, CustomTestStringConvertible {
        case inAnotherApp
        case backIntoTeams
        var testDescription: String { rawValue }
    }

    @Test(arguments: Backspace.reads, Backspace.Shows.behind)
    func aClickWhileAwayFromTeamsKeepsWhatABackspaceLeft(field: Magic.Field, shows: Backspace.Shows) throws {
        for click in AwayClick.allCases {
            let typist = try TeamsAt.typist(field, shows, trigger: "@", input: .chinese)
            Backspace.run(["3", " ", "⌫"], in: typist)
            let host = typist.host, app = host.app, shown = host.document
            host.send(.blur)
            if click == .inAnotherApp {
                host.app = "com.example.other"
                host.document = "other app's text"
                host.caretOffset = nil
                host.focus()
            }
            typist.rig.clickInTheField()
            if click == .inAnotherApp { host.send(.blur) }
            host.app = app
            host.document = shown
            host.caretOffset = nil
            host.focus()
            typist.rig.type(".")
            #expect(typist.rig.idle && host.document.last == ".",
                    "\(field), \(shows), \(click): 3 ␣ ⌫ [away, a click, back] .: the mark came out as Chinese punctuation after the 3 instead of \".\": \(typist.state)")
        }
    }

    @Test(arguments: Backspace.reads, Backspace.Shows.behind)
    func aBackspaceInTeamsDoesNotDistrustAnotherAppsFieldAfterTheRecordWasKept(field: Magic.Field, shows: Backspace.Shows) throws {
        let typist = try TeamsAt.typist(field, shows, trigger: "@", input: .english)
        Backspace.run(["x", "⌫"], in: typist)
        let host = typist.host
        host.send(.blur)
        host.app = "com.example.other"
        host.document = "100"
        host.caretOffset = nil
        host.focus()
        typist.rig.type("0")
        typist.rig.press(Backspace.backspace)
        host.document.removeLast()
        try #require(host.document == "100", "the premise: the other field tells its own text")
        typist.magicKey()
        #expect(typist.typedItsOwn("@") && host.document == "100@",
                "\(field), \(shows): x ⌫ in Teams, away to another app's field with 100: 0 ⌫ @ there: the command list opened after text instead of \"@\" going in: \(typist.state)")
    }

    @Test(arguments: Backspace.reads)
    func aClickTheSystemToldOfAfterABackspaceThatEmptiedTheRunEndsIt(field: Magic.Field) throws {
        let rig = Magic.Rig(field, trigger: "@", input: .chinese)
        try Magic.check(rig, types: .chinese)
        rig.type(" ")
        rig.press(Backspace.backspace)
        rig.host.document = ""
        rig.host.document = "1"
        rig.world.button()
        rig.type("1")
        rig.press(Backspace.backspace)
        rig.host.document.removeLast()
        rig.type(".")
        #expect(rig.idle && rig.document == "1.",
                "\(field): a space ⌫, a click back after a 1, 1 ⌫ .: the mark came out after the old space as Chinese punctuation, not \".\" after the 1: \(rig.state)")
    }
}
