import AllInOneIMETestSupport
import Foundation
import Testing
@testable import AllInOneIMECore

// Core gaps round, test author (pass 3). Written for the implementer (AGENTS.md rules 11 and 20).
//
// 20a (review of PR #20, finding 1): a resumed Claude session's follow-up is hidden by a fresh `Redaction`
// (`Composer.resumeSession()` → `sending(_, to: .handOff)` → `Egress.check`), numbered from 1, while the session's
// earlier rounds were hidden by `ClaudeSessionManager.redacting`, which carries `known` and `numbers`. The follow-up
// that reaches the session (`services.continueClaudeSession`) must use the session's own numbering.
//
// 21a (review of PR #21, finding 1): an empty or whitespace-only Claude Code settings.json is `.value(Data())` for
// `StoreFile.read`; `keptProviderSettings` throws `settingsUnreadable` and every Claude-session question stops. The
// coordinator decided: a file with no content (empty after trimming whitespace) can set no gateway, so it counts as no
// provider settings and the question goes ahead; content that isn't a JSON object still stops it.

@Suite(.serialized)
struct CoreGapsEgressSettingsAcceptanceTests {
    typealias Session = Quality079EgressReview3AcceptanceTests.SessionRig
    static let commandReturn = Quality079EgressReview3AcceptanceTests.commandReturn

    // MARK: - 20a: the follow-up of a resumed session goes with the session's own numbers

    /// The session's rounds hid Phoenix and Orion; the follow-up names Orion (known: keeps its number) and Zephyr (new:
    /// the next free number), and nothing hidden goes in clear.
    @Test func aResumedSessionsFollowUpUsesTheSessionsOwnPlaceholderNumbers() async throws {
        try await withInterfaceLanguage("en") {
            let s = Session(words: ["Phoenix", "Orion", "Zephyr"])
            try #require(s.askTheSession("tell me about Phoenix and Orion"), "the premise: the session answered")
            let first = try #require(s.fake.last?.messages.first, "the premise: the question reached the session")
            try #require(!first.contains("Phoenix") && !first.contains("Orion"), "the premise: hidden: \(first)")
            let number = { (word: String) -> Int? in
                // The placeholder that stands in the question where the word was (in order of appearance).
                let order = ["Phoenix", "Orion"]
                let marks = first.matches(of: /\[ITEM_(\d+)\]/).compactMap { Int($0.1) }
                return order.firstIndex(of: word).flatMap { marks.indices.contains($0) ? marks[$0] : nil }
            }
            let (phoenix, orion) = (try #require(number("Phoenix")), try #require(number("Orion")))
            try #require(phoenix != orion, "the premise: two numbers: \(first)")
            let mark = s.rig.mark()
            s.rig.host.press(Self.commandReturn)
            s.rig.host.type("and Orion and Zephyr?")
            s.rig.host.press(AskRowsRig.optionDigit(1))
            s.rig.host.settle(timeout: 3) { s.rig.sinks(after: mark).entries.contains { $0.sink == "claude session" } }
            let sent = s.rig.sinks(after: mark).entries.filter { $0.sink == "claude session" }.map(\.text)
            let next = max(phoenix, orion) + 1
            #expect(sent == ["and [ITEM_\(orion)] and [ITEM_\(next)]?"],
                    "the follow-up must keep Orion's [ITEM_\(orion)] and give Zephyr [ITEM_\(next)]: \(sent)")
            #expect(!sent.contains { $0.contains("Orion") || $0.contains("Zephyr") }, "a hidden value went in clear: \(sent)")
        }
    }

    // MARK: - 21a: a settings.json with no content sets no gateway

    /// A settings file whose content is empty after trimming whitespace.
    enum NoContent: String, CaseIterable, Sendable, CustomTestStringConvertible {
        case empty = "an empty file"
        case spaces = "spaces only"
        case newlines = "newlines only"
        case mixed = "spaces, tabs and newlines"
        var testDescription: String { rawValue }
        var data: Data {
            switch self {
            case .empty: Data()
            case .spaces: Data("   ".utf8)
            case .newlines: Data("\n\n\r\n".utf8)
            case .mixed: Data(" \t\n  \r\n".utf8)
            }
        }
    }

    let root = TestScratch.temporary("core-gaps-empty-settings-\(UUID().uuidString)")
    var userFile: URL { root.appendingPathComponent("config/settings.json") }

    func write(_ data: Data) throws {
        try FileManager.default.createDirectory(at: userFile.deletingLastPathComponent(), withIntermediateDirectories: true)
        try data.write(to: userFile)
    }

    /// The settings copied for `--settings` are none, and nothing throws.
    @Test(arguments: NoContent.allCases)
    func aSettingsFileWithNoContentCopiesNoProviderSettings(_ file: NoContent) throws {
        try write(file.data)
        let store = ClaudeSessionStore(directory: root.appendingPathComponent("session"))
        let copied = try store.copyProviderSettings(from: userFile)
        #expect(copied == nil, "no provider settings were expected: \(String(describing: copied))")
    }

    /// The question goes ahead: a process is started, without `--settings`, and its answer comes.
    @Test(arguments: NoContent.allCases)
    func aSettingsFileWithNoContentDoesNotStopTheQuestion(_ file: NoContent) async throws {
        try write(file.data)
        let fake = FakeClaude()
        let store = ClaudeSessionStore(directory: root.appendingPathComponent("session"))
        let user = userFile
        let session = ClaudeSessionManager(launcher: fake, store: store, userSettings: { user })
        let stream = session.ask("what is rust", in: nil)
        let process = try #require(fake.last, "\(file): no claude was started: the question was stopped")
        #expect(!process.arguments.contains("--settings"), "\(file): there is nothing to pass on")
        process.started()
        process.messageStarted()
        process.text("Hello.")
        process.done("Hello.")
        var answers: [String] = []
        var failure: Error?
        do { for try await answer in stream { answers.append(answer) } } catch { failure = error }
        #expect(answers.last == "Hello." && failure == nil, "\(file): \(answers), \(String(describing: failure))")
        session.stop()
    }
}
