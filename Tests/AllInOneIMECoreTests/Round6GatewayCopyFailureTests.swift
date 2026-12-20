import AllInOneIMETestSupport
import Foundation
import Testing
@testable import AllInOneIMECore

#if canImport(Darwin)
import Darwin
#elseif canImport(Glibc)
import Glibc
#endif

private enum Round6Settings {
    static let gateway = "https://llm-gateway.example.com"

    static let withGateway = Data(#"{"env":{"ANTHROPIC_BASE_URL":"\#(gateway)"},"theme":"dark"}"#.utf8)

    static let withoutGateway = Data(#"{"theme":"dark"}"#.utf8)
}

private let writesThroughPermissions: Bool = getuid() == 0

struct Round6GatewayCopyFailureTests {
    static let question = "what does the quarterly report from Alex Chen say"
    static let earlierAnswer = "The report from Alex Chen lists three open items."

    let root = TestScratch.temporary("round6-gateway-copy-\(UUID().uuidString)")
    var sessionFolder: URL { root.appendingPathComponent("session") }
    var store: ClaudeSessionStore { ClaudeSessionStore(directory: sessionFolder) }
    var userFile: URL { root.appendingPathComponent("config/settings.json") }

    enum Unwritable: String, CaseIterable, Sendable, CustomTestStringConvertible {
        case folderAtTheCopy = "a folder (with a file in it) at the session folder's provider-settings.json"
        case fileAtTheSessionFolder = "a file where the session folder goes"

        var testDescription: String { rawValue }
    }

    func writeUserSettings(_ data: Data) throws {
        try FileManager.default.createDirectory(at: userFile.deletingLastPathComponent(), withIntermediateDirectories: true)
        try data.write(to: userFile)
    }

    func make(_ unwritable: Unwritable) throws {
        switch unwritable {
        case .folderAtTheCopy:
            let copy = store.providerSettingsFile
            try FileManager.default.createDirectory(at: copy, withIntermediateDirectories: true)
            try Data("x".utf8).write(to: copy.appendingPathComponent("inside"))
        case .fileAtTheSessionFolder:
            try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
            try Data("x".utf8).write(to: sessionFolder)
        }
    }

    func makeReadOnlySessionFolder() throws {
        try FileManager.default.createDirectory(at: sessionFolder, withIntermediateDirectories: true)
        try FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: sessionFolder.path)
    }

    func restoreSessionFolder() {
        try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: sessionFolder.path)
        try? FileManager.default.removeItem(at: root)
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
        #expect(fake.processes.isEmpty, "\(why): claude was started without the gateway's settings", sourceLocation: sourceLocation)
        #expect(outcome.error != nil, "\(why): the question didn't end with an error the user sees", sourceLocation: sourceLocation)
    }

    func answer(_ process: FakeClaude.Process, _ text: String) {
        process.started()
        process.messageStarted()
        process.text(text)
        process.done(text)
    }

    @Test(TaskLanguage("en"), arguments: Unwritable.allCases)
    func aQuestionWhoseGatewaySettingsCantBeCopiedGoesToNoProvider(_ unwritable: Unwritable) async throws {
        try writeUserSettings(Round6Settings.withGateway)
        try make(unwritable)
        let fake = FakeClaude()
        let (converter, apple, session) = converter(fake)
        let outcome = await collect(converter.generate(.question, input: Self.question))
        expectStopped(outcome, apple, fake, unwritable.rawValue)
        session.stop()
        restoreSessionFolder()
    }

    @Test(TaskLanguage("en"), arguments: Unwritable.allCases)
    func aConversationWhoseGatewaySettingsCantBeCopiedGoesToNoProvider(_ unwritable: Unwritable) async throws {
        try writeUserSettings(Round6Settings.withGateway)
        try make(unwritable)
        let fake = FakeClaude()
        let (converter, apple, session) = converter(fake)
        let turns = [Refinement.Turn(answer: ConversionResult(versions: [CandidateLine(Self.earlierAnswer)]),
                                     instruction: "which one is late")]
        let outcome = await collect(converter.generate(.question, input: Self.question, turns: turns))
        expectStopped(outcome, apple, fake, unwritable.rawValue + ", in a conversation")
        #expect(!Self.sent(apple).contains(Self.earlierAnswer), "the conversation's earlier answer went to the provider")
        session.stop()
        restoreSessionFolder()
    }

    @Test(TaskLanguage("en"), .enabled(if: !writesThroughPermissions, "root writes into a read-only folder"))
    func aReadOnlySessionFolderWithAGatewayGoesToNoProvider() async throws {
        try writeUserSettings(Round6Settings.withGateway)
        try makeReadOnlySessionFolder()
        defer { restoreSessionFolder() }
        let fake = FakeClaude()
        let (converter, apple, session) = converter(fake)
        let outcome = await collect(converter.generate(.question, input: Self.question))
        expectStopped(outcome, apple, fake, "a read-only session folder")
        session.stop()
    }

    @Test(TaskLanguage("en")) func aCopyThatFailsLaterStopsTheNextQuestion() async throws {
        try writeUserSettings(Round6Settings.withGateway)
        let fake = FakeClaude()
        let (converter, apple, session) = converter(fake)
        let first = converter.generate(.question, input: "first question")
        #expect(await Timing.eventually { fake.last?.messages.count == 1 })
        try answer(#require(fake.last), "From the session.")
        #expect(await collect(first).texts.last == "From the session.")
        session.stop()

        try writeUserSettings(Data(#"{"env":{"ANTHROPIC_BASE_URL":"https://other-gateway.example.com"}}"#.utf8))
        try? FileManager.default.removeItem(at: store.providerSettingsFile)
        try make(.folderAtTheCopy)
        let before = fake.processes.count
        let outcome = await collect(converter.generate(.question, input: Self.question))
        #expect(apple.requests.isEmpty, "the question went to the fast provider: \(Self.sent(apple))")
        #expect(fake.processes.count == before, "claude was started without the gateway's settings")
        #expect(outcome.error != nil, "no error the user sees")
        session.stop()
        restoreSessionFolder()
    }

    @Test func aCopiedGatewayAnswersThroughTheSession() async throws {
        try writeUserSettings(Round6Settings.withGateway)
        let fake = FakeClaude()
        let (converter, apple, session) = converter(fake)
        let stream = converter.generate(.question, input: Self.question)
        #expect(await Timing.eventually { fake.last?.messages.count == 1 })
        let process = try #require(fake.last)
        #expect(process.arguments.contains(store.providerSettingsFile.path), "\(process.arguments)")
        answer(process, "From the session.")
        let outcome = await collect(stream)
        #expect(outcome.error == nil && outcome.texts.last == "From the session.")
        #expect(apple.requests.isEmpty)
        session.stop()
        restoreSessionFolder()
    }

    @Test func withoutAGatewayAFolderAtTheCopyIsNoObstacle() async throws {
        try writeUserSettings(Round6Settings.withoutGateway)
        try make(.folderAtTheCopy)
        let fake = FakeClaude()
        let (converter, apple, session) = converter(fake)
        let stream = converter.generate(.question, input: Self.question)
        #expect(await Timing.eventually { fake.last?.messages.count == 1 })
        try answer(#require(fake.last), "From the session.")
        #expect(await collect(stream).texts.last == "From the session.")
        #expect(apple.requests.isEmpty)
        session.stop()
        restoreSessionFolder()
    }

    @Test(TaskLanguage("en")) func withoutAGatewayASessionThatCantStartStillFallsBack() async throws {
        try writeUserSettings(Round6Settings.withoutGateway)
        try make(.fileAtTheSessionFolder)
        let fake = FakeClaude()
        let (converter, apple, session) = converter(fake)
        let outcome = await collect(converter.generate(.question, input: Self.question))
        #expect(outcome.error == nil && outcome.texts.last == "From the provider.", "\(Self.shown(outcome.error))")
        #expect(apple.requests.count == 1)
        session.stop()
        restoreSessionFolder()
    }

    @Test(TaskLanguage("en")) func withoutSettingsASessionThatCantStartStillFallsBack() async throws {
        try make(.fileAtTheSessionFolder)
        let fake = FakeClaude()
        let (converter, apple, session) = converter(fake)
        let outcome = await collect(converter.generate(.question, input: Self.question))
        #expect(outcome.error == nil && outcome.texts.last == "From the provider.", "\(Self.shown(outcome.error))")
        #expect(apple.requests.count == 1)
        session.stop()
        restoreSessionFolder()
    }
}
