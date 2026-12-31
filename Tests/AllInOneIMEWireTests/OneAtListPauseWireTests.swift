import AllInOneIMECore
@testable import AllInOneIMEWire
import Foundation
import Testing

private final class DrawingHost: WireHost, @unchecked Sendable {
    let clock = ManualClock(now: 1000)
    private(set) var drawnFolded: [Bool] = []

    func perform(_ effect: Composer.Effect, in session: ComposerSession) {}
    func panel(shown: Bool, in session: ComposerSession) { if shown { drawnFolded.append(session.composer.oneAtFolded) } }
    func later(_ seconds: TimeInterval, _ work: @escaping @Sendable () -> Void) { clock.after(seconds, work) }
}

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

    @Test func theListIsDrawnAgainAsItOpens() throws {
        let host = DrawingHost()
        let session = ClipboardApp.session(host, process: "notepad.exe")
        _ = session.focus(serial: 1, field: nil)
        for (time, character) in zip(1000..., "@im") {
            _ = session.keyDown(KeyFrame(sid: 1, t: UInt64(time), key: try WireAutocompleteApp.key(character), ctx: nil))
        }
        #expect(host.drawnFolded.last == true, "\(host.drawnFolded)")
        host.clock.advance(to: host.clock.now + 0.6)
        #expect(host.drawnFolded.last == false, "\(host.drawnFolded)")
    }
}
