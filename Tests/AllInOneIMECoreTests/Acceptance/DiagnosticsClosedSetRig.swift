import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

final class DXStub: Sendable {
    typealias Reply = StubURLProtocol.Response
    let server = StubHTTP()

    func serve(_ host: String, _ replies: [Reply]) { server.register(host: host, replies) }
    func session() -> URLSession { server.session() }
    func requests(_ host: String) -> [URLRequest] { server.requests(host: host) }

    static func host(_ name: String) -> String { "dxs-\(name)-\(UUID().uuidString.prefix(8).lowercased()).test" }

    static func json(_ status: Int, _ object: Any, headers: [String: String] = [:]) -> Reply {
        let data = (try? JSONSerialization.data(withJSONObject: object, options: [.sortedKeys])) ?? Data()
        return Reply(status: status, headers: ["Content-Type": "application/json"].merging(headers) { $1 }, chunks: [data])
    }

    static func text(_ status: Int, _ body: String, type: String = "text/plain") -> Reply {
        Reply(status: status, headers: ["Content-Type": type], chunks: [Data(body.utf8)])
    }

    static func events(_ lines: [Any]) -> Reply {
        let body = lines.map { line -> String in
            if let text = line as? String { return text + "\n\n" }
            let data = (try? JSONSerialization.data(withJSONObject: line, options: [.sortedKeys])) ?? Data()
            return "data: " + String(decoding: data, as: UTF8.self) + "\n\n"
        }.joined()
        return Reply(status: 200, headers: ["Content-Type": "text/event-stream"], chunks: [Data(body.utf8)])
    }
}

enum DXS {
    static let typeWithSpaces = "DXSTYPE01 rate limited for Alex Chen"
    static let code = "DXSCODE02 alex.chen@example.com"
    static let message = "DXSMSG03 the server says: your text was 'hello'"
    static let param = "DXSPARAM04"
    static let nested = "DXSNEST05 inside an object"
    static let header = "DXSHDR06 from a header"
    static let plainBody = "DXSPLAIN07 Bad Gateway from a proxy"
    static let html = "<html><body>DXSHTML08 Service Unavailable</body></html>"
    static let oversized = "DXSBIG09" + String(repeating: "x", count: 60_000)
    static let newline = "DXSNL10\nsecond line"
    static let quotes = #"DXSQ11 "quoted" and 'single'"#
    static let urlSpecial = "DXSURL12&title=x#frag?y=%20+/"
    static let nonASCII = "DXSUNI13é中文😀"
    static let tooLong = "DXSLONG14_" + String(repeating: "a", count: 31)
    static let echo = "Meet Robin Lee DXSECHO15 at noon"
    static let status = "DXSSTAT16 not a number"
    static let title = "DXSTITLE17 Upstream said no"
    static let errorCode = "DXSERRC18 event stream error"
    static let pastLimit = "DXSPAST19" + String(repeating: "y", count: 70_000)
    static let key = "sk-DXSKEY20-0123456789abcdef"
    static let accessKeyID = "AKIAIOSFODNN7EXAMPLE"

    static let markers = ["DXSTYPE01", "DXSCODE02", "DXSMSG03", "DXSPARAM04", "DXSNEST05", "DXSHDR06", "DXSPLAIN07",
                          "DXSHTML08", "DXSBIG09", "DXSNL10", "DXSQ11", "DXSURL12", "DXSUNI13", "DXSLONG14", "DXSECHO15",
                          "DXSSTAT16", "DXSTITLE17", "DXSERRC18", "DXSPAST19", "DXSKEY20"]

    static func found(in texts: [String: [String]]) -> [String] {
        var hits: [String] = []
        for (surface, lines) in texts.sorted(by: { $0.key < $1.key }) {
            for line in lines {
                let readings = [line, line.removingPercentEncoding ?? line, ReportDraftRig.unescaped(line)]
                for marker in markers where readings.contains(where: { $0.contains(marker) }) {
                    hits.append("\(marker) in \(surface): \(line.prefix(160))")
                }
            }
        }
        return hits
    }
}

struct DXSurfaces {
    var log: [String] = []
    var trace: [String] = []
    var prompt: [String] = []
    var url: [String] = []
    var sent: [String] = []

    var all: [String: [String]] { ["log": log, "trace": trace, "prompt": prompt, "url": url, "sent": sent] }

    static func report(trace: [String]) -> (prompt: String, url: String) {
        let diagnostics = IssueReport.Diagnostics(config: .default, appVersion: "0.7.9", macOS: "26.1", architecture: "arm64",
                                                  interfaceLanguage: "en", languagePacks: [], plugins: 0, extensions: 0)
        let report = IssueDraft.template(sentence: "", context: IssueDraft.Context(trace: trace, frontApp: "com.example.notes"),
                                         diagnostics: diagnostics)
        return (IssueDraft.prompt(for: report), report.url.absoluteString)
    }

    static func of(_ error: Error) -> (kind: String, surfaces: DXSurfaces) {
        let kind = InputSession.errorKind(error)
        let recorder = ReportTraceRecorder()
        recorder.record(.aiStarted, at: 1)
        recorder.record(.aiFailed(kind), at: 2)
        let trace = recorder.trace.lines(at: 3)
        let (prompt, url) = report(trace: trace)
        return (kind, DXSurfaces(log: ["conversion 1 failed: \(kind)"], trace: trace, prompt: [prompt], url: [url]))
    }
}

final class DXLog: @unchecked Sendable {
    private let lines = Locked<[String]>(initialState: [])
    private var stop: (@Sendable () -> Void)?

    init() {
        let lines = lines
        stop = CoreLog.listen { message in lines.withLock { $0.append(message) } }
    }

    deinit { stop?() }

    var heard: [String] { lines.withLock { $0 } }
    func end() { stop?(); stop = nil }
}

enum DXWire {
    static let body = ConverseRequest(system: [.init("You are the writing assistant.")],
                                      messages: [.init(role: "user", text: DXS.echo)], inferenceConfig: .init(maxTokens: 100))

    static func error(_ provider: Provider, _ reply: DXStub.Reply, key: String = DXS.key) async throws -> Error? {
        if provider == .bedrock { return try await bedrockError(reply) }
        let stub = DXStub()
        defer { withExtendedLifetime(stub) {} }
        let host = DXStub.host(provider.rawValue)
        stub.serve(host, [reply])
        let settings = ProviderSettings(model: "dxs-model", baseURL: "https://\(host)" + (provider == .openai ? "/v1" : ""))
        let request = try HTTPProviders.makeRequest(body, provider: provider, settings: settings, key: key,
                                                    maxTokens: 100, timeout: 10)
        do {
            for try await _ in SSEStream.events(request, provider: provider, session: stub.session()) {}
        } catch {
            return error
        }
        return nil
    }

    static func bedrockError(_ reply: DXStub.Reply, accessKeyID: String = DXS.accessKeyID) async throws -> Error? {
        let stub = DXStub()
        defer { withExtendedLifetime(stub) {} }
        let region = "dxs-\(UUID().uuidString.prefix(8).lowercased())"
        stub.serve("bedrock-runtime.\(region).amazonaws.com", [reply])
        let stream = BedrockClient.converseStream(body, modelId: "dxs.model-v1", region: region,
                                                  credentials: AWSCredentials(accessKeyId: accessKeyID, secretAccessKey: "s"),
                                                  timeout: 10, session: stub.session())
        do {
            for try await _ in stream {}
        } catch {
            return error
        }
        return nil
    }

    static func notionError(_ reply: DXStub.Reply, token: String = DXNotion.token) async -> Error? {
        let stub = DXStub()
        defer { withExtendedLifetime(stub) {} }
        stub.serve(NotionAPI.host, [reply])
        let target = NotionTarget(id: DXNotion.pageID, kind: .page, title: "Journal")
        do {
            _ = try await NotionDestination(target: target, token: token, session: stub.session())
                .save(NoteDraft(text: "milk"))
        } catch {
            return error
        }
        return nil
    }

    static func bedrockFrame(_ headers: [(String, String)], _ payload: String) -> DXStub.Reply {
        DXStub.Reply(status: 200, headers: ["Content-Type": "application/vnd.amazon.eventstream"],
                     chunks: [Data(AWSAccEventStream.frame(headers, payload))])
    }
}

enum DXNotion {
    static let pageID = "1f2e3d4c5b6a49788796a5b4c3d2e1f0"
    static let token = "secret_dxsNotionToken0000000000"

    static func settings() -> NoteSettings {
        NoteSettings(destination: .notion, notion: NotionTarget(id: pageID, kind: .page, title: "Journal"))
    }
}
