import Foundation
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

struct DXSessionRig {
    let stub: DXStub
    let host: FakeHost
    let providerHost: String
    let log: DXLog
    let service: ReportDraftService

    init(_ provider: Provider, replies: [DXStub.Reply], notion: DXStub.Reply? = nil) {
        var config = Config.default
        config.uiLanguage = "en"
        config.setOrder([Language.english])
        config.redaction = RedactionSettings(enabled: false)
        config.customCommands = [CustomCommand(name: "zebra", type: .prompt, prompt: "Rewrite it more politely.")]
        switch provider {
        case .bedrock:
            let region = "dxs-\(UUID().uuidString.prefix(8).lowercased())"
            providerHost = "bedrock-runtime.\(region).amazonaws.com"
            config.provider = .bedrock
            config.region = region
        default:
            providerHost = DXStub.host("session-\(provider.rawValue)")
            config.provider = provider
            let settings = ProviderSettings(model: "dxs-model", baseURL: "https://\(providerHost)" + (provider == .openai ? "/v1" : ""))
            switch provider {
            case .gemini: config.gemini = settings
            case .openai: config.openai = settings
            default: config.anthropic = settings
            }
        }
        if notion != nil { config.notes = DXNotion.settings() }
        let stub = DXStub()
        self.stub = stub
        stub.serve(providerHost, replies)
        if let notion { stub.serve(NotionAPI.host, [notion]) }
        let fixed = config
        let converter = Converter(
            client: BedrockClient(session: stub.session()), loadConfig: { fixed },
            loadCredentials: { _ in
                AWSSharedConfig.Resolved(credentials: AWSCredentials(accessKeyId: DXS.accessKeyID, secretAccessKey: "s"), region: nil)
            },
            loadKey: { _, _ in DXS.key }, loadJargon: { _ in [] }, hasAWSProfile: { _ in true })
        var services = SessionServices(converter: converter, loadSettings: { fixed })
        services.reportTrace = ReportTraceRecorder()
        services.noteDestination = { notes in
            NotionDestination(target: notes.notion, token: DXNotion.token, session: stub.session())
        }
        let service = ReportDraftService(refusals: 1)
        self.service = service
        services.sendReport = { try await service.take($0) }
        let engine = FakeEngine()
        services.levelOne = { .engine(engine) }
        let composer = Composer(engine: engine, actionKey: .enter)
        composer.issueDiagnostics = {
            IssueReport.Diagnostics(config: fixed, appVersion: "0.7.9", macOS: "26.1", architecture: "arm64",
                                    interfaceLanguage: "en", languagePacks: [], plugins: 0, extensions: 0)
        }
        log = DXLog()
        host = FakeHost(services: services, composer: composer)
        host.app = "com.example.notes"
        host.appTypesKeys = true
        host.focus()
        composer.setInputMode(.english)
    }

    var composer: Composer { host.composer }

    func run(_ command: String, _ text: String, until done: () -> Bool) {
        if let last = host.document.last, !last.isNewline { host.document += "\n" }
        host.type("@\(command) \(text)")
        host.press(FakeHost.enter)
        let finished = host.settle(until: done)
        #expect(finished, "@\(command) didn't finish")
        host.press(FakeHost.escape)
        host.press(FakeHost.escape)
    }

    func askAndFail() {
        run("zebra", DXS.echo) {
            if case .translating = composer.phase { return false }
            return !stub.requests(providerHost).isEmpty
        }
    }

    func report() -> DXSurfaces {
        let sentBefore = stub.requests(providerHost).count
        if let last = host.document.last, !last.isNewline { host.document += "\n" }
        host.type("@reportissue")
        host.press(FakeHost.enter)
        _ = host.settle {
            if case .translating = composer.phase { return false }
            return true
        }
        let issue = composer.pendingIssue
        host.press(FakeHost.enter)
        _ = host.settle {
            if case .translating = composer.phase { return false }
            return true
        }
        #expect(service.messages.count == 1, "⏎ didn't send the report once: \(service.messages.count)")
        ReportDraftRig.chooseGitHub(host)
        host.press(FakeHost.enter)
        let sent = stub.requests(providerHost).dropFirst(sentBefore).map { RedactionTests.body($0) }
        let pages = host.opened.filter { $0.hasPrefix(IssueReport.newIssueAddress) }
        #expect(!pages.isEmpty, "no new-issue page opened")
        #expect(issue != nil, "no report pending")
        log.end()
        return DXSurfaces(log: log.heard, trace: host.session.services.reportTrace.trace.lines(at: host.session.services.uptime()),
                          prompt: (issue.map { [IssueDraft.prompt(for: $0)] } ?? []) + sent, url: pages, sent: service.texts)
    }
}

@Suite(.serialized)
struct DiagnosticsClosedSetSessionTests {
    static func expectNoSentinel(_ surfaces: DXSurfaces, _ name: String) {
        let found = DXS.found(in: surfaces.all)
        #expect(found.isEmpty, "\(name): the server's text left the Mac in the diagnostics: \(found)")
    }

    static func expect(_ surfaces: DXSurfaces, has word: String, _ name: String) {
        for (surface, lines) in surfaces.all.sorted(by: { $0.key < $1.key }) {
            let read = lines.map { $0.removingPercentEncoding ?? $0 }
            #expect(read.contains { $0.contains(word) }, "\(name): \(word) isn't in the \(surface)")
        }
    }

    @Test func anthropicTypeEchoingTheUsersWords() async {
        await withInterfaceLanguage("en") {
            let error = DiagnosticsClosedSetAcceptanceTests.anthropic(
                400, ["type": DXS.echo, "message": DXS.echo, "param": DXS.param])
            let rig = DXSessionRig(.anthropic, replies: [error])
            rig.askAndFail()
            let surfaces = rig.report()
            Self.expectNoSentinel(surfaces, "anthropic echo")
            Self.expect(surfaces, has: "anthropic http 400 other", "anthropic echo")
        }
    }

    @Test func anthropicLegitimateCodeStays() async {
        await withInterfaceLanguage("en") {
            let error = DiagnosticsClosedSetAcceptanceTests.anthropic(429, ["type": "rate_limit_error", "message": DXS.message])
            let draft = DXStub.Reply(status: 200, headers: ["Content-Type": "text/event-stream"],
                                     chunks: [RedactionTests.claudeAnswer(ReportDraftRig.draft)])
            let rig = DXSessionRig(.anthropic, replies: [error, draft])
            rig.askAndFail()
            let surfaces = rig.report()
            Self.expectNoSentinel(surfaces, "anthropic 429")
            Self.expect(surfaces, has: "anthropic http 429 rate_limit_error", "anthropic 429")
        }
    }

    @Test func openAIProblemTitle() async {
        await withInterfaceLanguage("en") {
            let problem = DXStub.events([#"{"title": "\#(DXS.title)", "detail": "\#(DXS.message)", "status": "\#(DXS.status)"}"#])
            let rig = DXSessionRig(.openai, replies: [problem])
            rig.askAndFail()
            let surfaces = rig.report()
            Self.expectNoSentinel(surfaces, "openai problem")
            Self.expect(surfaces, has: "openai stream other", "openai problem")
        }
    }

    @Test func geminiStatus() async {
        await withInterfaceLanguage("en") {
            let error = DiagnosticsClosedSetAcceptanceTests.errorObject(
                400, ["code": 400, "status": DXS.urlSpecial, "message": DXS.message])
            let rig = DXSessionRig(.gemini, replies: [error])
            rig.askAndFail()
            let surfaces = rig.report()
            Self.expectNoSentinel(surfaces, "gemini status")
            Self.expect(surfaces, has: "gemini http 400 other", "gemini status")
        }
    }

    @Test func bedrockHeader() async {
        await withInterfaceLanguage("en") {
            let error = DXStub.json(403, ["message": DXS.message],
                                    headers: ["x-amzn-ErrorType": DXS.header + ":http://internal.amazon.com/coral/"])
            let rig = DXSessionRig(.bedrock, replies: [error])
            rig.askAndFail()
            let surfaces = rig.report()
            Self.expectNoSentinel(surfaces, "bedrock header")
            Self.expect(surfaces, has: "http 403 other", "bedrock header")
        }
    }

    @Test func bedrockStreamException() async {
        await withInterfaceLanguage("en") {
            let exception = DXWire.bedrockFrame([(":message-type", "exception"), (":exception-type", DXS.nonASCII),
                                                 (":content-type", "application/json")], #"{"message":"\#(DXS.message)"}"#)
            let rig = DXSessionRig(.bedrock, replies: [exception])
            rig.askAndFail()
            let surfaces = rig.report()
            Self.expectNoSentinel(surfaces, "bedrock exception")
            Self.expect(surfaces, has: "stream other", "bedrock exception")
        }
    }

    @Test(arguments: [(DXS.typeWithSpaces, "other"), (DXS.tooLong, "other"), ("validation_error", "validation_error")])
    func notionCode(_ code: String, _ shown: String) async {
        await withInterfaceLanguage("en") {
            let notion = DXStub.json(400, ["object": "error", "status": 400, "code": code, "message": DXS.message])
            let rig = DXSessionRig(.anthropic, replies: [DXStub.text(500, "")], notion: notion)
            rig.run("note", "milk") {
                rig.log.heard.contains { $0.contains("@note: not saved") && ($0.contains("DXS") || $0.contains("refused \(shown)")) }
            }
            let surfaces = rig.report()
            Self.expectNoSentinel(surfaces, "notion \(shown)")
            #expect(surfaces.log.contains { $0.contains("notion refused \(shown)") },
                    "notion: not \"notion refused \(shown)\" in the log: \(surfaces.log.filter { $0.contains("@note") })")
        }
    }
}
