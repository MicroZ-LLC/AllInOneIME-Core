import Foundation
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

// Row 6 of the 0.7.9 quality plan, round 5: the independent review of Core #15 at 34a83d8, finding 2. Written by the
// test author, an agent separate from the implementer, from the review's decision:
//
// An answer the notice shows as it came (no message where its client reads one: the raw body or line, capped) may
// write a key percent-encoded AND JSON-escaped: the short key `k7/Qz9` percent-encoded is `k7%2FQz9`, and a JSON
// string may write its `%` as a `\u` escape (hex 0025), or every character so. Reading the JSON gives `k7%2FQz9`, and
// reading that one's percent-encoding gives the key back. `CredentialMask.masked` undoes each on its own (the JSON
// escapes of the text as written, or its percent-encoding), so neither reading finds the key, and the notice shows it.
// Decided: the readings are composed (the JSON escapes undone and then the percent-encoding, and the other way round),
// what is read back masked where it is written ("***" over all the characters it is written with), the rest as it
// came. The rule checked is round 4's (`R4Key.found`: each text also read with both undone, in either order).

/// The key as a server writes it, both ways at once.
enum R5Encoded {
    /// `key` percent-encoded (every byte but ASCII letters and digits), then written in a JSON string with `escape`.
    static func percentThenJSON(_ key: String, _ escape: DXEscape) -> String { escape.json(R4Key.percentEncoded(key)) }

    /// `text` percent-encoded, each `%` written as a JSON `\u` escape (hex 0025): what a JSON writer that escapes `%`
    /// sends for it.
    static func percentSignEscaped(_ text: String) -> String {
        R4Key.percentEncoded(text).replacingOccurrences(of: "%", with: DXEscape.everyCharacter.json("%"))
    }

    /// The short key percent-encoded, its `%` written as a JSON escape: "k7", the escape, "2FQz9".
    static let shortPercentSignEscaped = percentSignEscaped(R4Key.shortSlashed)
    /// The short key percent-encoded, every character written `\u00xx`.
    static let shortEveryEscaped = percentThenJSON(R4Key.shortSlashed, .everyCharacter)
    /// The base64-like key ("/", "+" or "=" every 4th character: no 8 of its characters in a row once percent-encoded),
    /// percent-encoded, every character written `\u00xx`.
    static let base64EveryEscaped = percentThenJSON(R4Key.base64Like, .everyCharacter)
    /// The other order: the short key with its slash JSON-escaped (`k7\/Qz9`), then percent-encoded: `k7%5C%2FQz9`.
    static let shortJSONThenPercent = R4Key.percentEncoded(DXEscape.slash.json(R4Key.shortSlashed))
}

@Suite struct DiagnosticsCombinedEncodingTests {
    static let cases: [(name: String, key: String, error: @Sendable () async throws -> Error?)] = {
        let short = R4Key.shortSlashed, base64 = R4Key.base64Like
        let percentSign = R5Encoded.shortPercentSignEscaped
        return [
            // The review's case: FastAPI's `detail`, the only field, shown as it came.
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
            // Controls, which pass today: each encoding alone.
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

    /// Masked where it is written ("***" over all of `R5Encoded.shortPercentSignEscaped`), the rest of the body as it
    /// came: its other escaped percent-encoding too.
    @Test func maskedWhereItIsWrittenTheRestAsItCame() async throws {
        // A path written the same way as the key: "models/r5" percent-encoded, its `%` escaped.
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

    /// A control, which passes today: a raw body encoded both ways with no key in it stays as it came.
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
