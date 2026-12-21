import Foundation
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

@Suite(.serialized)
struct KeptImagePasteTimeTests {
    private func shown(passes: Bool = true) throws -> FakeHost {
        let host = ClipboardHistoryImageTests().host()
        host.passesPasteKey = passes
        host.type("7")
        try #require(host.session.lastTyped.character == "7", "the digit is not remembered: \(host.session.lastTyped)")
        host.press(FakeHost.controlV)
        let rows = host.panel?.rows ?? []
        try #require(rows.count == 3 && rows[1].icon != nil, "no kept image row: \(rows.map(\.text))")
        try #require(host.session.lastTyped.character == "7", "forgotten before the paste: \(host.session.lastTyped)")
        return host
    }

    private func expectPaste(_ host: FakeHost, sourceLocation: SourceLocation = #_sourceLocation) {
        let typed = host.session.lastTyped
        let now = ProcessInfo.processInfo.systemUptime
        #expect(host.imagesPasted == [ClipboardHistoryImageTests.shot.id], sourceLocation: sourceLocation)
        #expect(typed.pasteJustSeen(now: now), "no paste time: \(typed)", sourceLocation: sourceLocation)
        #expect(typed.caretOffsetRead.pasteJustSeen(now: now), "the caret offset read saw no paste", sourceLocation: sourceLocation)
        #expect(typed.character == nil && typed.runEnd == nil, "what was typed before is still remembered: \(typed)",
                sourceLocation: sourceLocation)
    }

    private func expectNoPaste(_ host: FakeHost, sourceLocation: SourceLocation = #_sourceLocation) {
        let typed = host.session.lastTyped
        let now = ProcessInfo.processInfo.systemUptime
        #expect(typed.pastedAt == nil && !typed.pasteJustSeen(now: now), "taken for a paste: \(typed)",
                sourceLocation: sourceLocation)
        #expect(!typed.caretOffsetRead.pasteJustSeen(now: now), sourceLocation: sourceLocation)
    }

    @Test func aKeptImagePastedByReturnIsAPaste() async throws {
        try await withInterfaceLanguage("en") {
            let host = try shown()
            host.press(FakeHost.down)
            #expect(host.press(FakeHost.enter))
            expectPaste(host)
        }
    }

    @Test func aKeptImagePastedByAClickIsAPaste() async throws {
        try await withInterfaceLanguage("en") {
            let host = try shown()
            host.send(.pick(1))
            expectPaste(host)
        }
    }

    @Test func aKeptImageOnlyPutOnTheClipboardIsNoPaste() async throws {
        try await withInterfaceLanguage("en") {
            let host = try shown(passes: false)
            host.press(FakeHost.down)
            host.press(FakeHost.enter)
            #expect(host.imagesPasted == [ClipboardHistoryImageTests.shot.id])
            expectNoPaste(host)
        }
    }

    @Test func aKeptImageTakenByACommandIsNoPasteIntoTheField() async throws {
        try await withInterfaceLanguage("en") {
            let host = ClipboardHistoryImageTests().host()
            host.press(FakeHost.at)
            host.type("i")
            host.press(FakeHost.tab)
            host.press(FakeHost.controlV)
            host.press(FakeHost.down)
            host.press(FakeHost.enter)
            #expect(host.settle(timeout: 5) { host.composer.attachment != nil }, "not read as a screenshot")
            #expect(host.imagesPasted.isEmpty)
            expectNoPaste(host)
        }
    }
}
