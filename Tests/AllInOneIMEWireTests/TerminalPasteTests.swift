@testable import AllInOneIMECore
@testable import AllInOneIMEWire
import Testing

struct TerminalPasteTests {
    private func terminal(pastesLines: Bool, _ texts: [String]) -> ClipboardApp {
        let app = ClipboardApp(texts)
        (app.host.runsText, app.host.linesArePasted) = (true, pastesLines)
        return app
    }

    @Test func severalLinesGoInAsOnePaste() {
        let app = terminal(pastesLines: true, ["first"])
        #expect(app.session.put("echo a\r\necho b\u{1B}\n") == [])
        #expect(app.host.linesPasted == ["echo a\necho b"])
        #expect(app.session.put("echo a\n") == [.commit(text: "echo a")])
        #expect(app.session.put("a\nb", afterKey: true) == [.commit(text: "a b", afterKey: true)])
        #expect(app.host.linesPasted.count == 1)
    }

    @Test func aTerminalThatRunsEachLineGetsOne() {
        let app = terminal(pastesLines: false, ["first"])
        #expect(app.session.put("echo a\necho b") == [.commit(text: "echo a echo b")])
        #expect(app.host.linesPasted.isEmpty)
    }

    @Test func outsideATerminalTheTextIsAsItIs() {
        let app = terminal(pastesLines: true, ["first"])
        app.host.runsText = false
        #expect(app.session.put("a\nb") == [.commit(text: "a\nb")])
    }
}
