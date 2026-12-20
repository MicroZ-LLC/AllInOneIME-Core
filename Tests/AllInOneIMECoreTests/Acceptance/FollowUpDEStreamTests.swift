import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import Testing
@testable import AllInOneIMECore

struct FollowUpDEStreamTests {
    static let key = "sk-test-followup-d4-NOT-A-REAL-KEY-0000"
    static let message = "The server had an error while processing your request (follow-up D4)"
    static let text = #"data: {"id":"chatcmpl-d4","object":"chat.completion.chunk","choices":[{"index":0,"delta":{"role":"assistant","content":"Hello"},"finish_reason":null}]}"#
        + "\n\n"
    static let stop = #"data: {"id":"chatcmpl-d4","object":"chat.completion.chunk","choices":[{"index":0,"delta":{},"finish_reason":"stop"}]}"#
        + "\n\n"

    struct Shape: Sendable, CustomTestStringConvertible {
        var name: String
        var object: String
        var says: [String]
        var testDescription: String { name }
    }

    static let shapes: [Shape] = [
        Shape(name: "error-object",
              object: #"{"error":{"message":"\#(message)","type":"server_error","param":null,"code":null}}"#,
              says: [message]),
        Shape(name: "problem-object", object: #"{"title":"Bad Gateway","detail":"\#(message)","status":502}"#,
              says: ["502", message]),
    ]

    struct Outcome {
        var events: [BedrockStreamEvent] = []
        var ended: Result<Void, any Error>?
        var text: String { events.reduce(into: "") { text, event in _ = event.apply(to: &text) } }
    }

    static func read(_ stream: AsyncThrowingStream<BedrockStreamEvent, Error>) async throws -> Outcome {
        let state = Locked(initialState: Outcome())
        let reader = Task {
            do {
                for try await event in stream { state.withLock { $0.events.append(event) } }
                state.withLock { $0.ended = .success(()) }
            } catch {
                state.withLock { $0.ended = .failure(error) }
            }
        }
        let end = Date().addingTimeInterval(10)
        while state.withLock({ $0.ended == nil }), Date() < end { try await Task.sleep(nanoseconds: 20_000_000) }
        if state.withLock({ $0.ended == nil }) { reader.cancel() }
        return state.withLock { $0 }
    }

    static func expectError(_ outcome: Outcome, says: [String], _ what: String) {
        guard let ended = outcome.ended else {
            Issue.record("\(what): the stream was still open 10 s after the service's last bytes: \(outcome.events)")
            return
        }
        guard case let .failure(error) = ended else {
            Issue.record("\(what): the stream ended normally; the error object sent after the answer was lost: \(outcome.events)")
            return
        }
        let shown = OpenAIStreamErrorsAcceptanceTests.shown(error)
        for part in says { #expect(shown.contains(part), "\(what): the error shown is \(shown) (\(error))") }
        #expect(shown.contains("OpenAI-compatible") && !shown.contains("Bedrock"), "\(what): \(shown)")
    }

    let body = ConverseRequest(system: [.init("Rewrite what the user typed.")],
                               messages: [.init(role: "user", text: "followup-d4 typed text")],
                               inferenceConfig: .init(maxTokens: 300, temperature: nil))

    @Test(.timeLimit(.minutes(1)), arguments: shapes)
    func anErrorObjectWithoutALineBreakAfterTheFinishReasonEndsTheStream(_ shape: Shape) async throws {
        let host = AuditStreamEndAcceptanceTests.host("d4-\(shape.name)")
        AuditOpenStreamProtocol.serve(host, .init(steps: [.send(Self.text), .send(Self.stop), .send(shape.object)]))
        let request = try HTTPProviders.makeRequest(body, provider: .openai,
                                                    settings: ProviderSettings(model: "d4-model", baseURL: "https://\(host)/v1"),
                                                    key: Self.key, maxTokens: 300, timeout: 60)
        let outcome = try await Self.read(SSEStream.events(request, provider: .openai, session: AuditOpenStreamProtocol.session()))
        #expect(outcome.text == "Hello", "\(outcome.events)")
        Self.expectError(outcome, says: shape.says, shape.name)
    }

    @Test(.timeLimit(.minutes(1)), arguments: shapes)
    func theSameObjectWithALineBreakIsAnError(_ shape: Shape) async throws {
        let host = AuditStreamEndAcceptanceTests.host("d4-line-\(shape.name)")
        AuditOpenStreamProtocol.serve(host, .init(steps: [.send(Self.text), .send(Self.stop), .send(shape.object + "\n")]))
        let request = try HTTPProviders.makeRequest(body, provider: .openai,
                                                    settings: ProviderSettings(model: "d4-model", baseURL: "https://\(host)/v1"),
                                                    key: Self.key, maxTokens: 300, timeout: 60)
        let outcome = try await Self.read(SSEStream.events(request, provider: .openai, session: AuditOpenStreamProtocol.session()))
        #expect(outcome.text == "Hello", "\(outcome.events)")
        Self.expectError(outcome, says: shape.says, "\(shape.name) with a line break")
    }

    @Test(.timeLimit(.minutes(1)))
    func theErrorReachesTheCaller() async throws {
        let host = AuditStreamEndAcceptanceTests.host("d4-client")
        let shape = Self.shapes[0]
        AuditOpenStreamProtocol.serve(host, .init(steps: [.send(Self.text), .send(Self.stop), .send(shape.object)]))
        var config = Config.default
        config.uiLanguage = "en"
        config.provider = .openai
        config.timeoutSeconds = 60
        config.openai = ProviderSettings(model: "d4-model", baseURL: "https://\(host)/v1", effort: "")
        let client = ChatClient(bedrock: BedrockClient(session: AuditOpenStreamProtocol.session()))
        let stream = client.stream(body, config: config,
                                   loadCredentials: { _ in throw BedrockError.invalidResponse("no AWS here") },
                                   loadKey: { _, _ in Self.key })
        let outcome = try await Self.read(stream)
        #expect(outcome.text == "Hello", "\(outcome.events)")
        Self.expectError(outcome, says: shape.says, "ChatClient")
    }
}
