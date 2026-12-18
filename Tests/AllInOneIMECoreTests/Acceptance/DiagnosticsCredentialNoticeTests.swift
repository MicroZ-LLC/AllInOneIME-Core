import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

// Row 6 of the 0.7.9 quality plan, round 3: Core #15's round 2 masks a credential a server echoes in the errors the
// clients throw (`CredentialMask`), and its tests (DiagnosticsEscapedKeyTests) look at the diagnostics only. Decided here:
// what the user is SHOWN of the same errors holds no credential either: `errorDescription`, `UIText.describe` (the
// candidate panel's line, the notices, Settings) in English and in Simplified Chinese, and `NoteError.message` in both.
// The rule is the rig's: no 8 characters in a row of a credential the request carries, read as written, with its
// percent-encoding or its JSON escapes undone (`DXKey.found`). Masked, not dropped: "***" where it was, the rest of the
// notice as before (the controls: `Claude API rate_limit_error: ***`, `Notion refused the note (validation_error)`).
//
// Covered: the rig's paths, keys and escapes (its 51 escaped-key and 36 key-shape cases); Bedrock's session token (a
// temporary credential's, sent as `X-Amz-Security-Token`); the OpenAI-compatible retry without streaming (`WholeAnswer`);
// the hosted service's session token (`HostedAccount.call`, /me); Notion's Settings → Notes → Test (`NotionAPI.resolve`).
//
// Decided beyond round 2 (DiagnosticsIDTokenAndRawAnswerTests): the ID token /login sends in its body is a credential the
// request carries, as any other; and an answer in JSON the notice shows as it came (no message where the client reads
// one: the raw body, capped) still holds the key when JSON escapes it, for reading it back is all it takes.

/// The credentials no rig file has: each with a marker, of its real shape.
enum DXCredential {
    /// A temporary credential's session token (STS's shape: base64 with "/", "+" and "="), 212 characters: longer than a
    /// type may be (`BedrockClient.capped`, 100).
    static let sessionToken = "IQoJb3JpZ2luX2VjEDXKEY27/wEaCXVzLWVhc3QtMSJIMEYCIQCz8Hn4Pv2Ls6Qd1Rf7Tg3Yk9Uj5Wm0Xa+bNcE2iFgAiEAo4G"
        + "p7Kq1Ms8Nt3Ov6Pw9Qx2Ry5Sz0Ta4Ub7Vc1Wd8Xe/Yf3Zg6Ah9Bi2Cj5Dk8El1Fm4Gn7Ho0Ip3Jq6Kr9Ls2Mt5Nu8Ov1Pw4Qx7Ry0Sz3Ta6Ub9Vc=="
    /// The secret key, which signs and is never sent.
    static let secretAccessKey = "dxsSecretAccessKeyNeverSent0000000000000"
    static var aws: AWSCredentials {
        AWSCredentials(accessKeyId: DXKey.accessKeyID, secretAccessKey: secretAccessKey, sessionToken: sessionToken)
    }

    /// The hosted service's session token ("v1.<payload>.<mac>", `HostedAccount.sessionSubject`), sent to /me.
    static let hostedSession = "v1.eyJzdWIiOiIxMDAxIiwiZXhwIjoxNzk5OTk5OTk5fQ.DXKEY28Zr5Tq8Wn2Lp7Xk4Vb9Hc3Jd6Mf1Ns0Pg"
    /// The user pool's ID token (a JWT), sent in /login's body to sign in.
    static let idToken = "eyJraWQiOiJkeHMyOSIsImFsZyI6IlJTMjU2In0.eyJ0b2tlbl91c2UiOiJpZCJ9.DXKEY29Hq3Lm7Pz2Wc5Ry8Tb4Nk1Vf6Xd0Sg9Ja"
}

/// What the user is shown of an error.
enum DXShown {
    static let languages = ["en", "zh-Hans"]

    static func describe(_ error: Error, in language: String) -> String {
        UIText.$scopedLanguage.withValue(language) { UIText.describe(error) }
    }

    /// Each text by where it is shown: its `errorDescription`, `UIText.describe` in each language, and a note's error's
    /// `message` in each.
    static func texts(_ error: Error) -> [String: String] {
        var texts = ["errorDescription": (error as? LocalizedError)?.errorDescription ?? "(none)"]
        for language in languages {
            texts["describe \(language)"] = describe(error, in: language)
            if let note = error as? NoteError { texts["message \(language)"] = note.message(language: language) }
        }
        return texts
    }

    /// No piece of `key` in what the user is shown of `error`, nor in its diagnostics (`DXSurfaces`); "***" in every
    /// text where it was (`masked`: masked, not dropped); its kind `other` where the type held it (`inType`).
    static func expectNoKey(_ error: Error?, key: String, inType: Bool = false, masked: Bool = true, _ name: String,
                            sourceLocation: SourceLocation = #_sourceLocation) {
        guard let error else {
            Issue.record("\(name): no error", sourceLocation: sourceLocation)
            return
        }
        let texts = texts(error)
        let shown = DXKey.found(key, in: texts.mapValues { [$0] })
        #expect(shown.isEmpty, "\(name): the key is shown: \(shown)", sourceLocation: sourceLocation)
        if masked {
            for (surface, text) in texts.sorted(by: { $0.key < $1.key }) where !text.contains("***") {
                Issue.record("\(name): no \"***\" where the key was in \(surface): \(text.prefix(200))", sourceLocation: sourceLocation)
            }
        }
        let (kind, surfaces) = DXSurfaces.of(error)
        let diagnosed = DXKey.found(key, in: surfaces.all)
        #expect(diagnosed.isEmpty, "\(name): the key is in the diagnostics (kind \"\(kind.prefix(120))\"): \(diagnosed)",
                sourceLocation: sourceLocation)
        if inType {
            #expect(kind.split(separator: " ").contains("other"), "\(name): not `other` where the key was: \(kind.prefix(120))",
                    sourceLocation: sourceLocation)
        }
    }

    /// How a server may write `key` in a JSON string: as it is, and escaped as the rig escapes it (`\/` too when it has
    /// a slash); in a header or an event's header, only as it is.
    static func escapes(of key: String, json: Bool) -> [DXEscape] {
        guard json else { return [.none] }
        return [.none, .oneCharacter, .everyCharacter, .mixedCaseHex] + (key.contains("/") ? [.slash] : [])
    }

    /// A part of `key` a server may echo, as it writes it.
    static let parts: [(name: String, value: @Sendable (String) -> String)] = [
        ("its last 24 characters", { String($0.suffix(24)) }),
        ("its last 24 characters, every one escaped", { DXEscape.everyCharacter.json(String($0.suffix(24))) }),
        ("its first 16 characters", { String($0.prefix(16)) }),
        ("12 of its characters in a longer type, one escaped", {
            "bad_key:" + DXEscape.oneCharacter.json(String($0.dropFirst(10).prefix(12)))
        }),
    ]
}

/// The errors of the paths no rig file reads, as the product reads them: one request to a stub of the test's own.
enum DXShownWire {
    /// Bedrock's error for `reply`, the request signed with `credentials` (an access key ID and a session token).
    static func bedrock(_ reply: DXStub.Reply, credentials: AWSCredentials = DXCredential.aws) async -> Error? {
        let stub = DXStub()
        defer { withExtendedLifetime(stub) {} }
        let region = "dxs-\(UUID().uuidString.prefix(8).lowercased())"
        stub.serve("bedrock-runtime.\(region).amazonaws.com", [reply])
        let stream = BedrockClient.converseStream(DXWire.body, modelId: "dxs.model-v1", region: region, credentials: credentials,
                                                  timeout: 10, session: stub.session())
        do {
            for try await _ in stream {}
        } catch {
            return error
        }
        return nil
    }

    /// The error of an OpenAI-compatible request asked again without streaming (`WholeAnswer`), carrying `key`.
    static func wholeAnswer(_ reply: DXStub.Reply, key: String) async throws -> Error? {
        let stub = DXStub()
        defer { withExtendedLifetime(stub) {} }
        let host = DXStub.host("whole")
        stub.serve(host, [reply])
        let settings = ProviderSettings(model: "dxs-model", baseURL: "https://\(host)/v1")
        let request = try HTTPProviders.makeRequest(DXWire.body, provider: .openai, settings: settings, key: key,
                                                    maxTokens: 100, timeout: 10)
        do {
            for try await _ in WholeAnswer.events(request, provider: .openai, session: stub.session()) {}
        } catch {
            return error
        }
        return nil
    }

    /// The hosted service's error for /me, asked with the session token `token` (`HostedAccount.call`).
    static func hostedMe(_ reply: DXStub.Reply, token: String = DXCredential.hostedSession) async -> Error? {
        let stub = DXStub()
        defer { withExtendedLifetime(stub) {} }
        let host = DXStub.host("hosted")
        stub.serve(host, [reply])
        do {
            _ = try await HostedAccount.call("/me", method: "GET", body: nil, token: token, baseURL: "https://\(host)",
                                             session: stub.session())
        } catch {
            return error
        }
        return nil
    }

    /// Signing in (/login) with `idToken`. Only refusals are served: no session token reaches the keychain.
    static func signIn(_ reply: DXStub.Reply, idToken: String = DXCredential.idToken) async -> Error? {
        let stub = DXStub()
        defer { withExtendedLifetime(stub) {} }
        let host = DXStub.host("login")
        stub.serve(host, [reply])
        do {
            _ = try await HostedAccount.signIn(idToken: idToken, baseURL: "https://\(host)", session: stub.session())
        } catch {
            return error
        }
        return nil
    }

    /// Settings → Notes → Test (`NotionAPI.resolve`) with `token`: the page's answer is `reply`.
    static func notionTest(_ reply: DXStub.Reply, token: String = DXKey.notion) async -> Error? {
        let stub = DXStub()
        defer { withExtendedLifetime(stub) {} }
        stub.serve(NotionAPI.host, [reply])
        do {
            _ = try await NotionAPI.resolve(DXNotion.pageID, token: token, session: stub.session())
        } catch {
            return error
        }
        return nil
    }

    /// The error the rig's `path` makes of `reply`, the request carrying `key` (`DXKeyPath.error`, without its log).
    static func error(_ path: DXKeyPath, _ reply: DXStub.Reply, key: String) async throws -> Error? {
        switch path.provider {
        case nil: return await DXWire.notionError(reply, token: key)
        case .bedrock?: return try await DXWire.bedrockError(reply, accessKeyID: key)
        case let provider?: return try await DXWire.error(provider, reply, key: key)
        }
    }
}

/// A path no rig file reads: the credential its request carries (`key`), whether the server writes it in a JSON string
/// (`json`: so it may be escaped) and where the type or code is read from (`inType`: so the kind is `other`), and the
/// error the product makes of an answer that has `value` (the key, as the server writes it) there and in its message.
struct DXEcho: Sendable {
    let name: String
    let key: String
    var json = true
    var inType = true
    let error: @Sendable (_ value: String) async throws -> Error?

    static let all: [DXEcho] = [
        DXEcho(name: "bedrock session token, body __type", key: DXCredential.sessionToken) {
            await DXShownWire.bedrock(DXKeyPath.named("bedrock body __type").reply($0))
        },
        DXEcho(name: "bedrock session token, header type", key: DXCredential.sessionToken, json: false) {
            await DXShownWire.bedrock(DXKeyPath.named("bedrock header type").reply($0))
        },
        DXEcho(name: "bedrock session token, stream exception type", key: DXCredential.sessionToken, json: false) {
            await DXShownWire.bedrock(DXKeyPath.named("bedrock stream exception type").reply($0))
        },
        DXEcho(name: "bedrock session token, stream error code", key: DXCredential.sessionToken, json: false) {
            await DXShownWire.bedrock(DXKeyPath.named("bedrock stream error code").reply($0))
        },
        DXEcho(name: "bedrock session token, stream exception message", key: DXCredential.sessionToken, inType: false) {
            await DXShownWire.bedrock(DXWire.bedrockFrame([(":message-type", "exception"), (":exception-type", "ExpiredTokenException"),
                                                           (":content-type", "application/json")], #"{"message":"token \#($0) expired"}"#))
        },
        DXEcho(name: "openai whole answer http code", key: DXKey.long) {
            try await DXShownWire.wholeAnswer(DXKeyPath.body(401, #"{"error":{"code":"\#($0)","message":"key \#($0) refused"}}"#),
                                              key: DXKey.long)
        },
        DXEcho(name: "openai whole answer error object", key: DXKey.long) {
            try await DXShownWire.wholeAnswer(DXKeyPath.body(200, #"{"error":{"type":"\#($0)","message":"key \#($0) refused"}}"#),
                                              key: DXKey.long)
        },
        DXEcho(name: "openai whole answer problem title", key: DXKey.long) {
            try await DXShownWire.wholeAnswer(DXKeyPath.body(200, #"{"title":"\#($0)","detail":"key \#($0) refused"}"#),
                                              key: DXKey.long)
        },
        DXEcho(name: "hosted me error type", key: DXCredential.hostedSession) {
            await DXShownWire.hostedMe(DXKeyPath.body(500, #"{"error":{"type":"\#($0)","message":"session \#($0) refused"}}"#))
        },
        DXEcho(name: "hosted me message", key: DXCredential.hostedSession, inType: false) {
            await DXShownWire.hostedMe(DXKeyPath.body(403, #"{"message":"session \#($0) refused"}"#))
        },
        DXEcho(name: "notion test code", key: DXKey.notion) {
            await DXShownWire.notionTest(DXKeyPath.body(409, #"{"object":"error","status":409,"code":"\#($0)","message":"token \#($0) refused"}"#))
        },
    ]

    static func named(_ name: String) -> DXEcho { all.first { $0.name == name }! }
}

@Suite struct DiagnosticsCredentialNoticeTests {
    /// The rig's paths, each its own key escaped each way (DiagnosticsEscapedKeyTests.escapedKey), as the user is shown it.
    @Test(arguments: DiagnosticsEscapedKeyTests.escapedCases)
    func escapedKeyIsNotShown(_ name: String) async throws {
        let parts = name.components(separatedBy: " / ")
        let path = DXKeyPath.named(parts[0]), escape = try #require(DXEscape(rawValue: parts[1]))
        let error = try await DXShownWire.error(path, path.reply(escape.json(path.key)), key: path.key)
        DXShown.expectNoKey(error, key: path.key, inType: true, name)
    }

    /// The rig's keys of other lengths and shapes, and its parts of a key (DiagnosticsEscapedKeyTests.keyShape).
    @Test(arguments: DiagnosticsEscapedKeyTests.shapePaths.flatMap { path in
        DiagnosticsEscapedKeyTests.shapes.map { "\(path) / \($0.name)" }
    })
    func keyShapeIsNotShown(_ name: String) async throws {
        let parts = name.components(separatedBy: " / ")
        let path = DXKeyPath.named(parts[0])
        let shape = try #require(DiagnosticsEscapedKeyTests.shapes.first { $0.name == parts[1] })
        let error = try await DXShownWire.error(path, path.reply(shape.value), key: shape.key)
        DXShown.expectNoKey(error, key: shape.key, inType: true, name)
    }

    static var echoCases: [String] {
        DXEcho.all.flatMap { echo in DXShown.escapes(of: echo.key, json: echo.json).map { "\(echo.name) / \($0)" } }
    }

    /// Bedrock's session token, the retry without streaming, the hosted service's /me and Notion's Test: the key escaped
    /// each way, shown nowhere and in no diagnostic.
    @Test(arguments: echoCases)
    func echoedCredentialIsNotShown(_ name: String) async throws {
        let parts = name.components(separatedBy: " / ")
        let echo = DXEcho.named(parts[0]), escape = try #require(DXEscape(rawValue: parts[1]))
        let error = try await echo.error(escape.json(echo.key))
        DXShown.expectNoKey(error, key: echo.key, inType: echo.inType, name)
    }

    static var partCases: [String] {
        DXEcho.all.filter(\.json).flatMap { echo in DXShown.parts.map { "\(echo.name) / \($0.name)" } }
    }

    /// A part of the key, as it is or escaped, on the same paths (those that read JSON).
    @Test(arguments: partCases)
    func partOfACredentialIsNotShown(_ name: String) async throws {
        let parts = name.components(separatedBy: " / ")
        let echo = DXEcho.named(parts[0])
        let part = try #require(DXShown.parts.first { $0.name == parts[1] })
        let error = try await echo.error(part.value(echo.key))
        DXShown.expectNoKey(error, key: echo.key, inType: echo.inType, name)
    }

    /// Bedrock: both credentials its request carries, in one answer.
    @Test func bothOfBedrocksCredentialsInOneAnswer() async throws {
        let token = DXEscape.slash.json(DXCredential.sessionToken)
        let reply = DXKeyPath.body(403, #"{"__type":"com.amazon.coral#AccessDeniedException","message":"key \#(DXKey.accessKeyID) with token \#(token) denied"}"#)
        let error = try #require(await DXShownWire.bedrock(reply))
        DXShown.expectNoKey(error, key: DXKey.accessKeyID, "the access key ID")
        DXShown.expectNoKey(error, key: DXCredential.sessionToken, "the session token")
        #expect(DXShown.describe(error, in: "en") == "Bedrock AccessDeniedException: key *** with token *** denied")
    }

    /// The hosted service's own answers stay what they mean with the token in them: signed out, out of requests, refused.
    @Test func theHostedServicesOwnAnswersStay() async throws {
        let token = DXCredential.hostedSession
        let body = #"{"error":{"type":"\#(token)","message":"\#(token)"}}"#
        #expect(await DXShownWire.hostedMe(DXKeyPath.body(401, body)) as? ProviderError == .signedOut)
        #expect(await DXShownWire.hostedMe(DXKeyPath.body(402, body)) as? ProviderError == .quotaExhausted)
        let refusal = #"{"error":{"type":"OpenAIcontent_filter","message":"\#(token)"}}"#
        #expect(await DXShownWire.hostedMe(DXKeyPath.body(502, refusal)) as? ProviderError == .refused(.hosted))
    }

    /// A control: an answer, what it is shown as (each text, `DXShown.texts`) and its kind.
    struct Control: Sendable {
        let name: String
        let error: @Sendable () async throws -> Error?
        let texts: [String: String]
        let kind: String

        /// A provider's error: `errorDescription`, then `UIText.describe` in English and in Simplified Chinese.
        static func shown(_ description: String, en: String, zh: String) -> [String: String] {
            ["errorDescription": description, "describe en": en, "describe zh-Hans": zh]
        }

        /// A note's error: its message in English (its `errorDescription` too) and in Simplified Chinese.
        static func note(en: String, zh: String) -> [String: String] {
            ["errorDescription": en, "describe en": en, "describe zh-Hans": zh, "message en": en, "message zh-Hans": zh]
        }
    }

    static let controls: [Control] = {
        let key = DXKey.short, every = DXEscape.everyCharacter.json(DXKey.short), long = DXKey.long
        let notion = DXKey.notion, everyNotion = DXEscape.everyCharacter.json(DXKey.notion)
        let token = DXEscape.everyCharacter.json(DXCredential.sessionToken)
        let session = DXEscape.everyCharacter.json(DXCredential.hostedSession)
        let help = "You can find your API key at https://platform.openai.com/account/api-keys."
        return [
            Control(name: "anthropic: a legitimate type, the key escaped as the whole message", error: {
                try await DXWire.error(.anthropic, DXKeyPath.body(429, #"{"type":"error","error":{"type":"rate_limit_error","message":"\#(every)"}}"#), key: key)
            }, texts: Control.shown("Claude API rate_limit_error: ***", en: "Claude API rate_limit_error: ***",
                                    zh: "Claude API rate_limit_error：***"),
            kind: "anthropic http 429 rate_limit_error"),
            Control(name: "openai: the key, one character escaped, in the server's sentence", error: {
                let value = DXEscape.oneCharacter.json(key)
                return try await DXWire.error(.openai, DXKeyPath.body(401, #"{"error":{"code":"invalid_api_key","message":"Incorrect API key provided: \#(value). \#(help)"}}"#), key: key)
            }, texts: Control.shown("OpenAI-compatible API invalid_api_key: Incorrect API key provided: ***. \(help)",
                                    en: "OpenAI-compatible API invalid_api_key: Incorrect API key provided: ***. \(help)",
                                    zh: "兼容 OpenAI 的服务 invalid_api_key：Incorrect API key provided: ***. \(help)"),
            kind: "openai http 401 invalid_api_key"),
            Control(name: "gemini: the key's last 24 characters", error: {
                let tail = String(long.suffix(24))
                return try await DXWire.error(.gemini, DXKeyPath.body(400, #"{"error":{"code":400,"status":"INVALID_ARGUMENT","message":"API key not valid (it ends \#(tail)). Please pass a valid API key."}}"#), key: long)
            }, texts: Control.shown("Gemini API INVALID_ARGUMENT: API key not valid (it ends ***). Please pass a valid API key.",
                                    en: "Gemini API INVALID_ARGUMENT: API key not valid (it ends ***). Please pass a valid API key.",
                                    zh: "Gemini API INVALID_ARGUMENT：API key not valid (it ends ***). Please pass a valid API key."),
            kind: "gemini http 400 INVALID_ARGUMENT"),
            Control(name: "anthropic: 7 characters every key starts with stay", error: {
                try await DXWire.error(.anthropic, DXKeyPath.body(401, #"{"type":"error","error":{"type":"authentication_error","message":"Claude API keys start with sk-ant-; this one is not valid"}}"#), key: key)
            }, texts: Control.shown("Claude API authentication_error: Claude API keys start with sk-ant-; this one is not valid",
                                    en: "Claude API authentication_error: Claude API keys start with sk-ant-; this one is not valid",
                                    zh: "Claude API authentication_error：Claude API keys start with sk-ant-; this one is not valid"),
            kind: "anthropic http 401 authentication_error"),
            Control(name: "hosted stream: a legitimate type", error: {
                try await DXWire.error(.hosted, DXKeyPath.line(#"data: {"error":{"type":"ThrottlingException","message":"\#(every)"}}"#), key: key)
            }, texts: Control.shown("AllInOneIME Cloud ThrottlingException: ***", en: "AllInOneIME Cloud (sign in) ThrottlingException: ***",
                                    zh: "AllInOneIME 云（登录即用） ThrottlingException：***"),
            kind: "hosted stream ThrottlingException"),
            Control(name: "openai whole answer: a legitimate code", error: {
                try await DXShownWire.wholeAnswer(DXKeyPath.body(401, #"{"error":{"code":"invalid_api_key","message":"Incorrect API key provided: \#(every)"}}"#), key: key)
            }, texts: Control.shown("OpenAI-compatible API invalid_api_key: Incorrect API key provided: ***",
                                    en: "OpenAI-compatible API invalid_api_key: Incorrect API key provided: ***",
                                    zh: "兼容 OpenAI 的服务 invalid_api_key：Incorrect API key provided: ***"),
            kind: "openai http 401 invalid_api_key"),
            Control(name: "bedrock: the access key ID in the server's sentence", error: {
                try await DXWire.bedrockError(DXKeyPath.body(403, #"{"__type":"com.amazon.coral#UnrecognizedClientException","message":"The security token included in the request is invalid (\#(DXKey.accessKeyID))"}"#))
            }, texts: Control.shown("Bedrock UnrecognizedClientException：The security token included in the request is invalid (***)",
                                    en: "Bedrock UnrecognizedClientException: The security token included in the request is invalid (***)",
                                    zh: "Bedrock UnrecognizedClientException：The security token included in the request is invalid (***)"),
            kind: "http 403 UnrecognizedClientException"),
            Control(name: "bedrock: the session token escaped", error: {
                await DXShownWire.bedrock(DXKeyPath.body(403, #"{"__type":"com.amazon.coral#ExpiredTokenException","message":"The security token \#(token) is expired"}"#))
            }, texts: Control.shown("Bedrock ExpiredTokenException：The security token *** is expired",
                                    en: "Bedrock ExpiredTokenException: The security token *** is expired",
                                    zh: "Bedrock ExpiredTokenException：The security token *** is expired"),
            kind: "http 403 ExpiredTokenException"),
            Control(name: "hosted me: a legitimate type", error: {
                await DXShownWire.hostedMe(DXKeyPath.body(500, #"{"error":{"type":"internal_error","message":"session \#(session) refused"}}"#))
            }, texts: Control.shown("AllInOneIME Cloud internal_error: session *** refused",
                                    en: "AllInOneIME Cloud (sign in) internal_error: session *** refused",
                                    zh: "AllInOneIME 云（登录即用） internal_error：session *** refused"),
            kind: "hosted http 500 internal_error"),
            Control(name: "notion: a legitimate code, the token escaped in the message", error: {
                await DXWire.notionError(DXKeyPath.body(400, #"{"object":"error","status":400,"code":"validation_error","message":"\#(everyNotion)"}"#), token: notion)
            }, texts: Control.note(en: "Notion refused the note (validation_error)", zh: "Notion 没有接受这条笔记（validation_error）"),
            kind: "notion refused validation_error"),
            Control(name: "notion: the token in a longer code", error: {
                await DXWire.notionError(DXKeyPath.body(400, #"{"object":"error","status":400,"code":"bad_token:\#(notion)","message":"x"}"#), token: notion)
            }, texts: Control.note(en: "Notion refused the note (bad_token:***)", zh: "Notion 没有接受这条笔记（bad_token:***）"),
            kind: "notion refused other"),
            Control(name: "notion: no code, its status as before", error: {
                await DXWire.notionError(DXKeyPath.body(400, #"{"object":"error","status":400,"message":"\#(notion)"}"#), token: notion)
            }, texts: Control.note(en: "Notion refused the note (HTTP 400)", zh: "Notion 没有接受这条笔记（HTTP 400）"),
            kind: "notion refused HTTP 400"),
            Control(name: "notion test: a legitimate code", error: {
                await DXShownWire.notionTest(DXKeyPath.body(409, #"{"object":"error","status":409,"code":"conflict_error","message":"\#(everyNotion)"}"#))
            }, texts: Control.note(en: "Notion refused the note (conflict_error)", zh: "Notion 没有接受这条笔记（conflict_error）"),
            kind: "notion refused conflict_error"),
        ]
    }()

    /// Controls: the notice as it was but for "***" where the key was (none here, where none of it was), each text exactly.
    @Test(arguments: controls.map(\.name))
    func theRestOfTheNoticeStays(_ name: String) async throws {
        let control = try #require(Self.controls.first { $0.name == name })
        let made = try await control.error()
        let error = try #require(made, "\(name): no error")
        #expect(DXShown.texts(error) == control.texts, "\(name)")
        #expect(InputSession.errorKind(error) == control.kind, "\(name)")
    }
}

/// Decided beyond round 2 (see the top of the file).
@Suite struct DiagnosticsIDTokenAndRawAnswerTests {
    /// Signing in: /login's ID token, which a refusal echoes in its type and its message, as it is and escaped.
    @Test(arguments: [DXEscape.none, .everyCharacter])
    func theIDTokenSignInSendsIsNotShown(_ escape: DXEscape) async {
        let value = escape.json(DXCredential.idToken)
        let reply = DXKeyPath.body(400, #"{"error":{"type":"\#(value)","message":"id token \#(value) is not valid"}}"#)
        let error = await DXShownWire.signIn(reply)
        DXShown.expectNoKey(error, key: DXCredential.idToken, inType: true, "sign-in \(escape)")
    }

    /// An answer in JSON with no message where its client reads one, which the notice shows as it came (the raw body or
    /// event, capped): the key in it escaped (as the rig escapes it); and, the control, part of it as it is.
    static let raw: [(name: String, key: String, error: @Sendable () async throws -> Error?)] = {
        let short = DXKey.short, akid = DXKey.accessKeyID, session = DXCredential.hostedSession
        return [
            ("anthropic http, the key escaped in a field of its own", short, {
                let value = DXEscape.everyCharacter.json(short)
                return try await DXWire.error(.anthropic, DXKeyPath.body(403, #"{"type":"error","error":{"type":"permission_error","detail":"\#(value)"}}"#), key: short)
            }),
            ("openai http, FastAPI's detail, the key escaped", short, {
                let value = DXEscape.mixedCaseHex.json(short)
                return try await DXWire.error(.openai, DXKeyPath.body(401, #"{"detail":"Invalid key: \#(value)"}"#), key: short)
            }),
            ("bedrock http, the access key ID escaped in a body with no message", akid, {
                try await DXWire.bedrockError(DXKeyPath.body(403, #"{"Reason":"\#(DXEscape.everyCharacter.json(akid))"}"#))
            }),
            ("bedrock stream exception, the access key ID escaped in a payload with no message", akid, {
                try await DXWire.bedrockError(DXWire.bedrockFrame([(":message-type", "exception"), (":exception-type", "ValidationException"),
                                                                    (":content-type", "application/json")],
                                                                   #"{"reason":"\#(DXEscape.everyCharacter.json(akid))"}"#))
            }),
            ("hosted me, the session token escaped in an error with no message", session, {
                await DXShownWire.hostedMe(DXKeyPath.body(500, #"{"error":{"type":"internal_error","detail":"\#(DXEscape.everyCharacter.json(session))"}}"#))
            }),
            ("openai http, FastAPI's detail, the long key's last 24 characters as they are (the control)", DXKey.long, {
                let tail = String(DXKey.long.suffix(24))
                return try await DXWire.error(.openai, DXKeyPath.body(401, #"{"detail":"Invalid key: ...\#(tail)"}"#), key: DXKey.long)
            }),
        ]
    }()

    @Test(arguments: raw.map(\.name))
    func aKeyInAnAnswerShownAsItCameIsNotShown(_ name: String) async throws {
        let item = try #require(Self.raw.first { $0.name == name })
        let error = try await item.error()
        DXShown.expectNoKey(error, key: item.key, masked: false, name)
    }
}
