import AllInOneIMETestSupport
import Foundation
import Testing
@testable import AllInOneIMECore

@Suite(MemorySecrets())
struct SettingsReportTests {
    private struct Rig {
        let settings: SettingsRig
        let sent = Locked(initialState: [IssueReport]())
        let copied = Locked(initialState: [String]())
        let posted = Locked(initialState: [URL]())

        static func diagnostics(_ config: Config) -> IssueReport.Diagnostics {
            IssueReport.Diagnostics(
                config: config, macOS: "10.0", architecture: "x86_64", interfaceLanguage: "en", languagePacks: [], plugins: 0, extensions: 0)
        }

        init(_ outcome: ReportOutcome) throws {
            settings = try SettingsRig()
            settings.service.report = SettingsReport(
                host: .init(
                    diagnostics: { Self.diagnostics($0) },
                    deliver: { [sent] report in
                        sent.withLock { $0.append(report) }
                        return outcome
                    },
                    copy: { [copied] text in
                        copied.withLock { $0.append(text) }
                        return true
                    },
                    post: { [posted] url in
                        posted.withLock { $0.append(url) }
                        return nil
                    }))
        }

        func field(_ id: String) -> SettingsDocument.Field? { settings.field(id) }

        func act(_ field: String, _ name: String, _ value: AIConfig.JSONValue? = nil) async -> SettingsProblem? {
            SettingsRig.problem(await settings.service.perform(SettingsAction(field: field, name: name, value: value)))
        }

        func settled() async throws -> SettingsDocument.Field {
            for _ in 0..<500 where field("report.send")?.running == true { try await Task.sleep(for: .milliseconds(10)) }
            return try #require(field("report.send"))
        }
    }

    @Test func whatGoesAlongIsShownAndOnlySendSendsIt() async throws {
        let rig = try Rig(.sent)
        let lines = try #require(rig.field("report.contents")?.items?.first?.detail)
        #expect(lines.contains("10.0") && lines.contains("Input languages"))
        #expect(rig.sent.withLock { $0 }.isEmpty)
        #expect(await rig.act("report.send", "report.send", .string("the list stays open")) == nil)
        let field = try await rig.settled()
        #expect(rig.sent.withLock { $0.map(\.title) } == ["the list stays open"])
        #expect(field.status == "Sent. Thank you for the report")
    }

    @Test func oneThatWasNotSentCanBeCopied() async throws {
        let rig = try Rig(.notSent)
        #expect(await rig.act("report.send", "report.send", .string("no answer")) == nil)
        #expect(try await rig.settled().status?.isEmpty == false)
        #expect(await rig.act("report.contents", "report.copy") == nil)
        let text = try #require(rig.copied.withLock { $0.first })
        #expect(text.hasPrefix("no answer\n\n") && text.contains("AllInOneIME"))
    }

    @Test(arguments: ["report.send", "report.post"])
    func whatWasSentOrPostedIsNotCopiedWithTheNextReport(_ action: String) async throws {
        let rig = try Rig(.sent)
        #expect(await rig.act("report.send", action, .string("my secret plan")) == nil)
        _ = try await rig.settled()
        #expect(await rig.act("report.contents", "report.copy") == nil)
        #expect(rig.copied.withLock { $0.first }?.contains("my secret plan") == false)
    }

    @Test func postingOpensGitHubWithTheWordsAndSendsNothing() async throws {
        let rig = try Rig(.sent)
        #expect(await rig.act("report.send", "report.post", .string("wrong word")) == nil)
        let url = try #require(rig.posted.withLock { $0.first })
        #expect(url.host == "github.com" && url.absoluteString.contains("wrong"))
        #expect(rig.sent.withLock { $0 }.isEmpty)
    }

    @Test func examplesOfCommandsCanBeSavedAsTheyAre() async throws {
        let rig = try Rig(.sent)
        let examples = try #require(rig.field("commands.custom")?.choices)
        #expect(examples.count == 9)
        for example in examples {
            let problem = await rig.act("commands.custom", "save", example.value)
            #expect(problem == nil, "\(example.label): \(problem?.message ?? "")")
        }
        #expect(try rig.settings.config().customCommands.contains { $0.name == "py" && $0.argv?.first == "python3" })
    }
}
