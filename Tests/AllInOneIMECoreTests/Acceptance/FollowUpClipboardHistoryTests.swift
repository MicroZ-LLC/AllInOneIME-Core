import Foundation
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

@Suite(.serialized, MacTerms())
struct FollowUpClipboardHistoryTests {
    private final class CannedModel: AppleModelBackend, @unchecked Sendable {
        let availability = AppleModelAvailability.available
        let contextSize = 4096
        let supportedLanguages: Set<String> = ["en", "zh"]

        func respond(to request: AppleModelRequest) -> AsyncThrowingStream<AppleModelSnapshot, Error> {
            AsyncThrowingStream { continuation in
                continuation.yield(AppleModelSnapshot(text: "OK"))
                continuation.finish()
            }
        }
    }

    private func host(items: [String] = ["older"], clipboard: ClipboardContent = .text("just copied"),
                      state: ClipboardHistoryState = .recording, historyOn: Bool = true,
                      withHistory: Bool = true) -> FakeHost {
        var config = Config.default
        config.uiLanguage = "en"
        config.provider = .apple
        config.clipboardHistory = historyOn
        let fixed = config
        let services = SessionServices(converter: Converter(loadConfig: { fixed }, loadJargon: { _ in [] }, appleModel: CannedModel()),
                                       loadSettings: { fixed })
        let composer = Composer()
        composer.setInputMode(.english)
        composer.remembersQuestions = false
        let host = FakeHost(services: services, composer: composer)
        host.clipboard = clipboard
        host.clipboardHistoryState = state
        host.clipboardNow = Date(timeIntervalSince1970: 1_000_000)
        host.clipboardHistory = items.enumerated().map { index, text in
            ClipboardHistoryItem(text: text, copiedAt: host.clipboardNow.addingTimeInterval(-Double(index + 1) * 60))
        }
        if withHistory { host.keepClipboardHistory() }
        host.focus()
        return host
    }

    private func conversation(_ h: FakeHost, command: String = "question", text: String = "what is rust",
                              typed: String = "who ") throws {
        h.type("@\(command) ")
        h.type(text)
        h.press(FakeHost.enter)
        try #require(h.settle { h.composer.canRefine && h.composer.isQuestionChat },
                     "no conversation: \(h.composer.phase) \(h.composer.draft)")
        h.type(typed)
        try #require(h.composer.refineText == typed && h.composer.typesRefine, "line: \(h.composer.refineText)")
    }

    private func commits(_ outputs: ArraySlice<SessionOutput>) -> [String] {
        outputs.compactMap { if case let .commit(text) = $0 { text } else { nil } }
    }

    private func passedPasteKey(_ h: FakeHost) -> Bool {
        h.platformActions.contains { if case .passPasteKey = $0 { true } else { false } }
    }

    @Test func roundOneQuestionLineOpensTheHistory() async throws {
        try await withInterfaceLanguage("en") {
            let h = host()
            h.type("@question ")
            h.type("what ")
            let draft = h.composer.draft
            #expect(h.press(FakeHost.controlV))
            #expect(h.session.clipboardShown)
            #expect(h.panel?.rows.map(\.text) == ["just copied", "older"])
            #expect(h.composer.draft == draft && h.document.isEmpty)
            h.press(FakeHost.down)
            h.press(FakeHost.enter)
            #expect(!h.session.clipboardShown)
            #expect(h.composer.draft == draft + "older" && h.document.isEmpty)
        }
    }

    @Test func followUpLineOpensTheSameHistory() async throws {
        try await withInterfaceLanguage("en") {
            let first = host()
            first.type("@question ")
            first.type("what ")
            first.press(FakeHost.controlV)
            try #require(first.session.clipboardShown)
            let roundOne = try #require(first.panel)

            let h = host()
            try conversation(h)
            let rounds = h.composer.chatRounds
            let before = h.outputs.count
            #expect(h.press(FakeHost.controlV))
            #expect(h.session.clipboardShown, "⌃V on the follow-up line opened no history")
            #expect(h.panel?.rows.map(\.text) == ["just copied", "older"])
            #expect(h.panel?.rows.map(\.text) == roundOne.rows.map(\.text))
            #expect(h.panel?.footer == roundOne.footer)
            #expect(h.panel?.detail == roundOne.detail)
            #expect(h.composer.refineText == "who ", "pasted at once: \(h.composer.refineText)")
            #expect(h.document.isEmpty && commits(h.outputs[before...]).isEmpty && !passedPasteKey(h))
            #expect(h.composer.isQuestionChat && h.composer.canRefine && h.composer.chatRounds == rounds)
        }
    }

    @Test(arguments: [false, true])
    func pickingARowPutsItOnTheFollowUpLine(click: Bool) async throws {
        try await withInterfaceLanguage("en") {
            let h = host()
            try conversation(h)
            let rounds = h.composer.chatRounds
            let before = h.outputs.count
            h.press(FakeHost.controlV)
            try #require(h.session.clipboardShown, "⌃V on the follow-up line opened no history")
            if click {
                h.send(.pick(1))
            } else {
                h.press(FakeHost.down)
                #expect(h.panel?.highlighted == 1)
                h.press(FakeHost.enter)
            }
            #expect(!h.session.clipboardShown)
            #expect(h.composer.refineText == "who older")
            #expect(h.panel?.input?.text == "who older")
            #expect(h.document.isEmpty && commits(h.outputs[before...]).isEmpty && !passedPasteKey(h))
            #expect(h.composer.isQuestionChat && h.composer.canRefine && h.composer.chatRounds == rounds)
            #expect(h.panel?.transcript == true)
            h.type("?")
            #expect(h.composer.refineText == "who older?")
            h.press(FakeHost.enter)
            #expect(h.settle { h.composer.chatRounds.count == 2 && h.composer.canRefine })
            #expect(h.composer.chatRounds.last?.question == "who older?")
            #expect(h.document.isEmpty)
        }
    }

    @Test func multiLineRowGoesOnOneLineAsInRoundOne() async throws {
        try await withInterfaceLanguage("en") {
            let first = host(clipboard: .text("latest\ncopy"))
            first.type("@question ")
            first.press(FakeHost.controlV)
            try #require(first.session.clipboardShown)
            first.press(FakeHost.enter)
            #expect(first.composer.draft == "@question latest copy")

            let h = host(clipboard: .text("latest\ncopy"))
            try conversation(h)
            h.press(FakeHost.controlV)
            try #require(h.session.clipboardShown, "⌃V on the follow-up line opened no history")
            h.press(FakeHost.enter)
            #expect(h.composer.refineText == "who latest copy")
            #expect(h.document.isEmpty && h.composer.isQuestionChat)
        }
    }

    @Test(arguments: [false, true])
    func escapeAndRightCloseBackToTheLineUnchanged(right: Bool) async throws {
        try await withInterfaceLanguage("en") {
            let h = host()
            try conversation(h)
            let rounds = h.composer.chatRounds
            let shown = try #require(h.panel)
            h.press(FakeHost.controlV)
            try #require(h.session.clipboardShown, "⌃V on the follow-up line opened no history")
            #expect(h.press(right ? FakeHost.right : FakeHost.escape))
            #expect(!h.session.clipboardShown)
            #expect(h.composer.refineText == "who ")
            #expect(h.composer.isQuestionChat && h.composer.canRefine && h.composer.chatRounds == rounds)
            #expect(h.panel?.transcript == true && h.panel?.rows == shown.rows && h.panel?.input == shown.input)
            #expect(h.document.isEmpty)
            h.type("x")
            #expect(h.composer.refineText == "who x")
        }
    }

    @Test func whereRoundOneDoesNotOpenItRoundTwoDoesNot() async throws {
        try await withInterfaceLanguage("en") {
            let legacy = host(withHistory: false)
            let off = host(historyOn: false)
            let unavailable = host(state: .unavailable)
            for h in [legacy, off, unavailable] { try conversation(h) }
            let handled = [legacy, off, unavailable].map { $0.press(FakeHost.controlV) }
            #expect(legacy.composer.refineText == "who just copied")
            for (index, h) in [off, unavailable].enumerated() {
                #expect(!h.session.clipboardShown)
                #expect(handled[index + 1] == handled[0])
                #expect(h.composer.refineText == legacy.composer.refineText)
                #expect(h.comparablePanel == legacy.comparablePanel && h.document.isEmpty)
            }

            let secureLegacy = host(withHistory: false)
            let secure = host()
            for h in [secureLegacy, secure] {
                try conversation(h)
                h.session.services.secureInputActive = { true }
            }
            #expect(secure.press(FakeHost.controlV) == secureLegacy.press(FakeHost.controlV))
            #expect(!secure.session.clipboardShown)
            #expect(secure.composer.refineText == secureLegacy.composer.refineText)
            #expect(secure.comparablePanel == secureLegacy.comparablePanel && secure.document.isEmpty)
        }
    }

    @Test func aiCommandsFollowUpLineOpensTheHistory() async throws {
        try await withInterfaceLanguage("en") {
            let h = host()
            try conversation(h, command: "improve", text: "hello", typed: "shorter ")
            try #require(h.composer.isAIChat)
            let rounds = h.composer.chatRounds
            let before = h.outputs.count
            #expect(h.press(FakeHost.controlV))
            #expect(h.composer.refineText == "shorter ", "pasted at once: \(h.composer.refineText)")
            try #require(h.session.clipboardShown, "⌃V on @improve's follow-up line opened no history")
            #expect(h.panel?.rows.map(\.text) == ["just copied", "older"])
            h.press(FakeHost.enter)
            #expect(!h.session.clipboardShown)
            #expect(h.composer.refineText == "shorter just copied")
            #expect(h.composer.isAIChat && h.composer.chatRounds == rounds)
            #expect(h.document.isEmpty && commits(h.outputs[before...]).isEmpty && !passedPasteKey(h))
        }
    }
}
