import AllInOneIMETestSupport
import Foundation
import Testing
@testable import AllInOneIMECore

// The review of PR #21 (0.7.9/decoder-fuzz) at 0b973e8: "Rejecting Claude Code settings can bypass the configured
// gateway" (ClaudeSession.swift:250). Written by the test author for the implementer (AGENTS.md rules 11, 19 and 20).
// The refused and unreadable cases fail today; the controls pass.
//
// How it goes today: the user's settings.json (`ClaudeSession.userSettingsFile`) is read before each start
// (`ClaudeSessionManager.providerSettings()` → `ClaudeSessionStore.writeProviderSettings(from:)` →
// `ClaudeSession.providerSettings`), and every way of not getting its provider keys is the same nil: no file, a file
// that can't be read (`try? Data(contentsOf:)`), one `OutsideJSON` refuses (nested past `maximumDepth`, 64), one that
// isn't JSON or isn't an object. Nil deletes the copy in the session's folder and `claude` starts without `--settings`;
// with `--setting-sources project` it doesn't read the user's settings itself, so it signs in with its saved Claude
// login and the question goes to Anthropic, not to the gateway the user set (`env.ANTHROPIC_BASE_URL`). The deep files
// are this PR's (5290b68): before it `JSONSerialization` read them whole and the gateway went with `--settings`; the
// invalid and unreadable ones went around the gateway before it too.
//
// The maintainer's decision: a refused or unreadable settings file never means a request goes around the gateway the
// user configured: it fails closed. No file, or a file read whole with none of the provider keys, starts as today (no
// `--settings`).
//
// "Stopped", in the manager's terms: no `claude` process is started for it (the launcher's `start` is never called, by
// the question or by `prewarm`), and the request's stream (`Request.answer`, `ask`) ends throwing a
// `ClaudeSessionError` with no answer text, as a start that throws does (`ClaudeSessionManager.start` throws, `pump`
// finishes the turns waiting with it). Which case it is, is the implementer's. The next question reads the file again:
// once it is fixed, the session starts with the gateway.

/// The user's Claude Code settings the tests write.
private enum UserSettings {
    /// The gateway the user set (`env.ANTHROPIC_BASE_URL`).
    static let gateway: String = "https://llm-gateway.example.com"

    /// The user's settings with the gateway, and nothing else of note.
    static let withGateway: Data = Data(#"{"env":{"ANTHROPIC_BASE_URL":"\#(gateway)"},"theme":"dark"}"#.utf8)

    /// The same settings with an unrelated field ("notes", no key Claude Code reads) nested `levels` below the top
    /// object, in objects or arrays: the file is `levels + 1` deep.
    static func withDeepField(_ levels: Int, arrays: Bool = false) -> Data {
        let (open, close) = arrays ? ("[", "]") : (#"{"a":"#, "}")
        return Data((#"{"env":{"ANTHROPIC_BASE_URL":"\#(gateway)"},"theme":"dark","notes":"#
            + String(repeating: open, count: levels) + "0" + String(repeating: close, count: levels) + "}").utf8)
    }
}

struct ClaudeSessionRefusedSettingsTests {
    static let gateway: String = UserSettings.gateway

    let root = TestScratch.temporary("claude-refused-settings-\(UUID().uuidString)")
    var folder: URL { root.appendingPathComponent("session") }
    var store: ClaudeSessionStore { ClaudeSessionStore(directory: folder) }
    var userFile: URL { root.appendingPathComponent("config/settings.json") }

    func manager(_ fake: FakeClaude, userSettings: URL?) -> ClaudeSessionManager {
        ClaudeSessionManager(launcher: fake, store: store, userSettings: { userSettings })
    }

    func write(_ data: Data) throws {
        let config = userFile.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: config, withIntermediateDirectories: true)
        try data.write(to: userFile)
    }

    func collect(_ stream: AsyncThrowingStream<String, Error>) async -> (answers: [String], error: Error?) {
        var answers: [String] = []
        do {
            for try await answer in stream { answers.append(answer) }
            return (answers, nil)
        } catch {
            return (answers, error)
        }
    }

    func answer(_ process: FakeClaude.Process, _ text: String) {
        process.started()
        process.messageStarted()
        process.text(text)
        process.done(text)
    }

    /// The gateway `process` was started with: `env.ANTHROPIC_BASE_URL` of the file after its `--settings`; nil without
    /// one (Claude Code then signs in with its saved login: Anthropic).
    func gateway(of process: FakeClaude.Process) -> String? {
        guard let at = process.arguments.firstIndex(of: "--settings"), at + 1 < process.arguments.count,
              let data = try? Data(contentsOf: URL(fileURLWithPath: process.arguments[at + 1])),
              let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
        return (object["env"] as? [String: Any])?["ANTHROPIC_BASE_URL"] as? String
    }

    /// A settings file the input method refuses, each with the gateway in it as far as it can be read.
    enum Refused: String, CaseIterable, Sendable, CustomTestStringConvertible {
        case justPastTheLimit = "an unrelated field nested in objects, 65 deep in all"
        case justPastTheLimitInArrays = "an unrelated field nested in arrays, 65 deep in all"
        case farPastTheLimit = "an unrelated field nested in objects, 201 deep in all"
        case cutOff = "invalid JSON: cut off before its last brace"
        case notJSON = "invalid JSON: not JSON at all"
        case notAnObject = "JSON, but an array, not an object"

        var testDescription: String { rawValue }

        var data: Data {
            switch self {
            case .justPastTheLimit: UserSettings.withDeepField(64)
            case .justPastTheLimitInArrays: UserSettings.withDeepField(64, arrays: true)
            case .farPastTheLimit: UserSettings.withDeepField(200)
            case .cutOff: Data(#"{"env":{"ANTHROPIC_BASE_URL":"\#(UserSettings.gateway)"},"theme":"dark""#.utf8)
            case .notJSON: Data("env.ANTHROPIC_BASE_URL = \(UserSettings.gateway)\n".utf8)
            case .notAnObject: Data(#"[{"env":{"ANTHROPIC_BASE_URL":"\#(UserSettings.gateway)"}}]"#.utf8)
            }
        }

        /// Refused by the depth check alone: Foundation reads it, the gateway in it.
        var deep: Bool { [.justPastTheLimit, .justPastTheLimitInArrays, .farPastTheLimit].contains(self) }
    }

    /// `session` asked a question with the user's settings refused or unreadable: stopped. No process starts (one that
    /// does today, without the gateway, answers, so that the stream ends and the test doesn't wait for it), and the
    /// stream ends with a `ClaudeSessionError`, no answer.
    func expectStopped(_ session: ClaudeSessionManager, _ fake: FakeClaude, _ why: String,
                       sourceLocation: SourceLocation = #_sourceLocation) async {
        let before = fake.processes.count
        let stream = session.ask("what is rust", in: nil)
        let started = Array(fake.processes.dropFirst(before))
        #expect(started.isEmpty, "\(why): claude was started for the question", sourceLocation: sourceLocation)
        for process in started {
            let how = process.arguments.contains("--settings") ? "--settings without it" : "no --settings"
            #expect(gateway(of: process) == Self.gateway,
                    "\(why): claude was started without the gateway (\(how)): the question goes to Anthropic",
                    sourceLocation: sourceLocation)
            answer(process, "From Anthropic.")
        }
        let outcome = await collect(stream)
        #expect(outcome.answers.isEmpty, "\(why): the question was answered: \(outcome.answers)",
                sourceLocation: sourceLocation)
        #expect(outcome.error is ClaudeSessionError,
                "\(why): the request didn't end with a ClaudeSessionError (\(outcome.error.map { "\($0)" } ?? "none"))",
                sourceLocation: sourceLocation)
    }

    /// `session` asked a question that starts a process: the process, answered; the stream's answer checked.
    func expectAnswered(_ session: ClaudeSessionManager, _ fake: FakeClaude,
                        sourceLocation: SourceLocation = #_sourceLocation) async throws -> FakeClaude.Process {
        let before = fake.processes.count
        let stream = session.ask("what is rust", in: nil)
        #expect(fake.processes.count == before + 1, "no claude was started", sourceLocation: sourceLocation)
        let process = try #require(fake.last, sourceLocation: sourceLocation)
        answer(process, "Hello.")
        let outcome = await collect(stream)
        #expect(outcome.answers.last == "Hello." && outcome.error == nil, sourceLocation: sourceLocation)
        session.stop()
        return process
    }

    // MARK: - Refused or unreadable: stopped

    /// The finding: the session first started with the gateway; then the settings got a field nested past the depth
    /// limit (or turned invalid) and the next start went without `--settings`, to Anthropic. Stopped instead; once the
    /// file is fixed, the next question goes through the gateway again.
    @Test(arguments: Refused.allCases)
    func aRefusedSettingsFileStopsTheRequest(_ refused: Refused) async throws {
        try write(UserSettings.withGateway)
        let fake = FakeClaude()
        let session = manager(fake, userSettings: userFile)
        let first = try await expectAnswered(session, fake)
        #expect(gateway(of: first) == Self.gateway, "the control: the gateway goes with --settings")

        try write(refused.data)
        await expectStopped(session, fake, refused.rawValue)
        session.stop()

        try write(UserSettings.withGateway)
        let fixed = try await expectAnswered(session, fake)
        #expect(gateway(of: fixed) == Self.gateway, "fixed, the next question goes through the gateway")
    }

    /// The same, the first question already finding the file refused (no copy of it from an earlier start).
    @Test(arguments: Refused.allCases)
    func aRefusedSettingsFileStopsTheFirstRequest(_ refused: Refused) async throws {
        try write(refused.data)
        let fake = FakeClaude()
        let session = manager(fake, userSettings: userFile)
        await expectStopped(session, fake, refused.rawValue)
        session.stop()
    }

    /// The deep files hold the gateway, and only the depth check refuses them: Foundation reads them whole (as the
    /// session did before 5290b68).
    @Test(arguments: Refused.allCases.filter(\.deep))
    func theDeepFilesHoldTheGateway(_ refused: Refused) throws {
        let object = try #require(try JSONSerialization.jsonObject(with: refused.data) as? [String: Any])
        #expect((object["env"] as? [String: Any])?["ANTHROPIC_BASE_URL"] as? String == Self.gateway)
        #expect(!OutsideJSON.isShallow(refused.data))
    }

    /// `prewarm` with the settings refused starts no process either: the question it is for would go into it.
    @Test func aPrewarmWithTheSettingsRefusedStartsNothing() async throws {
        try write(UserSettings.withDeepField(64))
        let fake = FakeClaude()
        let session = manager(fake, userSettings: userFile)
        session.prewarm()
        let started = fake.processes
        #expect(started.isEmpty, "prewarm started claude with the settings refused")
        #expect(started.allSatisfy { gateway(of: $0) == Self.gateway }, "prewarm started claude without the gateway")
        session.stop()
        await expectStopped(session, fake, "after a prewarm")
        session.stop()
    }

    /// A settings.json that is there but can't be read (a folder at its path: an I/O error, not "no such file") is
    /// unreadable, not absent.
    @Test func aSettingsPathThatIsAFolderStopsTheRequest() async throws {
        try FileManager.default.createDirectory(at: userFile, withIntermediateDirectories: true)
        let fake = FakeClaude()
        let session = manager(fake, userSettings: userFile)
        await expectStopped(session, fake, "settings.json is a folder")
        session.stop()
    }

    /// A settings.json this user may not read (mode 000).
    @Test(.enabled(if: Quality079Permissions.hold, "this process reads a 000 file (root): the case can't be made"))
    func aSettingsFileThatCannotBeReadStopsTheRequest() async throws {
        try write(UserSettings.withGateway)
        try FileManager.default.setAttributes([.posixPermissions: 0o000], ofItemAtPath: userFile.path)
        defer { try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: userFile.path) }
        let fake = FakeClaude()
        let session = manager(fake, userSettings: userFile)
        await expectStopped(session, fake, "settings.json can't be read (mode 000)")
        session.stop()
    }

    // MARK: - Controls: as today

    /// No settings file (none at the path, or none given): Claude Code starts without `--settings`, as today.
    @Test func noSettingsFileStartsWithoutSettings() async throws {
        let fake = FakeClaude()
        let absent = try await expectAnswered(manager(fake, userSettings: userFile), fake)
        #expect(!FileManager.default.fileExists(atPath: userFile.path))
        #expect(!absent.arguments.contains("--settings"))
        let none = try await expectAnswered(manager(fake, userSettings: nil), fake)
        #expect(!none.arguments.contains("--settings"))
    }

    /// A settings file read whole with none of the provider keys (no gateway): starts without `--settings`, as today.
    @Test(arguments: [#"{}"#, #"{"env":{}}"#,
                      #"{"theme":"dark","hooks":{"Stop":[]},"permissions":{"allow":["Bash"]}}"#])
    func aSettingsFileWithoutAGatewayStartsWithoutSettings(_ text: String) async throws {
        try write(Data(text.utf8))
        let fake = FakeClaude()
        let process = try await expectAnswered(manager(fake, userSettings: userFile), fake)
        #expect(!process.arguments.contains("--settings"))
    }

    /// A settings file with the gateway that is read whole.
    enum Within: String, CaseIterable, Sendable, CustomTestStringConvertible {
        case shallow = "no field nested"
        case atTheLimit = "an unrelated field nested in objects, 64 deep in all"
        case atTheLimitInArrays = "an unrelated field nested in arrays, 64 deep in all"

        var testDescription: String { rawValue }

        var data: Data {
            switch self {
            case .shallow: UserSettings.withGateway
            case .atTheLimit: UserSettings.withDeepField(63)
            case .atTheLimitInArrays: UserSettings.withDeepField(63, arrays: true)
            }
        }
    }

    /// The gateway with an unrelated field nested to the depth limit (64 in all), or not nested: read, passed.
    @Test(arguments: Within.allCases)
    func aSettingsFileWithinTheLimitPassesTheGateway(_ within: Within) async throws {
        try write(within.data)
        let fake = FakeClaude()
        let process = try await expectAnswered(manager(fake, userSettings: userFile), fake)
        #expect(gateway(of: process) == Self.gateway)
    }
}
