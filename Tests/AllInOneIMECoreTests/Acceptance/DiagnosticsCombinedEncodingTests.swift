import Foundation
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

enum R5Encoded {
    static func percentThenJSON(_ key: String, _ escape: DXEscape) -> String { escape.json(R4Key.percentEncoded(key)) }

    static func percentSignEscaped(_ text: String) -> String {
        R4Key.percentEncoded(text).replacingOccurrences(of: "%", with: DXEscape.everyCharacter.json("%"))
    }

    static let shortPercentSignEscaped = percentSignEscaped(R4Key.shortSlashed)
    static let shortEveryEscaped = percentThenJSON(R4Key.shortSlashed, .everyCharacter)
    static let base64EveryEscaped = percentThenJSON(R4Key.base64Like, .everyCharacter)
    static let shortJSONThenPercent = R4Key.percentEncoded(DXEscape.slash.json(R4Key.shortSlashed))
}

@Suite struct DiagnosticsCombinedEncodingTests {
    static let cases: [(name: String, key: String, error: @Sendable () async throws -> Error?)] = {
        let short = R4Key.shortSlashed, base64 = R4Key.base64Like
        let percentSign = R5Encoded.shortPercentSignEscaped
        return [
            ("openai http, FastAPI's detail, the short key percent-encoded, its % escaped", short, {
                try await DXWire.error(.openai, DXKeyPath.body(401, #"{"detail":"Invalid key: \#(percentSign)"}"#), key: short)
            }),
            ("openai http, FastAPI's detail, the short key percent-encoded, every character escaped", short, {
                try await DXWire.error(.openai, DXKeyPath.body(401, #"{"detail":"Invalid key: \#(R5Encoded.shortEveryEscaped)"}"#), key: short)
            }),
            ("openai http, FastAPI's detail, the base64-like key percent-encoded, every character escaped", base64, {
                try await DXWire.error(.openai, DXKeyPath.body(401, #"{"detail":"Invalid key: \#(R5Encoded.base64EveryEscaped)"}"#), key: base64)
            }),
            ("anthropic http, an error with a detail and no message", short, {
                try await DXWire.error(.anthropic, DXKeyPath.body(403, #"{"type":"error","error":{"type":"permission_error","detail":"key \#(percentSign) refused"}}"#), key: short)
            }),
            ("openai whole answer, FastAPI's detail", short, {
                try await DXShownWire.wholeAnswer(DXKeyPath.body(401, #"{"detail":"Invalid key: \#(percentSign)"}"#), key: short)
            }),
            ("openai stream, a data line that isn't whole JSON", short, {
                try await DXWire.error(.openai, DXKeyPath.line(#"data: {"error":"Invalid key: \#(percentSign)""#), key: short)
            }),
            ("openai http, FastAPI's detail, the short key JSON-escaped, then percent-encoded", short, {
                try await DXWire.error(.openai, DXKeyPath.body(401, #"{"detail":"Invalid key: \#(R5Encoded.shortJSONThenPercent)"}"#), key: short)
            }),
            ("openai http, FastAPI's detail, the short key percent-encoded only (control)", short, {
                try await DXWire.error(.openai, DXKeyPath.body(401, #"{"detail":"Invalid key: \#(R4Key.percentEncoded(short))"}"#), key: short)
            }),
            ("openai http, FastAPI's detail, the short key JSON-escaped only (control)", short, {
                try await DXWire.error(.openai, DXKeyPath.body(401, #"{"detail":"Invalid key: \#(DXEscape.everyCharacter.json(short))"}"#), key: short)
            }),
        ]
    }()

    @Test(arguments: cases.map(\.name))
    func aKeyEncodedBothWaysIsNotShown(_ name: String) async throws {
        let item = try #require(Self.cases.first { $0.name == name })
        let error = try await item.error()
        R4Key.expectNotShown(error, key: item.key, name)
    }

    @Test func maskedWhereItIsWrittenTheRestAsItCame() async throws {
        let short = R4Key.shortSlashed, path = R5Encoded.percentSignEscaped("models/r5")
        let body = #"{"detail":"Invalid key \#(R5Encoded.shortPercentSignEscaped) for \#(path)"}"#
        let shown = #"{"detail":"Invalid key *** for \#(path)"}"#
        try await R4Key.expectExactly(.init(name: "the key encoded both ways in a raw body", error: {
            try await DXWire.error(.openai, DXKeyPath.body(401, body), key: short)
        }, texts: DiagnosticsCredentialNoticeTests.Control.shown("OpenAI-compatible API HTTP 401: \(shown)",
                                                                  en: "OpenAI-compatible API HTTP 401: \(shown)",
                                                                  zh: "兼容 OpenAI 的服务 HTTP 401：\(shown)"),
        kind: "openai http 401 -"))
    }

    @Test func aBodyEncodedBothWaysWithoutTheKeyStays() async throws {
        let body = #"{"detail":"no model at \#(R5Encoded.percentThenJSON("models/r5", .everyCharacter)) for this key"}"#
        try await R4Key.expectExactly(.init(name: "a raw body with no key", error: {
            try await DXWire.error(.openai, DXKeyPath.body(404, body), key: R4Key.shortSlashed)
        }, texts: DiagnosticsCredentialNoticeTests.Control.shown("OpenAI-compatible API HTTP 404: \(body)",
                                                                  en: "OpenAI-compatible API HTTP 404: \(body)",
                                                                  zh: "兼容 OpenAI 的服务 HTTP 404：\(body)"),
        kind: "openai http 404 -"))
    }
}
