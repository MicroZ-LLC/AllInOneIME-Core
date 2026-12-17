import Foundation
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

// Acceptance tests for row 6 of the 0.7.9 quality plan, written from the decision, not from a fix: diagnostics carry no
// text from outside. An error's type or code goes on to the log, the trace, the draft's prompt and the issue's address
// only when it matches `^[A-Za-z0-9_.:-]{1,40}$`; anything else is the literal `other`. (The rig: DiagnosticsClosedSetRig.)
//
// Here every error arm of every provider and of Notion, read from a stub server by the product's own client, then put
// through the functions the session puts it through (`InputSession.errorKind`, the trace, `IssueDraft.prompt`,
// `IssueReport.url`). DiagnosticsClosedSetSessionTests does it end to end in a session for a few of them.

/// What a case's kind must say where its type goes: `other`, the server's own short code, or nothing from the server.
enum DXExpected: Equatable {
    case other
    case code(String)
    /// The server sent no type: nothing of its is in the kind (a control: these pass today).
    case none
}

struct DXCase {
    let name: String
    let provider: Provider?  // nil: Notion
    let reply: DXStub.Reply
    let expected: DXExpected
}

@Suite(.serialized)
struct DiagnosticsClosedSetAcceptanceTests {
    static func anthropic(_ status: Int, _ error: [String: Any]) -> DXStub.Reply {
        DXStub.json(status, ["type": "error", "error": error])
    }

    static func errorObject(_ status: Int, _ error: [String: Any]) -> DXStub.Reply { DXStub.json(status, ["error": error]) }

    /// An HTTP error's body (the status isn't 200).
    static let httpCases: [DXCase] = [
        DXCase(name: "anthropic type with spaces", provider: .anthropic,
               reply: anthropic(400, ["type": DXS.typeWithSpaces, "message": DXS.message, "param": DXS.param]), expected: .other),
        DXCase(name: "anthropic type that echoes the request", provider: .anthropic,
               reply: anthropic(400, ["type": DXS.echo, "message": DXS.echo]), expected: .other),
        DXCase(name: "anthropic type that echoes the key", provider: .anthropic,
               reply: anthropic(401, ["type": DXS.key, "message": DXS.key]), expected: .other),
        DXCase(name: "anthropic oversized type", provider: .anthropic,
               reply: anthropic(400, ["type": DXS.oversized, "message": DXS.message]), expected: .other),
        DXCase(name: "anthropic legitimate rate_limit_error", provider: .anthropic,
               reply: anthropic(429, ["type": "rate_limit_error", "message": DXS.message]), expected: .code("rate_limit_error")),
        DXCase(name: "anthropic non-JSON body", provider: .anthropic, reply: DXStub.text(503, DXS.html, type: "text/html"),
               expected: .none),
        DXCase(name: "anthropic body past the 64 KB read", provider: .anthropic,
               reply: DXStub.text(400, #"{"error":{"type":""# + DXS.pastLimit + #""}}"#), expected: .none),
        DXCase(name: "openai code with a line break", provider: .openai,
               reply: errorObject(400, ["code": DXS.newline, "message": DXS.message, "param": DXS.param]), expected: .other),
        DXCase(name: "openai code that is an object", provider: .openai,
               reply: errorObject(400, ["code": ["inner": DXS.nested], "message": DXS.message]), expected: .other),
        DXCase(name: "openai code with an address", provider: .openai,
               reply: errorObject(403, ["code": DXS.code, "message": DXS.message]), expected: .other),
        DXCase(name: "openai type with quotes", provider: .openai,
               reply: errorObject(400, ["type": DXS.quotes, "code": "invalid_api_key", "message": DXS.message]), expected: .other),
        DXCase(name: "openai legitimate invalid_api_key", provider: .openai,
               reply: errorObject(401, ["code": "invalid_api_key", "message": DXS.message, "param": DXS.param]),
               expected: .code("invalid_api_key")),
        DXCase(name: "openai plain-text body", provider: .openai, reply: DXStub.text(502, DXS.plainBody), expected: .none),
        DXCase(name: "gemini status with URL characters", provider: .gemini,
               reply: errorObject(400, ["code": 400, "status": DXS.urlSpecial, "message": DXS.message]), expected: .other),
        DXCase(name: "gemini legitimate RESOURCE_EXHAUSTED", provider: .gemini,
               reply: errorObject(429, ["code": 429, "status": "RESOURCE_EXHAUSTED", "message": DXS.message]),
               expected: .code("RESOURCE_EXHAUSTED")),
        DXCase(name: "hosted type in non-ASCII", provider: .hosted,
               reply: errorObject(500, ["type": DXS.nonASCII, "message": DXS.message]), expected: .other),
        DXCase(name: "hosted 41-character code", provider: .hosted,
               reply: errorObject(502, ["type": DXS.tooLong, "message": DXS.message]), expected: .other),
        DXCase(name: "bedrock header type", provider: .bedrock,
               reply: DXStub.json(403, ["message": DXS.message],
                                  headers: ["x-amzn-ErrorType": DXS.header + ":http://internal.amazon.com/coral/"]),
               expected: .other),
        DXCase(name: "bedrock body __type", provider: .bedrock,
               reply: DXStub.json(400, ["__type": "com.amazon.coral#" + DXS.typeWithSpaces, "message": DXS.message]),
               expected: .other),
        DXCase(name: "bedrock legitimate AccessDeniedException", provider: .bedrock,
               reply: DXStub.json(403, ["message": DXS.message],
                                  headers: ["x-amzn-ErrorType": "AccessDeniedException:http://internal.amazon.com/coral/"]),
               expected: .code("AccessDeniedException")),
        DXCase(name: "bedrock plain-text body", provider: .bedrock, reply: DXStub.text(500, DXS.plainBody), expected: .none),
    ]

    /// An error once the answer started (HTTP 200).
    static let streamCases: [DXCase] = [
        DXCase(name: "anthropic stream error type with quotes", provider: .anthropic,
               reply: DXStub.events([["type": "error", "error": ["type": DXS.quotes, "message": DXS.message]]]), expected: .other),
        DXCase(name: "anthropic stream legitimate overloaded_error", provider: .anthropic,
               reply: DXStub.events([["type": "error", "error": ["type": "overloaded_error", "message": DXS.message]]]),
               expected: .code("overloaded_error")),
        DXCase(name: "gemini stream status with a line break", provider: .gemini,
               reply: DXStub.events([["error": ["code": 500, "status": DXS.newline, "message": DXS.message]]]), expected: .other),
        DXCase(name: "openai stream code that is an object", provider: .openai,
               reply: DXStub.events([["error": ["code": ["inner": DXS.nested], "message": DXS.message]]]), expected: .other),
        DXCase(name: "openai problem object's title", provider: .openai,
               reply: DXStub.events([#"{"title": "\#(DXS.title)", "detail": "\#(DXS.message)"}"#]), expected: .other),
        DXCase(name: "openai problem object's status that isn't a number", provider: .openai,
               reply: DXStub.events([#"{"status": "\#(DXS.status)", "title": "\#(DXS.title)"}"#]), expected: .other),
        DXCase(name: "openai error string", provider: .openai, reply: DXStub.events([["error": DXS.message]]), expected: .none),
        DXCase(name: "hosted stream 41-character type", provider: .hosted,
               reply: DXStub.events([["error": ["type": DXS.tooLong, "message": DXS.message]]]), expected: .other),
        DXCase(name: "bedrock stream exception type", provider: .bedrock,
               reply: DXWire.bedrockFrame([(":message-type", "exception"), (":exception-type", DXS.typeWithSpaces),
                                           (":content-type", "application/json")], #"{"message":"\#(DXS.message)"}"#),
               expected: .other),
        DXCase(name: "bedrock stream error code", provider: .bedrock,
               reply: DXWire.bedrockFrame([(":message-type", "error"), (":error-code", DXS.errorCode),
                                           (":error-message", DXS.message)], ""),
               expected: .other),
        DXCase(name: "bedrock stream legitimate throttlingException", provider: .bedrock,
               reply: DXWire.bedrockFrame([(":message-type", "exception"), (":exception-type", "throttlingException"),
                                           (":content-type", "application/json")], #"{"message":"\#(DXS.message)"}"#),
               expected: .code("throttlingException")),
    ]

    /// Notion's answer to a note's save.
    static let notionCases: [DXCase] = [
        DXCase(name: "notion code with spaces", provider: nil,
               reply: DXStub.json(400, ["object": "error", "status": 400, "code": DXS.typeWithSpaces, "message": DXS.message]),
               expected: .other),
        DXCase(name: "notion 41-character code", provider: nil,
               reply: DXStub.json(400, ["object": "error", "status": 400, "code": DXS.tooLong, "message": DXS.message]),
               expected: .other),
        DXCase(name: "notion code with URL characters", provider: nil,
               reply: DXStub.json(409, ["object": "error", "code": DXS.urlSpecial, "message": DXS.message]), expected: .other),
        DXCase(name: "notion legitimate validation_error", provider: nil,
               reply: DXStub.json(400, ["object": "error", "status": 400, "code": "validation_error", "message": DXS.message]),
               expected: .code("validation_error")),
        DXCase(name: "notion no code, a message", provider: nil,
               reply: DXStub.json(400, ["object": "error", "message": DXS.message]), expected: .none),
        DXCase(name: "notion non-JSON body", provider: nil, reply: DXStub.text(400, DXS.html, type: "text/html"), expected: .none),
    ]

    /// Every case's error, read by the product's client; what it became on each surface.
    static func check(_ cases: [DXCase]) async throws {
        for item in cases {
            let error: Error?
            if let provider = item.provider {
                error = try await DXWire.error(provider, item.reply)
            } else {
                error = await DXWire.notionError(item.reply)
            }
            guard let error else {
                Issue.record("\(item.name): no error")
                continue
            }
            let (kind, surfaces) = DXSurfaces.of(error)
            let found = DXS.found(in: surfaces.all)
            #expect(found.isEmpty, "\(item.name): the server's text is in the diagnostics (kind \"\(kind.prefix(120))\"): \(found)")
            let words = kind.split(separator: " ").map(String.init)
            switch item.expected {
            case .other:
                #expect(words.contains("other"), "\(item.name): not `other` where the server's type was: \(kind.prefix(120))")
            case let .code(code):
                #expect(words.contains(code), "\(item.name): the server's short code \(code) is gone: \(kind)")
                #expect(surfaces.trace.contains { $0.contains(code) } && surfaces.prompt.contains { $0.contains(code) }
                        && surfaces.url.contains { $0.contains(code) }, "\(item.name): \(code) isn't on every surface")
            case .none:
                #expect(!words.contains("other"), "\(item.name): `other` where the server sent no type: \(kind)")
            }
        }
    }

    /// Each case's error, one test each: which arms leak (a sentinel on a surface) and which don't, named in the report.
    @Test(arguments: httpCases.map(\.name) + streamCases.map(\.name) + notionCases.map(\.name))
    func oneCase(_ name: String) async throws {
        try await Self.check((Self.httpCases + Self.streamCases + Self.notionCases).filter { $0.name == name })
    }
}
