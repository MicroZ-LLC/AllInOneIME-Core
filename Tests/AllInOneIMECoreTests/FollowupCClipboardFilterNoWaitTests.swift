import AllInOneIMETestSupport
import Foundation
import Testing
@testable import AllInOneIMECore

@Suite(.serialized)
struct FollowupCClipboardFilterNoWaitTests {
    enum Key: String, CaseIterable, Sendable {
        case down, enter, backspace

        var event: KeyEvent {
            switch self {
            case .down: FakeHost.down
            case .enter: FakeHost.enter
            case .backspace: KeyEvent(keyCode: VirtualKey.delete, characters: "\u{7F}")
            }
        }

        var typed: String { self == .backspace ? "memo 1x" : "memo 1" }
    }

    static let noWait: TimeInterval = 0.2
    static let tries = 3

    @Test(arguments: Key.allCases)
    func aKeyAfterEnterNeverWaitsForTheRows(_ key: Key) async throws {
        let texts = AuditCReviewClipboardFilterTests.texts()
        let rows = texts.map { ClipboardHistoryField.Row.text($0, copiedAt: nil) }
        _ = await ClipboardFilter.Index(rows, language: "en").rows("memo 1")
        let started = Date()
        let found = await ClipboardFilter.Index(rows, language: "en").rows("memo 1")
        let takes = Date().timeIntervalSince(started)
        #expect(found == [2])

        var answered: FakeHost?, pressed: FakeHost?
        var tried: [String] = []
        for _ in 0..<Self.tries where answered == nil {
            let h = AuditCReviewClipboardFilterTests.host(texts)
            let opened = Date()
            try #require(h.session.clipboard.index != nil, "the history is filtered at once: not a longer one")
            h.type(key.typed)
            _ = h.press(FakeHost.enter)
            let typedIn = Date().timeIntervalSince(opened)
            guard takes - typedIn > Self.noWait + 0.1 else {
                tried.append("the rows (found in \(takes) s) are about in by the key (typed in \(typedIn) s): nothing to wait for")
                continue
            }
            let asked = Date(), queued = Timing.threadRunQueueNanoseconds()
            let working = Timing.cpuSeconds { _ = h.press(key.event) }.seconds
            let took = Date().timeIntervalSince(asked)
                - Double(Timing.threadRunQueueNanoseconds().flatMap { now in queued.map { now - $0 } } ?? 0) / 1e9
            pressed = h
            if took - working < Self.noWait {
                answered = h
            } else {
                tried.append("""
                    \(key) after ⏎ waited \(String(format: "%.2f", took - working)) s on the session's thread for the rows \
                    "\(key.typed)" keeps (the key took \(String(format: "%.2f", took)) s, \(String(format: "%.2f", working)) s \
                    of it working; the rows take \(String(format: "%.2f", takes)) s to find)
                    """)
            }
        }
        #expect(answered != nil, "a key must never wait for the search; at \(Self.tries) tries: \(tried.joined(separator: "; "))")
        let h = try #require(answered ?? pressed, "no try had the rows on their way at the key: \(tried.joined(separator: "; "))")

        let shown = h.settle(timeout: max(2 * takes + 2, 60)) {
            h.panel.map { $0.rows.map(\.text) == ["memo 1"] } ?? (h.document == "memo 1")
        }
        #expect(shown, """
            once its rows could be found, the panel shows \
            \(h.panel.map { $0.rows.isEmpty ? "no match" : "\($0.rows.count) rows" } ?? "nothing") for \
            "\(h.panel?.input?.text ?? "")"; the field: "\(h.document.prefix(20))"
            """)
    }
}
