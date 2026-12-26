import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

final class ReportDraftClock: @unchecked Sendable {
    private let lock = NSLock()
    private var value: TimeInterval = 5000
    var now: TimeInterval { lock.withLock { value } }
    func advance(_ seconds: TimeInterval) { lock.withLock { value += seconds } }
}

final class ReportDraftService: @unchecked Sendable {
    struct Refused: Error {}

    private let lock = NSLock()
    private var received: [ReportMessage] = []
    private var refusals: Int
    private var held: Bool

    init(refusals: Int = 0, held: Bool = false) { (self.refusals, self.held) = (refusals, held) }

    var messages: [ReportMessage] { lock.withLock { received } }
    var texts: [String] { messages.map { $0.title + "\n" + $0.body } }
    func answer() { lock.withLock { held = false } }

    func take(_ message: ReportMessage) async throws {
        let refused = lock.withLock {
            received.append(message)
            guard refusals > 0 else { return false }
            refusals -= 1
            return true
        }
        while lock.withLock({ held }) { try await Task.sleep(for: .milliseconds(5)) }
        if refused { throw Refused() }
    }
}

enum ReportDraftAnswer {
    case draft(String)
    case httpError(Int)
    case unanswered
}

struct ReportDraftRig {
    let host: FakeHost
    let http = StubHTTP()
    let engine: FakeEngine
    let clock: ReportDraftClock
    let providerHost: String
    let config: Config
    let service: ReportDraftService

    static let app = "com.example.notes"
    static let draft = """
        Title: Candidates disappear after picking one

        ### What happened

        The candidate panel closed after a candidate was picked.

        ### Steps to reproduce

        1. Type pinyin
        2. Pick the first candidate

        ### What you expected

        The panel should stay usable.
        """

    init(_ name: String = #function, app: String? = ReportDraftRig.app, answer: ReportDraftAnswer = .draft(ReportDraftRig.draft),
         problems: [String] = [], screenshot: ReportScreenshot = .none, english: Bool = true, uiLanguage: String = "en",
         service: ReportDraftService = ReportDraftService(), change: (inout Config) -> Void = { _ in }) {
        self.init(name, app: app, answers: [answer], problems: problems, screenshot: screenshot, english: english,
                  uiLanguage: uiLanguage, service: service, change: change)
    }

    init(_ name: String = #function, app: String? = ReportDraftRig.app, answers: [ReportDraftAnswer],
         problems: [String] = [], screenshot: ReportScreenshot = .none, english: Bool = true, uiLanguage: String = "en",
         service: ReportDraftService = ReportDraftService(), change: (inout Config) -> Void = { _ in }) {
        self.service = service
        providerHost = "report-draft-\(UUID().uuidString.prefix(8).lowercased()).test"
        if answers.contains(where: { if case .unanswered = $0 { true } else { false } }) {
            http.register(host: providerHost, [])
        } else {
            http.register(host: providerHost, answers.map(Self.response))
        }
        var config = Config.default
        config.uiLanguage = uiLanguage
        config.setOrder([Language.chinese, .english])
        config.provider = .anthropic
        config.anthropic.baseURL = "https://\(providerHost)"
        config.anthropic.model = "claude-haiku-4-5"
        config.redaction = RedactionSettings(enabled: false)
        change(&config)
        let fixed = config
        self.config = fixed
        let converter = Converter(client: BedrockClient(session: http.session()), loadConfig: { fixed },
                                  loadCredentials: { _ in throw ProviderError.missingKey(.bedrock) },
                                  loadKey: { _, _ in "sk-test" }, loadJargon: { _ in [] }, hasAWSProfile: { _ in false })
        let clock = ReportDraftClock()
        clock.advance(Double(abs(name.hashValue % 1000)))
        self.clock = clock
        var services = SessionServices(converter: converter, loadSettings: { fixed })
        services.uptime = { clock.now }
        services.recentProblems = { problems }
        services.reportScreenshot = { _ in screenshot }
        services.sendReport = { try await service.take($0) }
        let engine = FakeEngine()
        self.engine = engine
        services.levelOne = { .engine(engine) }
        let composer = Composer(engine: engine, actionKey: .enter)
        composer.setInputMode(english ? .english : .chinese)
        composer.issueDiagnostics = {
            IssueReport.Diagnostics(config: fixed, appVersion: "0.7.8", macOS: "26.1", architecture: "arm64",
                                    interfaceLanguage: "en", languagePacks: ["zh-pinyin 1.0.0"], plugins: 0, extensions: 0)
        }
        host = FakeHost(services: services, composer: composer)
        host.app = app
        host.appTypesKeys = true
        host.focus()
        composer.setInputMode(english ? .english : .chinese)
    }

    var composer: Composer { host.composer }

    static func response(_ answer: ReportDraftAnswer) -> StubURLProtocol.Response {
        switch answer {
        case let .draft(text):
            return .init(status: 200, headers: ["Content-Type": "text/event-stream"], chunks: [RedactionTests.claudeAnswer(text)])
        case let .httpError(status):
            return .init(status: status, headers: ["Content-Type": "application/json"],
                         chunks: [Data(#"{"type":"error","error":{"type":"api_error","message":"boom"}}"#.utf8)])
        case .unanswered:
            return .init(status: 200, headers: [:], chunks: [])
        }
    }

    func type(_ text: String, every seconds: TimeInterval = 0.2) {
        for character in text {
            clock.advance(seconds)
            host.type(String(character))
        }
    }

    func press(_ key: KeyEvent) {
        clock.advance(0.2)
        host.press(key)
    }

    func report(_ sentence: String = "") {
        clock.advance(1)
        if let last = host.document.last, !last.isNewline { host.document += "\n" }
        host.type("@reportissue" + (sentence.isEmpty ? "" : " " + sentence))
        host.press(FakeHost.enter)
    }

    @discardableResult
    func settle(timeout: TimeInterval = FakeHost.patience) -> Bool {
        host.settle(timeout: timeout) {
            if case .translating = composer.phase { return false }
            return true
        }
    }

    static func chooseGitHub(_ host: FakeHost) {
        let last = (host.panel?.rows.count ?? 0) - 1
        for _ in 0..<max(last, 0) where host.panel?.highlighted != last { host.press(FakeHost.down) }
        let row = host.panel?.rows.last
        #expect(last > 0 && host.panel?.highlighted == last && row?.text.contains("GitHub") == true,
                "GitHub's row isn't the last one, chosen with ↓: \(host.panel?.rows.map(\.text) ?? [])")
    }

    func chooseGitHub() { Self.chooseGitHub(host) }

    func open() {
        chooseGitHub()
        host.press(FakeHost.enter)
    }

    @discardableResult
    func send() -> Bool {
        host.press(FakeHost.enter)
        return settle()
    }

    var requests: [URLRequest] { http.requests(host: providerHost) }
    var requestBodies: [String] { requests.map { RedactionTests.body($0) } }
    var requestTexts: [String] { requestBodies.map(Self.unescaped) }

    var issuePages: [String] { host.opened.filter { $0.hasPrefix(IssueReport.newIssueAddress) } }

    var openedIssue: (title: String, body: String)? {
        guard let page = issuePages.last, let parts = URLComponents(string: page) else { return nil }
        let items = parts.queryItems ?? []
        return (items.first { $0.name == "title" }?.value ?? "", items.first { $0.name == "body" }?.value ?? "")
    }

    var traceLines: [String] { host.session.services.reportTrace.trace.lines(at: clock.now) }
    var traceEntries: [ReportTrace.Entry] { host.session.services.reportTrace.trace.entries }

    var pictureSteps: [ReportPicture] {
        host.platformActions.compactMap { if case let .reportPicture(step) = $0 { step } else { nil } }
    }

    static func texts(_ model: PanelModel?) -> [String] {
        guard let model else { return [] }
        var found: [String] = []
        func walk(_ value: Any) {
            if let text = value as? String {
                found.append(text)
                return
            }
            for child in Mirror(reflecting: value).children { walk(child.value) }
        }
        walk(model)
        return found
    }

    var panels: [PanelModel] { host.outputs.compactMap { if case let .panel(model) = $0 { model } else { nil } } }

    static func unescaped(_ json: String) -> String {
        var text = json.replacingOccurrences(of: "\\n", with: "\n").replacingOccurrences(of: "\\\"", with: "\"")
            .replacingOccurrences(of: "\\/", with: "/").replacingOccurrences(of: "\\t", with: "\t")
        while let range = text.range(of: #"\\u[0-9a-fA-F]{4}"#, options: .regularExpression),
              let scalar = UInt32(text[range].dropFirst(2), radix: 16).flatMap(Unicode.Scalar.init) {
            text.replaceSubrange(range, with: String(Character(scalar)))
        }
        return text
    }
}
