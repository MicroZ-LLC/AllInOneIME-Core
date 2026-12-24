import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

final class AuditOpenStreamProtocol: URLProtocol, @unchecked Sendable {
    enum Step: Sendable {
        case send(String)
        case pause(TimeInterval)
    }

    struct Script: Sendable {
        var status = 200
        var contentType = "text/event-stream"
        var headers: [String: String] = [:]
        var steps: [Step]
        var finishes = false
    }

    private static let scripts = Locked(initialState: [String: Script]())

    static func serve(_ host: String, method: String = "", _ script: Script) {
        scripts.withLock { $0["\(host) \(method)"] = script }
    }

    static func session() -> URLSession {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [AuditOpenStreamProtocol.self]
        return URLSession(configuration: configuration)
    }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        guard let url = request.url, let host = url.host else { return }
        let body = (try? JSONSerialization.jsonObject(with: Self.body(of: request))) as? [String: Any]
        let method = body?["method"] as? String ?? ""
        let script = Self.scripts.withLock { $0["\(host) \(method)"] }
        #if canImport(Darwin)
        let stub = self
        #else
        nonisolated(unsafe) let stub = self
        #endif
        Thread { stub.play(script, url: url, host: host) }.start()
    }

    private func play(_ script: Script?, url: URL, host: String) {
        guard let script else {
            client?.urlProtocol(self, didFailWithError: URLError(.cannotFindHost))
            return
        }
        guard let response = HTTPURLResponse(url: url, statusCode: script.status, httpVersion: "HTTP/1.1",
                                             headerFields: script.headers.merging(["Content-Type": script.contentType]) { $1 })
        else { return }
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        for step in script.steps {
            switch step {
            case let .send(text): client?.urlProtocol(self, didLoad: Data(text.utf8))
            case let .pause(seconds): Thread.sleep(forTimeInterval: seconds)
            }
        }
        if script.finishes { client?.urlProtocolDidFinishLoading(self) }
    }

    override func stopLoading() {}

    static func body(of request: URLRequest) -> Data {
        if let body = request.httpBody { return body }
        guard let stream = request.httpBodyStream else { return Data() }
        stream.open()
        defer { stream.close() }
        var data = Data()
        var buffer = [UInt8](repeating: 0, count: 4096)
        while true {
            let count = stream.read(&buffer, maxLength: buffer.count)
            if count <= 0 { break }
            data.append(buffer, count: count)
        }
        return data
    }
}

struct AuditStreamEndAcceptanceTests {
    struct Read {
        var events: [BedrockStreamEvent] = []
        var ended: Result<Void, any Error>?
        var text: String { events.reduce(into: "") { text, event in _ = event.apply(to: &text) } }
    }

    func readStream(_ provider: Provider, host: String, path: String, _ steps: [AuditOpenStreamProtocol.Step],
              deadline: TimeInterval = FakeHost.patience) async throws -> Read {
        AuditOpenStreamProtocol.serve(host, AuditOpenStreamProtocol.Script(steps: steps))
        var request = URLRequest(url: try #require(URL(string: "https://\(host)\(path)")), timeoutInterval: 5 * FakeHost.patience)
        request.httpMethod = "POST"
        request.httpBody = Data(#"{"stream":true}"#.utf8)
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("text/event-stream", forHTTPHeaderField: "Accept")
        let stream = SSEStream.events(request, provider: provider, session: AuditOpenStreamProtocol.session())
        let state = Locked(initialState: Read())
        let reader = Task {
            do {
                for try await event in stream { state.withLock { $0.events.append(event) } }
                state.withLock { $0.ended = .success(()) }
            } catch {
                state.withLock { $0.ended = .failure(error) }
            }
        }
        let end = Date().addingTimeInterval(deadline)
        while state.withLock({ $0.ended == nil }), Date() < end { try await Task.sleep(nanoseconds: 20_000_000) }
        if state.withLock({ $0.ended == nil }) { reader.cancel() }
        return state.withLock { $0 }
    }

    func expectEndedByItself(_ read: Read, _ provider: Provider) {
        switch read.ended {
        case nil: Issue.record("\(provider)'s stream never ended, with the connection left open: \(read.events)")
        case let .failure(error)?: Issue.record("\(provider)'s stream ended with an error: \(error)")
        case .success?: break
        }
    }

    func expectEndedAfterTheStop(_ read: Read, within grace: TimeInterval, _ provider: Provider) {
        expectEndedByItself(read, provider)
        #expect(SSEStream.afterStop < grace, "\(provider)'s stream waits \(SSEStream.afterStop) s for more after its stop")
    }

    static func host(_ name: String) -> String { "audit-sse-\(name)-\(UUID().uuidString.prefix(8).lowercased()).test" }

    @Test(.timeLimit(.minutes(2)))
    func claudeAPIStreamEndsAtMessageStop() async throws {
        let host = Self.host("anthropic")
        let read = try await readStream(.anthropic, host: host, path: "/v1/messages", [
            .send("event: message_start\ndata: {\"type\":\"message_start\",\"message\":{\"id\":\"msg_audit\",\"type\":\"message\",\"role\":\"assistant\",\"content\":[],\"model\":\"claude-test\",\"usage\":{\"input_tokens\":12,\"output_tokens\":1}}}\n\n"),
            .send("event: content_block_start\ndata: {\"type\":\"content_block_start\",\"index\":0,\"content_block\":{\"type\":\"text\",\"text\":\"\"}}\n\n"),
            .send("event: content_block_delta\ndata: {\"type\":\"content_block_delta\",\"index\":0,\"delta\":{\"type\":\"text_delta\",\"text\":\"Hello\"}}\n\n"),
            .send("event: content_block_stop\ndata: {\"type\":\"content_block_stop\",\"index\":0}\n\n"),
            .send("event: message_delta\ndata: {\"type\":\"message_delta\",\"delta\":{\"stop_reason\":\"end_turn\",\"stop_sequence\":null},\"usage\":{\"output_tokens\":5}}\n\n"),
            .send("event: message_stop\ndata: {\"type\":\"message_stop\"}\n\n"),
        ])
        #expect(read.text == "Hello")
        #expect(read.events.contains(.messageStop(reason: "end_turn")), "\(read.events)")
        expectEndedByItself(read, .anthropic)
    }

    @Test(.timeLimit(.minutes(2)))
    func claudeAPIMessageStopAloneEndsTheStream() async throws {
        let host = Self.host("anthropic-stop")
        let read = try await readStream(.anthropic, host: host, path: "/v1/messages", [
            .send("event: content_block_delta\ndata: {\"type\":\"content_block_delta\",\"index\":0,\"delta\":{\"type\":\"text_delta\",\"text\":\"Hello\"}}\n\n"),
            .send("event: message_stop\ndata: {\"type\":\"message_stop\"}\n\n"),
        ])
        #expect(read.text == "Hello" && !read.events.contains(where: \.isStop), "\(read.events)")
        expectEndedByItself(read, .anthropic)
    }

    @Test(.timeLimit(.minutes(2)))
    func geminiStreamEndsAfterTheFinishReason() async throws {
        let host = Self.host("gemini")
        let read = try await readStream(.gemini, host: host, path: "/v1beta/models/gemini-test:streamGenerateContent?alt=sse", [
            .send("data: {\"candidates\":[{\"content\":{\"parts\":[{\"text\":\"Hello\"}],\"role\":\"model\"},\"index\":0}]}\n\n"),
            .send("data: {\"candidates\":[{\"content\":{\"parts\":[{\"text\":\" there\"}],\"role\":\"model\"},\"finishReason\":\"STOP\",\"index\":0}],\"usageMetadata\":{\"promptTokenCount\":12,\"candidatesTokenCount\":5}}\n\n"),
        ])
        #expect(read.text == "Hello there")
        #expect(read.events.contains(.messageStop(reason: "stop")), "\(read.events)")
        expectEndedAfterTheStop(read, within: 3, .gemini)
    }

    @Test(.timeLimit(.minutes(2)))
    func openAICompatibleStreamEndsAfterTheFinishReasonWithoutDone() async throws {
        let host = Self.host("openai")
        let read = try await readStream(.openai, host: host, path: "/v1/chat/completions", [
            .send("data: {\"id\":\"c1\",\"object\":\"chat.completion.chunk\",\"choices\":[{\"index\":0,\"delta\":{\"role\":\"assistant\",\"content\":\"Hello\"},\"finish_reason\":null}]}\n\n"),
            .send("data: {\"id\":\"c1\",\"object\":\"chat.completion.chunk\",\"choices\":[{\"index\":0,\"delta\":{},\"finish_reason\":\"stop\"}]}\n\n"),
        ])
        #expect(read.text == "Hello")
        #expect(read.events.contains(.messageStop(reason: "stop")), "\(read.events)")
        expectEndedAfterTheStop(read, within: 3, .openai)
    }

    @Test(.timeLimit(.minutes(2)))
    func openAICompatibleUsageAfterTheFinishReasonIsStillRead() async throws {
        let host = Self.host("openai-usage")
        let read = try await readStream(.openai, host: host, path: "/v1/chat/completions", [
            .send("data: {\"id\":\"c2\",\"object\":\"chat.completion.chunk\",\"choices\":[{\"index\":0,\"delta\":{\"role\":\"assistant\",\"content\":\"Hi\"},\"finish_reason\":null}]}\n\n"),
            .send("data: {\"id\":\"c2\",\"object\":\"chat.completion.chunk\",\"choices\":[{\"index\":0,\"delta\":{},\"finish_reason\":\"stop\"}]}\n\n"),
            .pause(0.1),
            .send("data: {\"id\":\"c2\",\"object\":\"chat.completion.chunk\",\"choices\":[],\"usage\":{\"prompt_tokens\":12,\"completion_tokens\":5,\"total_tokens\":17}}\n\n"),
        ])
        #expect(read.text == "Hi")
        #expect(read.events.contains(.messageStop(reason: "stop")), "\(read.events)")
        #expect(read.events.contains(.metadata(latencyMs: nil, inputTokens: 12, outputTokens: 5)), "\(read.events)")
        expectEndedAfterTheStop(read, within: 3, .openai)
    }

    @Test(.timeLimit(.minutes(2)))
    func hostedServiceStreamEndsAfterItsStop() async throws {
        let host = Self.host("hosted")
        let read = try await readStream(.hosted, host: host, path: "/chat", [
            .send("data: {\"text\":\"Hello\"}\n\n"),
            .send("data: {\"stop\":\"end_turn\"}\n\n"),
        ])
        #expect(read.text == "Hello")
        #expect(read.events.contains(.messageStop(reason: "end_turn")), "\(read.events)")
        expectEndedAfterTheStop(read, within: 3, .hosted)
    }
}

struct AuditMCPStreamableHTTPAcceptanceTests {
    @Test(.timeLimit(.minutes(1)))
    func toolsListedOverEventStreamsLeftOpenArriveAtOnce() async throws {
        let host = "audit-mcp-\(UUID().uuidString.prefix(8).lowercased()).test"
        let initialized = #"{"jsonrpc":"2.0","id":1,"result":{"protocolVersion":"2025-06-18","capabilities":{"tools":{}},"serverInfo":{"name":"audit-docs","version":"1.0.0"}}}"#
        let tools = #"{"jsonrpc":"2.0","id":2,"result":{"tools":[{"name":"search_docs","description":"Search","inputSchema":{"type":"object"},"annotations":{"readOnlyHint":true}},{"name":"write_doc","description":"Write","inputSchema":{"type":"object"}}]}}"#
        AuditOpenStreamProtocol.serve(host, method: "initialize", .init(headers: ["Mcp-Session-Id": "audit-session-1"],
                                                                        steps: [.send("event: message\ndata: \(initialized)\n\n")]))
        AuditOpenStreamProtocol.serve(host, method: "notifications/initialized",
                                      .init(status: 202, contentType: "application/json", steps: [], finishes: true))
        AuditOpenStreamProtocol.serve(host, method: "tools/list", .init(steps: [.send("event: message\ndata: \(tools)\n\n")]))
        let server = MCPServer(name: "docs", transport: .http(url: "https://\(host)/mcp", headers: [:], sse: false))

        let started = Date()
        let listing = Task {
            try await MCPToolList.list(server, session: AuditOpenStreamProtocol.session(), timeout: .seconds(10))
        }
        let result = await AuditDeadline.result(of: listing, within: 15)
        let waited = Date().timeIntervalSince(started)
        switch result {
        case nil:
            listing.cancel()
            Issue.record("the tool list was still waiting 15 s later, past its own 10 s timeout")
        case let .failure(error):
            Issue.record("the tool list failed after \(String(format: "%.1f", waited)) s: \(error)")
        case let .success(listed):
            #expect(listed == [MCPTool(name: "search_docs", readOnly: true), MCPTool(name: "write_doc", readOnly: false)])
            #expect(waited < 3, "the tools came \(String(format: "%.1f", waited)) s after the list was asked for")
        }
    }
}
