import Foundation
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

enum R5Typed {
    static let project = "Project-Orchid"
    static let word = "hello"
    static let name = "Robin.Lee"
    static let codeShaped = "Kestrel_7"
    static let values = [project, word, name, codeShaped]

    static func found(_ value: String, in texts: [String: [String]]) -> [String] {
        var hits: [String] = []
        for (surface, lines) in texts.sorted(by: { $0.key < $1.key }) {
            for line in lines {
                let readings = [line, line.removingPercentEncoding ?? line, ReportDraftRig.unescaped(line)]
                if readings.contains(where: { $0.localizedCaseInsensitiveContains(value) }) {
                    hits.append("\(value) in \(surface): \(line.prefix(160))")
                }
            }
        }
        return hits
    }
}

enum R5Codes {
    static let recognized: [(family: String, codes: [String])] = [
        ("anthropic", ["invalid_request_error", "authentication_error", "permission_error", "not_found_error",
                       "request_too_large", "rate_limit_error", "api_error", "overloaded_error"]),
        ("openai", ["invalid_request_error", "invalid_api_key", "insufficient_quota", "rate_limit_exceeded",
                    "model_not_found", "context_length_exceeded", "server_error"]),
        ("gemini", ["INVALID_ARGUMENT", "FAILED_PRECONDITION", "PERMISSION_DENIED", "UNAUTHENTICATED", "NOT_FOUND",
                    "RESOURCE_EXHAUSTED", "INTERNAL", "UNAVAILABLE", "DEADLINE_EXCEEDED"]),
        ("bedrock", ["AccessDeniedException", "ValidationException", "ThrottlingException", "ResourceNotFoundException",
                     "ServiceQuotaExceededException", "ModelTimeoutException", "ModelErrorException",
                     "ModelNotReadyException", "InternalServerException", "ServiceUnavailableException",
                     "ExpiredTokenException", "UnrecognizedClientException", "InvalidSignatureException"]),
        ("bedrock stream", ["internalServerException", "modelStreamErrorException", "validationException",
                            "throttlingException", "serviceUnavailableException"]),
        ("notion", ["invalid_json", "invalid_request_url", "invalid_request", "invalid_grant", "validation_error",
                    "missing_version", "conflict_error"]),
    ]

    static func errors(_ family: String, _ code: String) -> [(error: Error, kind: String)] {
        let message = "R5MSG the server's words"
        switch family {
        case "bedrock": return [(BedrockError.http(status: 400, type: code, message: message), "http 400 \(code)")]
        case "bedrock stream": return [(BedrockError.stream(type: code, message: message), "stream \(code)")]
        case "notion": return [(NoteError.notionRefused(code: code), "notion refused \(code)")]
        default:
            let provider = Provider(rawValue: family) ?? .openai
            return [(ProviderError.http(provider: provider, status: 400, type: code, message: message), "\(family) http 400 \(code)"),
                    (ProviderError.stream(provider: provider, type: code, message: message), "\(family) stream \(code)")]
        }
    }
}

struct R5Arm: Sendable {
    let name: String
    let error: @Sendable (_ value: String) async throws -> Error?

    static let message = "R5MSG the server's words"

    static let all: [R5Arm] = [
        R5Arm(name: "anthropic http type") { value in
            try await DXWire.error(.anthropic, DiagnosticsClosedSetAcceptanceTests.anthropic(400, ["type": value, "message": message]))
        },
        R5Arm(name: "anthropic stream type") { value in
            try await DXWire.error(.anthropic, DXStub.events([["type": "error", "error": ["type": value, "message": message]]]))
        },
        R5Arm(name: "openai http code") { value in
            try await DXWire.error(.openai, DiagnosticsClosedSetAcceptanceTests.errorObject(400, ["code": value, "message": message]))
        },
        R5Arm(name: "openai http type") { value in
            try await DXWire.error(.openai, DiagnosticsClosedSetAcceptanceTests.errorObject(400, ["type": value, "message": message]))
        },
        R5Arm(name: "openai stream code") { value in
            try await DXWire.error(.openai, DXStub.events([["error": ["code": value, "message": message]]]))
        },
        R5Arm(name: "openai problem title") { value in
            try await DXWire.error(.openai, DXStub.events([#"{"title": "\#(value)", "detail": "\#(message)"}"#]))
        },
        R5Arm(name: "gemini http status") { value in
            try await DXWire.error(.gemini, DiagnosticsClosedSetAcceptanceTests.errorObject(400, ["code": 400, "status": value, "message": message]))
        },
        R5Arm(name: "gemini stream status") { value in
            try await DXWire.error(.gemini, DXStub.events([["error": ["code": 500, "status": value, "message": message]]]))
        },
        R5Arm(name: "hosted http type") { value in
            try await DXWire.error(.hosted, DiagnosticsClosedSetAcceptanceTests.errorObject(500, ["type": value, "message": message]))
        },
        R5Arm(name: "hosted stream type") { value in
            try await DXWire.error(.hosted, DXStub.events([["error": ["type": value, "message": message]]]))
        },
        R5Arm(name: "bedrock header type") { value in
            try await DXWire.error(.bedrock, DXStub.json(403, ["message": message],
                                                         headers: ["x-amzn-ErrorType": value + ":http://internal.amazon.com/coral/"]))
        },
        R5Arm(name: "bedrock body __type") { value in
            try await DXWire.error(.bedrock, DXStub.json(400, ["__type": "com.amazon.coral#" + value, "message": message]))
        },
        R5Arm(name: "bedrock stream exception type") { value in
            try await DXWire.error(.bedrock, DXWire.bedrockFrame([(":message-type", "exception"), (":exception-type", value),
                                                                  (":content-type", "application/json")], #"{"message":"\#(message)"}"#))
        },
        R5Arm(name: "bedrock stream error code") { value in
            try await DXWire.error(.bedrock, DXWire.bedrockFrame([(":message-type", "error"), (":error-code", value),
                                                                  (":error-message", message)], ""))
        },
        R5Arm(name: "notion code") { value in
            await DXWire.notionError(DXStub.json(400, ["object": "error", "status": 400, "code": value, "message": message]))
        },
    ]

    static func named(_ name: String) -> R5Arm {
        all.first { $0.name == name } ?? all[0]
    }
}

@Suite struct DiagnosticsKnownCodesTests {
    static var cases: [String] { R5Arm.all.flatMap { arm in R5Typed.values.map { "\(arm.name) / \($0)" } } }

    @Test(arguments: cases)
    func aTypedValueEchoedAsTheCodeIsOther(_ name: String) async throws {
        let parts = name.components(separatedBy: " / ")
        let arm = R5Arm.named(parts[0]), value = parts[1]
        let error = try #require(try await arm.error(value), "\(name): no error")
        let (kind, surfaces) = DXSurfaces.of(error)
        #expect(kind.split(separator: " ").last == "other", "\(name): not `other`: \(kind)")
        let found = R5Typed.found(value, in: surfaces.all)
        #expect(found.isEmpty, "\(name): what the user typed is in the diagnostics: \(found)")
    }

    @Test(arguments: R5Codes.recognized.map(\.family))
    func aProvidersOwnCodeStays(_ family: String) throws {
        let codes = try #require(R5Codes.recognized.first { $0.family == family }).codes
        for code in codes {
            for (error, kind) in R5Codes.errors(family, code) {
                #expect(InputSession.errorKind(error) == kind, "\(family): \(code)")
            }
        }
    }

    @Test(arguments: [("anthropic http type", "overloaded_error"), ("openai http type", "insufficient_quota"),
                      ("gemini http status", "UNAVAILABLE"), ("bedrock header type", "ServiceUnavailableException"),
                      ("bedrock stream exception type", "modelStreamErrorException"), ("notion code", "invalid_json")])
    func aProvidersOwnCodeStaysThroughItsClient(_ armName: String, _ code: String) async throws {
        let error = try #require(try await R5Arm.named(armName).error(code), "\(armName): no error")
        let (kind, surfaces) = DXSurfaces.of(error)
        #expect(kind.split(separator: " ").last.map(String.init) == code, "\(armName): \(kind)")
        #expect(surfaces.trace.contains { $0.contains(code) } && surfaces.prompt.contains { $0.contains(code) }
                && surfaces.url.contains { $0.contains(code) }, "\(armName): \(code) isn't on every surface")
    }
}

@Suite(.serialized)
struct DiagnosticsKnownCodesSessionTests {
    static func expectNothingTyped(_ surfaces: DXSurfaces, _ value: String, kind: String, _ name: String) {
        let found = R5Typed.found(value, in: surfaces.all)
        #expect(found.isEmpty, "\(name): what the user typed left the Mac in the diagnostics: \(found)")
        DiagnosticsClosedSetSessionTests.expect(surfaces, has: kind, name)
    }

    static func askAndFail(_ rig: DXSessionRig, typing text: String) {
        rig.run("zebra", text) {
            if case .translating = rig.composer.phase { return false }
            return !rig.stub.requests(rig.providerHost).isEmpty
        }
    }

    @Test func theClaudeAPIEchoesTheProjectTyped() async {
        await withInterfaceLanguage("en") {
            let error = DiagnosticsClosedSetAcceptanceTests.anthropic(400, ["type": R5Typed.project, "message": R5Arm.message])
            let rig = DXSessionRig(.anthropic, replies: [error])
            Self.askAndFail(rig, typing: "\(R5Typed.project) launch notes")
            let surfaces = rig.report()
            Self.expectNothingTyped(surfaces, R5Typed.project, kind: "anthropic http 400 other", "anthropic project")
        }
    }

    @Test func bedrocksStreamExceptionEchoesAWordTyped() async {
        await withInterfaceLanguage("en") {
            let exception = DXWire.bedrockFrame([(":message-type", "exception"), (":exception-type", R5Typed.codeShaped),
                                                 (":content-type", "application/json")], #"{"message":"\#(R5Arm.message)"}"#)
            let rig = DXSessionRig(.bedrock, replies: [exception])
            Self.askAndFail(rig, typing: "ask \(R5Typed.codeShaped) about it")
            let surfaces = rig.report()
            Self.expectNothingTyped(surfaces, R5Typed.codeShaped, kind: "stream other", "bedrock exception")
        }
    }
}
