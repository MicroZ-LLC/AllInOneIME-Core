@testable import AllInOneIMECore
@testable import AllInOneIMEWire
import AllInOneIMETestSupport
import Foundation
import Testing

@Suite(.serialized)
struct AgentResultWireTests {
    static let result = AgentResult(title: "Reply to Ann", text: "See you at 3pm.\nBring the report.")

    private func field(_ wire: WireField = GoldenWriter.notepad) throws -> (WireAutocompleteApp, ComposerSession) {
        let app = try WireAutocompleteApp(offers: false, field: wire), session = try #require(app.host.session)
        let (clock, store) = (app.host.clock, app.host.store)
        session.makeAutocomplete = { _ in
            AutocompleteLine(store: store, converter: ScriptedCloud.converter(nil, .default), loadSettings: { .default }, uptime: { clock.now },
                             deliver: { [weak session] in session?.autocompleteReceived($0) })
        }
        try app.send(.blur(sid: 1))
        try app.focus()
        return (app, session)
    }

    private func show(_ app: WireAutocompleteApp, _ session: ComposerSession) throws -> Bool {
        let shown = Locked(initialState: false)
        session.showAgentResult(Self.result) { was in shown.withLock { $0 = was } }
        try app.handlePushes()
        return shown.withLock { $0 }
    }

    @Test func returnPutsItInAtTheCaret() throws {
        let (app, session) = try field()
        #expect(try show(app, session) && app.panelShown)
        #expect(session.rowsPanel()?.rows.map(\.text) == [Self.result.text] && session.rowsPanel()?.detail == "Reply to Ann")
        #expect(try app.press(SuggestionRowsWireTests.down) && app.panelShown)
        #expect(try app.press(SuggestionRowsWireTests.enter))
        #expect(app.before == Self.result.text && !app.panelShown && session.rowsPanel() == nil)
        #expect(try !app.press(WireAutocompleteApp.tab))
    }

    @Test func escapeLeavesItAndALetterTypesOn() throws {
        let (app, session) = try field()
        #expect(try show(app, session) && app.press(WireAutocompleteApp.escape) && !app.panelShown && app.before.isEmpty)
        #expect(try show(app, session))
        try app.type("ok")
        #expect(app.before == "ok" && !app.panelShown && !session.agentResultShown)
    }

    @Test func aClickPutsItInAndLeavingTheFieldHidesIt() throws {
        let (app, session) = try field()
        #expect(try show(app, session))
        session.choose(row: 0)
        try app.handlePushes()
        #expect(app.before == Self.result.text && !app.panelShown)
        #expect(try show(app, session))
        try app.send(.blur(sid: 1))
        #expect(!session.agentResultShown)
    }

    @Test func nothingShowsWhileSomethingIsHalfTypedNorInAPasswordField() throws {
        let (app, session) = try field()
        try app.type("@")
        #expect(try app.panelShown && !show(app, session))
        var secret = GoldenWriter.notepad
        secret.secure = true
        let (other, its) = try field(secret)
        #expect(try !show(other, its) && !other.panelShown)
    }

    @Test func aResultGoesIntoTheBoxOnlyWhileNothingIsHalfTyped() throws {
        let (app, session) = try field(), put = Locked(initialState: [Bool]())
        session.putIn("Done: see the draft") { did in put.withLock { $0.append(did) } }
        try app.handlePushes()
        #expect(app.before == "Done: see the draft")
        let (other, its) = try field()
        try other.type("@")
        its.putIn("once more") { did in put.withLock { $0.append(did) } }
        try other.handlePushes()
        #expect(other.before.isEmpty && put.withLock { $0 } == [true, false], "\(other.before)")
    }

    @Test(arguments: [true, false])
    func aResultIsInOnceTheFieldTookIt(_ takes: Bool) throws {
        let field = TypeOutWireTests.Field(), put = Locked(initialState: [Bool]()), (engine, app) = (field.base.engine, field.base)
        field.session.putIn("Done") { did in put.withLock { $0.append(did) } }
        engine.runUntilIdle()
        let push = try #require(engine.takePushes(for: app.connection).last)
        #expect(put.withLock { $0 }.isEmpty)
        let id = try WireJSON.decode(EngineFrame.self, from: push).id
        _ = app.send(.applied(re: id, ok: takes, reason: takes ? nil : "denied", ctx: nil))
        #expect(put.withLock { $0 } == [takes])
    }

    @Test func aResultOnItsWayAsTheAppEndsIsNotIn() throws {
        let field = TypeOutWireTests.Field(), put = Locked(initialState: [Bool]())
        field.session.putIn("Done") { did in put.withLock { $0.append(did) } }
        field.base.engine.runUntilIdle()
        #expect(put.withLock { $0 }.isEmpty)
        _ = field.base.send(.close(sid: 1))
        #expect(put.withLock { $0 } == [false])
    }

    @Test(arguments: [WireField.privateScope, 31])
    func aResultShownGoesAwayWhenTheFieldTurnsPrivate(_ scope: Int) throws {
        let (app, session) = try field()
        #expect(try show(app, session) && app.panelShown)
        var hidden = GoldenWriter.notepad
        (hidden.scopes, hidden.secure) = ([scope], scope != WireField.privateScope)
        try app.send(.focus(sid: 1, focus: session.focusSerial, field: hidden))
        try app.handlePushes()
        #expect(!session.agentResultShown && !app.panelShown && app.before.isEmpty)
    }

    @Test func aResultWaitsWhileAnotherIsTypedOut() throws {
        let field = TypeOutWireTests.Field(), put = Locked(initialState: [Bool]())
        func putsIn() {
            field.session.putIn("Done") { did in put.withLock { $0.append(did) } }
            field.base.engine.runUntilIdle()
        }
        field.typeOut("Hello there")
        field.run { $0.text == "Hel" }
        putsIn()
        #expect(put.withLock { $0 } == [false])
        field.run()
        #expect(field.text == "Hello there")
        putsIn()
        field.run(1) { _ in false }
        #expect(field.text == "Hello thereDone" && put.withLock { $0 } == [false, true])
    }

    @Test func anAnswerWithABadContextStillSettlesWhatWasPutIn() throws {
        let field = TypeOutWireTests.Field(), put = Locked(initialState: [Bool]()), (engine, app) = (field.base.engine, field.base)
        field.session.putIn("Done") { did in put.withLock { $0.append(did) } }
        engine.runUntilIdle()
        let push = try #require(engine.takePushes(for: app.connection).last), id = try WireJSON.decode(EngineFrame.self, from: push).id
        let answers = app.send(.applied(re: id, ok: true, reason: nil, ctx: WireContext(sel: [1], before: "Done")))
        guard case .error(re: _, code: .badMessage, message: _, versions: _) = answers.first else { return #expect(Bool(false), "\(answers)") }
        #expect(put.withLock { $0 } == [true] && field.session.context?.before != "Done")
    }

    @Test func aPrivateFieldOrATerminalGetsNoResult() throws {
        var hidden = GoldenWriter.notepad, terminal = GoldenWriter.notepad
        hidden.scopes = [WireField.privateScope]
        (terminal.app, terminal.process) = ("win:windowsterminal.exe", "windowsterminal.exe")
        for place in [hidden, terminal] {
            let (app, session) = try field(place), put = Locked(initialState: [Bool]())
            session.putIn("Done") { did in put.withLock { $0.append(did) } }
            try app.handlePushes()
            #expect(app.before.isEmpty && put.withLock { $0 } == [false], "\(place.app)")
            #expect(try !show(app, session))
        }
    }
}
