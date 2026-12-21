import Foundation
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

@Suite("Chat keys", .serialized)
struct ChatKeysAcceptanceTests {
    final class Recent: @unchecked Sendable {
        var history = QuestionHistory()
    }

    struct Chat {
        let host: FakeHost
        let endpoint: String
        let recent: Recent

        var composer: Composer { host.composer }
        var requests: Int { QCStubProtocol.bodies(endpoint).count }
    }

    enum Line: String, CaseIterable, Sendable, CustomTestStringConvertible {
        case empty, text, pinyin
        var testDescription: String { rawValue }
    }

    enum Typing: String, CaseIterable, Sendable, CustomTestStringConvertible {
        case english, chinese
        var testDescription: String { rawValue }
    }

    private func field() -> Chat {
        let endpoint = "chat-keys-\(UUID().uuidString.lowercased()).test"
        var config = Config.default
        config.uiLanguage = "en"
        config.provider = .anthropic
        config.anthropic = ProviderSettings(baseURL: "https://\(endpoint)")
        config.rememberQuestions = true
        config.outputLanguages = [.english]
        config.rewriteStyles = []
        config.setOrder([Language.chinese, .english])
        let fixed = config
        let converter = Converter(client: BedrockClient(session: QCStubProtocol.session()), loadConfig: { fixed },
                                  loadKey: { _, _ in "sk-test" }, loadJargon: { _ in [] })
        let engine = FakeEngine()
        let recent = Recent()
        var services = SessionServices(converter: converter, loadSettings: { fixed })
        services.levelOne = { .engine(engine) }
        services.loadQuestionHistory = { recent.history }
        services.recordQuestion = { recent.history.record($0) }
        let host = FakeHost(services: services)
        host.app = "com.example.editor"
        host.focus()
        host.composer.setInputMode(.english)
        return Chat(host: host, endpoint: endpoint, recent: recent)
    }

    private func answered(round: Int) throws -> Chat {
        let chat = field()
        let host = chat.host
        host.press(FakeHost.at)
        host.type("q")
        host.press(FakeHost.tab)
        try #require(chat.composer.draft == "@question ", "draft=\(chat.composer.draft)")
        host.type("q1")
        host.press(FakeHost.enter)
        try #require(settled(chat, round: 1), "phase=\(chat.composer.phase)")
        var next = 2
        while next <= round {
            host.type("q\(next)")
            host.press(FakeHost.enter)
            try #require(settled(chat, round: next), "round \(next): phase=\(chat.composer.phase)")
            next += 1
        }
        try #require(chat.composer.isQuestionChat && chat.composer.chatRound == round)
        try #require(chat.composer.chatRounds.map(\.question) == (1...round).map { "q\($0)" })
        try #require(chat.requests == round)
        try #require(chat.host.document.isEmpty && chat.host.panel != nil)
        return chat
    }

    private func settled(_ chat: Chat, round: Int) -> Bool {
        chat.host.settle(timeout: 10) {
            chat.composer.canRefine && chat.composer.chatRound == round
                && chat.composer.chatRounds.last.map { !$0.answer.isEmpty } == true
        }
    }

    private func switchToChinese(_ chat: Chat) throws {
        chat.host.modifiers(ModifierChange(key: .modifier(.shift, .left), modifiers: [.shift, .leftShift], timestamp: 100))
        chat.host.modifiers(ModifierChange(key: .modifier(.shift, .left), modifiers: [], timestamp: 100.1))
        try #require(chat.composer.inputLanguage == .chinese)
    }

    private func fill(_ line: Line, _ chat: Chat) throws {
        switch line {
        case .empty:
            try #require(chat.composer.refineLine == nil && chat.composer.refineText.isEmpty)
        case .text:
            chat.host.type("half")
            try #require(chat.composer.refineLine == "half")
        case .pinyin:
            try switchToChinese(chat)
            chat.host.type("nihao")
            try #require(chat.composer.refineIsComposing && chat.composer.refineLine == "nihao")
        }
    }

    private func inserted(_ chat: Chat, since mark: Int) -> [String] {
        chat.host.outputs.dropFirst(mark).compactMap { output -> String? in
            switch output {
            case let .commit(text), let .commitAfterKey(text), let .typeOut(text): return text
            case let .replace(text, _): return text
            default: return nil
            }
        }
    }

    private func expectUnchanged(_ chat: Chat, rounds: [QuestionChat.Round], requests: Int, mark: Int,
                                 sourceLocation: SourceLocation = #_sourceLocation) {
        let composer = chat.composer
        #expect(composer.isQuestionChat && composer.phase == .choosing, "phase=\(composer.phase)",
                sourceLocation: sourceLocation)
        #expect(composer.chatRound == rounds.count && composer.chatRounds == rounds,
                "rounds=\(composer.chatRounds.map(\.question))", sourceLocation: sourceLocation)
        #expect(chat.host.panel != nil, "the panel stays up", sourceLocation: sourceLocation)
        #expect(composer.refineLine == nil && composer.refineText.isEmpty,
                "the line stays empty: \(String(describing: composer.refineLine))", sourceLocation: sourceLocation)
        #expect(chat.requests == requests, "nothing sent", sourceLocation: sourceLocation)
        #expect(chat.host.document.isEmpty && inserted(chat, since: mark).isEmpty,
                "nothing inserted: \(chat.host.document) \(inserted(chat, since: mark))", sourceLocation: sourceLocation)
    }

    @Test(arguments: [1, 3], Typing.allCases)
    func p1_spaceWithTheLineEmptyDoesNothing(round: Int, typing: Typing) throws {
        let chat = try answered(round: round)
        if typing == .chinese { try switchToChinese(chat) }
        try fill(.empty, chat)
        let (rounds, requests, mark) = (chat.composer.chatRounds, chat.requests, chat.host.outputs.count)
        let handled = chat.host.press(FakeHost.space)
        #expect(handled, "Space is consumed, not passed to the app")
        expectUnchanged(chat, rounds: rounds, requests: requests, mark: mark)
        _ = chat.host.settle(timeout: 0.3) { false }
        expectUnchanged(chat, rounds: rounds, requests: requests, mark: mark)
    }

    @Test(arguments: [1, 3], Typing.allCases)
    func p2_returnWithTheLineEmptyDoesNothing(round: Int, typing: Typing) throws {
        let chat = try answered(round: round)
        if typing == .chinese { try switchToChinese(chat) }
        try fill(.empty, chat)
        let (rounds, requests, mark) = (chat.composer.chatRounds, chat.requests, chat.host.outputs.count)
        let handled = chat.host.press(FakeHost.enter)
        #expect(handled, "⏎ is consumed, not passed to the app")
        expectUnchanged(chat, rounds: rounds, requests: requests, mark: mark)
        _ = chat.host.settle(timeout: 0.3) { false }
        expectUnchanged(chat, rounds: rounds, requests: requests, mark: mark)
    }

    @Test(arguments: [1, 3])
    func p3_shiftReturnWithTheLineEmptyInsertsTheSelectedAnswer(round: Int) throws {
        let chat = try answered(round: round)
        try fill(.empty, chat)
        let latest = try #require(chat.composer.chatRounds.last?.answer)
        #expect(latest == "Answer: q\(round)")
        let requests = chat.requests
        chat.host.press(acceptanceShiftReturn)
        #expect(chat.host.document == latest)
        #expect(chat.host.panel == nil && chat.composer.phase == .idle && !chat.composer.isQuestionChat)
        #expect(chat.requests == requests)
    }

    @Test(arguments: [1, 3])
    func p4a_pinyinAndSpacePicksTheFirstCandidateIntoTheLine(round: Int) throws {
        let chat = try answered(round: round)
        try fill(.pinyin, chat)
        let (rounds, requests, mark) = (chat.composer.chatRounds, chat.requests, chat.host.outputs.count)
        let handled = chat.host.press(FakeHost.space)
        #expect(handled)
        #expect(chat.composer.refineText == "你好" && chat.composer.refineLine == "你好")
        #expect(!chat.composer.refineIsComposing)
        #expect(chat.composer.isQuestionChat && chat.composer.chatRounds == rounds && chat.host.panel != nil)
        #expect(chat.requests == requests, "nothing sent")
        #expect(chat.host.document.isEmpty && inserted(chat, since: mark).isEmpty, "nothing inserted")
    }

    @Test(arguments: [1, 3])
    func p4b_spaceAfterTextTypesASpaceIntoTheLine(round: Int) throws {
        let chat = try answered(round: round)
        try fill(.text, chat)
        let (rounds, requests, mark) = (chat.composer.chatRounds, chat.requests, chat.host.outputs.count)
        let handled = chat.host.press(FakeHost.space)
        #expect(handled)
        #expect(chat.composer.refineLine == "half ")
        chat.host.type("x")
        #expect(chat.composer.refineLine == "half x")
        #expect(chat.composer.isQuestionChat && chat.composer.chatRounds == rounds && chat.host.panel != nil)
        #expect(chat.requests == requests, "nothing sent")
        #expect(chat.host.document.isEmpty && inserted(chat, since: mark).isEmpty, "nothing inserted")
    }

    @Test(arguments: [1, 3])
    func p4c_returnWithTextAsksTheNextRound(round: Int) throws {
        let chat = try answered(round: round)
        let mark = chat.host.outputs.count
        chat.host.type("next one")
        let handled = chat.host.press(FakeHost.enter)
        #expect(handled)
        #expect(settled(chat, round: round + 1), "phase=\(chat.composer.phase)")
        #expect(chat.requests == round + 1)
        #expect(chat.composer.chatRounds.map(\.question) == (1...round).map { "q\($0)" } + ["next one"])
        #expect(chat.composer.chatRounds.last?.answer == "Answer: next one")
        #expect(chat.host.panel != nil && chat.host.document.isEmpty && inserted(chat, since: mark).isEmpty)
    }

    @Test(arguments: [1, 3], Line.allCases)
    func p5_escapeClosesThePanelAndLeavesNothing(round: Int, line: Line) throws {
        let chat = try answered(round: round)
        try fill(line, chat)
        let (requests, mark) = (chat.requests, chat.host.outputs.count)
        if line != .empty { chat.host.press(FakeHost.escape) }
        chat.host.press(FakeHost.escape)
        let composer = chat.composer
        #expect(chat.host.panel == nil, "the panel closes")
        #expect(composer.phase == .idle && !composer.isComposing, "idle, not a round back nor the draft: \(composer.phase)")
        #expect(!composer.isQuestionChat && composer.chatRounds.isEmpty)
        #expect(composer.draft.isEmpty, "not back to the draft: \(composer.draft)")
        #expect(chat.host.marked.isEmpty && composer.markedText.isEmpty, "no marked text: \(chat.host.marked)")
        #expect(chat.host.document.isEmpty && inserted(chat, since: mark).isEmpty,
                "nothing in the field: \(chat.host.document) \(inserted(chat, since: mark))")
        #expect(chat.requests == requests, "nothing sent")
        _ = chat.host.settle(timeout: 0.3) { false }
        #expect(chat.host.panel == nil && composer.phase == .idle && chat.host.document.isEmpty)
        #expect(inserted(chat, since: mark).isEmpty && chat.requests == requests)
    }

    @Test(arguments: [1, 3])
    func p6_afterEscapeTheConversationIsInTheRecentQuestions(round: Int) throws {
        let chat = try answered(round: round)
        let rounds = chat.composer.chatRounds
        try #require(rounds.count == round && rounds.allSatisfy { !$0.answer.isEmpty })
        chat.host.press(FakeHost.escape)

        #expect(chat.recent.history.entries.count == 1)
        #expect(chat.recent.history.entries.first?.thread == rounds,
                "kept: \(String(describing: chat.recent.history.entries.first?.thread))")
        #expect(chat.composer.questionHistory.entries.first?.thread == rounds)

        try #require(chat.host.panel == nil && chat.composer.phase == .idle,
                     "Esc closes the chat (point 5): \(chat.composer.phase), draft=\(chat.composer.draft)")
        let requests = chat.requests
        chat.host.press(FakeHost.at)
        chat.host.type("q")
        chat.host.press(FakeHost.tab)
        #expect(chat.composer.draft == "@question ")
        #expect(chat.composer.questionMatches.first?.thread == rounds)
        chat.host.type("1")
        #expect(chat.composer.showsSavedAnswer && chat.composer.isQuestionChat)
        #expect(chat.composer.chatRounds == rounds)
        #expect(chat.requests == requests && chat.host.document.isEmpty)
    }

    private func expectClosed(_ chat: Chat, mark: Int, _ note: String = "", sourceLocation: SourceLocation = #_sourceLocation) {
        let composer = chat.composer
        #expect(chat.host.panel == nil, "the panel closes \(note)", sourceLocation: sourceLocation)
        #expect(composer.phase == .idle && !composer.isComposing, "idle \(note): \(composer.phase)", sourceLocation: sourceLocation)
        #expect(!composer.isQuestionChat && composer.chatRounds.isEmpty, "no conversation \(note)", sourceLocation: sourceLocation)
        #expect(composer.draft.isEmpty, "not back to the draft \(note): \(composer.draft)", sourceLocation: sourceLocation)
        #expect(chat.host.marked.isEmpty && composer.markedText.isEmpty, "no marked text \(note): \(chat.host.marked)",
                sourceLocation: sourceLocation)
        #expect(chat.host.document.isEmpty && inserted(chat, since: mark).isEmpty,
                "nothing in the field \(note): \(chat.host.document) \(inserted(chat, since: mark))", sourceLocation: sourceLocation)
    }

    @Test(arguments: [false, true])
    func p7_escapeWhileRoundOnesAnswerComesInClosesWithNothingCommitted(arrived: Bool) throws {
        let chat = field()
        let host = chat.host
        host.press(FakeHost.at)
        host.type("q")
        host.press(FakeHost.tab)
        try #require(chat.composer.draft == "@question ", "draft=\(chat.composer.draft)")
        host.type("q1")
        let mark = host.outputs.count
        host.press(FakeHost.enter)
        guard case .translating = chat.composer.phase else {
            Issue.record("not asking round 1: \(chat.composer.phase)")
            return
        }
        try #require(chat.composer.chatRounds.allSatisfy { $0.answer.isEmpty }, "no answer shown yet")
        if arrived {
            try #require(host.waitForAnswer { event in
                if case let .task(_, .converted(update, _)) = event { update.isFinal } else { false }
            }, "the answer never came")
        }
        let handled = host.press(FakeHost.escape)
        #expect(handled, "Esc is consumed, not passed to the app")
        expectClosed(chat, mark: mark, "at Esc")
        _ = host.settle(timeout: 0.5) { false }
        expectClosed(chat, mark: mark, "after the answer")
        #expect(chat.requests <= 1, "asked again: \(chat.requests)")
        if arrived { #expect(chat.requests == 1) }
    }

    @Test(arguments: [1, 3], Typing.allCases)
    func p8_onASavedAnswerSpaceDoesNothingAndEscapeGoesBackToTheList(round: Int, typing: Typing) throws {
        let chat = try answered(round: round)
        let host = chat.host
        let rounds = chat.composer.chatRounds
        host.press(FakeHost.escape)
        try #require(host.panel == nil && chat.recent.history.entries.first?.thread == rounds,
                     "Esc closes and keeps it (point 5, 6)")
        host.press(FakeHost.at)
        host.type("q")
        host.press(FakeHost.tab)
        try #require(chat.composer.draft == "@question " && chat.composer.questionMatches.first?.thread == rounds)
        host.type("1")
        try #require(chat.composer.showsSavedAnswer && chat.composer.chatRounds == rounds)
        if typing == .chinese { try switchToChinese(chat) }
        try fill(.empty, chat)
        let (requests, mark) = (chat.requests, host.outputs.count)

        let handled = host.press(FakeHost.space)
        #expect(handled, "Space is consumed, not passed to the app")
        #expect(chat.composer.showsSavedAnswer && chat.composer.isQuestionChat && chat.composer.chatRounds == rounds,
                "the saved answer stays: \(chat.composer.phase)")
        #expect(host.panel != nil && chat.composer.refineLine == nil && chat.composer.refineText.isEmpty)
        #expect(chat.requests == requests && host.document.isEmpty && inserted(chat, since: mark).isEmpty,
                "nothing inserted or asked: \(host.document) \(inserted(chat, since: mark))")
        _ = host.settle(timeout: 0.3) { false }
        #expect(chat.requests == requests && host.document.isEmpty && inserted(chat, since: mark).isEmpty)

        host.press(FakeHost.escape)
        #expect(!chat.composer.showsSavedAnswer && !chat.composer.isLevelTwo, "\(chat.composer.phase)")
        #expect(chat.composer.draft == "@question ", "back to the list: \(chat.composer.draft)")
        #expect(chat.composer.questionMatches.first?.thread == rounds && host.panel != nil)
        #expect(chat.requests == requests && host.document.isEmpty && inserted(chat, since: mark).isEmpty)

        host.type("1")
        try #require(chat.composer.showsSavedAnswer, "picked again: \(chat.composer.draft)")
        host.press(acceptanceShiftReturn)
        #expect(host.document == rounds.last?.answer, "inserted: \(host.document)")
        #expect(host.panel == nil && chat.composer.phase == .idle && chat.requests == requests)
    }
}
