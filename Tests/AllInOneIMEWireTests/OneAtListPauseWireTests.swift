import AllInOneIMECore
@testable import AllInOneIMEWire
import Testing

struct OneAtListPauseWireTests {
    private func typed(_ text: String) throws -> (app: WireAutocompleteApp, session: ComposerSession) {
        let app = try WireAutocompleteApp(offers: false)
        try app.type(text)
        return (app, try #require(app.host.session))
    }

    @Test func theListOpensOnceTheTypingPauses() throws {
        let (app, session) = try typed("@im")
        #expect(session.composer.oneAtFolded)
        app.pass(0.4)
        #expect(session.composer.oneAtFolded)
        app.pass(0.2)
        #expect(!session.composer.oneAtFolded)
        #expect(app.panelShown)
    }

    @Test func eachKeyStartsThePauseAgain() throws {
        let (app, session) = try typed("@im")
        app.pass(0.4)
        try app.type("p")
        app.pass(0.3)
        #expect(session.composer.oneAtFolded)
        app.pass(0.3)
        #expect(!session.composer.oneAtFolded)
    }

    @Test func aCommandGivenUpOpensNothing() throws {
        let (app, session) = try typed("@im")
        try app.press(WireAutocompleteApp.escape)
        app.pass(1)
        #expect(!session.composer.wantsPanel)
        #expect(!app.panelShown)
    }

    @Test func aFieldLeftOpensNothing() throws {
        let (app, session) = try typed("@im")
        try app.send(.blur(sid: 1))
        let panels = app.panels
        app.pass(1)
        #expect(!session.composer.wantsPanel)
        #expect(app.panels == panels)
    }
}
