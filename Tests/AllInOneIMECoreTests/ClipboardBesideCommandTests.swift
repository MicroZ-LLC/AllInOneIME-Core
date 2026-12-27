import Foundation
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

@Suite(.serialized)
struct ClipboardBesideCommandTests {
    func host(_ history: [String] = ["gamma", "beta"]) -> FakeHost {
        var config = Config.default
        config.uiLanguage = "en"
        config.setOrder([Language.chinese, .english])
        let engine = FakeEngine()
        var services = SessionServices(loadSettings: { [config] in config })
        services.levelOne = { .engine(engine) }
        services.programInstalled = { _ in true }
        let host = FakeHost(services: services)
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        host.clipboardNow = now
        host.clipboardHistory = history.map { ClipboardHistoryItem(text: $0, copiedAt: now - 300) }
        host.clipboard = history.first.map(ClipboardContent.text) ?? .none
        host.keepClipboardHistory()
        host.focus()
        return host
    }

    func typeCommand(_ host: FakeHost) {
        host.press(FakeHost.at)
        host.type("i")
        host.press(FakeHost.tab)
    }

    func inEnglish(_ body: () throws -> Void) async rethrows { try await withInterfaceLanguage("en", body) }

    @Test func theCommandAndItsTextStayWhileTheListShows() async throws {
        try await inEnglish {
            let host = host()
            typeCommand(host)
            let before = try #require(host.panel)
            host.press(FakeHost.controlV)
            let list = try #require(host.panel)
            #expect(list.rows.map(\.text) == ["gamma", "beta"] && list.highlighted == 0)
            let command = try #require(list.commandPanel)
            #expect(command.input == before.input && command.input != nil, "\(String(describing: command.input))")
            #expect(command.rows == before.rows)
            #expect(command.highlighted == nil && command.footerHints.hints.isEmpty, "Return and the arrows are the list's")
            host.press(FakeHost.down)
            #expect(host.panel?.highlighted == 1 && host.panel?.commandPanel == command, "choosing a row leaves the command as it is")
        }
    }

    @Test func whatTheActionKeyWouldDoIsNotSaidWhileTheListHasTheKeys() async throws {
        try await inEnglish {
            let host = host()
            typeCommand(host)
            host.press(FakeHost.controlV)
            host.press(FakeHost.enter)
            let before = try #require(host.panel)
            guard case .hint = before.status else {
                Issue.record("\(before.status)")
                return
            }
            host.press(FakeHost.controlV)
            let command = try #require(host.panel?.commandPanel)
            #expect(command.status == .none && command.input == before.input, "\(command.status)")
            host.press(FakeHost.escape)
            #expect(host.panel == before)
        }
    }

    @Test func aPanelWithoutKeyHintsDoesNotSayDownInItsDetailEither() {
        #expect(PanelModel(rows: [], footer: "⏎ do it", detail: "↓ more").withoutKeyHints.detail == nil)
        #expect(PanelModel(rows: [], footer: "⏎ do it", detail: "page 2").withoutKeyHints.detail == "page 2")
    }

    @Test func escapeClosesTheListAloneAndTheCommandHasTheKeysAgain() async throws {
        try await inEnglish {
            let host = host()
            typeCommand(host)
            let before = try #require(host.panel)
            host.press(FakeHost.controlV)
            host.press(FakeHost.escape)
            #expect(host.panel == before && host.composer.draft == "@improve ")
        }
    }

    @Test func aRowPutInClosesTheList() async throws {
        try await inEnglish {
            let host = host()
            typeCommand(host)
            host.press(FakeHost.controlV)
            host.press(FakeHost.enter)
            #expect(host.composer.draft == "@improve gamma")
            let panel = try #require(host.panel)
            #expect(panel.commandPanel == nil && panel.input?.text.contains("gamma") == true)
        }
    }

    @Test func typingOnClosesTheListAndGoesIntoTheCommand() async throws {
        try await inEnglish {
            let host = host()
            typeCommand(host)
            host.press(FakeHost.controlV)
            host.type("x")
            let panel = try #require(host.panel)
            #expect(panel.commandPanel == nil && panel.input?.text.contains("x") == true)
        }
    }

    @Test func outsideACommandTheListStandsAlone() async throws {
        try await inEnglish {
            let host = host()
            host.press(FakeHost.controlV)
            let list = try #require(host.panel)
            #expect(list.rows.count == 2 && list.commandPanel == nil)
        }
    }

    @Test func besideACommandALongRowIsShorterAndPreviewed() async throws {
        try await inEnglish {
            let long = String(repeating: "a", count: 50)
            let alone = host([long]), beside = host([long])
            alone.press(FakeHost.controlV)
            typeCommand(beside)
            beside.press(FakeHost.controlV)
            #expect(alone.panel?.rows.first?.text == long && alone.panel?.rows.first?.previewsOriginal == false)
            let row = try #require(beside.panel?.rows.first)
            #expect(row.text == String(repeating: "a", count: 28) + "…" && row.fullText == long && row.previewsOriginal)
        }
    }
}
