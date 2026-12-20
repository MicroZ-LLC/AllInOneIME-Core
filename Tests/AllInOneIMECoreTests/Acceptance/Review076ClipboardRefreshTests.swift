import Foundation
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

@Suite("0.7.6 review: clipboard history shown anew", .serialized)
struct Review076ClipboardRefreshTests {
    static let now = Date(timeIntervalSince1970: 1_800_000_000)

    func host(_ texts: [String]) -> FakeHost {
        var config = Config.default
        config.uiLanguage = "en"
        config.setOrder([Language.chinese, .english])
        var services = SessionServices(loadSettings: { [config] in config })
        services.levelOne = { .engine(FakeEngine()) }
        let host = FakeHost(services: services)
        host.clipboardNow = Self.now
        host.clipboardHistory = texts.enumerated().map { ClipboardHistoryItem(text: $1, copiedAt: Self.now - Double(60 * ($0 + 1))) }
        host.clipboard = .text(texts[0])
        host.keepClipboardHistory()
        host.focus()
        return host
    }

    @Test func aClickOnTheFirstRowShownAfterARefreshPutsThatRowIn() async {
        await withInterfaceLanguage("en") {
            let texts = (1...8).map { "copy \($0)" }
            let host = host(texts)
            host.press(FakeHost.controlV)
            #expect(host.panel?.rows.map(\.text) == Array(texts.prefix(ListPage.size)), "\(host.panel?.rows.map(\.text) ?? [])")
            for _ in 1..<ListPage.size { host.press(FakeHost.down) }
            host.clipboardHistory.insert(ClipboardHistoryItem(text: "kept later", copiedAt: Self.now - 1), at: 0)
            host.clipboard = .text("kept later")
            host.send(.clipboardHistoryChanged)
            let shown = host.panel?.rows.map(\.text) ?? []
            guard shown.count == ListPage.size, shown.first != "kept later" else {
                Issue.record("the page shown after the refresh isn't the one the finding is about: \(shown)")
                return
            }
            #expect(shown.contains(texts[ListPage.size - 1]), "the chosen row is no longer shown: \(shown)")
            host.send(.pick(0))
            #expect(host.document == shown[0],
                    "a click on the first row shown (\"\(shown[0])\") put in \"\(host.document)\"")
        }
    }

    @Test func returnAfterARefreshPutsTheChosenRowIn() async {
        await withInterfaceLanguage("en") {
            let texts = (1...8).map { "copy \($0)" }
            let host = host(texts)
            host.press(FakeHost.controlV)
            for _ in 1..<ListPage.size { host.press(FakeHost.down) }
            host.clipboardHistory.insert(ClipboardHistoryItem(text: "kept later", copiedAt: Self.now - 1), at: 0)
            host.clipboard = .text("kept later")
            host.send(.clipboardHistoryChanged)
            host.press(FakeHost.enter)
            #expect(host.document == texts[ListPage.size - 1], "⏎ put in \"\(host.document)\"")
        }
    }
}
