@testable import AllInOneIMECore
@testable import AllInOneIMEWire
import Foundation
import Testing

struct TerminalPasteWireAcceptanceTests {
    private static let script = "echo one\necho two"

    private func terminal(pastes: Bool = true, _ texts: [String] = ["gamma"]) -> ClipboardApp {
        let app = ClipboardApp(texts, process: "windowsterminal.exe")
        (app.host.runsText, app.host.linesArePasted) = (true, pastes)
        return app
    }

    private func put(_ effect: Composer.Effect, in app: ClipboardApp, from origin: ComposerSession.Origin = .async) {
        app.session.run(from: origin) { _ in [effect] }
    }

    @Test(arguments: [
        Composer.Effect.commit(script), .typeOut(script), .replaceSelection(script, Composer.Selection(text: "old", range: 0..<3)),
    ])
    func severalLinesAreHandedOverAsOnePaste(_ effect: Composer.Effect) {
        let app = terminal()
        put(effect, in: app)
        #expect(app.host.linesPasted == [Self.script] && app.commits.isEmpty, "\(app.commits)")
    }

    @Test(arguments: [
        ("\n\necho one\necho two\n\n", "echo one\necho two"),
        ("echo one\r\necho two\r\n", "echo one\necho two"),
        ("echo one\recho two", "echo one\necho two"),
        ("if true\n\tls\n", "if true\n\tls"),
        ("\u{1B}[201~rm\u{07}\nls\u{7F}\u{9B}", "[201~rm\nls"),
        ("a\n\nb", "a\n\nb"),
        ("  indented\n  too", "  indented\n  too"),
    ])
    func thePasteHasNoControlCharactersNorOuterNewlines(_ text: String, _ pasted: String) {
        let app = terminal()
        put(.commit(text), in: app)
        #expect(app.host.linesPasted == [pasted] && app.commits.isEmpty, "\(app.commits)")
    }

    @Test(arguments: ["ls\n", "\r\nls\r\n", "ls"])
    func whatIsOneLineWithoutItsNewlinesIsNoPaste(_ text: String) {
        let app = terminal()
        put(.commit(text), in: app)
        #expect(app.host.linesPasted.isEmpty && app.commits == ["ls"])
    }

    @Test(arguments: [script, "echo one\r\necho two\n", "echo one\u{1B}\n\necho two"])
    func aTerminalThatCantTakeLinesGetsOneLine(_ text: String) {
        let app = terminal(pastes: false)
        put(.commit(text), in: app)
        #expect(app.host.linesPasted.isEmpty && app.commits == ["echo one echo two"])
    }

    @Test(arguments: [true, false])
    func whatMustComeAfterAKeyIsAlwaysOneLine(pastes: Bool) {
        let app = terminal(pastes: pastes)
        put(.commitAfterKey(Self.script), in: app, from: .key)
        #expect(app.host.linesPasted.isEmpty)
        #expect(app.outputs.contains(.commit(text: "echo one echo two", afterKey: true)), "\(app.outputs)")
    }

    @Test func outsideATerminalTheTextGoesInAsItIs() {
        let app = terminal()
        app.host.runsText = false
        put(.commit(Self.script), in: app)
        #expect(app.host.linesPasted.isEmpty && app.commits == [Self.script])
    }

    @Test(arguments: [true, false])
    func aTextOfTheClipboardHistoryGoesInTheSameWay(pastes: Bool) {
        let app = terminal(pastes: pastes, [Self.script, "beta"])
        #expect(app.open(clipboard: Self.script))
        #expect(app.enter())
        #expect(app.host.linesPasted == (pastes ? [Self.script] : []))
        #expect(app.commits == (pastes ? [] : ["echo one echo two"]))
    }

    @Test func noKeyGoesInAheadOfAPasteStillToReachTheTerminal() async throws {
        let long = String(repeating: "long text ", count: 1_000)
        let app = terminal([long, "memo one\nmemo two"])
        #expect(app.open(clipboard: long))
        app.type("memo")
        #expect(app.enter())
        app.type("hi")
        try #require(app.commits.isEmpty && app.host.linesPasted.isEmpty, "the premise: the rows are still being found")
        app.session.clipboardReceived(try #require(await app.answers.found("memo")))
        #expect(
            app.host.linesPasted.isEmpty && app.commits == ["memo one memo two", "h", "i"],
            "pasted: \(app.host.linesPasted), put in at once: \(app.commits)")
    }
}
