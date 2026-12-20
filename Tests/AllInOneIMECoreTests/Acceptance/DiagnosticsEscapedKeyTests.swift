import Foundation
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

enum DXKey {
    static let short = "sk-ant-DXKEY21-q7Wm2Rt9Lp4Zx8Vn3Kb6Hj"
    static let forty = "sk-DXKEY22-Wq7m2Rt9Lp4Zx8Vn3Kb6HjYc5Fg2T"
    static let long = "sk-proj-DXKEY23-Pq4Ws8Ek2Rm6Tn9Yb3Uc7Vh5Jx1Lz0Ad4Sf8Gk2Mr"
    static let slashed = "DXKEY24/q7Wm2Rt9Lp4Zx8Vn3Kb6"
    static let accessKeyID = DXS.accessKeyID
    static let notion = "secret_DXKEY26q7Wm2Rt9Lp4Zx8Vn3Kb6"

    static func pieces(_ key: String, length: Int = 8) -> [String] {
        let characters = Array(key)
        guard characters.count >= length else { return [key] }
        return (0...(characters.count - length)).map { String(characters[$0..<($0 + length)]) }
    }

    static func found(_ key: String, in texts: [String: [String]]) -> [String] {
        let pieces = pieces(key)
        var hits: [String] = []
        for (surface, lines) in texts.sorted(by: { $0.key < $1.key }) {
            for line in lines {
                let readings = [line, line.removingPercentEncoding ?? line, ReportDraftRig.unescaped(line)]
                if let piece = pieces.first(where: { piece in readings.contains { $0.contains(piece) } }) {
                    hits.append("\"\(piece)\" in \(surface): \(line.prefix(160))")
                }
            }
        }
        return hits
    }
}

enum DXEscape: String, CaseIterable, Sendable {
    case none
    case oneCharacter
    case everyCharacter
    case mixedCaseHex
    case slash

    func json(_ text: String) -> String {
        func escaped(_ character: Character, upper: Bool) -> String {
            let hex = String(format: "%04x", character.unicodeScalars.first!.value)
            return "\\u" + (upper ? hex.uppercased() : hex)
        }
        let characters = Array(text)
        switch self {
        case .none: return text
        case .oneCharacter:
            return characters.enumerated().map { $0.offset == 2 ? escaped($0.element, upper: false) : String($0.element) }.joined()
        case .everyCharacter: return characters.map { escaped($0, upper: false) }.joined()
        case .mixedCaseHex: return characters.enumerated().map { escaped($0.element, upper: $0.offset.isMultiple(of: 2)) }.joined()
        case .slash: return text.replacingOccurrences(of: "/", with: "\\/")
        }
    }
}

struct DXKeyPath: Sendable {
    let name: String
    let provider: Provider?
    let reply: @Sendable (_ value: String) -> DXStub.Reply
    var json = true

    static func body(_ status: Int, _ json: String) -> DXStub.Reply {
        DXStub.Reply(status: status, headers: ["Content-Type": "application/json"], chunks: [Data(json.utf8)])
    }

    static func line(_ text: String) -> DXStub.Reply { DXStub.events([text]) }

    static let all: [DXKeyPath] = [
        DXKeyPath(name: "anthropic http type", provider: .anthropic) {
            body(403, #"{"type":"error","error":{"type":"\#($0)","message":"key \#($0) refused"}}"#)
        },
        DXKeyPath(name: "anthropic stream type", provider: .anthropic) {
            line(#"data: {"type":"error","error":{"type":"\#($0)","message":"key \#($0) refused"}}"#)
        },
        DXKeyPath(name: "openai http code", provider: .openai) {
            body(401, #"{"error":{"code":"\#($0)","message":"key \#($0) refused"}}"#)
        },
        DXKeyPath(name: "openai http type", provider: .openai) {
            body(401, #"{"error":{"type":"\#($0)","message":"key \#($0) refused"}}"#)
        },
        DXKeyPath(name: "openai stream code", provider: .openai) {
            line(#"data: {"error":{"code":"\#($0)","message":"key \#($0) refused"}}"#)
        },
        DXKeyPath(name: "openai problem title", provider: .openai) {
            line(#"{"title":"\#($0)","detail":"key \#($0) refused","status":"\#($0)"}"#)
        },
        DXKeyPath(name: "gemini http status", provider: .gemini) {
            body(400, #"{"error":{"code":400,"status":"\#($0)","message":"key \#($0) refused"}}"#)
        },
        DXKeyPath(name: "gemini stream status", provider: .gemini) {
            line(#"data: {"error":{"code":500,"status":"\#($0)","message":"key \#($0) refused"}}"#)
        },
        DXKeyPath(name: "hosted http type", provider: .hosted) {
            body(500, #"{"error":{"type":"\#($0)","message":"key \#($0) refused"}}"#)
        },
        DXKeyPath(name: "hosted stream type", provider: .hosted) {
            line(#"data: {"error":{"type":"\#($0)","message":"key \#($0) refused"}}"#)
        },
        DXKeyPath(name: "bedrock body __type", provider: .bedrock) {
            body(400, #"{"__type":"com.amazon.coral#\#($0)","message":"key \#($0) refused"}"#)
        },
        DXKeyPath(name: "bedrock header type", provider: .bedrock, reply: {
            DXStub.json(403, ["message": "refused"], headers: ["x-amzn-ErrorType": $0 + ":http://internal.amazon.com/coral/"])
        }, json: false),
        DXKeyPath(name: "bedrock stream exception type", provider: .bedrock, reply: {
            DXWire.bedrockFrame([(":message-type", "exception"), (":exception-type", $0), (":content-type", "application/json")],
                                #"{"message":"refused"}"#)
        }, json: false),
        DXKeyPath(name: "bedrock stream error code", provider: .bedrock, reply: {
            DXWire.bedrockFrame([(":message-type", "error"), (":error-code", $0), (":error-message", "refused")], "")
        }, json: false),
        DXKeyPath(name: "notion code", provider: nil) {
            body(400, #"{"object":"error","status":400,"code":"\#($0)","message":"key \#($0) refused"}"#)
        },
    ]

    static func named(_ name: String) -> DXKeyPath { all.first { $0.name == name }! }

    var key: String {
        switch provider {
        case .bedrock: DXKey.accessKeyID
        case nil: DXKey.notion
        default: DXKey.short
        }
    }

    func error(_ reply: DXStub.Reply, key: String) async throws -> (Error?, [String]) {
        let log = DXLog()
        defer { log.end() }
        let error: Error?
        switch provider {
        case nil: error = await DXWire.notionError(reply, token: key)
        case .bedrock?: error = try await DXWire.bedrockError(reply, accessKeyID: key)
        case let provider?: error = try await DXWire.error(provider, reply, key: key)
        }
        return (error, log.heard)
    }
}

@Suite(.serialized)
struct DiagnosticsEscapedKeyTests {
    static func expectNoKey(_ path: DXKeyPath, value: String, key: String, _ name: String) async throws {
        let (error, heard) = try await path.error(path.reply(value), key: key)
        guard let error else {
            Issue.record("\(name): no error")
            return
        }
        let (kind, of) = DXSurfaces.of(error)
        var surfaces = of
        surfaces.log += heard
        let found = DXKey.found(key, in: surfaces.all)
        #expect(found.isEmpty, "\(name): the key is in the diagnostics (kind \"\(kind.prefix(120))\"): \(found)")
        #expect(kind.split(separator: " ").contains("other"), "\(name): not `other` where the key was: \(kind.prefix(120))")
    }

    static var escapedCases: [String] {
        DXKeyPath.all.flatMap { path in
            (path.json ? [DXEscape.none, .oneCharacter, .everyCharacter, .mixedCaseHex] : [.none]).map { "\(path.name) / \($0)" }
        }
    }

    @Test(arguments: escapedCases)
    func escapedKey(_ name: String) async throws {
        let parts = name.components(separatedBy: " / ")
        let path = DXKeyPath.named(parts[0]), escape = DXEscape(rawValue: parts[1])!
        try await Self.expectNoKey(path, value: escape.json(path.key), key: path.key, name)
    }

    static let shapes: [(name: String, key: String, value: String)] = [
        ("40 characters, every one escaped", DXKey.forty, DXEscape.everyCharacter.json(DXKey.forty)),
        ("40 characters, one escaped", DXKey.forty, DXEscape.oneCharacter.json(DXKey.forty)),
        ("57 characters, every one escaped", DXKey.long, DXEscape.everyCharacter.json(DXKey.long)),
        ("a slash written \\/", DXKey.slashed, DXEscape.slash.json(DXKey.slashed)),
        ("a slash written \\/, the rest mixed-case hex", DXKey.slashed,
         DXEscape.mixedCaseHex.json(String(DXKey.slashed.prefix(7))) + "\\/" + DXEscape.mixedCaseHex.json(String(DXKey.slashed.dropFirst(8)))),
        ("the key in a longer type", DXKey.forty.dropFirst(20).description,
         "bad_key:" + DXEscape.oneCharacter.json(String(DXKey.forty.dropFirst(20)))),
        ("the long key's last 24 characters", DXKey.long, String(DXKey.long.suffix(24))),
        ("the long key's last 24 characters, escaped", DXKey.long, DXEscape.everyCharacter.json(String(DXKey.long.suffix(24)))),
        ("the long key's first 40 characters", DXKey.long, String(DXKey.long.prefix(40))),
    ]

    static let shapePaths = ["anthropic http type", "openai problem title", "gemini stream status", "notion code"]

    @Test(arguments: shapePaths.flatMap { path in shapes.map { "\(path) / \($0.name)" } })
    func keyShape(_ name: String) async throws {
        let parts = name.components(separatedBy: " / ")
        let path = DXKeyPath.named(parts[0]), shape = Self.shapes.first { $0.name == parts[1] }!
        try await Self.expectNoKey(path, value: shape.value, key: shape.key, name)
    }

    static let legitimate: [(path: String, reply: DXStub.Reply, code: String)] = {
        let key = DXEscape.everyCharacter.json(DXKey.short)
        let notion = DXEscape.everyCharacter.json(DXKey.notion)
        return [
            ("anthropic http type", DXKeyPath.body(429, #"{"type":"error","error":{"type":"rate_limit_error","message":"\#(key)"}}"#),
             "rate_limit_error"),
            ("openai http code", DXKeyPath.body(401, #"{"error":{"code":"invalid_api_key","message":"\#(key)"}}"#), "invalid_api_key"),
            ("gemini http status", DXKeyPath.body(429, #"{"error":{"code":429,"status":"RESOURCE_EXHAUSTED","message":"\#(key)"}}"#),
             "RESOURCE_EXHAUSTED"),
            ("bedrock body __type", DXKeyPath.body(403, #"{"__type":"com.amazon.coral#AccessDeniedException","message":"\#(key)"}"#),
             "AccessDeniedException"),
            ("notion code", DXKeyPath.body(400, #"{"object":"error","status":400,"code":"validation_error","message":"\#(notion)"}"#),
             "validation_error"),
        ]
    }()

    @Test(arguments: legitimate.map(\.path))
    func legitimateCodeStays(_ name: String) async throws {
        let item = Self.legitimate.first { $0.path == name }!
        let path = DXKeyPath.named(name)
        let (error, heard) = try await path.error(item.reply, key: path.key)
        guard let error else {
            Issue.record("\(name): no error")
            return
        }
        let (kind, of) = DXSurfaces.of(error)
        var surfaces = of
        surfaces.log += heard
        #expect(DXKey.found(path.key, in: surfaces.all).isEmpty, "\(name): the key is in the diagnostics")
        #expect(kind.split(separator: " ").contains(Substring(item.code)), "\(name): \(item.code) is gone: \(kind)")
    }
}

struct DiagnosticsNotionFallbackTests {
    static func notion(_ status: Int, code: String?) -> DXStub.Reply {
        var object: [String: Any] = ["object": "error", "status": status, "message": DXS.message]
        if let code { object["code"] = code }
        return DXStub.json(status, object)
    }

    @Test(arguments: ["HTTP 123456", "HTTP 400", "HTTP 4 0 0", "HTTP 400 leak", "http 400", "HTTP 99999999999999999999"])
    func aServersCodeLikeOurFallbackIsOther(_ code: String) async throws {
        let error = try #require(await DXWire.notionError(Self.notion(400, code: code)))
        #expect(InputSession.errorKind(error) == "notion refused other", "the server's \"\(code)\": \(InputSession.errorKind(error))")
    }

    @Test(arguments: [(400, notion(400, code: nil)), (422, notion(422, code: nil)), (400, notion(400, code: "")),
                      (409, DXStub.text(409, DXS.html, type: "text/html"))])
    func ourOwnStatusStays(_ status: Int, _ reply: DXStub.Reply) async throws {
        let error = try #require(await DXWire.notionError(reply))
        #expect(InputSession.errorKind(error) == "notion refused HTTP \(status)")
    }
}

extension DiagnosticsClosedSetSessionTests {
    @Suite struct NotionFallback {
        @Test(arguments: [("HTTP 123456", "@note: not saved: notion refused other"),
                          ("HTTP 400", "@note: not saved: notion refused other"),
                          (nil, "@note: not saved: notion refused HTTP 400")] as [(String?, String)])
        func theSessionLogsIt(_ code: String?, _ line: String) async {
            await withInterfaceLanguage("en") {
                let notion = DiagnosticsNotionFallbackTests.notion(400, code: code)
                let rig = DXSessionRig(.anthropic, replies: [DXStub.text(500, "")], notion: notion)
                rig.run("note", "milk") { rig.log.heard.contains { $0.hasPrefix("@note: not saved") } }
                rig.log.end()
                #expect(rig.log.heard.contains(line), "not \"\(line)\": \(rig.log.heard.filter { $0.contains("@note") })")
                #expect(!rig.log.heard.contains { $0.contains("123456") }, "the server's code is in the log")
            }
        }
    }

    @Suite struct EscapedKey {
        static func expectNoKey(_ surfaces: DXSurfaces, key: String, _ name: String) {
            let found = DXKey.found(key, in: surfaces.all)
            #expect(found.isEmpty, "\(name): the key left the Mac in the diagnostics: \(found)")
            #expect(surfaces.log.contains { $0.contains(" other") }, "\(name): no `other` in the log")
        }

        @Test func anthropicTypeEveryCharacterEscaped() async {
            await withInterfaceLanguage("en") {
                let key = DXEscape.everyCharacter.json(DXS.key)
                let rig = DXSessionRig(.anthropic, replies: [DXKeyPath.body(403, #"{"type":"error","error":{"type":"\#(key)","message":"\#(key)"}}"#)])
                rig.askAndFail()
                Self.expectNoKey(rig.report(), key: DXS.key, "anthropic")
            }
        }

        @Test func openAIProblemTitleMixedCaseHex() async {
            await withInterfaceLanguage("en") {
                let key = DXEscape.mixedCaseHex.json(DXS.key)
                let rig = DXSessionRig(.openai, replies: [DXKeyPath.line(#"{"title":"\#(key)","detail":"\#(key)"}"#)])
                rig.askAndFail()
                Self.expectNoKey(rig.report(), key: DXS.key, "openai problem")
            }
        }

        @Test func geminiStatusOneCharacterEscaped() async {
            await withInterfaceLanguage("en") {
                let key = DXEscape.oneCharacter.json(DXS.key)
                let rig = DXSessionRig(.gemini, replies: [DXKeyPath.body(400, #"{"error":{"code":400,"status":"\#(key)","message":"\#(key)"}}"#)])
                rig.askAndFail()
                Self.expectNoKey(rig.report(), key: DXS.key, "gemini")
            }
        }

        @Test func bedrockHeaderAccessKeyID() async {
            await withInterfaceLanguage("en") {
                let error = DXStub.json(403, ["message": "refused"], headers: ["x-amzn-ErrorType": DXS.accessKeyID + ":http://x/"])
                let rig = DXSessionRig(.bedrock, replies: [error])
                rig.askAndFail()
                Self.expectNoKey(rig.report(), key: DXS.accessKeyID, "bedrock")
            }
        }

        @Test(arguments: [DXEscape.none, .everyCharacter])
        func notionToken(_ escape: DXEscape) async {
            await withInterfaceLanguage("en") {
                let token = escape.json(DXNotion.token)
                let notion = DXKeyPath.body(400, #"{"object":"error","status":400,"code":"\#(token)","message":"\#(token)"}"#)
                let rig = DXSessionRig(.anthropic, replies: [DXStub.text(500, "")], notion: notion)
                rig.run("note", "milk") { rig.log.heard.contains { $0.hasPrefix("@note: not saved: notion refused") } }
                Self.expectNoKey(rig.report(), key: DXNotion.token, "notion \(escape)")
            }
        }
    }
}
