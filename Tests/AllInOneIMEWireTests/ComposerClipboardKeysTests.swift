import AllInOneIMECore
@testable import AllInOneIMEWire
import Foundation
import Testing

struct ComposerClipboardKeysTests {
    static let marked = "**bold** text"
    static let long = String(repeating: "long text ", count: 1_000)

    func rows(_ app: ClipboardApp) -> [String] { app.session.clipboardPanel()?.rows.prefix(2).map(\.text) ?? [] }

    func ran(_ app: ClipboardApp) -> Bool { app.host.effects.contains { ComposerSession.kind(of: $0).hasPrefix("start") } }

    func openHoldingControl(_ app: ClipboardApp, clipboard: String = marked) {
        app.control(down: true)
        #expect(app.open(clipboard: clipboard))
        app.control(down: false)
    }

    @Test(arguments: [0, 1, 2, 3])
    func aControlTapCleansTheListAndReturnPutsInWhatIsShown(taps: Int) {
        let app = ClipboardApp([Self.marked, "plain"])
        openHoldingControl(app)
        #expect(rows(app) == [Self.marked, "plain"], "the release of the Ctrl that opened it")
        for _ in 0..<taps { app.tapControl() }
        let clean = taps % 2 == 1
        #expect(rows(app) == [clean ? "bold text" : Self.marked, "plain"] && app.outputs == [.panel(shown: true)], "\(rows(app))")
        #expect(app.enter() && app.commits == (clean ? ["bold text"] : []), "\(app.commits)")
        #expect(app.host.pastesPressed == (clean ? 0 : 1), "the clipboard's own text is pasted only as it is there")
    }

    @Test func theControlOfASecondControlVIsNoTap() {
        let app = ClipboardApp([Self.marked, "plain"])
        app.session.composer.actionKey = .optionTap
        app.type("@improve helo")
        for _ in 1...2 {
            openHoldingControl(app)
            #expect(rows(app) == [Self.marked, "plain"], "\(rows(app))")
            app.control(down: true)
            #expect(app.controlV() && !app.session.clipboardShown)
            app.control(down: false)
        }
        #expect(!ran(app) && app.commits.isEmpty, "\(app.host.effects)")
    }

    @Test(arguments: [false, true])
    func aControlTapIsTheComposersAgainOnceTheListIsGone(byClick: Bool) {
        let app = ClipboardApp([Self.marked, "plain"])
        app.session.composer.actionKey = .optionTap
        app.type("@improve helo")
        openHoldingControl(app)
        app.tapControl()
        #expect(!ran(app) && rows(app) == ["bold text", "plain"], "the list's: \(app.host.effects)")
        if byClick { app.session.choose(row: 1) } else { app.press(WireKey(vk: 0x1B, scan: 0x01, text: "\u{1B}")) }
        #expect(!app.session.clipboardShown && !ran(app))
        app.tapControl()
        #expect(ran(app), "\(app.host.effects)")
    }

    @Test(arguments: [("hi u", ["memo 1", "h", "i", " ", "u"], ""), ("@im", ["memo 1"], "@im")] as [(String, [String], String)])
    func keysTypedWhileTheRowsAreFoundGoToTheComposerAfterTheText(typed: String, commits: [String], draft: String) async throws {
        let app = ClipboardApp([Self.long, "memo 1"])
        #expect(app.open(clipboard: Self.long))
        app.type("memo")
        #expect(app.enter())
        app.type(typed)
        #expect(app.commits.isEmpty && app.session.composer.draft.isEmpty && app.session.clipboardShown)
        app.session.clipboardReceived(try #require(await app.answers.found("memo")))
        #expect(app.commits == commits && app.session.composer.draft == draft, "\(app.outputs)")
        #expect(!app.session.clipboardShown && app.host.panelShown == !draft.isEmpty)
    }

    @Test func theClipboardsOwnTextComesBeforeTheKeysTypedAfterItToo() async throws {
        let app = ClipboardApp(["memo 1", Self.long])
        #expect(app.open(clipboard: "memo 1"))
        app.type("memo")
        #expect(app.enter())
        app.type("hi")
        app.session.clipboardReceived(try #require(await app.answers.found("memo")))
        #expect(app.commits == ["memo 1", "h", "i"] && app.host.pastesPressed == 0,
                "a paste pressed is still to reach the app when the keys go in: \(app.commits), \(app.host.pastesPressed) pressed")
    }

    @Test(arguments: [("WindowsTerminal.exe", true), ("notepad.exe", false)])
    func theRightArrowPutsTheFilterInAndIsTakenInATerminal(process: String, taken: Bool) {
        let app = ClipboardApp(process: process)
        #expect(app.open())
        app.type("ga")
        let handled = app.press(WireKey(vk: 0x27, scan: 0x4D, extended: true))
        #expect(handled == taken && app.commits == ["ga"] && !app.session.clipboardShown, "\(app.outputs)")
    }
}
