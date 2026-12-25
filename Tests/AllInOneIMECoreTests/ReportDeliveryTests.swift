import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

final class SentReports: @unchecked Sendable {
    private let lock = NSLock()
    private var messages: [ReportMessage] = []
    private var answers: [Bool]
    private var held: Bool

    init(answers: [Bool] = [], held: Bool = false) { (self.answers, self.held) = (answers, held) }

    var all: [ReportMessage] { lock.withLock { messages } }
    func release() { lock.withLock { held = false } }

    func take(_ message: ReportMessage) async throws {
        let succeeds = lock.withLock {
            messages.append(message)
            return answers.isEmpty ? true : answers.removeFirst()
        }
        while lock.withLock({ held }) { try await Task.sleep(for: .milliseconds(5)) }
        if !succeeds { throw SessionServicesError.unsupported }
    }
}

struct ReportDeliverySessionTests {
    static func host(_ sent: SentReports) -> FakeHost {
        var config = Config.default
        config.provider = .apple
        config.uiLanguage = "en"
        config.setOrder([Language.english])
        config.appProfiles = ["com.example.editor": AppProfile(noAI: true)]
        let fixed = config
        var services = SessionServices(converter: Converter(loadConfig: { fixed }), loadSettings: { fixed })
        services.sendReport = { try await sent.take($0) }
        let host = FakeHost(services: services)
        host.focus()
        host.type("@reportissue panel stuck")
        host.press(enterKey)
        return host
    }

    @Test func returnSendsItOnceAndNothingElseIsOpenedOrCopied() throws {
        let sent = SentReports(), host = Self.host(sent)
        #expect(host.composer.phase == .choosing && sent.all.isEmpty)
        let message = try #require(host.composer.pendingIssue).message
        host.press(enterKey)
        host.press(enterKey)
        #expect(host.settle { host.composer.phase == .idle })
        #expect(sent.all == [message] && message.title == "panel stuck")
        #expect(host.opened.isEmpty && host.copied.isEmpty && host.document.isEmpty && host.platformActions.isEmpty)
        #expect(host.noticeAlone == "Sent. Thank you for the report")
    }

    @Test func aFailureKeepsTheReportAndOffersTheOtherWays() {
        let sent = SentReports(answers: [false, true]), host = Self.host(sent)
        host.press(enterKey)
        #expect(host.settle { host.composer.phase == .choosing })
        if case .error = host.panel?.status {} else { Issue.record("\(String(describing: host.panel?.status))") }
        #expect(host.panel?.rows.map(\.text) == ["panel stuck", "Copy the report", "Post it publicly on GitHub"])
        host.press(enterKey)
        #expect(host.settle { host.composer.phase == .idle })
        #expect(sent.all.count == 2 && sent.all.first == sent.all.last)
    }

    @Test func aReportThatFailedCanBeCopied() throws {
        let sent = SentReports(answers: [false]), host = Self.host(sent)
        host.press(enterKey)
        #expect(host.settle { host.composer.phase == .choosing })
        host.press(downKey)
        host.press(enterKey)
        let copied = try #require(host.copied.last)
        #expect(copied.hasPrefix("panel stuck\n\n") && copied.contains("### Diagnostics") && host.composer.phase == .idle)
    }

    @Test func leftWhileSendingItGoesOnAndTellsHowItEnded() {
        for succeeds in [true, false] {
            let sent = SentReports(answers: [succeeds], held: true), host = Self.host(sent)
            host.press(enterKey)
            #expect(host.settle { sent.all.count == 1 })
            host.press(escKey)
            #expect(host.composer.draft == "@reportissue panel stuck")
            sent.release()
            let told = succeeds ? "Sent. Thank you for the report" : "The report wasn't sent. Please try again"
            #expect(host.settle { host.session.notice == told }, "\(String(describing: host.session.notice))")
            #expect(host.composer.draft == "@reportissue panel stuck")
        }
    }

    @Test func nothingIsSentDuringSecureInput() {
        let sent = SentReports(), host = Self.host(sent)
        host.secure = true
        host.press(enterKey)
        host.settle(timeout: 0.3) { false }
        #expect(sent.all.isEmpty)
    }
}

struct ReportMessageTests {
    static let diagnostics = IssueReport.Diagnostics(
        appVersion: "0.8.0", macOS: "26.1", architecture: "arm64", interfaceLanguage: "en", inputLanguages: ["en"], languagePacks: [],
        provider: "apple", model: nil, actionKey: "enter", customCommands: 0, plugins: 0, extensions: 0)

    @Test func itHoldsWhatThePanelListsWithNoWordsForGitHub() {
        let report = IssueReport(title: "", sentence: "", diagnostics: Self.diagnostics, facts: ["Front app: com.example.editor"])
        let body = report.message.body
        #expect((report.lines + report.facts).allSatisfy(body.contains))
        #expect(!body.contains("A screenshot helps") && !body.contains("What to do to see it again"))
        #expect(report.url.absoluteString.contains("screenshot"))
    }

    @Test func aLongReportFitsWhatTheServiceTakes() {
        let report = IssueReport(title: String(repeating: "👩‍👩‍👧‍👦", count: 200), sentence: String(repeating: "卡👩‍👩‍👧‍👦", count: 9000), diagnostics: Self.diagnostics)
        #expect(report.message.title.utf16.count <= 200 && report.message.body.utf16.count <= ReportMessage.maxBodyLength)
        #expect(report.message.body.hasSuffix("…"))
    }

    @Test func itIsPostedWithNoSignInAndARefusalIsAnError() async throws {
        let http = StubHTTP(), host = "report-\(UUID().uuidString.prefix(8).lowercased()).test"
        let json = ["Content-Type": "application/json"]
        http.register(host: host, [.init(status: 200, headers: json, chunks: [Data(#"{"id":"1"}"#.utf8)]),
                                   .init(status: 429, headers: json, chunks: [Data(#"{"error":{"type":"too_many_reports"}}"#.utf8)])])
        let message = ReportMessage(title: "候选框卡住", body: "x")
        try await ReportDelivery.send(message, baseURL: "https://\(host)", session: http.session())
        let request = try #require(http.requests(host: host).first)
        #expect(request.url?.path == "/report" && request.httpMethod == "POST")
        #expect(request.value(forHTTPHeaderField: "Authorization") == nil)
        #expect(try JSONDecoder().decode(ReportMessage.self, from: Data(RedactionTests.body(request).utf8)) == message)
        await #expect(throws: (any Error).self) {
            try await ReportDelivery.send(message, baseURL: "https://\(host)", session: http.session())
        }
    }
}
