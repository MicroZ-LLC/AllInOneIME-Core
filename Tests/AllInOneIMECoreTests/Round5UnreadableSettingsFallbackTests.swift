import AllInOneIMETestSupport
import Foundation
import Testing
@testable import AllInOneIMECore

private enum Round5Settings {
    static let gateway: String = "https://llm-gateway.example.com"

    static let readable: Data = Data(#"{"env":{"ANTHROPIC_BASE_URL":"\#(gateway)"},"theme":"dark"}"#.utf8)

    static func deep(_ levels: Int, arrays: Bool = false) -> Data {
        let (open, close) = arrays ? ("[", "]") : (#"{"a":"#, "}")
        return Data((#"{"env":{"ANTHROPIC_BASE_URL":"\#(gateway)"},"theme":"dark","notes":"#
            + String(repeating: open, count: levels) + "0" + String(repeating: close, count: levels) + "}").utf8)
    }
}

struct Round5UnreadableSettingsFallbackTests {
    static let question = "what does the quarterly report from Alex Chen say"
    static let earlierAnswer = "The report from Alex Chen lists three open items."

    let root = TestScratch.temporary("round5-settings-fallback-\(UUID().uuidString)")
    var store: ClaudeSessionStore { ClaudeSessionStore(directory: root.appendingPathComponent("session")) }
    var userFile: URL { root.appendingPathComponent("config/settings.json") }

    enum Unreadable: String, CaseIterable, Sendable, CustomTestStringConvertible {
        case deepObjects = "the gateway, and an unrelated field nested in objects 65 deep in all"
        case deepArrays = "the gateway, and an unrelated field nested in arrays 65 deep in all"
        case notJSON = "the gateway in a file cut off before its last brace"
        case folder = "a folder at the settings file's path"

        var testDescription: String { rawValue }
    }

    func write(_ data: Data) throws {
        try FileManager.default.createDirectory(at: userFile.deletingLastPathComponent(), withIntermediateDirectories: true)
        try data.write(to: userFile)
    }

    func make(_ unreadable: Unreadable) throws {
        switch unreadable {
        case .deepObjects: try write(Round5Settings.deep(64))
        case .deepArrays: try write(Round5Settings.deep(64, arrays: true))
        case .notJSON: try write(Data(#"{"env":{"ANTHROPIC_BASE_URL":"\#(Round5Settings.gateway)"},"theme":"dark""#.utf8))
        case .folder: try FileManager.default.createDirectory(at: userFile, withIntermediateDirectories: true)
        }
    }

    func converter(_ fake: FakeClaude) -> (Converter, StubAppleModel, ClaudeSessionManager) {
        let session = ClaudeSessionManager(launcher: fake, store: store, userSettings: { [userFile] in userFile })
        var settings = Config.default
        settings.provider = .apple
        settings.questionBackend = .claudeSession
        let config = settings
        let apple = StubAppleModel(answer: ["From the provider."])
        return (Converter(loadConfig: { config }, appleModel: apple, claudeSession: session), apple, session)
    }

    func collect(_ stream: AsyncThrowingStream<ConversionUpdate, Error>) async -> (texts: [String], error: Error?) {
        var texts: [String] = []
        do {
            for try await update in stream { texts += update.result.versions.map(\.text) }
            return (texts, nil)
        } catch {
            return (texts, error)
        }
    }

    static func shown(_ error: Error?) -> String {
        guard let error else { return "no error" }
        return (error as? LocalizedError)?.errorDescription ?? "\(error)"
    }

    static func sent(_ apple: StubAppleModel) -> String {
        apple.requests.map { ($0.examples.map { $0.prompt + " / " + $0.response } + [$0.prompt]).joined(separator: " | ") }
            .joined(separator: " || ")
    }

    func expectStopped(_ outcome: (texts: [String], error: Error?), _ apple: StubAppleModel, _ fake: FakeClaude, _ why: String,
                       sourceLocation: SourceLocation = #_sourceLocation) {
        #expect(apple.requests.isEmpty,
                "\(why): the question went to the fast provider, outside the gateway: \(Self.sent(apple))",
                sourceLocation: sourceLocation)
        #expect(!outcome.texts.contains("From the provider."), "\(why): the provider's answer was shown",
                sourceLocation: sourceLocation)
        #expect(fake.processes.isEmpty, "\(why): claude was started", sourceLocation: sourceLocation)
        let unreadable = ClaudeSessionError.settingsUnreadable.description(for: .claude)
        #expect(Self.shown(outcome.error).contains(unreadable),
                "\(why): the question didn't end with the settings error: \(Self.shown(outcome.error))",
                sourceLocation: sourceLocation)
    }

    @Test(TaskLanguage("en"), arguments: Unreadable.allCases)
    func aQuestionWithUnreadableSettingsGoesToNoProvider(_ unreadable: Unreadable) async throws {
        try make(unreadable)
        let fake = FakeClaude()
        let (converter, apple, session) = converter(fake)
        let outcome = await collect(converter.generate(.question, input: Self.question))
        expectStopped(outcome, apple, fake, unreadable.rawValue)
        session.stop()
    }

    @Test(TaskLanguage("en"), arguments: Unreadable.allCases)
    func aConversationWithUnreadableSettingsGoesToNoProvider(_ unreadable: Unreadable) async throws {
        try make(unreadable)
        let fake = FakeClaude()
        let (converter, apple, session) = converter(fake)
        let turns = [Refinement.Turn(answer: ConversionResult(versions: [CandidateLine(Self.earlierAnswer)]),
                                     instruction: "which one is late")]
        let outcome = await collect(converter.generate(.question, input: Self.question, turns: turns))
        expectStopped(outcome, apple, fake, unreadable.rawValue + ", in a conversation")
        #expect(!Self.sent(apple).contains(Self.earlierAnswer), "the conversation's earlier answer went to the provider")
        session.stop()
    }

    @Test(TaskLanguage("en")) func settingsThatBecomeUnreadableStopTheNextQuestion() async throws {
        try write(Round5Settings.readable)
        let fake = FakeClaude()
        let (converter, apple, session) = converter(fake)
        let first = converter.generate(.question, input: "first question")
        #expect(await Timing.eventually { fake.last?.messages.count == 1 })
        try answer(#require(fake.last), "From the session.")
        #expect(await collect(first).texts.last == "From the session.")
        session.stop()

        try write(Round5Settings.deep(64))
        let before = fake.processes.count
        let outcome = await collect(converter.generate(.question, input: Self.question))
        #expect(apple.requests.isEmpty, "the question went to the fast provider: \(Self.sent(apple))")
        #expect(fake.processes.count == before, "claude was started")
        #expect(Self.shown(outcome.error).contains(ClaudeSessionError.settingsUnreadable.description(for: .claude)),
                "\(Self.shown(outcome.error))")
        session.stop()
    }

    func answer(_ process: FakeClaude.Process, _ text: String) {
        process.started()
        process.messageStarted()
        process.text(text)
        process.done(text)
    }

    @Test func readableSettingsAnswerThroughTheSession() async throws {
        try write(Round5Settings.deep(63))
        let fake = FakeClaude()
        let (converter, apple, session) = converter(fake)
        let stream = converter.generate(.question, input: Self.question)
        #expect(await Timing.eventually { fake.last?.messages.count == 1 })
        try answer(#require(fake.last), "From the session.")
        let outcome = await collect(stream)
        #expect(outcome.error == nil && outcome.texts.last == "From the session.")
        #expect(apple.requests.isEmpty)
        session.stop()
    }

    @Test func aMissingClaudeStillFallsBack() async throws {
        let fake = FakeClaude()
        fake.missing = true
        let (converter, apple, session) = converter(fake)
        let outcome = await collect(converter.generate(.question, input: Self.question))
        #expect(outcome.error == nil && outcome.texts.last == "From the provider.", "\(Self.shown(outcome.error))")
        #expect(apple.requests.count == 1)
        session.stop()
    }

    @Test func noSettingsFileAnswersThroughTheSession() async throws {
        let fake = FakeClaude()
        let (converter, apple, session) = converter(fake)
        let stream = converter.generate(.question, input: Self.question)
        #expect(await Timing.eventually { fake.last?.messages.count == 1 })
        try answer(#require(fake.last), "From the session.")
        #expect(await collect(stream).texts.last == "From the session.")
        #expect(apple.requests.isEmpty)
        session.stop()
    }
}
