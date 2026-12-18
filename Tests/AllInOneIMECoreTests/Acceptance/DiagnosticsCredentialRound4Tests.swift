import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

// Row 6 of the 0.7.9 quality plan, round 4: the independent review of Core #15 at ce43b8d. Written by the test author,
// an agent separate from the implementer, from the maintainer's decisions:
//
// - Finding 1: a credential the request carries is in no `errorDescription`, `UIText.describe`, `NoteError.message`,
//   public log line or issue report, WHATEVER ITS LENGTH. Today `HTTPProviders.secret` drops a key under 8 characters
//   and `CredentialMask` skips any credential under `least`, so a 7-character key a server echoes as its code passes
//   `closedSet` and is in the log, the trace, the draft and the address, and in the notice. Decided: below the
//   8-character window the WHOLE value is masked where it occurs; a part of it, or an ordinary word that is not the
//   credential, stays.
// - Finding 2: the temperature retry (`TemperatureSupport.adapting`) still works when the credential holds a run of the
//   word "temperature" (a custom OpenAI-compatible key, a session token): it is decided on the error as the server said
//   it, inside the process; only what is shown or logged is masked. Today `taskStream` masks the error before the retry
//   reads it, "temperature" becomes "***", and the request fails instead of going again without it.
// - Finding 3: an answer the notice shows as it came (no message where its client reads one: the raw body or line,
//   capped) writes a key with a backslash in it the way JSON does, the backslash doubled (`\\`). With fewer than 8
//   characters on each side of it no run of the key is written as it is, and `CredentialMask.unescaped` reads `\\` as
//   two characters: the key is shown, and reading the JSON gives it back.
// - Also decided: a credential echoed percent-encoded (`%2F` for "/", or every character) is masked too.
//
// The rule checked is the rig's (`DXKey.found`), read one way more: each text also with every JSON escape undone, `\\`
// included (`R4Key.readings`). A credential of 8 characters or more: no 8 of its characters in a row; a shorter one:
// not the whole of it. Masked, not dropped: "***" where it was, the rest of the notice as before.

/// This round's credentials, and the stricter reading of what is shown.
enum R4Key {
    /// Shorter than `CredentialMask.least`: a local server's or a proxy's key.
    static let seven = "q7Wm2Rt"
    static let four = "Kb6H"
    /// 7 characters, sharing a word ("error") with the answers around it: only the whole of it is the credential.
    static let sharingAWord = "error42"
    /// A custom OpenAI-compatible key with the word "temperature" in it.
    static let withTemperature = "sk-local-temperature-proxy-0042"
    /// A backslash with 6 characters on each side: every run of 8 of it holds the backslash.
    static let backslashed = #"q7Wm2R\9Lp4Zx"#
    /// Base64-like ("/", "+" or "=" every 4th character): percent-encoded, no 8 of its characters are in a row.
    static let base64Like = "Lp4/Zx8+Vn3=Kb6/Hj2+Wq9="
    /// A short key with a slash.
    static let shortSlashed = "k7/Qz9"
    /// A temporary credential's session token (STS's shape) with the word "temperature" in it.
    static let sessionTokenWithTemperature = "IQoJb3JpZ2luX2VjEDXKEY30temperatureWEaCXVzLWVhc3QtMSJIMEYCIQCz8Hn4Pv2Ls6Qd1Rf7Tg3Yk9Uj5Wm0Xa"
        + "+bNcE2iFgAiEAo4Gp7Kq1Ms8Nt3Ov6Pw9Qx2Ry5Sz0Ta4Ub7Vc1Wd8Xe/Yf3Zg6Ah9Bi2Cj5Dk8El1Fm4Gn7Ho0Ip3Jq6Kr9Ls2Mt5Nu8Ov=="

    /// `key` as JSON writes it inside a string: each backslash doubled.
    static func jsonWritten(_ key: String) -> String { key.replacingOccurrences(of: "\\", with: "\\\\") }

    /// `key` percent-encoded: every byte but ASCII letters and digits (`every`: every byte), the hex upper case unless
    /// `lowercase`.
    static func percentEncoded(_ key: String, every: Bool = false, lowercase: Bool = false) -> String {
        key.utf8.map { byte -> String in
            let character = Character(Unicode.Scalar(byte))
            if !every, character.isASCII, character.isLetter || character.isNumber { return String(character) }
            return "%" + String(format: lowercase ? "%02x" : "%02X", byte)
        }.joined()
    }

    /// `text` with its JSON string escapes undone, left to right: `\\` is one backslash, `\uXXXX` its character.
    static func jsonDecoded(_ text: String) -> String {
        let simple: [Character: Character] = ["\\": "\\", "/": "/", "\"": "\"", "n": "\n", "t": "\t", "r": "\r",
                                              "b": "\u{8}", "f": "\u{C}"]
        let characters = Array(text)
        var result = "", index = 0
        while index < characters.count {
            if characters[index] == "\\", index + 1 < characters.count {
                let next = characters[index + 1]
                if next == "u", index + 6 <= characters.count {
                    let hex = characters[(index + 2)..<(index + 6)]
                    if hex.allSatisfy(\.isHexDigit), let scalar = UInt32(String(hex), radix: 16).flatMap(Unicode.Scalar.init) {
                        result.append(Character(scalar))
                        index += 6
                        continue
                    }
                }
                if let decoded = simple[next] {
                    result.append(decoded)
                    index += 2
                    continue
                }
            }
            result.append(characters[index])
            index += 1
        }
        return result
    }

    /// Each way `text` may be read back: as it is, its percent-encoding undone, its JSON escapes undone (`\\` too), both
    /// in either order, and as the rig reads it (`ReportDraftRig.unescaped`).
    static func readings(_ text: String) -> [String] {
        let json = jsonDecoded(text)
        return [text, text.removingPercentEncoding, json, json.removingPercentEncoding,
                text.removingPercentEncoding.map(jsonDecoded), ReportDraftRig.unescaped(text)].compactMap { $0 }
    }

    /// Where `key` is in `texts`: 8 of its characters in a row (`DXKey.pieces`), or all of a shorter one, in any reading.
    static func found(_ key: String, in texts: [String: [String]]) -> [String] {
        let pieces = DXKey.pieces(key)
        var hits: [String] = []
        for (surface, lines) in texts.sorted(by: { $0.key < $1.key }) {
            for line in lines {
                let readings = readings(line)
                if let piece = pieces.first(where: { piece in readings.contains { $0.contains(piece) } }) {
                    hits.append("\"\(piece)\" in \(surface): \(line.prefix(200))")
                }
            }
        }
        return hits
    }

    /// `key` in nothing the user is shown of `error` (`DXShown.texts`) nor in its diagnostics (`DXSurfaces`); "***" in
    /// every text where it was (`masked`); the kind `other` where the type held it (`inType`).
    static func expectNotShown(_ error: Error?, key: String, inType: Bool = false, masked: Bool = true, _ name: String,
                               sourceLocation: SourceLocation = #_sourceLocation) {
        guard let error else {
            Issue.record("\(name): no error", sourceLocation: sourceLocation)
            return
        }
        let texts = DXShown.texts(error)
        let shown = found(key, in: texts.mapValues { [$0] })
        #expect(shown.isEmpty, "\(name): the credential is shown: \(shown)", sourceLocation: sourceLocation)
        if masked {
            for (surface, text) in texts.sorted(by: { $0.key < $1.key }) where !text.contains("***") {
                Issue.record("\(name): no \"***\" where the credential was in \(surface): \(text.prefix(200))",
                             sourceLocation: sourceLocation)
            }
        }
        let (kind, surfaces) = DXSurfaces.of(error)
        let diagnosed = found(key, in: surfaces.all)
        #expect(diagnosed.isEmpty, "\(name): the credential is in the diagnostics (kind \"\(kind.prefix(120))\"): \(diagnosed)",
                sourceLocation: sourceLocation)
        if inType {
            #expect(kind.split(separator: " ").contains("other"), "\(name): not `other` where the credential was: \(kind.prefix(120))",
                    sourceLocation: sourceLocation)
        }
    }

    /// Controls: each text exactly (`DiagnosticsCredentialNoticeTests.Control`), and the kind.
    static func expectExactly(_ control: DiagnosticsCredentialNoticeTests.Control) async throws {
        let made = try await control.error()
        let error = try #require(made, "\(control.name): no error")
        #expect(DXShown.texts(error) == control.texts, "\(control.name)")
        #expect(InputSession.errorKind(error) == control.kind, "\(control.name)")
    }
}

// MARK: - Finding 1: a credential shorter than 8 characters

@Suite struct DiagnosticsShortCredentialTests {
    static let keys = [R4Key.seven, R4Key.four]

    /// Every path of the rig (`DXKeyPath.all`: the type, code, status or title, and the message), each short key in it,
    /// as it is and (where the server writes JSON) every character escaped.
    static var cases: [String] {
        keys.flatMap { key in
            DXKeyPath.all.flatMap { path in
                (path.json ? [DXEscape.none, .everyCharacter] : [.none]).map { "\(path.name) / \($0) / \(key.count) characters" }
            }
        }
    }

    @Test(arguments: cases)
    func aShortCredentialIsNotShown(_ name: String) async throws {
        let parts = name.components(separatedBy: " / ")
        let path = DXKeyPath.named(parts[0]), escape = try #require(DXEscape(rawValue: parts[1]))
        let key = try #require(Self.keys.first { "\($0.count) characters" == parts[2] })
        let error = try await DXShownWire.error(path, path.reply(escape.json(key)), key: key)
        R4Key.expectNotShown(error, key: key, inType: true, name)
    }

    /// The OpenAI-compatible request asked again without streaming (`WholeAnswer`).
    @Test(arguments: [DXEscape.none, .everyCharacter])
    func aShortKeyInTheAnswerAskedWithoutStreamingIsNotShown(_ escape: DXEscape) async throws {
        let value = escape.json(R4Key.seven)
        let reply = DXKeyPath.body(401, #"{"error":{"code":"\#(value)","message":"key \#(value) refused"}}"#)
        let error = try await DXShownWire.wholeAnswer(reply, key: R4Key.seven)
        R4Key.expectNotShown(error, key: R4Key.seven, inType: true, "whole answer \(escape)")
    }

    /// An answer shown as it came (FastAPI's `detail`, no message): the short key in it, as it is and escaped.
    @Test(arguments: [DXEscape.none, .everyCharacter])
    func aShortKeyInAnAnswerShownAsItCameIsNotShown(_ escape: DXEscape) async throws {
        let reply = DXKeyPath.body(401, #"{"detail":"Invalid key: \#(escape.json(R4Key.seven))"}"#)
        let error = try await DXWire.error(.openai, reply, key: R4Key.seven)
        R4Key.expectNotShown(error, key: R4Key.seven, "FastAPI's detail \(escape)")
    }

    static let controls: [DiagnosticsCredentialNoticeTests.Control] = {
        let help = "You can find your API key at https://platform.openai.com/account/api-keys."
        return [
            .init(name: "openai: a 7-character key in the server's sentence, masked whole", error: {
                try await DXWire.error(.openai, DXKeyPath.body(401, #"{"error":{"code":"invalid_api_key","message":"Incorrect API key provided: \#(R4Key.seven). \#(help)"}}"#),
                                       key: R4Key.seven)
            }, texts: DiagnosticsCredentialNoticeTests.Control.shown(
                "OpenAI-compatible API invalid_api_key: Incorrect API key provided: ***. \(help)",
                en: "OpenAI-compatible API invalid_api_key: Incorrect API key provided: ***. \(help)",
                zh: "兼容 OpenAI 的服务 invalid_api_key：Incorrect API key provided: ***. \(help)"),
            kind: "openai http 401 invalid_api_key"),
            .init(name: "anthropic: a key sharing a word with the answer: only the key is masked", error: {
                try await DXWire.error(.anthropic, DXKeyPath.body(429, #"{"type":"error","error":{"type":"rate_limit_error","message":"error: rate limit reached for key \#(R4Key.sharingAWord) (error code 429)"}}"#),
                                       key: R4Key.sharingAWord)
            }, texts: DiagnosticsCredentialNoticeTests.Control.shown(
                "Claude API rate_limit_error: error: rate limit reached for key *** (error code 429)",
                en: "Claude API rate_limit_error: error: rate limit reached for key *** (error code 429)",
                zh: "Claude API rate_limit_error：error: rate limit reached for key *** (error code 429)"),
            kind: "anthropic http 429 rate_limit_error"),
            // Pass today: a long key, masked as before; no part of the key in the answer, every word of it stays.
            .init(name: "openai: a long key in the server's sentence, masked as before", error: {
                try await DXWire.error(.openai, DXKeyPath.body(401, #"{"error":{"code":"invalid_api_key","message":"Incorrect API key provided: \#(DXKey.long). \#(help)"}}"#),
                                       key: DXKey.long)
            }, texts: DiagnosticsCredentialNoticeTests.Control.shown(
                "OpenAI-compatible API invalid_api_key: Incorrect API key provided: ***. \(help)",
                en: "OpenAI-compatible API invalid_api_key: Incorrect API key provided: ***. \(help)",
                zh: "兼容 OpenAI 的服务 invalid_api_key：Incorrect API key provided: ***. \(help)"),
            kind: "openai http 401 invalid_api_key"),
            .init(name: "gemini: a 7-character key, none of it in the answer: every word stays", error: {
                try await DXWire.error(.gemini, DXKeyPath.body(400, #"{"error":{"code":400,"status":"INVALID_ARGUMENT","message":"temperature must be between 0 and 2, got 7"}}"#),
                                       key: R4Key.seven)
            }, texts: DiagnosticsCredentialNoticeTests.Control.shown(
                "Gemini API INVALID_ARGUMENT: temperature must be between 0 and 2, got 7",
                en: "Gemini API INVALID_ARGUMENT: temperature must be between 0 and 2, got 7",
                zh: "Gemini API INVALID_ARGUMENT：temperature must be between 0 and 2, got 7"),
            kind: "gemini http 400 INVALID_ARGUMENT"),
        ]
    }()

    @Test(arguments: controls.map(\.name))
    func onlyTheCredentialIsMasked(_ name: String) async throws {
        try await R4Key.expectExactly(try #require(Self.controls.first { $0.name == name }))
    }
}

// MARK: - Finding 2: the temperature retry decided on the error as the server said it

@Suite struct DiagnosticsTemperatureRetryUnmaskedTests {
    /// One request through a `ChatClient` of the test's own (nothing remembered: `BedrockClient(session:)`), as every
    /// caller sends one, to a stub of the test's own; the provider's temperature 0.7.
    struct Rig {
        let stub = DXStub()
        let host: String
        let provider: Provider
        let config: Config

        init(_ provider: Provider, model: String = "r4-model", replies: [DXStub.Reply]) {
            self.provider = provider
            var config = Config.default
            config.uiLanguage = "en"
            if provider == .bedrock {
                let region = "dxs-\(UUID().uuidString.prefix(8).lowercased())"
                host = "bedrock-runtime.\(region).amazonaws.com"
                config = TemperatureRetryTests.bedrock(region: region, model: model, temperature: 0.7)
            } else {
                host = DXStub.host("r4-\(provider.rawValue)")
                config.provider = provider
                let settings = ProviderSettings(model: model, baseURL: "https://\(host)" + (provider == .openai ? "/v1" : ""),
                                                temperature: 0.7)
                if provider == .anthropic { config.anthropic = settings } else { config.openai = settings }
            }
            self.config = config
            stub.serve(host, replies)
        }

        /// The answer's text, or the error the client ends with; the request carrying `key` (Bedrock: `credentials`).
        func ask(key: String, credentials: AWSCredentials = DXCredential.aws) async -> (text: String, error: Error?) {
            let client = ChatClient(bedrock: BedrockClient(session: stub.session()))
            let body = TemperatureRetryTests.body(temperature: provider == .bedrock ? config.temperature : nil)
            var text = ""
            do {
                for try await event in client.stream(body, config: config,
                                                     loadCredentials: { _ in AWSSharedConfig.Resolved(credentials: credentials, region: nil) },
                                                     loadKey: { _, _ in key }) {
                    if case let .textDelta(delta) = event { text += delta }
                }
            } catch {
                return (text, error)
            }
            return (text, nil)
        }

        /// Each request's temperature ("none" without one), and "unstreamed" for one asked without streaming.
        var sent: [String] {
            stub.requests(host).map { request in
                let json = (try? JSONSerialization.jsonObject(with: request.httpBody ?? Data())) as? [String: Any] ?? [:]
                let settings = provider == .bedrock ? json["inferenceConfig"] as? [String: Any] : json
                let temperature = (settings?["temperature"] as? Double).map { "\($0)" } ?? "none"
                return temperature + (json["stream"] as? Bool == false ? " unstreamed" : "")
            }
        }
    }

    static let openAIRefusal = DXKeyPath.body(400, #"{"error":{"message":"Unsupported parameter: 'temperature' is not supported with this model.","type":"invalid_request_error","param":"temperature","code":"unsupported_parameter"}}"#)
    static let claudeRefusal = DXKeyPath.body(400, #"{"type":"error","error":{"type":"invalid_request_error","message":"`temperature` may only be set to 1 when thinking is enabled."}}"#)

    /// The Claude API and an OpenAI-compatible service refuse the temperature (HTTP 400): asked again without it, though
    /// the key holds the word.
    @Test(arguments: [Provider.openai, .anthropic])
    func aRefusedTemperatureIsAskedAgainWhenTheKeyHoldsTheWord(_ provider: Provider) async {
        let rig = Rig(provider, replies: provider == .openai ? [Self.openAIRefusal, TemperatureRetryTests.openAIAnswer]
                                                             : [Self.claudeRefusal, TemperatureRetryTests.claudeAnswer])
        let (text, error) = await rig.ask(key: R4Key.withTemperature)
        #expect(error == nil && text == "OK", "\(provider): not asked again: \(error.map { DXShown.describe($0, in: "en") } ?? text)")
        #expect(rig.sent == ["0.7", "none"], "\(provider)")
    }

    /// The same refusal as an error event in the stream (HTTP 200): asked again without the temperature, streamed, not
    /// without streaming with it (`StreamingSupport.fallsBack` reads the same error).
    @Test func aRefusedTemperatureInTheStreamIsAskedAgainWithoutIt() async {
        let refusal = DXKeyPath.line(#"data: {"error":{"type":"invalid_request_error","message":"Unsupported value: 'temperature' does not support 0.7 with this model."}}"#)
        let rig = Rig(.openai, replies: [refusal, TemperatureRetryTests.openAIAnswer])
        let (text, error) = await rig.ask(key: R4Key.withTemperature)
        #expect(error == nil && text == "OK", "not asked again: \(error.map { DXShown.describe($0, in: "en") } ?? text)")
        #expect(rig.sent == ["0.7", "none"])
    }

    /// Bedrock: a session token that holds the word, and its ValidationException.
    @Test func bedrockAsksAgainWhenTheSessionTokenHoldsTheWord() async throws {
        let refusal = TemperatureRetryTests.bedrockRefusal("The model returned the following errors: temperature is not supported for this model.")
        let rig = Rig(.bedrock, model: "us.deepseek.r1-v1:0", replies: [refusal, try TemperatureRetryTests.bedrockAnswer()])
        let credentials = AWSCredentials(accessKeyId: DXKey.accessKeyID, secretAccessKey: DXCredential.secretAccessKey,
                                         sessionToken: R4Key.sessionTokenWithTemperature)
        let (text, error) = await rig.ask(key: "", credentials: credentials)
        #expect(error == nil && text.contains("under the weather"), "not asked again: \(error.map { DXShown.describe($0, in: "en") } ?? text)")
        #expect(rig.sent == ["0.7", "none"])
    }

    /// Asked again and refused again, the key echoed in both: what the user is shown and what is logged hold none of it.
    @Test func refusedAgainTheErrorShownIsMasked() async {
        let key = R4Key.withTemperature
        let first = DXKeyPath.body(400, #"{"error":{"message":"temperature is not supported for key \#(key)","type":"invalid_request_error","code":"unsupported_parameter"}}"#)
        let second = DXKeyPath.body(401, #"{"error":{"message":"Incorrect API key provided: \#(key)","type":"invalid_request_error","code":"invalid_api_key"}}"#)
        let rig = Rig(.openai, replies: [first, second])
        let (_, error) = await rig.ask(key: key)
        #expect(rig.sent == ["0.7", "none"])
        R4Key.expectNotShown(error, key: key, "refused again")
        // The second refusal's: its `type`, read before its `code` (`HTTPProviders.errorType`).
        #expect(error.map(InputSession.errorKind) == "openai http 401 invalid_request_error")
    }

    /// Controls, which pass today: an ordinary key, asked again as before; a refusal of something else, the key echoed
    /// in it, one request and masked.
    @Test func anOrdinaryKeyIsAskedAgainAsBefore() async {
        let rig = Rig(.openai, replies: [Self.openAIRefusal, TemperatureRetryTests.openAIAnswer])
        let (text, error) = await rig.ask(key: DXKey.long)
        #expect(error == nil && text == "OK")
        #expect(rig.sent == ["0.7", "none"])
    }

    @Test func aRefusalOfSomethingElseIsOneRequestAndMasked() async {
        let key = R4Key.withTemperature
        let refusal = DXKeyPath.body(400, #"{"error":{"message":"max_tokens is too large for key \#(key)","type":"invalid_request_error","code":"invalid_value"}}"#)
        let rig = Rig(.openai, replies: [refusal, TemperatureRetryTests.openAIAnswer])
        let (_, error) = await rig.ask(key: key)
        #expect(rig.sent == ["0.7"])
        R4Key.expectNotShown(error, key: key, "something else")
    }

    /// Through the client too (finding 1): a short key echoed as the code is masked in what it ends with.
    @Test func aShortKeyIsMaskedInWhatTheClientEndsWith() async {
        let rig = Rig(.openai, replies: [DXKeyPath.body(401, #"{"error":{"code":"\#(R4Key.seven)","message":"key \#(R4Key.seven) refused"}}"#)])
        let (_, error) = await rig.ask(key: R4Key.seven)
        R4Key.expectNotShown(error, key: R4Key.seven, inType: true, "short key through the client")
    }
}

// MARK: - Finding 3: a key with a backslash, in an answer shown as it came

@Suite struct DiagnosticsBackslashedKeyTests {
    /// Each answer with the key as JSON writes it (`q7Wm2R\\9Lp4Zx`, `R4Key.jsonWritten`).
    static let cases: [(name: String, error: @Sendable () async throws -> Error?)] = {
        let key = R4Key.backslashed, written = R4Key.jsonWritten(R4Key.backslashed)
        return [
            ("openai http, FastAPI's detail", {
                try await DXWire.error(.openai, DXKeyPath.body(401, #"{"detail":"Invalid key: \#(written)"}"#), key: key)
            }),
            ("anthropic http, an error with a detail and no message", {
                try await DXWire.error(.anthropic, DXKeyPath.body(403, #"{"type":"error","error":{"type":"permission_error","detail":"key \#(written) refused"}}"#), key: key)
            }),
            ("openai whole answer, FastAPI's detail", {
                try await DXShownWire.wholeAnswer(DXKeyPath.body(401, #"{"detail":"Invalid key: \#(written)"}"#), key: key)
            }),
            ("openai stream, a data line that isn't whole JSON", {
                try await DXWire.error(.openai, DXKeyPath.line(#"data: {"error":"Invalid key: \#(written)""#), key: key)
            }),
            // Controls, which pass today: the backslash written `\u005c` (read back by `CredentialMask.unescaped`), and
            // the key in a message, read as JSON.
            ("openai http, FastAPI's detail, the backslash written \\u005c (control)", {
                try await DXWire.error(.openai, DXKeyPath.body(401, #"{"detail":"Invalid key: \#(key.replacingOccurrences(of: "\\", with: "\\u005c"))"}"#), key: key)
            }),
            ("openai http, the key in a message read as JSON (control)", {
                try await DXWire.error(.openai, DXKeyPath.body(401, #"{"error":{"code":"invalid_api_key","message":"Incorrect API key provided: \#(written)"}}"#), key: key)
            }),
        ]
    }()

    @Test(arguments: cases.map(\.name))
    func aBackslashedKeyIsNotShown(_ name: String) async throws {
        let item = try #require(Self.cases.first { $0.name == name })
        let error = try await item.error()
        R4Key.expectNotShown(error, key: R4Key.backslashed, name)
    }

    /// A control, which passes today: backslashes that aren't the key's stay as they came.
    @Test func backslashesThatAreNotTheKeysStay() async throws {
        let body = #"{"detail":"no model at C:\\models\\r4 for this key"}"#
        try await R4Key.expectExactly(.init(name: "a raw body with other backslashes", error: {
            try await DXWire.error(.openai, DXKeyPath.body(404, body), key: R4Key.backslashed)
        }, texts: DiagnosticsCredentialNoticeTests.Control.shown("OpenAI-compatible API HTTP 404: \(body)",
                                                                  en: "OpenAI-compatible API HTTP 404: \(body)",
                                                                  zh: "兼容 OpenAI 的服务 HTTP 404：\(body)"),
        kind: "openai http 404 -"))
    }
}

// MARK: - A credential echoed percent-encoded

@Suite struct DiagnosticsPercentEncodedKeyTests {
    static let cases: [(name: String, key: String, error: @Sendable () async throws -> Error?)] = {
        let base64 = R4Key.base64Like
        return [
            ("openai http message, a base64-like key, its / + = percent-encoded", base64, {
                try await DXWire.error(.openai, DXKeyPath.body(401, #"{"error":{"code":"invalid_api_key","message":"Incorrect API key provided: \#(R4Key.percentEncoded(base64))"}}"#), key: base64)
            }),
            ("anthropic stream message, a base64-like key, lower-case hex", base64, {
                try await DXWire.error(.anthropic, DXKeyPath.line(#"data: {"type":"error","error":{"type":"authentication_error","message":"invalid x-api-key \#(R4Key.percentEncoded(base64, lowercase: true))"}}"#), key: base64)
            }),
            ("openai whole answer message, a base64-like key percent-encoded", base64, {
                try await DXShownWire.wholeAnswer(DXKeyPath.body(401, #"{"error":{"code":"invalid_api_key","message":"key=\#(R4Key.percentEncoded(base64)) refused"}}"#), key: base64)
            }),
            ("gemini http message, every character percent-encoded", DXKey.short, {
                try await DXWire.error(.gemini, DXKeyPath.body(400, #"{"error":{"code":400,"status":"INVALID_ARGUMENT","message":"API key not valid: \#(R4Key.percentEncoded(DXKey.short, every: true))"}}"#), key: DXKey.short)
            }),
            ("openai http message, a long key's slash percent-encoded", DXKey.slashed, {
                try await DXWire.error(.openai, DXKeyPath.body(401, #"{"error":{"code":"invalid_api_key","message":"Incorrect API key provided: \#(R4Key.percentEncoded(DXKey.slashed))"}}"#), key: DXKey.slashed)
            }),
            ("openai http message, a short key percent-encoded", R4Key.shortSlashed, {
                try await DXWire.error(.openai, DXKeyPath.body(401, #"{"error":{"code":"invalid_api_key","message":"Incorrect API key provided: \#(R4Key.percentEncoded(R4Key.shortSlashed))"}}"#), key: R4Key.shortSlashed)
            }),
            // A control, which passes today: the same key as it is.
            ("openai http message, the base64-like key as it is (control)", base64, {
                try await DXWire.error(.openai, DXKeyPath.body(401, #"{"error":{"code":"invalid_api_key","message":"Incorrect API key provided: \#(R4Key.jsonWritten(base64))"}}"#), key: base64)
            }),
        ]
    }()

    @Test(arguments: cases.map(\.name))
    func aPercentEncodedKeyIsNotShown(_ name: String) async throws {
        let item = try #require(Self.cases.first { $0.name == name })
        let error = try await item.error()
        R4Key.expectNotShown(error, key: item.key, name)
    }

    /// Masked where it was, the rest of the address as it came (its own percent-encoding too).
    @Test func theRestOfTheAddressStays() async throws {
        let key = R4Key.base64Like
        let url = "GET /v1/models?api_key=\(R4Key.percentEncoded(key))&topic=api%20keys refused"
        let shown = "GET /v1/models?api_key=***&topic=api%20keys refused"
        try await R4Key.expectExactly(.init(name: "the key percent-encoded in an address", error: {
            try await DXWire.error(.openai, DXKeyPath.body(400, #"{"error":{"code":"invalid_request","message":"\#(url)"}}"#), key: key)
        }, texts: DiagnosticsCredentialNoticeTests.Control.shown("OpenAI-compatible API invalid_request: \(shown)",
                                                                  en: "OpenAI-compatible API invalid_request: \(shown)",
                                                                  zh: "兼容 OpenAI 的服务 invalid_request：\(shown)"),
        kind: "openai http 400 invalid_request"))
    }
}
