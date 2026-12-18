import AllInOneIMETestSupport
import Foundation
import Testing
@testable import AllInOneIMECore

#if canImport(Darwin)
import Darwin
#elseif canImport(Glibc)
import Glibc
#endif

// The review of PR #21 (0.7.9/decoder-fuzz) at 7a73235: "A failed gateway settings copy can send the conversation to
// the fallback provider" (ClaudeSession+UserSettings.swift:61). Written by the test author for the implementer
// (AGENTS.md rules 11, 19 and 20). The gateway cases fail today; the controls pass.
//
// How it goes today: the user's Claude Code settings are read whole and name a gateway (`env.ANTHROPIC_BASE_URL`), but
// their copy for `--settings` (`ClaudeSessionStore.copyProviderSettings`, the session folder's provider-settings.json)
// can't be written. The write's own error (a CocoaError) is kept in `LaunchInputs.settings`; `start` looks at it only
// after `store.prepare()`, the session id, the lock and `writeMCP`, so a failure of those (the same unwritable folder)
// comes first. `pump` turns either into `ClaudeSessionError.failed(...)`, and `FastRoute.fallbackNote` lets the fast
// provider answer every error but `.settingsUnreadable`: the question, and a conversation's earlier rounds, go to that
// provider, not through the gateway the user set for Claude Code.
//
// What these tests ask: with a gateway in the settings and their copy not written, whatever else fails with it, no
// provider is asked (the stub fast provider gets no request), no `claude` process starts, and the question ends with an
// error (the user sees why; its words are the implementer's). Without a gateway there is nothing to copy: the session
// answers, or the provider does as before when the session can't start (the controls).

/// The user's Claude Code settings the tests write.
private enum Round6Settings {
    static let gateway = "https://llm-gateway.example.com"

    /// Settings with the gateway, read whole.
    static let withGateway = Data(#"{"env":{"ANTHROPIC_BASE_URL":"\#(gateway)"},"theme":"dark"}"#.utf8)

    /// Settings read whole that name no provider settings at all: nothing to copy.
    static let withoutGateway = Data(#"{"theme":"dark"}"#.utf8)
}

/// Whether this process can write into a folder whose permissions say it can't (root: the Linux CI's container).
private let writesThroughPermissions: Bool = getuid() == 0

struct Round6GatewayCopyFailureTests {
    static let question = "what does the quarterly report from Alex Chen say"
    static let earlierAnswer = "The report from Alex Chen lists three open items."

    let root = TestScratch.temporary("round6-gateway-copy-\(UUID().uuidString)")
    var sessionFolder: URL { root.appendingPathComponent("session") }
    var store: ClaudeSessionStore { ClaudeSessionStore(directory: sessionFolder) }
    var userFile: URL { root.appendingPathComponent("config/settings.json") }

    /// The ways the copy of the settings can't be written.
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

    /// A session folder this process may read but not write (its permissions 0o555).
    func makeReadOnlySessionFolder() throws {
        try FileManager.default.createDirectory(at: sessionFolder, withIntermediateDirectories: true)
        try FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: sessionFolder.path)
    }

    func restoreSessionFolder() {
        try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: sessionFolder.path)
        try? FileManager.default.removeItem(at: root)
    }

    /// A Converter whose questions go to the Claude Code session, with a ready fast provider (Apple's model, stubbed)
    /// that answers "From the provider." and counts what it is sent.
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

    // MARK: - The gateway's settings not copied: no provider is asked

    /// The finding: an `@question` with the gateway in the settings and their copy not written. Nothing is sent.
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

    /// The same in a conversation: neither the question nor the earlier rounds go to the fast provider.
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

    /// A session folder that can't be written (its permissions): the copy fails, and so does `prepare`, which `start`
    /// runs before it looks at the copy. Neither may let the provider answer. (Not as root, which writes anyway: the
    /// Linux CI's container. The two cases above stand for it there.)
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

    /// Settings whose copy was written for an earlier start (the session answered through the gateway); the copy can't be
    /// written now: the next question isn't sent to the provider either.
    @Test(TaskLanguage("en")) func aCopyThatFailsLaterStopsTheNextQuestion() async throws {
        try writeUserSettings(Round6Settings.withGateway)
        let fake = FakeClaude()
        let (converter, apple, session) = converter(fake)
        let first = converter.generate(.question, input: "first question")
        #expect(await Timing.eventually { fake.last?.messages.count == 1 })
        try answer(#require(fake.last), "From the session.")
        #expect(await collect(first).texts.last == "From the session.")
        session.stop()

        // The gateway changes, and the copy (now a folder) can't take the new one.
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

    // MARK: - Controls (pass today)

    /// The gateway's settings copied: the session answers, the provider isn't asked.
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

    /// No gateway (settings with nothing to copy), a folder at the copy's path: nothing is copied, the session answers.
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

    /// No gateway, and the session can't start (a file where its folder goes): the provider answers, as before.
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

    /// No settings file at all, the session can't start: the provider answers, as before.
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
