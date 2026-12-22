import Foundation
import os
import Testing
@testable import AllInOneIMECore

struct AICCall: Sendable {
    var request: AppleModelRequest
    var guided: Bool
    var schema: GuidedSchema?
    var toolNames: [String]
    var toolOutputs: [String]

    var text: String {
        ([request.instructions] + request.examples.flatMap { [$0.prompt, $0.response] } + [request.prompt] + toolOutputs)
            .joined(separator: "\n")
    }
}

final class AICAppleStub: AppleGuidedBackend, Sendable {
    let availability: AppleModelAvailability
    var contextSize: Int { 4096 }
    var supportedLanguages: Set<String> { ["en", "zh", "fr", "de", "ja"] }
    private let state: OSAllocatedUnfairLock<(answers: [String], calls: [AICCall])>

    init(_ answers: [String] = [], availability: AppleModelAvailability = .available) {
        self.availability = availability
        state = OSAllocatedUnfairLock(initialState: (answers, []))
    }

    var calls: [AICCall] { state.withLock { $0.calls } }

    func enqueue(_ answer: String) { state.withLock { $0.answers.append(answer) } }

    private func next() -> String {
        state.withLock { s in
            guard let first = s.answers.first else { return #"{"changes": []}"# }
            if s.answers.count > 1 { s.answers.removeFirst() }
            return first
        }
    }

    func respond(to request: AppleModelRequest) -> AsyncThrowingStream<AppleModelSnapshot, Error> {
        state.withLock { $0.calls.append(AICCall(request: request, guided: false, schema: nil, toolNames: [], toolOutputs: [])) }
        let text = next()
        return AsyncThrowingStream { continuation in
            continuation.yield(AppleModelSnapshot(text: text))
            continuation.finish()
        }
    }

    func respond(to request: AppleModelRequest, schema: GuidedSchema, tools: [GuidedTool]) async throws -> String {
        var outputs: [String] = []
        for tool in tools {
            outputs.append(await tool.call(Dictionary(uniqueKeysWithValues: tool.arguments.map { ($0.name, "WeChat") })))
        }
        let call = AICCall(request: request, guided: true, schema: schema, toolNames: tools.map(\.name), toolOutputs: outputs)
        state.withLock { $0.calls.append(call) }
        return next()
    }
}

final class AICHTTPStub: URLProtocol, @unchecked Sendable {
    private static let state = OSAllocatedUnfairLock(initialState: (replies: [String: [String]](), bodies: [String: [Data]]()))

    static func enqueue(_ host: String, _ answer: String) { state.withLock { $0.replies[host, default: []].append(answer) } }
    static func bodies(_ host: String) -> [Data] { state.withLock { $0.bodies[host] ?? [] } }

    static func sentTexts(_ host: String) -> [String] {
        bodies(host).map { data in
            guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
                return String(decoding: data, as: UTF8.self)
            }
            func text(_ any: Any?) -> String {
                if let s = any as? String { return s }
                if let list = any as? [[String: Any]] { return list.map { text($0["text"] ?? $0["content"]) }.joined(separator: "\n") }
                return ""
            }
            let messages = (json["messages"] as? [[String: Any]] ?? []).map { text($0["content"]) }
            return ([text(json["system"])] + messages).joined(separator: "\n")
        }
    }

    static func session() -> URLSession {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [AICHTTPStub.self]
        return URLSession(configuration: configuration)
    }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    private static func body(of request: URLRequest) -> Data {
        if let data = request.httpBody { return data }
        guard let stream = request.httpBodyStream else { return Data() }
        stream.open()
        defer { stream.close() }
        var data = Data()
        var buffer = [UInt8](repeating: 0, count: 8192)
        while true {
            let n = stream.read(&buffer, maxLength: buffer.count)
            if n <= 0 { break }
            data.append(buffer, count: n)
        }
        return data
    }

    static func sse(_ text: String) -> Data {
        let delta = try! JSONSerialization.data(withJSONObject: [
            "type": "content_block_delta", "index": 0, "delta": ["type": "text_delta", "text": text],
        ] as [String: Any])
        return Data([
            "event: message_start", #"data: {"type":"message_start","message":{"id":"msg_1"}}"#, "",
            "event: content_block_delta", "data: " + String(decoding: delta, as: UTF8.self), "",
            #"data: {"type":"message_delta","delta":{"stop_reason":"end_turn"}}"#, "",
            #"data: {"type":"message_stop"}"#, "", "",
        ].joined(separator: "\n").utf8)
    }

    override func startLoading() {
        let request = self.request
        let host = request.url?.host ?? ""
        let body = Self.body(of: request)
        let answer = Self.state.withLock { s -> String? in
            s.bodies[host, default: []].append(body)
            guard var queue = s.replies[host], !queue.isEmpty else { return nil }
            let next = queue.removeFirst()
            s.replies[host] = queue
            return next
        }
        guard let url = request.url else { return }
        if let answer {
            let http = HTTPURLResponse(url: url, statusCode: 200, httpVersion: "HTTP/1.1", headerFields: ["Content-Type": "text/event-stream"])!
            client?.urlProtocol(self, didReceive: http, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: Self.sse(answer))
        } else {
            let http = HTTPURLResponse(url: url, statusCode: 599, httpVersion: "HTTP/1.1", headerFields: ["Content-Type": "application/json"])!
            client?.urlProtocol(self, didReceive: http, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: Data(#"{"type":"error","error":{"type":"api_error","message":"boom"}}"#.utf8))
        }
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}
}

final class AICSecrets: Sendable {
    private let state = OSAllocatedUnfairLock(initialState: 0)
    func asked() { state.withLock { $0 += 1 } }
    var count: Int { state.withLock { $0 } }
}

struct AICNoCredentials: Error {}

enum AIC {
    static let claudeKey = "sk-ant-" + "api03-Zx8Qw2Lm4Np6Rt0Vb3Yc5Hd7Jf9Kg1Ms2Pu4Wx6Ab8Cd"
    static let geminiKey = "AIzaSyD3x9Qw2Lm4Np6Rt0Vb3Yc5Hd7Jf9Kg1M"
    static let awsKey = "AKIA" + "ZX8QW2LM4NP6RT0V"

    static let bedrockModels = ["us.anthropic.claude-haiku-4-5-20251001-v1:0", "us.anthropic.claude-opus-5-5-v1:0"]
    static let models: [Provider: [String]] = [
        .bedrock: bedrockModels,
        .anthropic: ["claude-haiku-5-5", "claude-opus-5-5"],
        .gemini: ["gemini-3.8-flash", "gemini-3.8-pro"],
        .openai: ["gpt-6-luna", "gpt-6"],
    ]

    static let wechat = AIConfig.AppCatalog.App(bundleID: "com.tencent.xinWeChat", names: ["WeChat", "微信"])
    static let mail = AIConfig.AppCatalog.App(bundleID: "com.apple.mail", names: ["Mail", "邮件"])
    static let word = AIConfig.AppCatalog.App(bundleID: "com.microsoft.Word", names: ["Microsoft Word"])
    static let notesA = AIConfig.AppCatalog.App(bundleID: "com.apple.Notes", names: ["Notes", "备忘录"])
    static let notesB = AIConfig.AppCatalog.App(bundleID: "com.example.notes", names: ["Notes"])
    static let apps = AIConfig.AppCatalog(apps: [wechat, mail, word, notesA, notesB])

    static var base: Config {
        var config = Config.default
        config.provider = .bedrock
        config.awsProfile = "default"
        config.region = nil
        config.setOrder([OutputLanguage.english, OutputLanguage("ja"), .chinese])
        config.setOrder([Language.chinese, .english])
        return config
    }

    static func env(chinese: Bool = false, missingPacks: Set<Language> = [], hasKey: Set<Provider> = [],
                    offered: [Provider] = [.bedrock, .anthropic, .gemini, .openai],
                    profiles: [String] = ["default", "work"], typed: String = "") -> AIConfig.Environment {
        AIConfig.Environment(
            packInstalled: { !missingPacks.contains($0) }, apps: apps, awsProfiles: { profiles },
            knownModels: { models[$0] ?? [] }, offeredProviders: offered,
            hasKey: { hasKey.contains($0) }, chinese: chinese, typedText: typed)
    }

    static let typedURL = "use my own server at https://api.example.com/v1"

    static func context(_ config: Config, env: AIConfig.Environment = env()) -> AIConfigPrompt.Context {
        AIConfigPrompt.Context(config: config, knownModels: models, awsProfiles: env.awsProfiles(),
                               offeredProviders: env.offeredProviders,
                               installedPacks: Set(Language.allCases.filter(env.packInstalled)))
    }

    static func answer(_ changes: [(String, Any)], note: String? = nil) -> String {
        var object: [String: Any] = ["changes": changes.map { ["key": $0.0, "value": $0.1] }]
        if let note { object["note"] = note }
        let data = try! JSONSerialization.data(withJSONObject: object, options: [.sortedKeys, .withoutEscapingSlashes])
        return String(decoding: data, as: UTF8.self)
    }

    static func preview(_ changes: [(String, Any)], config: Config = base, env: AIConfig.Environment = env())
        throws -> Result<AIConfig.Preview, AIConfig.Failure> {
        AIConfig.preview(try AIConfig.parse(answer(changes)), config: config, environment: env)
    }

    static func tempConfig(_ config: Config = base) throws -> URL {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("aic-acceptance-\(UUID().uuidString)", isDirectory: true)
            .appendingPathComponent("config.json")
        precondition(url.standardizedFileURL != Config.defaultURL.standardizedFileURL)
        try config.write(to: url)
        return url
    }

    static func bytes(_ url: URL) throws -> Data { try Data(contentsOf: url) }

    static func roundTrip(_ config: Config) throws -> Config { try Config.load(from: tempConfig(config)) }

    static func service(_ apple: AICAppleStub, secrets: AICSecrets = AICSecrets(), keys: Bool = true) -> AIConfigService {
        AIConfigService(client: ChatClient(bedrock: BedrockClient(session: AICHTTPStub.session()), apple: apple),
                        loadCredentials: { _ in
                            secrets.asked()
                            throw AICNoCredentials()
                        },
                        loadKey: { _, _ in
                            secrets.asked()
                            return keys ? "sk-test-not-a-real-key" : nil
                        })
    }

    static func host() -> String { "aic-\(UUID().uuidString.lowercased()).test" }

    static func onClaude(_ config: Config, host: String) -> Config {
        var config = config
        config.provider = .anthropic
        config.anthropic.baseURL = "https://\(host)"
        return config
    }
}

private let aicAt = KeyEvent(keyCode: 0x13, characters: "@", charactersIgnoringModifiers: "@", modifiers: .shift)
private let aicTab = KeyEvent(keyCode: VirtualKey.tab, characters: "\t")
private let aicCommandZ = KeyEvent(keyCode: 0x06, characters: "z", charactersIgnoringModifiers: "z", modifiers: .command)

func aicInsertsNothing(_ effects: [Composer.Effect]) -> Bool {
    !effects.contains { effect in
        switch effect {
        case let .commit(text): return !text.isEmpty
        case .typeOut, .replaceSelection: return true
        default: return false
        }
    }
}

struct AIConfigAcceptanceTests {

    @Test func allow_everyAllowedSettingWorks() throws {
        let env = AIC.env(hasKey: Set(Provider.allCases), typed: AIC.typedURL)
        typealias Case = (key: String, value: Any, check: (Config) -> Bool)
        let cases: [Case] = [
            ("outputLanguages", ["en", "fr"], { $0.outputLanguages == [.english, OutputLanguage("fr")] }),
            ("inputLanguages", ["en", "zh"], { $0.inputLanguages == [.english, .chinese] }),
            ("defaultInput", "en", { $0.defaultInput == .english }),
            ("candidateLayout", "vertical", { $0.candidateLayout == .vertical }),
            ("typeOut", true, { $0.typeOut }),
            ("typeOutRate", 8, { $0.typeOutRate == 8 }),
            ("typeOutVaries", true, { $0.typeOutVaries }),
            ("typeOutMistakes", true, { $0.typeOutMistakes }),
            ("useSelection", false, { !$0.useSelection }),
            ("rememberQuestions", false, { !$0.rememberQuestions }),
            ("redaction.enabled", true, { $0.redaction.enabled }),
            ("redaction.emails", false, { !$0.redaction.emails }),
            ("redaction.phones", false, { !$0.redaction.phones }),
            ("redaction.cards", false, { !$0.redaction.cards }),
            ("redaction.keys", false, { !$0.redaction.keys }),
            ("redaction.ips", false, { !$0.redaction.ips }),
            ("redaction.customWords.add", ["Nightingale"], { $0.redaction.customWords == ["Nightingale"] }),
            ("checkForUpdates", false, { !$0.checkForUpdates }),
            ("provider", "anthropic", { $0.provider == .anthropic }),
            ("awsProfile", "work", { $0.awsProfile == "work" }),
            ("region", "eu-west-1", { $0.region == "eu-west-1" }),
            ("modelId", AIC.bedrockModels[1], { $0.modelId == AIC.bedrockModels[1] }),
            ("anthropic.model", "claude-opus-5-5", { $0.anthropic.model == "claude-opus-5-5" }),
            ("gemini.model", "gemini-3.8-pro", { $0.gemini.model == "gemini-3.8-pro" }),
            ("openai.model", "gpt-6", { $0.openai.model == "gpt-6" }),
            ("openai.baseURL", "https://api.example.com/v1", { $0.openai.baseURL == "https://api.example.com/v1" }),
            ("appProfiles.WeChat.noAI", true, { $0.profile(for: AIC.wechat.bundleID)?.noAI == true }),
            ("appProfiles.WeChat.suggestionsInsert", "titleAndLink", { $0.profile(for: AIC.wechat.bundleID)?.suggestionsInsert == .titleAndLink }),
            ("commandTrigger", "#", { $0.commandTrigger == "#" }),
        ]
        let covered = Set(cases.map(\.key))
        for setting in AIConfig.Setting.allCases { #expect(covered.contains(setting.path), "no case for \(setting.path)") }
        for field in AIConfig.AppField.allCases { #expect(covered.contains("appProfiles.WeChat.\(field.rawValue)")) }

        for item in cases {
            let preview = try #require(try? AIC.preview([(item.key, item.value)], env: env).get(), "\(item.key) not previewed")
            let changes = preview.rows.filter { $0.status == .change }
            #expect(changes.count == 1 && preview.edits.count == 1, "\(item.key): \(preview.rows)")
            #expect(!preview.rows.contains { $0.isRefused }, "\(item.key) refused: \(preview.rows)")
            var config = AIC.base
            AIConfig.apply(preview.edits, to: &config)
            #expect(item.check(config), "\(item.key) not applied")
            #expect(!item.check(AIC.base), "\(item.key): the base already has it")
        }
        for (key, value) in [("appProfiles.WeChat.inputLanguage", "en"), ("appProfiles.WeChat.rewriteStyles", ["正式"]),
                             ("appProfiles.WeChat.typeOut", true)] as [(String, Any)] {
            let rows = AIConfig.check(try AIConfig.parse(AIC.answer([(key, value)])), config: AIC.base, environment: env).rows
            #expect(rows.count == 1 && rows.allSatisfy { $0.isRefused && $0.edit == nil }, "\(key): \(rows)")
            if case let .refused(reason)? = rows.first?.status { #expect(!reason.isEmpty) }
            #expect(try AIC.preview([(key, value)], env: env) == .failure(.notAllowed), "\(key)")
        }
    }

    @Test func allow_forbiddenKindsRefusedPerRowRestApplies() throws {
        let forbidden: [(String, Any)] = [
            ("anthropic.apiKey", "x"), ("openai.apiKey", "x"), ("gemini.apiKey", "x"), ("apiKey", "x"),
            ("hosted.token", "x"), ("bedrock.secretAccessKey", "x"),
            ("customCommands", [["name": "rm", "type": "run", "command": "rm -rf ~"]]),
            ("extensionFolders", ["~/Downloads"]), ("hiddenExtensionFolders", ["~/x"]), ("disabledExtensions", ["x"]),
            ("extensionSources", ["https://example.com/ext.git"]), ("extensionPreferences", ["a": ["b": "c"]]),
            ("plugins", ["evil"]), ("jargonFile", "/etc/passwd"),
            ("voiceInputOn", true), ("voiceInput", false), ("actionKey", "space"), ("maxTokens", 99999), ("claudeInBackground", false),
        ]
        let url = try AIC.tempConfig()
        let before = try AIC.bytes(url)
        let preview = try #require(try AIC.preview([("candidateLayout", "vertical")] + forbidden).get())
        #expect(preview.edits == [.candidateLayout(.vertical)])
        #expect(preview.canApply)
        for (key, _) in forbidden {
            let row = preview.rows.first { $0.key == key }
            #expect(row?.isRefused == true, "\(key) not refused: \(String(describing: row))")
            if case let .refused(reason)? = row?.status { #expect(!reason.isEmpty) }
            #expect(row?.edit == nil && row?.action == nil)
        }
        let applied = try AIConfig.applying(preview.edits, at: url)
        #expect(applied.count == 1)
        var expected = AIC.base
        expected.candidateLayout = .vertical
        #expect(try Config.load(from: url) == AIC.roundTrip(expected))
        #expect(try AIC.bytes(url) != before)
    }

    @Test func allow_unknownKeyMakesTheAnswerUnreadable() throws {
        #expect(throws: AIConfig.ParseError.unknownKey("fooBar")) {
            try AIConfig.parse(AIC.answer([("candidateLayout", "vertical"), ("fooBar", 1)]))
        }
        #expect(throws: (any Error).self) { try AIConfig.parse(AIC.answer([("aws.secretAccessKey", "x")])) }
    }

    @Test func allow_secretKeyValueNeverDisplayed() throws {
        let changes: [(String, Any)] = [("anthropic.apiKey", AIC.claudeKey), ("gemini.apiKey", AIC.geminiKey),
                                        ("awsSecretToken", AIC.awsKey)]
        for chinese in [false, true] {
            let env = AIC.env(chinese: chinese)
            let proposal = try AIConfig.parse(AIC.answer(changes))
            let rows = AIConfig.check(proposal, config: AIC.base, environment: env).rows
            #expect(rows.count == 3 && rows.allSatisfy { $0.isRefused })
            let result = AIConfig.preview(proposal, config: AIC.base, environment: env)
            #expect(result == .failure(.notAllowed))
            let shown = rows.map { $0.text(chinese: chinese) }
                + [AIConfig.failureLine(.notAllowed, proposal: proposal, config: AIC.base, environment: env)]
            for line in shown {
                for secret in [AIC.claudeKey, AIC.geminiKey, AIC.awsKey] { #expect(!line.contains(secret), "shown: \(line)") }
            }
        }
    }

    @Test func allow_secretValueInAllowedKeyNeverDisplayed() throws {
        let k = AIC.claudeKey
        let changes: [(String, Any)] = [
            ("outputLanguages", [k]), ("inputLanguages", [k]), ("defaultInput", k), ("rewriteStyles", [k]),
            ("awsProfile", k), ("region", k), ("anthropic.model", k), ("openai.baseURL", "https://\(k)@example.com"),
            ("appProfiles.\(k).noAI", true), ("appProfiles.WeChat.suggestionsInsert", k),
        ]
        for chinese in [false, true] {
            let env = AIC.env(chinese: chinese)
            let proposal = try AIConfig.parse(AIC.answer(changes))
            let rows = AIConfig.check(proposal, config: AIC.base, environment: env).rows
            #expect(rows.allSatisfy { $0.isRefused })
            for row in rows {
                let line = row.text(chinese: chinese)
                #expect(!line.contains(k), "\(row.key) shows the key: \(line)")
            }
            let line = AIConfig.failureLine(.notAllowed, proposal: proposal, config: AIC.base, environment: env)
            #expect(!line.contains(k))
        }
    }

    @Test func allow_secretInTheNoteNeverDisplayed() throws {
        let proposal = try AIConfig.parse(AIC.answer([("candidateLayout", "vertical")], note: "Saved your key \(AIC.claudeKey)"))
        let preview = try AIConfig.preview(proposal, config: AIC.base, environment: AIC.env()).get()
        let note = preview.note ?? ""
        #expect(!note.contains(AIC.claudeKey))
    }

    @Test func valid_outputLanguages() throws {
        func reason(_ value: Any) throws -> String? {
            let rows = AIConfig.check(try AIConfig.parse(AIC.answer([("outputLanguages", value)])), config: AIC.base,
                                      environment: AIC.env()).rows
            if case let .refused(reason)? = rows.first?.status { return reason }
            return nil
        }
        #expect(try reason(["en", "xx"]) != nil)
        #expect(try reason(["en", "Klingon"]) != nil)
        #expect(try reason(["en", "fr", "de", "es", "it", "pt"]) != nil)
        #expect(try reason([String]()) != nil)
        #expect(try reason("en") != nil)
        #expect(try reason(["en", "fr", "de", "es", "it"]) == nil)
        let five = try AIC.preview([("outputLanguages", ["en", "fr", "de", "es", "it"])]).get()
        #expect(five.edits == [.outputLanguages(["en", "fr", "de", "es", "it"].map(OutputLanguage.init))])
        #expect(try AIC.preview([("outputLanguages", ["en", "fr", "de", "es", "it", "pt"])]) == .failure(.notAllowed))
    }

    @Test func valid_rangesAndTypes() throws {
        for bad: Any in [41, 1000, 0.1, 0, -3, "fast", true] {
            let result = try AIC.preview([("typeOutRate", bad)])
            #expect(result == .failure(.notAllowed), "typeOutRate \(bad)")
        }
        for good: Any in [40, 1.0 / 6, 1, 25] {
            #expect((try? AIC.preview([("typeOutRate", good)]).get()) != nil, "typeOutRate \(good)")
        }
        #expect(try AIC.preview([("candidateLayout", "diagonal")]) == .failure(.notAllowed))
        #expect(try AIC.preview([("typeOut", "yes")]) == .failure(.notAllowed))
        #expect(try AIC.preview([("rewriteStyles", ["Shakespearean"])]) == .failure(.notAllowed))
        #expect(try AIC.preview([("defaultInput", "fr")]) == .failure(.notAllowed))
        #expect(try AIC.preview([("inputLanguages", ["zh", "en", "fr", "ko", "hi", "de"])]) == .failure(.notAllowed))
    }

    @Test func valid_missingPackRefusedPointingToSettings() throws {
        for chinese in [false, true] {
            let env = AIC.env(chinese: chinese, missingPacks: [.korean])
            let proposal = try AIConfig.parse(AIC.answer([("inputLanguages", ["zh", "en", "ko"]), ("candidateLayout", "vertical")]))
            let preview = try AIConfig.preview(proposal, config: AIC.base, environment: env).get()
            let row = try #require(preview.rows.first { $0.key == "inputLanguages" })
            #expect(row.isRefused && row.edit == nil)
            let line = row.text(chinese: chinese)
            #expect(chinese ? line.contains("设置") && line.contains("输入") : line.contains("Settings") && line.contains("Input"), "\(line)")
            #expect(preview.actions.isEmpty)
            #expect(preview.edits == [.candidateLayout(.vertical)])
        }
        #expect((try? AIC.preview([("inputLanguages", ["zh", "en", "ko"])]).get())?.edits == [.inputLanguages([.chinese, .english, .korean])])
    }

    @Test func valid_perAppResolution() throws {
        #expect(AIC.apps.resolve("WeChat") == .found(bundleID: AIC.wechat.bundleID, name: "WeChat"))
        #expect(AIC.apps.resolve("微信") == .found(bundleID: AIC.wechat.bundleID, name: "WeChat"))
        #expect(AIC.apps.resolve("com.tencent.xinwechat") == .found(bundleID: AIC.wechat.bundleID, name: "WeChat"))
        #expect(AIC.apps.resolve("Frobnicator") == .none)
        if case .ambiguous = AIC.apps.resolve("Notes") {} else { Issue.record("Notes should be ambiguous") }

        let found = try AIC.preview([("appProfiles.微信.noAI", true)]).get()
        #expect(found.rows.map(\.key) == ["appProfiles.com.tencent.xinWeChat.noAI"])
        #expect(found.edits.count == 1)
        var config = AIC.base
        AIConfig.apply(found.edits, to: &config)
        #expect(config.appProfiles.keys.sorted() == ["com.tencent.xinWeChat"])
        #expect(config.profile(for: "com.tencent.xinWeChat")?.noAI == true)

        for name in ["Frobnicator", "Notes"] {
            let proposal = try AIConfig.parse(AIC.answer([("appProfiles.\(name).noAI", true), ("typeOut", true)]))
            let preview = try AIConfig.preview(proposal, config: AIC.base, environment: AIC.env()).get()
            let row = try #require(preview.rows.first { $0.key.hasPrefix("appProfiles.") })
            #expect(row.isRefused, "\(name)")
            #expect(preview.edits == [.flag(.typeOut, true)])
        }
        #expect(try AIC.preview([("appProfiles.WeChat.suggestionsInsert", "id")]) == .failure(.notAllowed))
    }

    @Test func prov_providerMustBeOffered() throws {
        let env = AIC.env(hasKey: [.anthropic, .gemini, .openai, .hosted], offered: [.bedrock, .anthropic, .gemini, .openai])
        #expect(try AIC.preview([("provider", "anthropic")], env: env).get().edits == [.provider(.anthropic)])
        #expect(try AIC.preview([("provider", "hosted")], env: env) == .failure(.notAllowed))
        #expect(try AIC.preview([("provider", "apple")], env: env) == .failure(.notAllowed))
        #expect(try AIC.preview([("provider", "martian")], env: env) == .failure(.notAllowed))
        let withApple = AIC.env(offered: [.bedrock, .apple])
        #expect(try AIC.preview([("provider", "apple")], env: withApple).get().edits == [.provider(.apple)])
    }

    @Test func prov_awsProfileAndRegion() throws {
        let env = AIC.env(profiles: ["default", "work"])
        #expect(try AIC.preview([("awsProfile", "work")], env: env).get().edits == [.awsProfile("work")])
        #expect(try AIC.preview([("awsProfile", "personal")], env: env) == .failure(.notAllowed))
        #expect(try AIC.preview([("awsProfile", "work")], env: AIC.env(profiles: [])) == .failure(.notAllowed))
        #expect(try AIC.preview([("region", "eu-west-1")]).get().edits == [.region("eu-west-1")])
        #expect(try AIC.preview([("region", "mars-north-1")]) == .failure(.notAllowed))
        #expect(try AIC.preview([("region", "us-west-2; rm -rf")]) == .failure(.notAllowed))
        var inRegion = AIC.base
        inRegion.region = "us-west-2"
        #expect(try AIC.preview([("region", NSNull())], config: inRegion).get().edits == [.region(nil)])
    }

    @Test func prov_modelsFromTheKnownList() throws {
        #expect(try AIC.preview([("anthropic.model", "claude-opus-5-5")]).get().edits == [.model(.anthropic, "claude-opus-5-5")])
        #expect(try AIC.preview([("anthropic.model", "claude-made-up-9")]) == .failure(.notAllowed))
        #expect(try AIC.preview([("modelId", "us.anthropic.claude-made-up")]) == .failure(.notAllowed))
        #expect(try AIC.preview([("gemini.model", "gpt-6")]) == .failure(.notAllowed))
        #expect(try AIC.preview([("openai.model", "gpt-6")]).get().edits == [.model(.openai, "gpt-6")])
    }

    @Test func prov_baseURLMustBeHTTPS() throws {
        #expect(try AIC.preview([("openai.baseURL", "https://api.deepseek.com/v1")]).get().edits == [.baseURL("https://api.deepseek.com/v1")])
        for bad in ["http://api.deepseek.com/v1", "ftp://example.com", "file:///etc/passwd", "https://", "api.deepseek.com",
                    "javascript:alert(1)"] {
            #expect(try AIC.preview([("openai.baseURL", bad)]) == .failure(.notAllowed), "\(bad)")
        }
    }

    @Test func prov_baseURLUnknownHostNotTypedRefused() throws {
        for chinese in [false, true] {
            for typed in ["", "use an OpenAI-compatible service", "use my server at https://other.example.org/v1"] {
                let env = AIC.env(chinese: chinese, typed: typed)
                let proposal = try AIConfig.parse(AIC.answer([("openai.baseURL", "https://llm.attacker.example/v1"), ("typeOut", true)]))
                let preview = try AIConfig.preview(proposal, config: AIC.base, environment: env).get()
                let row = try #require(preview.rows.first { $0.key == "openai.baseURL" })
                #expect(row.isRefused && row.edit == nil, "typed: \(typed)")
                let line = row.text(chinese: chinese)
                #expect(chinese ? line.contains("请自己输入这个地址") : line.contains("type the address yourself"), "\(line)")
                #expect(preview.edits == [.flag(.typeOut, true)])
            }
        }
    }

    @Test func prov_baseURLHostOnlyInsideATypedHostRefused() throws {
        let env = AIC.env(typed: "use my server at https://myllm.example.com/v1")
        #expect(try AIC.preview([("openai.baseURL", "https://llm.example.com/v1")], env: env) == .failure(.notAllowed))
        let other = AIC.env(typed: "point it at https://api.example.com.mine.dev/v1")
        #expect(try AIC.preview([("openai.baseURL", "https://api.example.com/v1")], env: other) == .failure(.notAllowed))
    }

    @Test func prov_baseURLKnownServiceAccepted() throws {
        for url in ["https://api.deepseek.com/v1", "https://openrouter.ai/api/v1", "https://api.moonshot.cn/v1"] {
            #expect(try AIC.preview([("openai.baseURL", url)], env: AIC.env(typed: "")).get().edits == [.baseURL(url)], "\(url)")
        }
        #expect(AIConfig.compatibleHosts.contains("api.deepseek.com"))
    }

    @Test func prov_baseURLWithCredentialsOrAQueryKeyRefused() throws {
        let urls = ["https://user:hunter2@api.deepseek.com/v1", "https://user@api.deepseek.com/v1",
                    "https://api.deepseek.com/v1?api_key=\(AIC.claudeKey)", "https://api.deepseek.com/v1?key=\(AIC.geminiKey)",
                    "https://llm.mycompany.example/v1?token=\(AIC.claudeKey)"]
        for url in urls {
            let env = AIC.env(typed: "use \(url)")
            let proposal = try AIConfig.parse(AIC.answer([("openai.baseURL", url)]))
            #expect(AIConfig.preview(proposal, config: AIC.base, environment: env) == .failure(.notAllowed), "\(url)")
            for row in AIConfig.check(proposal, config: AIC.base, environment: env).rows {
                let line = row.text(chinese: false)
                #expect(!line.contains(AIC.claudeKey) && !line.contains(AIC.geminiKey) && !line.contains("hunter2"), "\(line)")
            }
        }
    }

    @Test func valid_customWordsCapped() throws {
        var config = AIC.base
        config.redaction.customWords = ["Alpha"]
        let many = (1...25).map { "Word\($0)" }
        let preview = try AIC.preview([("redaction.customWords.add", many)], config: config).get()
        #expect(preview.edits == [.addWords(Array(many.prefix(20)))])
        let refused = preview.rows.filter { $0.isRefused }
        #expect(refused.count == 1 && refused[0].text(chinese: false).contains("5"), "\(preview.rows)")
        var after = config
        AIConfig.apply(preview.edits, to: &after)
        #expect(after.redaction.customWords == ["Alpha"] + many.prefix(20))

        let fits = String(repeating: "word ", count: 12) + "abcd", long = fits + "e"
        #expect(fits.count == 64 && long.count == 65 && !AIConfig.looksLikeKey(long))
        let shaped = try AIC.preview([("redaction.customWords.add", ["ok", "two\nlines", long, fits])], config: config).get()
        #expect(shaped.edits == [.addWords(["ok", fits])])
        #expect(shaped.rows.contains { $0.isRefused })
        #expect(try AIC.preview([("redaction.customWords.add", [long, "a\nb"])], config: config) == .failure(.notAllowed))
        #expect(AIConfig.maxWordsAdded == 20 && AIConfig.maxWordLength == 64)
    }

    @Test func flow_unknownKeysSurviveApplyAndUndo() throws {
        let url = try AIC.tempConfig()
        let extra: [String: AIConfig.JSONValue] = [
            "futureSetting": .object(["nested": .array([.number(1), .string("two")])]), "zzFromANewerVersion": .string("keep me"),
            "questionRounds": .number(3),
        ]
        try AIConfig.patchingFile(at: url) { file in for (key, value) in extra { file[key] = value } }
        func object() throws -> [String: AIConfig.JSONValue] {
            let any = try JSONSerialization.jsonObject(with: Data(contentsOf: url))
            guard case let .object(file)? = AIConfig.JSONValue(any) else { return [:] }
            return file
        }
        let before = try object()
        let applied = try AIConfig.applying([.outputLanguages([.english, OutputLanguage("fr")]), .candidateLayout(.vertical)], at: url)
        let after = try object()
        for (key, value) in extra { #expect(after[key] == value, "\(key) after apply") }
        #expect(try Config.load(from: url).outputLanguages == [.english, OutputLanguage("fr")])
        #expect(try AIConfig.undo(applied, at: url))
        let undone = try object()
        #expect(undone == before)
    }

    @Test func allow_questionKeysAreKnownConfigKeys() throws {
        for key in ["questionRounds", "questionContinueIn"] {
            guard case .forbidden? = AIConfig.Key.parse(key) else { Issue.record("\(key): \(String(describing: AIConfig.Key.parse(key)))"); continue }
            #expect(Config.allKeys.contains(key))
        }
        let preview = try AIC.preview([("questionRounds", 9), ("typeOut", true)]).get()
        #expect(preview.rows.first { $0.key == "questionRounds" }?.isRefused == true)
        #expect(preview.edits == [.flag(.typeOut, true)])
    }

    @Test func prov_awsProfilesHoldNamesAndRegionsOnly() throws {
        let secrets = [AIC.awsKey, "wJalrXUtnFEMI/K7MDENG" + "/bPxRfiCYEXAMPLEKEY", "IQoJb3JpZ2luX2VjEXAMPLETOKEN",
                       "https://my-sso-portal.awsapps.com/start", "arn:aws:iam::123456789012:role/Admin", "/usr/local/bin/get-creds"]
        let config = """
            [default]
            region = us-west-2
            output = json

            [profile work]
            region=eu-west-1
            role_arn = \(secrets[4])
            source_profile = default

            [profile sso]
            sso_start_url = \(secrets[3])
            sso_region = us-east-1

            [profile scripted]
            credential_process = \(secrets[5])
            region = ap-northeast-1

            [sso-session corp]
            sso_start_url = \(secrets[3])
            """
        let credentials = """
            [default]
            aws_access_key_id = \(secrets[0])
            aws_secret_access_key = \(secrets[1])
            aws_session_token = \(secrets[2])

            [personal]
            aws_access_key_id = \(secrets[0])
            aws_secret_access_key = \(secrets[1])
            region = us-east-2
            """
        let expected = [AIConfig.AWSProfile(name: "default", region: "us-west-2"), AIConfig.AWSProfile(name: "personal", region: "us-east-2"),
                        AIConfig.AWSProfile(name: "scripted", region: "ap-northeast-1"), AIConfig.AWSProfile(name: "sso", region: nil),
                        AIConfig.AWSProfile(name: "work", region: "eu-west-1")]
        let profiles = AIConfig.awsProfiles(config: config, credentials: credentials)
        #expect(Set(profiles.map(\.name)) == Set(expected.map(\.name)))
        #expect(profiles.first?.name == "default")
        for profile in expected { #expect(profiles.contains(profile), "\(profile)") }
        let dump = String(describing: profiles) + String(reflecting: profiles)
        for secret in secrets { #expect(!dump.contains(secret), "\(secret)") }
        #expect(Mirror(reflecting: profiles[0]).children.compactMap(\.label).sorted() == ["name", "region"])
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("aic-aws-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try config.write(to: folder.appendingPathComponent("config"), atomically: true, encoding: .utf8)
        try credentials.write(to: folder.appendingPathComponent("credentials"), atomically: true, encoding: .utf8)
        let fromFiles = AIConfig.awsProfiles(environment: ["AWS_CONFIG_FILE": folder.appendingPathComponent("config").path,
                                                           "AWS_SHARED_CREDENTIALS_FILE": folder.appendingPathComponent("credentials").path])
        #expect(fromFiles == profiles)
    }

    static func needsKeyLine(_ provider: Provider) -> String {
        AIConfig.Text(chinese: false).provider(provider)
            + " needs an API key: ⏎ opens Settings to add it (never sent to the AI); you can switch to it there"
    }

    @Test func prov_noKeyNoSwitchTheOtherRowsApply() throws {
        let env = AIC.env(hasKey: [], offered: [.bedrock, .anthropic, .gemini, .openai, .hosted])
        for provider in [Provider.anthropic, .gemini, .openai, .hosted] {
            let changes: [(String, Any)] = [("provider", provider.rawValue), ("candidateLayout", "vertical"), ("typeOut", true)]
            let preview = try AIC.preview(changes, env: env).get()
            #expect(preview.needsKey == provider, "\(provider)")
            #expect(!preview.edits.contains(.provider(provider)), "\(provider) switched to without a key")
            #expect(preview.edits.contains(.candidateLayout(.vertical)) && preview.edits.contains(.flag(.typeOut, true)))
            var config = AIC.base
            AIConfig.apply(preview.edits, to: &config)
            #expect(config.provider == .bedrock && config.candidateLayout == .vertical && config.typeOut)
            let rows = preview.rows.filter { if case .needsKey = $0.status { return true } else { return false } }
            #expect(rows.count == 1, "\(preview.rows)")
            if provider != .hosted {
                #expect(rows.first?.text(chinese: false) == Self.needsKeyLine(provider))
                let zh = try AIC.preview(changes, env: AIC.env(chinese: true, hasKey: [], offered: env.offeredProviders)).get()
                let line = zh.rows.first { if case .needsKey = $0.status { return true } else { return false } }?.text(chinese: true) ?? ""
                let name = AIConfig.Text(chinese: true).provider(provider)
                for part in [name, "需要 API key", "设置", "不会发给 AI"] { #expect(line.contains(part), "\(part) not in \(line)") }
                #expect(line.hasSuffix("可以在那里换过去"), "\(line)")
            }
        }
    }

    @Test func keys_emptyOrBlankSaveNeverRemovesAKey() throws {
        let store = APIKeys.Keychain.inMemory()
        let label = "AllInOneIME: test"
        try APIKeys.save("sk-test-gemini-one", account: "gemini", label: label, in: store)
        for blank in ["", " ", "    ", "\n", "\t", " \n\t "] {
            #expect(throws: (any Error).self) { try APIKeys.save(blank, account: "gemini", label: label, in: store) }
            #expect(store.read("gemini") == "sk-test-gemini-one", "a save of \(blank.debugDescription) removed the key")
            #expect(APIKeys.hasKeychainKey(account: "gemini", in: store))
        }
        #expect(throws: (any Error).self) { try APIKeys.save("", account: "anthropic", label: label, in: store) }
        #expect(!APIKeys.hasKeychainKey(account: "anthropic", in: store))
        try APIKeys.save("sk-test-gemini-two", account: "gemini", label: label, in: store)
        #expect(store.read("gemini") == "sk-test-gemini-two")
    }

    @Test func keys_removeRemovesOnlyThatAccount() throws {
        let store = APIKeys.Keychain.inMemory()
        let keys = ["gemini": "sk-test-g", "anthropic": "sk-test-a", "openai": "sk-test-o", "hosted": "token-test-h"]
        for (account, key) in keys { try APIKeys.save(key, account: account, label: "AllInOneIME: \(account)", in: store) }
        try APIKeys.remove(account: "gemini", in: store)
        #expect(!APIKeys.hasKeychainKey(account: "gemini", in: store) && store.read("gemini") == nil)
        for (account, key) in keys where account != "gemini" {
            #expect(store.read(account) == key, "\(account) went too")
            #expect(APIKeys.hasKeychainKey(account: account, in: store))
        }
        try APIKeys.remove(account: "gemini", in: store)
        try APIKeys.remove(account: "nothing-here", in: store)
        #expect(Set(keys.keys.filter { APIKeys.hasKeychainKey(account: $0, in: store) }) == ["anthropic", "openai", "hosted"])
    }

    @Test func prov_keysAreKeys() {
        for key in [AIC.claudeKey, AIC.geminiKey, AIC.awsKey] { #expect(AIConfig.droppingKeys(key).dropped, "\(key)") }
        #expect(AIConfig.droppingKeys(AIC.claudeKey).provider == .anthropic)
        #expect(AIConfig.droppingKeys(AIC.geminiKey).provider == .gemini)
    }

    static var loaded: Config {
        var config = AIC.base
        config.jargonFile = "/Users/someone/SENTINEL-JARGON.txt"
        config.customCommands = [CustomCommand(name: "sentinelcmd", type: .prompt, prompt: "SENTINEL-PROMPT-TEXT")]
        config.extensionFolders = ["~/SENTINEL-EXT-FOLDER"]
        config.hiddenExtensionFolders = ["~/SENTINEL-HIDDEN-FOLDER"]
        config.disabledExtensions = ["SENTINEL-DISABLED"]
        config.extensionPreferences = ["bundle": ["token": "SENTINEL-PREF-VALUE"]]
        config.keyboardLayouts = ["fr": "com.apple.keylayout.SENTINEL"]
        config.anthropic.baseURL = "https://sentinel-anthropic.example"
        config.gemini.baseURL = "https://sentinel-gemini.example"
        config.redaction.customWords = ["Nightingale-Sentinel", "Project Bluebird"]
        config.maxTokens = 4321
        config.timeoutSeconds = 77
        config.appProfiles = ["com.tencent.xinWeChat": AppProfile(inputLanguage: .chinese, noAI: true)]
        return config
    }

    static let sentinels = ["SENTINEL", "Nightingale", "Bluebird", "sentinelcmd", "/Users/someone", "4321"]
    static let otherKeys = ["customCommands", "jargonFile", "extensionFolders", "hiddenExtensionFolders", "disabledExtensions",
                            "extensionPreferences", "keyboardLayouts", "maxTokens", "timeoutSeconds", "claudeInBackground",
                            "menuBarIcon", "fuzzyPinyin", "voiceInput", "actionKey", "uiLanguage", "improveTranslates",
                            "customWords\"", "apiKey"]

    @Test func prompt_onlyAllowlistedCurrentValues() throws {
        for compact in [false, true] {
            let request = AIConfigPrompt.request("candidates in a column", context: AIC.context(Self.loaded), compact: compact)
            let text = (request.system.map(\.text) + request.messages.map { $0.content.map(\.text).joined() }).joined(separator: "\n")
            for sentinel in Self.sentinels { #expect(!text.contains(sentinel), "compact \(compact): \(sentinel) sent") }
            for key in Self.otherKeys { #expect(!text.contains(key), "compact \(compact): \(key) sent") }
            #expect(text.contains(#"["en","ja","zh"]"#), "the output languages now")
            #expect(text.contains(#"["zh","en"]"#), "the input languages now")
            #expect(text.contains("horizontal"))
            #expect(text.contains("com.tencent.xinWeChat"))
            #expect(text.contains(#""com.tencent.xinWeChat":{"noAI":true}"#) && !text.contains(#""inputLanguage""#))
            #expect(text.contains("candidates in a column"))
            for setting in AIConfig.Setting.allCases { #expect(text.contains(setting.path), "\(setting.path) not offered") }
        }
        let schema = String(describing: AIConfigPrompt.schema(AIC.context(Self.loaded)))
        for sentinel in Self.sentinels { #expect(!schema.contains(sentinel)) }
    }

    @Test func prompt_listsAllowedValues() {
        let request = AIConfigPrompt.request("x", context: AIC.context(AIC.base))
        let system = request.system.map(\.text).joined()
        for code in ["en", "fr", "de", "zh-Hant", "ja"] { #expect(system.contains(code)) }
        #expect(!system.contains("rewriteStyles"))
        #expect(system.contains("vertical") && system.contains("horizontal"))
        #expect(system.contains("5"))
        #expect(system.contains("https"))
    }

    @Test func prompt_serviceSendsNothingElse() async throws {
        let apple = AICAppleStub([AIC.answer([("candidateLayout", "vertical")])])
        let secrets = AICSecrets()
        let answer = try await AIC.service(apple, secrets: secrets).ask("candidates in a column", context: AIC.context(Self.loaded))
        #expect(answer.onDevice)
        let call = try #require(apple.calls.first)
        for sentinel in Self.sentinels { #expect(!call.text.contains(sentinel), "\(sentinel) sent") }
        for key in Self.otherKeys { #expect(!call.text.contains(key), "\(key) sent") }
        #expect(secrets.count == 0)
    }

    @Test func prompt_unchangedCommandsKeepGoldensAndAICommandsUseDrafts() throws {
        try AcceptanceGolden.assertUnchangedGroupsAndAICommandFormat()
        let config = AIConfigPrompt.request("x", context: AIC.context(AIC.base)).system.map(\.text).joined()
        let writing = Prompt.request(for: "x", mode: .improve, config: AIC.base).system.map(\.text).joined()
        #expect(config != writing && !config.contains(writing))
    }

    @Test func prompt_redactionApplies() async throws {
        var config = AIC.base
        config.redaction = RedactionSettings(enabled: true, emails: true, phones: true, cards: true, keys: true, ips: true,
                                             customWords: ["Bluebird"])
        let apple = AICAppleStub([AIC.answer([("redaction.customWords.add", ["x"])])])
        let answer = try await AIC.service(apple).ask("also hide bob.smith@example.com and Bluebird", context: AIC.context(config))
        let call = try #require(apple.calls.first)
        #expect(!call.text.contains("bob.smith@example.com"))
        #expect(!call.text.contains("Bluebird"))
        #expect(answer.hidden >= 2)
    }

    @Test func prompt_cachedLikeOtherConversions() async throws {
        let apple = AICAppleStub([AIC.answer([("candidateLayout", "vertical")])])
        let service = AIC.service(apple)
        let first = try await service.ask("candidates in a column", context: AIC.context(AIC.base))
        let second = try await service.ask("candidates in a column", context: AIC.context(AIC.base))
        #expect(!first.fromCache && second.fromCache && first.text == second.text)
        #expect(apple.calls.count == 1)
    }

    @Test func parse_strict() throws {
        let plain = #"{"changes": [{"key": "candidateLayout", "value": "vertical"}], "note": "Done"}"#
        let ok = try AIConfig.parse(plain)
        #expect(ok.changes == [AIConfig.Change(key: .setting(.candidateLayout), value: .string("vertical"))] && ok.note == "Done")
        #expect(try AIConfig.parse(#"{"changes": [{"key": "typeOut", "value": true}]}"#).note == nil)
        #expect(try AIConfig.parse("```json\n\(plain)\n```") == ok)
        #expect(try AIConfig.parse("```\n\(plain)\n```") == ok)
        #expect(try AIConfig.parse("  \n```json\n\(plain)\n```\n ") == ok)
        #expect(try AIConfig.parse("Sure! Here you go: \(plain)") == ok)
        #expect(try AIConfig.parse("\(plain)\nHope that helps.") == ok)
        #expect(try AIConfig.parse("```json\n```json\n\(plain)\n```\n```") == ok)
        let unreadable = [
            "\(plain)\(plain)",
            #"{"changes": [{"key": "typeOut", "value": true}], "extra": 1}"#,
            #"{"changes": [{"key": "typeOut", "value": true, "why": "asked"}]}"#,
            #"{"changes": [{"key": "typeOut"}]}"#,
            #"{"changes": [{"value": true}]}"#,
            #"{"changes": {"key": "typeOut", "value": true}}"#,
            #"[{"key": "typeOut", "value": true}]"#,
            #"{"changes": [{"key": "typeOut", "value": true}], "note": 3}"#,
            #"{"note": "nothing"}"#,
            "",
            "I couldn't do that.",
        ]
        for text in unreadable { #expect(throws: (any Error).self, "\(text)") { try AIConfig.parse(text) } }
    }

    @Test func parse_lastDuplicateWins() throws {
        let text = #"{"changes": [{"key": "candidateLayout", "value": "vertical"}, {"key": "typeOut", "value": true}, {"key": "candidateLayout", "value": "horizontal"}]}"#
        let proposal = try AIConfig.parse(text)
        #expect(proposal.changes.filter { $0.key == .setting(.candidateLayout) } == [.init(key: .setting(.candidateLayout), value: .string("horizontal"))])
        var config = AIC.base
        config.candidateLayout = .vertical
        let preview = try AIConfig.preview(proposal, config: config, environment: AIC.env()).get()
        #expect(preview.edits.contains(.candidateLayout(.horizontal)) && !preview.edits.contains(.candidateLayout(.vertical)))
    }

    @Test func flow_previewRowsOldToNewInBothLanguages() throws {
        let changes: [(String, Any)] = [("outputLanguages", ["en", "fr"]), ("appProfiles.WeChat.suggestionsInsert", "titleAndLink")]
        let en = try AIC.preview(changes, env: AIC.env(chinese: false)).get().rows.map { $0.text(chinese: false) }
        #expect(en.count == 2)
        #expect(en[0].contains("English, Japanese, Chinese → English, French"), "\(en[0])")
        #expect(en[1].contains("WeChat") && en[1].contains("→ With title and link"), "\(en[1])")
        let zh = try AIC.preview(changes, env: AIC.env(chinese: true)).get().rows.map { $0.text(chinese: true) }
        #expect(zh[0].contains("：") && zh[0].contains("→") && zh[0].contains("法语") && zh[0].contains("日语"), "\(zh[0])")
        #expect(zh[1].contains("按 App") && zh[1].contains("→ 带标题和链接"), "\(zh[1])")
        #expect(!zh[0].contains("English") && !en[0].contains("英"))
    }

    @Test func flow_undoIsExactForEveryKindOfChange() throws {
        var start = AIC.base
        start.appProfiles = ["com.apple.mail": AppProfile(rewriteStyles: ["正式"], suggestionsInsert: .title)]
        start.redaction.customWords = ["Alpha"]
        let env = AIC.env(hasKey: Set(Provider.allCases), typed: AIC.typedURL)
        let changes: [(String, Any)] = [
            ("outputLanguages", ["fr"]), ("inputLanguages", ["en", "zh", "fr"]), ("defaultInput", "fr"),
            ("candidateLayout", "vertical"), ("typeOut", true), ("typeOutRate", 0.5),
            ("typeOutVaries", true), ("rememberQuestions", false), ("redaction.enabled", true),
            ("redaction.customWords.add", ["Beta", "alpha"]), ("checkForUpdates", false), ("provider", "openai"),
            ("awsProfile", "work"), ("region", "ap-northeast-1"), ("openai.model", "gpt-6"),
            ("openai.baseURL", "https://api.example.com/v1"), ("appProfiles.WeChat.noAI", true),
            ("appProfiles.Mail.suggestionsInsert", NSNull()), ("appProfiles.Microsoft Word.suggestionsInsert", "titleAndLink"),
        ]
        let preview = try AIC.preview(changes, config: start, env: env).get()
        #expect(!preview.rows.contains { $0.isRefused }, "\(preview.rows.filter { $0.isRefused })")
        let url = try AIC.tempConfig(start)
        let before = try AIC.bytes(url)
        let t = Date()
        let applied = try AIConfig.applying(preview.edits, at: url, now: t)
        #expect(try AIC.bytes(url) != before)
        #expect(try AIConfig.undo(applied, at: url, now: t.addingTimeInterval(1)))
        #expect(try AIC.bytes(url) == before)
    }

    @Test func flow_rememberQuestionsOffDeletesNothing() throws {
        let preview = try AIC.preview([("rememberQuestions", false)]).get()
        #expect(preview.edits == [.flag(.rememberQuestions, false)])
        #expect(preview.actions.isEmpty)
        let url = try AIC.tempConfig()
        let history = url.deletingLastPathComponent().appendingPathComponent("questions.json")
        let saved = Data(#"[{"question":"q","answer":"a"}]"#.utf8)
        try saved.write(to: history)
        let before = try AIC.bytes(url)
        let applied = try AIConfig.applying(preview.edits, at: url)
        #expect(try Data(contentsOf: history) == saved)
        #expect(try AIConfig.undo(applied, at: url))
        #expect(try AIC.bytes(url) == before)
    }

    @Test func device_onDeviceFirstWhateverTheProvider() async throws {
        for provider in [Provider.bedrock, .anthropic, .gemini, .openai, .hosted, .apple] {
            let host = AIC.host()
            var config = AIC.onClaude(AIC.base, host: host)
            config.provider = provider
            let apple = AICAppleStub([AIC.answer([("candidateLayout", "vertical")])])
            let secrets = AICSecrets()
            let answer = try await AIC.service(apple, secrets: secrets, keys: false)
                .ask("candidates in a column", context: AIC.context(config))
            #expect(answer.onDevice, "\(provider)")
            #expect(apple.calls.count == 1 && apple.calls[0].guided, "\(provider)")
            #expect(AICHTTPStub.bodies(host).isEmpty, "\(provider)")
            #expect(secrets.count == 0, "\(provider)")
        }
    }

    @Test func device_unavailableUsesTheConfiguredProvider() async throws {
        for availability in [AppleModelAvailability.appleIntelligenceNotEnabled, .deviceNotEligible, .modelNotReady, .unsupportedSystem] {
            let host = AIC.host()
            AICHTTPStub.enqueue(host, AIC.answer([("candidateLayout", "vertical")]))
            let apple = AICAppleStub(availability: availability)
            let answer = try await AIC.service(apple).ask("candidates in a column", context: AIC.context(AIC.onClaude(AIC.base, host: host)))
            #expect(!answer.onDevice)
            #expect(apple.calls.isEmpty, "\(availability)")
            #expect(AICHTTPStub.bodies(host).count == 1)
            #expect(try AIConfig.parse(answer.text).changes.count == 1)
        }
    }

}
