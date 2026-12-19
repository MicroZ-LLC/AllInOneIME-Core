import Foundation
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

// The independent review of the typed-run fixes (CoreGapsTypedRunAcceptanceTests, 0.7.9 core-gaps round) found three more
// ways the memory of what was typed (`LastTyped`) outlives what it belongs to, or is dropped where it should stay:
//
//   - A: Teams (a field behind a ⌫), "3 ␣ ⌫", away and back, a mouse button used while away (the session hears of the click
//     and leaves it, `LastTyped.pointed`: it is on its way back): the next key ended the run by `endRun` seeing the button
//     and forgot what ⌫ left, as release-0.7.9 never did: "." after "3" is the ASCII mark.
//   - B: Teams "x ⌫", the focus leaves (kept), another app's field with "100": the first key forgets the kept record and
//     Teams' ⌫ distrusts this field's text again (`behindUnseen`): "0 ⌫ @" there is "100@", as after a plain field change.
//   - C: a ⌫ that took the whole run out, then a click the session is not told of: the old run is over: "1 ⌫ ." after
//     the click is "1." (a record a heard click keeps for Teams, `keptByClick`, is the one thing spared).
@Suite(.serialized)
struct CoreGapsTypedRunReviewAcceptanceTests {
    typealias Magic = MagicKeyAtStartAcceptanceTests
    typealias Backspace = WebViewApps079BackspaceAcceptanceTests

    /// Where the mouse is used while the focus is away from Teams.
    enum AwayClick: String, CaseIterable, Sendable, CustomTestStringConvertible {
        /// In another app's field that has the focus meanwhile.
        case inAnotherApp
        /// With no other field focused, just before the focus comes back (the click into Teams itself).
        case backIntoTeams
        var testDescription: String { rawValue }
    }

    // MARK: - A: a mouse button used while away from Teams

    /// Teams, Chinese input: "3 ␣ ⌫" (the run is "3", the field still shows the space), away, a click, back, ".": the field is
    /// known to be behind the ⌫, the run ends with "3": the ASCII mark.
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
            typist.rig.type(".")  // the field still shows the space the ⌫ took: no catching up before the key
            #expect(typist.rig.idle && host.document.last == ".",
                    "\(field), \(shows), \(click): 3 ␣ ⌫ [away, a click, back] .: the mark came out as Chinese punctuation after the 3 instead of \".\": \(typist.state)")
        }
    }

    // MARK: - B: the record kept for Teams, the first keys of another app's field

    /// Teams "x ⌫", the focus leaves (by ⌘Tab or a click: kept) for another app's field with "100": "0 ⌫ @" there is the key's
    /// own character after "100", not the command list.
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
        host.document.removeLast()  // the other app's field shows the ⌫ at once
        try #require(host.document == "100", "the premise: the other field tells its own text")
        typist.magicKey()
        #expect(typist.typedItsOwn("@") && host.document == "100@",
                "\(field), \(shows): x ⌫ in Teams, away to another app's field with 100: 0 ⌫ @ there: the command list opened after text instead of \"@\" going in: \(typist.state)")
    }

    // MARK: - C: ⌫ emptied the run, then a click the session was not told of

    /// Chinese input, a field that tells the truth, empty: a space, ⌫, a click the system told of (no event) puts the caret
    /// after an existing "1", "1" typed and ⌫: "." follows the "1", the ASCII mark.
    @Test(arguments: Backspace.reads)
    func aClickTheSystemToldOfAfterABackspaceThatEmptiedTheRunEndsIt(field: Magic.Field) throws {
        let rig = Magic.Rig(field, trigger: "@", input: .chinese)
        try Magic.check(rig, types: .chinese)
        rig.type(" ")
        rig.press(Backspace.backspace)
        rig.host.document = ""  // the field shows the ⌫
        rig.host.document = "1"  // the click put the caret after an existing "1"
        rig.world.button()
        rig.type("1")
        rig.press(Backspace.backspace)
        rig.host.document.removeLast()
        rig.type(".")
        #expect(rig.idle && rig.document == "1.",
                "\(field): a space ⌫, a click back after a 1, 1 ⌫ .: the mark came out after the old space as Chinese punctuation, not \".\" after the 1: \(rig.state)")
    }
}
