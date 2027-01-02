@testable import AllInOneIMECore
@testable import AllInOneIMEWire
import AllInOneIMETestSupport
import Foundation
import Testing

struct KeptDraftWireTests {
    private func half(_ draft: String = "@improve helo", field: WireField = GoldenWriter.notepad,
                      before: String = "Dear team\n", after: String = "") throws -> (app: WireAutocompleteApp, session: ComposerSession) {
        let app = try WireAutocompleteApp(offers: false, field: field)
        (app.before, app.after) = (before, after)
        try app.type(draft)
        let session = try #require(app.host.session)
        #expect(app.panelShown && session.composer.wantsPanel)
        return (app, session)
    }

    private func leave(_ app: WireAutocompleteApp, toAnotherField: Bool = false) throws {
        for message in try app.send(.blur(sid: 1, reason: toAnotherField ? "anotherField" : "")) {
            guard case let .result(_, _, outputs) = message else { continue }
            app.apply(outputs)
        }
    }

    @Test(arguments: ["Dear team\n", ""])
    func aCommandHalfTypedComesBackWithItsField(before: String) throws {
        let (app, session) = try half(before: before)
        let typed = session.composer.shownDraft
        try leave(app)
        #expect(!app.panelShown && app.commits.isEmpty)
        app.pass(30)
        #expect(!app.panelShown)
        try app.focus()
        #expect(app.panelShown && session.composer.shownDraft == typed && session.draftPlace == nil)
        try app.type("o")
        #expect(session.composer.shownDraft == typed + "o" && app.commits.isEmpty)
    }

    @Test(arguments: [("Dear team\n", "", true), ("", "", false), ("", "more", true)])
    func anEmptyBoxLeftForAnotherOfItsPageKeepsNothing(_ before: String, _ after: String, _ comesBack: Bool) throws {
        let app = try WireAutocompleteApp(offers: false)
        (app.before, app.after) = (before, after)
        try app.type("@improve helo")
        try leave(app, toAnotherField: true)
        try app.focus()
        #expect(app.panelShown == comesBack && app.commits.isEmpty)
    }

    @Test func aWordHalfTypedComesBackToo() throws {
        let app = try WireAutocompleteApp(offers: false)
        let session = try #require(app.host.session)
        session.composer.engine = FakeEngine()
        session.composer.setInputMode(.chinese)
        try app.type("niha")
        #expect(app.panelShown && session.composer.isComposing)
        let typed = session.composer.markedText
        try leave(app)
        #expect(!app.panelShown && app.commits.isEmpty)
        try app.focus()
        #expect(app.panelShown && session.composer.markedText == typed && app.commits.isEmpty)
    }

    @Test func aWordHalfTypedWhereNothingCanWaitGoesInAsLetters() throws {
        let app = try WireAutocompleteApp(offers: false)
        let session = try #require(app.host.session)
        session.composer.engine = FakeEngine()
        session.composer.setInputMode(.chinese)
        try app.type("niha")
        session.context?.keepsNoDraft = true
        try leave(app)
        #expect(!app.panelShown && app.commits.joined() == "niha" && session.draftPlace == nil)
        let told = try WireJSON.encode(WireContext(before: "a"))
        #expect(!String(decoding: told, as: UTF8.self).contains("keepsNoDraft"))
    }

    @Test(arguments: [true, false])
    func whetherAWordWaitsGoesByTheTextToldOnLeaving(_ waits: Bool) throws {
        let app = try WireAutocompleteApp(offers: false)
        let session = try #require(app.host.session)
        session.composer.engine = FakeEngine()
        session.composer.setInputMode(.chinese)
        try app.type("niha")
        session.context = waits ? WireContext(before: "old") : WireContext(before: "old", after: "")
        let told = WireContext(before: "new", after: waits ? "" : nil)
        for case let .result(_, _, outputs) in try app.send(.blur(sid: 1, reason: "", ctx: told)) { app.apply(outputs) }
        #expect(app.commits.joined() == (waits ? "" : "niha") && (session.draftPlace?.context?.before == "new") == waits)
    }

    @Test(arguments: ["secure", "ended"])
    func aWordKeptGoesNowhereBeforeItsFieldIsRead(_ how: String) throws {
        let app = try WireAutocompleteApp(offers: false)
        let session = try #require(app.host.session)
        session.composer.engine = FakeEngine()
        session.composer.setInputMode(.chinese)
        try app.type("niha")
        try leave(app)
        app.answersReads = false
        try app.focus()
        var hidden = session.field
        hidden.secure = true
        let message: ClientMessage = how == "secure"
            ? .focus(sid: 1, focus: session.focusSerial, field: hidden) : .endComposition(sid: 1, reason: "terminated")
        for case let .result(_, _, outputs) in try app.send(message) { app.apply(outputs) }
        try app.handlePushes()
        #expect(app.commits.isEmpty && !session.composer.isComposing && session.draftPlace == nil)
    }

    @Test func aKeyBeforeTheFieldIsReadGoesIntoTheCommand() throws {
        let (app, session) = try half()
        let typed = session.composer.shownDraft
        try leave(app)
        app.answersReads = false
        try app.focus()
        #expect(!app.panelShown)
        try app.type("o")
        #expect(app.panelShown && session.composer.shownDraft == typed + "o")
    }

    @Test func aClickThatComesOnceTheFieldWasLeftTakesNothingOfIt() throws {
        let (app, session) = try half("@")
        let choice = try #require(session.input.panelUp()?.shown.rows.compactMap(\.choice).first)
        let typed = session.composer.shownDraft
        try leave(app)
        session.choose(choice)
        #expect(session.composer.shownDraft == typed && app.commits.isEmpty)
        app.answersReads = false
        try app.focus()
        session.choose(choice)
        #expect(session.composer.shownDraft == typed && app.commits.isEmpty)
    }

    @Test func itIsGivenUpWhereTheTextIsAnother() throws {
        let (app, session) = try half()
        try leave(app)
        app.before = "Another chat "
        try app.focus()
        #expect(!app.panelShown && !session.composer.wantsPanel && app.commits.isEmpty)
        #expect(try !app.press(WireAutocompleteApp.key("o")))
    }

    @Test(arguments: [("hello", "different hello", false), ("hello", "hello", true), ("", "hello", false),
                      (String(repeating: "a", count: 256), String(repeating: "a", count: 300), true),
                      (String(repeating: "a", count: 40), String(repeating: "a", count: 50), false)])
    func withoutTheCaretsPlaceTheWholeTextBeforeItIsToBeTheSame(_ left: String, _ now: String, _ isSame: Bool) {
        func context(_ before: String, at caret: Int? = nil) -> WireContext {
            WireContext(sel: caret.map { [$0, $0] }, before: before, after: "")
        }
        #expect(ComposerSession.isSamePlace(context(left), context(now)) == isSame)
        #expect(ComposerSession.isSamePlace(context(left, at: 5), context(now)) == isSame)
        #expect(!ComposerSession.isSamePlace(context(left, at: 5), context(now, at: 15)))
    }

    @Test(arguments: [("\nold text", "\nother text", false), ("\nsame", "\nsame", true), ("", "", true),
                      (String(repeating: "a", count: 200), String(repeating: "a", count: 200), true),
                      (String(repeating: "a", count: 200), "b" + String(repeating: "a", count: 199), false)])
    func theTextAfterTheCaretIsToBeTheSameToo(_ left: String, _ now: String, _ comesBack: Bool) throws {
        let (app, session) = try half(before: "", after: left)
        try leave(app)
        #expect(session.draftPlace != nil)
        (app.before, app.after) = ("", now)
        try app.focus()
        #expect(app.panelShown == comesBack && session.composer.wantsPanel == comesBack && app.commits.isEmpty)
    }

    @Test func itIsGivenUpAfterTenMinutes() throws {
        let (app, session) = try half()
        try leave(app)
        app.pass(599)
        #expect(session.composer.wantsPanel)
        app.pass(2)
        #expect(!session.composer.wantsPanel)
        try app.focus()
        #expect(!app.panelShown)
    }

    @Test func leftTwiceTheTimeStartsAgain() throws {
        let (app, _) = try half()
        try leave(app)
        app.pass(500)
        try app.focus()
        #expect(app.panelShown)
        try leave(app)
        app.pass(200)
        try app.focus()
        #expect(app.panelShown)
    }

    @Test func anotherFieldOfTheAppEndsIt() throws {
        let (app, session) = try half()
        try leave(app)
        try app.send(.open(sid: 2, field: GoldenWriter.notepad))
        try app.send(.focus(sid: 2, focus: 1, field: nil))
        app.pass(DraftKeeper.focusSettles)
        #expect(!session.composer.wantsPanel && session.draftPlace == nil)
    }

    @Test(arguments: [0.02, 0.2])
    func anotherFieldOfTheAppFocusedForAMomentOnTheWayBackDoesNot(_ moment: Double) throws {
        let (app, session) = try half()
        try leave(app)
        try app.send(.open(sid: 2, field: GoldenWriter.notepad))
        for focus in 1...2 {
            try app.send(.focus(sid: 2, focus: UInt32(focus), field: nil))
            app.pass(moment)
            try app.send(.blur(sid: 2, reason: "anotherField"))
        }
        try app.focus()
        app.pass(0.4)
        #expect(app.panelShown && session.composer.wantsPanel && session.draftPlace == nil && app.commits.isEmpty)
    }

    @Test func typingInAnotherFieldOfTheAppEndsItAtOnce() throws {
        let (app, session) = try half()
        try leave(app)
        try app.send(.open(sid: 2, field: GoldenWriter.notepad))
        try app.send(.focus(sid: 2, focus: 1, field: nil))
        try app.send(.keyDown(KeyFrame(sid: 2, t: 1, key: try WireAutocompleteApp.key("h"), ctx: nil)))
        try app.handlePushes()
        #expect(!session.composer.wantsPanel && session.draftPlace == nil)
    }

    @Test(arguments: ["Dear team\n", ""])
    func aFocusOnItsWayBackThroughTheAppsOtherFieldsKeepsIt(before: String) throws {
        let (app, session) = try half(before: before)
        let typed = session.composer.shownDraft
        try leave(app)
        try app.send(.open(sid: 2, field: GoldenWriter.notepad))
        try app.send(.focus(sid: 2, focus: 1, field: nil))
        app.pass(0.025)
        try app.send(.blur(sid: 2))
        try app.focus()
        try leave(app)
        try app.focus()
        app.pass(1)
        #expect(app.panelShown && session.composer.shownDraft == typed && app.commits.isEmpty)
    }

    @Test func typingInAnotherAppEndsItButLookingAtOneDoesNot() throws {
        let (app, session) = try half()
        try leave(app)
        let other = try #require(app.server.connect(WirePeer(pid: 9, integrity: .medium)))
        let key = KeyFrame(sid: 1, t: 1, key: try WireAutocompleteApp.key("h"), ctx: nil)
        let sent: [ClientMessage] = [.hello(Hello(client: "test")), .open(sid: 1, field: GoldenWriter.notepad),
                                     .focus(sid: 1, focus: 1, field: nil), .keyDown(key)]
        for (number, message) in sent.enumerated() {
            #expect(session.composer.wantsPanel)
            _ = app.server.receive(try WireJSON.encode(ClientFrame(id: UInt32(number + 1), message)), on: other)
            try app.handlePushes()
        }
        #expect(!session.composer.wantsPanel && !app.panelShown)
    }

    @Test(arguments: [true, false])
    func aPasswordFieldOfAnotherAppEndsIt(_ isPassword: Bool) throws {
        let (app, session) = try half()
        try leave(app)
        let other = try #require(app.server.connect(WirePeer(pid: 9, integrity: .medium)))
        var field = GoldenWriter.notepad
        field.secure = isPassword
        let sent: [ClientMessage] = [.hello(Hello(client: "test")), .open(sid: 1, field: field), .focus(sid: 1, focus: 1, field: nil)]
        for (number, message) in sent.enumerated() {
            _ = app.server.receive(try WireJSON.encode(ClientFrame(id: UInt32(number + 1), message)), on: other)
            try app.handlePushes()
        }
        #expect(session.composer.wantsPanel != isPassword)
    }

    @Test func aPasswordFieldEndsIt() throws {
        let (app, session) = try half()
        try leave(app)
        var password = GoldenWriter.notepad
        password.secure = true
        try app.focus(password)
        #expect(!session.composer.wantsPanel && !app.panelShown)
    }

    @Test func theUserAwayEndsIt() throws {
        let (app, session) = try half()
        try leave(app)
        app.server.dropKeptDraft()
        try app.handlePushes()
        #expect(!session.composer.wantsPanel)
    }

    @Test func aFieldThatTellsNoTextKeepsNothing() throws {
        let app = try WireAutocompleteApp(offers: false)
        (app.before, app.after) = ("", nil)
        try app.type("@improve helo")
        try leave(app)
        #expect(app.host.session?.composer.wantsPanel == false)
    }

    @Test(arguments: [("", "", true), ("typed since", "", false), ("", "there by now", false)])
    func anEmptyBoxKeepsItWhileItStaysEmpty(_ before: String, _ after: String, _ comesBack: Bool) throws {
        let (app, session) = try half(before: "")
        try leave(app)
        #expect(session.composer.wantsPanel && app.commits.isEmpty)
        (app.before, app.after) = (before, after)
        try app.focus()
        #expect(app.panelShown == comesBack && session.composer.wantsPanel == comesBack && app.commits.isEmpty)
    }

    @Test(arguments: [("niha", "niha"), ("wo niha", "我niha"), ("@img niha", "@imgniha")])
    func aWordHalfTypedGoesInAsItsLettersWhereNothingIsKept(_ typed: String, _ goesIn: String) throws {
        let app = try WireAutocompleteApp(offers: false)
        let session = try #require(app.host.session)
        (app.before, app.after) = ("", nil)
        session.composer.engine = FakeEngine()
        session.composer.setInputMode(.chinese)
        try app.type(typed)
        try leave(app)
        #expect(app.commits.joined() == goesIn)
        #expect(!session.composer.isComposing && !app.panelShown)
    }

    @Test func aWordHalfTypedDoesNotGoIntoTheNextFieldOfTheSameWindow() throws {
        let app = try WireAutocompleteApp(offers: false)
        let session = try #require(app.host.session)
        (app.before, app.after) = ("", "")
        session.composer.engine = FakeEngine()
        session.composer.setInputMode(.chinese)
        try app.type("niha")
        try leave(app, toAnotherField: true)
        #expect(app.commits.isEmpty && !session.composer.isComposing && !app.panelShown)
    }

    @Test func aCommandKeptForAnEmptyFieldIsGoneOnceTheNextFieldOfTheWindowIsClicked() throws {
        let (app, session) = try half(before: "")
        try leave(app)
        app.answersReads = false
        try app.focus()
        #expect(session.draftPlace != nil)
        try leave(app, toAnotherField: true)
        app.answersReads = true
        try app.focus()
        #expect(session.draftPlace == nil && !session.composer.wantsPanel && !app.panelShown && app.commits.isEmpty)
    }

    @Test func aCommandAlreadySentIsNotKept() throws {
        let (app, session) = try half()
        try app.press(WireKey(vk: 0x0D, scan: 0x1C, text: "\r"))
        try leave(app)
        #expect(!session.composer.wantsPanel && session.draftPlace == nil)
    }

    @Test func aPrivateFieldKeepsNoDraft() throws {
        var field = GoldenWriter.notepad
        field.scopes = [WireField.privateScope]
        let (app, session) = try half(field: field)
        try leave(app)
        #expect(session.draftPlace == nil && !session.composer.wantsPanel)
    }

    @Test func whatWasTypedInAPrivateFieldIsNotKeptOnceItTurnsOrdinary() throws {
        var field = GoldenWriter.notepad
        field.scopes = [WireField.privateScope]
        let (app, session) = try half(field: field)
        try app.focus(GoldenWriter.notepad)
        #expect(!session.composer.wantsPanel)
        try leave(app)
        #expect(session.draftPlace == nil && !session.input.keepsDraft)
    }

    @Test func aFieldThatTurnsPrivateGetsNoDraftBack() throws {
        let (app, session) = try half()
        try leave(app)
        #expect(session.draftPlace != nil)
        var field = GoldenWriter.notepad
        field.scopes = [WireField.privateScope]
        try app.focus(field)
        #expect(session.draftPlace == nil && !session.composer.wantsPanel && app.commits.isEmpty)
    }

    @Test(arguments: [(31, false), (31, true), (WireField.privateScope, false)])
    func aSessionOpenedAgainAsAPrivateFieldKeepsNothing(_ scope: Int, _ whileFocused: Bool) throws {
        let (app, session) = try half()
        if !whileFocused { try leave(app) }
        var field = GoldenWriter.notepad
        field.scopes = [scope]
        try app.send(.open(sid: 1, field: field))
        if !whileFocused { try app.send(.focus(sid: 1, focus: 9, field: nil)) }
        try app.handlePushes()
        #expect(session.field.scopes == [scope] && session.field.keepsNothing)
        #expect(session.draftPlace == nil && !session.composer.wantsPanel && app.commits.isEmpty)
    }

    @Test func aPasswordFieldWithoutASessionDropsTheDraft() throws {
        let (app, session) = try half()
        try leave(app)
        #expect(session.draftPlace != nil)
        try app.send(.secureField)
        #expect(session.draftPlace == nil && !session.composer.wantsPanel && app.commits.isEmpty)
    }

    @Test(arguments: [true, false])
    func aFieldThatChangesBeforeItIsReadGetsNoDraftBack(_ isPrivate: Bool) throws {
        let (app, session) = try half()
        try leave(app)
        app.answersReads = false
        try app.focus()
        #expect(session.draftPlace != nil)
        var field = GoldenWriter.notepad
        field.scopes = [isPrivate ? WireField.privateScope : 1]
        try app.focus(field)
        #expect(session.draftPlace == nil && !session.composer.wantsPanel)
        try app.type("o")
        #expect(!app.panelShown && app.commits.isEmpty)
    }
}
