import Foundation
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

@Suite(.serialized)
struct ClipboardHistoryRefreshTests {
    static let now = Date(timeIntervalSince1970: 1_800_000_000)
    static let shot = ClipboardHistoryImage(id: "def456", width: 800, height: 600, bytes: 1_048_576, thumbnail: "/tmp/def456-thumb.png")

    func host(_ texts: [String]) -> FakeHost {
        var config = Config.default
        config.uiLanguage = "en"
        config.setOrder([Language.chinese, .english])
        var services = SessionServices(loadSettings: { [config] in config })
        services.levelOne = { .engine(FakeEngine()) }
        let host = FakeHost(services: services)
        host.clipboardNow = Self.now
        host.clipboardHistory = texts.enumerated().map { ClipboardHistoryItem(text: $1, copiedAt: Self.now - Double(60 * ($0 + 1))) }
        host.clipboardImages = [Self.shot.id: Data([0x89, 0x50, 0x4E, 0x47])]
        host.clipboard = .text(texts[0])
        host.keepClipboardHistory()
        host.focus()
        return host
    }

    @Test func anImageKeptAfterThePanelOpenedIsPastedByReturn() async {
        await withInterfaceLanguage("en") {
            let host = host(["newest text", "older text"])
            host.press(FakeHost.controlV)
            #expect(host.panel?.rows.map(\.text) == ["newest text", "older text"], "\(host.panel?.rows.map(\.text) ?? [])")
            host.clipboardHistory.insert(ClipboardHistoryItem(image: Self.shot, copiedAt: Self.now - 90), at: 1)
            host.send(.clipboardHistoryChanged)
            let rows = host.panel?.rows ?? []
            #expect(rows.map(\.text) == ["newest text", "Image 800 × 600", "older text"], "\(rows.map(\.text))")
            #expect(rows.count == 3 && !rows[1].comment.contains("clipboard"), "\(rows.map(\.comment))")
            host.press(FakeHost.down)
            host.press(FakeHost.enter)
            #expect(host.imagesPasted == [Self.shot.id])
        }
    }

    @Test func withoutThePasteKeyTheImageKeptLaterSaysItGoesOnTheClipboard() async {
        await withInterfaceLanguage("en") {
            let host = host(["newest text", "older text"])
            host.passesPasteKey = false
            host.press(FakeHost.controlV)
            host.clipboardHistory.insert(ClipboardHistoryItem(image: Self.shot, copiedAt: Self.now - 90), at: 1)
            host.send(.clipboardHistoryChanged)
            let rows = host.panel?.rows ?? []
            #expect(rows.count == 3 && rows[1].comment.hasSuffix("⏎ puts it on the clipboard"), "\(rows.map(\.comment))")
        }
    }

    @Test func theRowsBeforeStopTheirFilterWork() async {
        await withInterfaceLanguage("en") {
            let long = (0..<40).map { "copy \($0) " + String(repeating: "x", count: 1000) }
            let host = host(long)
            host.press(FakeHost.controlV)
            let before = host.session.clipboard.index
            #expect(before != nil, "a history this long is filtered off the session's thread")
            host.clipboardHistory.insert(ClipboardHistoryItem(image: Self.shot, copiedAt: Self.now - 30), at: 0)
            host.send(.clipboardHistoryChanged)
            #expect(host.session.clipboard.index !== before && host.session.clipboard.index != nil)
            #expect(before?.stopped == true, "the rows before still have their keys worked out")
        }
    }
}
