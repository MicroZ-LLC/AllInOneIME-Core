import AllInOneIMETestSupport
import Foundation
import Testing
@testable import AllInOneIMECore

@Suite(.serialized)
struct AuditCReviewClipboardFilterTests {
    static func texts() -> [String] {
        let scalars = (0..<ClipboardHistoryItem.maxLength).compactMap { Unicode.Scalar(0x4E00 + ($0 * 7_919) % 20_000) }
        var view = String.UnicodeScalarView()
        view.append(contentsOf: scalars)
        let long = String(view)
        var texts = (0..<99).map { String(long.dropFirst($0) + long.prefix($0)) }
        texts.insert("memo 1", at: 2)
        return texts
    }

    static func host(_ texts: [String]) -> FakeHost {
        var config = Config.default
        config.clipboardHistoryLimit = 100
        let composer = Composer()
        composer.setInputMode(.english)
        let host = FakeHost(services: SessionServices(loadSettings: { [config] in config }), composer: composer)
        host.clipboardNow = Date(timeIntervalSince1970: 1_000_000)
        host.clipboardHistory = texts.enumerated().map { index, text in
            ClipboardHistoryItem(text: text, copiedAt: host.clipboardNow.addingTimeInterval(-Double(index + 1) * 60))
        }
        host.clipboard = .text(texts[0])
        host.keepClipboardHistory()
        host.focus()
        _ = host.press(FakeHost.controlV)
        return host
    }

    @Test func aWaitThatRanOutNeverLeavesThePanelOnNoMatch() async throws {
        let texts = Self.texts()
        let rows = texts.map { ClipboardHistoryField.Row.text($0, copiedAt: nil) }
        let started = Date()
        let found = await ClipboardFilter.Index(rows, language: "en").rows("memo 1")
        let takes = Date().timeIntervalSince(started)
        #expect(found == [2])
        try #require(takes > ClipboardFilter.Index.waitLimit + 0.25,
                     "this machine finds the rows in \(takes) s, before ↓'s wait (\(ClipboardFilter.Index.waitLimit) s) runs out")

        let h = Self.host(texts)
        try #require(h.session.clipboard.index != nil, "the history is filtered at once: not a longer one")
        h.type("memo 1")
        _ = h.press(FakeHost.enter)
        let asked = Date()
        _ = h.press(FakeHost.down)
        let waited = Date().timeIntervalSince(asked)
        let rowsThen = h.panel?.rows.map(\.text)

        let recovered = h.settle(timeout: 2 * takes + 1) {
            h.panel.map { $0.rows.map(\.text) == ["memo 1"] } ?? (h.document == "memo 1")
        }
        #expect(recovered, """
            the panel left on \(h.panel.map { $0.rows.isEmpty ? "no match" : "\($0.rows.count) rows" } ?? "nothing") for \
            "\(h.panel?.input?.text ?? "")" once its rows could be found (in \(String(format: "%.2f", takes)) s; ↓ waited \
            \(String(format: "%.2f", waited)) s, the panel's rows then: \(rowsThen.map { "\($0.count)" } ?? "no panel"); \
            the field: "\(h.document.prefix(20))")
            """)
    }
}
