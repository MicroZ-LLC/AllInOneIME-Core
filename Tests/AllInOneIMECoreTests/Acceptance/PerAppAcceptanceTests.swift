import CryptoKit
import Foundation
import os
import Testing
@testable import AllInOneIMECore

final class PerAppAccRecorder: URLProtocol, @unchecked Sendable {
    private static let state = OSAllocatedUnfairLock(initialState: [String: [Data]]())

    static func session() -> URLSession {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [PerAppAccRecorder.self]
        return URLSession(configuration: configuration)
    }

    static func bodies(_ host: String) -> [Data] { state.withLock { $0[host] ?? [] } }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        let host = request.url?.host ?? ""
        var body = request.httpBody ?? Data()
        if body.isEmpty, let stream = request.httpBodyStream {
            stream.open()
            var buffer = [UInt8](repeating: 0, count: 4096)
            while stream.hasBytesAvailable {
                let n = stream.read(&buffer, maxLength: buffer.count)
                if n <= 0 { break }
                body.append(buffer, count: n)
            }
            stream.close()
        }
        let sent = body
        Self.state.withLock { $0[host, default: []].append(sent) }
        let sse = [
            #"event: content_block_delta"#,
            #"data: {"type":"content_block_delta","index":0,"delta":{"type":"text_delta","text":"EN: Fine.\nEN: Good.\nEN: OK.\n"}}"#, "",
            #"data: {"type":"message_delta","delta":{"stop_reason":"end_turn"}}"#, "",
            #"data: {"type":"message_stop"}"#, "",
        ].joined(separator: "\n")
        let http = HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: "HTTP/1.1",
                                   headerFields: ["Content-Type": "text/event-stream"])!
        client?.urlProtocol(self, didReceive: http, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data(sse.utf8))
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}
}

enum PerAppAccGolden {
    enum Run {
        case convert(String, WritingMode)
        case generate(Command, String)
    }

    struct Case {
        var name: String
        var config: Config
        var run: Run
    }

    static let reply = Command.catalog([CustomCommand(name: "respond", type: .prompt, prompt: "Write a polite reply.")])
        .first { $0.name == "respond" }!

    static var configs: [(String, Config)] {
        var base = Config.default
        base.rewriteStyles = RewriteStyle.defaultNames
        base.outputLanguages = [.english, .chinese]
        base.improveTranslates = false
        var styles = base
        styles.rewriteStyles = ["口语", "委婉", "黑话"]
        var none = base
        none.rewriteStyles = []
        var three = base
        three.outputLanguages = [.english, .chinese, OutputLanguage("ja")]
        three.rewriteStyles = ["简洁"]
        return [("default", base), ("styles", styles), ("noStyles", none), ("threeOutputs", three)]
    }

    static let runs: [(String, Run)] = [
        ("improve-zh", .convert("今天天气很好，我们出去玩吧", .improve)),
        ("translate-zh", .convert("今天天气很好，我们出去玩吧", .translate)),
        ("both-zh", .convert("今天天气很好，我们出去玩吧", .both)),
        ("improve-en", .convert("this sentance have a error", .improve)),
        ("both-en", .convert("this sentance have a error", .both)),
        ("question", .generate(.question, "what is the capital of France")),
        ("custom-prompt", .generate(reply, "收到，谢谢")),
        ("edit-selection", .generate(.edit, Prompt.editRequest(instruction: "more formal", text: "hey can u send it"))),
        ("question-about-selection", .generate(.question, Prompt.question("summarize this", about: "Swift is a language."))),
    ]

    static var cases: [Case] {
        configs.flatMap { config in runs.map { Case(name: config.0 + "/" + $0.0, config: config.1, run: $0.1) } }
    }

    static func pointed(_ config: Config, at host: String, provider: Provider) -> Config {
        var config = config
        config.provider = provider
        switch provider {
        case .openai:
            config.openai.baseURL = "https://\(host)"
            config.openai.model = "gpt-test"
        default:
            config.anthropic.baseURL = "https://\(host)"
            config.anthropic.model = "claude-test"
        }
        return config
    }

    static func sha256(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    static func structure(_ c: Case) throws -> Data {
        let request: ConverseRequest
        switch c.run {
        case let .convert(text, mode): request = Prompt.request(for: text, mode: mode, config: c.config)
        case let .generate(command, input): request = Prompt.commandRequest(command, input: input, config: c.config)
        }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        return try encoder.encode(request)
    }
}

private let perAppAccGoldenTable = """
default/question	f08e33204e95bded1f27d28cd760dd395d2191a0bc2b152c37d8ebd6f6e4a102	81cc52d71928ca80be8fc52927761162a7535421991eb7bd791c82104b86b249	776	d6d5b1b873c2d238efd9103664500e2df766a4111f12657f55eaf586d1dda880	759
default/edit-selection	4a446a372622444365c704e1ec4ef93515cba7b65d7b295881db5926201f43ad	968d6e96c6828bf2f3583e5d08ee6ebc520348787ca8f5c857a296392737454f	1121	1090d983febb38f6b4637a4c571a8cc46f6b568d2dba0e5ba41c850f624cabb3	1104
default/question-about-selection	8e92fd68dcd9a419e8d6673e9b91028c669a16133df37bc4e0f99691d5bcdabf	035be327cf8cb278d5aaa7e9c95f9307a7237b907f170402850f459de1d93920	820	36416ffa931c39d90b2902d92190e4b9336e2f81ff1ac1770a2003906bdf5d55	803
styles/question	f08e33204e95bded1f27d28cd760dd395d2191a0bc2b152c37d8ebd6f6e4a102	81cc52d71928ca80be8fc52927761162a7535421991eb7bd791c82104b86b249	776	d6d5b1b873c2d238efd9103664500e2df766a4111f12657f55eaf586d1dda880	759
styles/edit-selection	4a446a372622444365c704e1ec4ef93515cba7b65d7b295881db5926201f43ad	968d6e96c6828bf2f3583e5d08ee6ebc520348787ca8f5c857a296392737454f	1121	1090d983febb38f6b4637a4c571a8cc46f6b568d2dba0e5ba41c850f624cabb3	1104
styles/question-about-selection	8e92fd68dcd9a419e8d6673e9b91028c669a16133df37bc4e0f99691d5bcdabf	035be327cf8cb278d5aaa7e9c95f9307a7237b907f170402850f459de1d93920	820	36416ffa931c39d90b2902d92190e4b9336e2f81ff1ac1770a2003906bdf5d55	803
noStyles/question	f08e33204e95bded1f27d28cd760dd395d2191a0bc2b152c37d8ebd6f6e4a102	81cc52d71928ca80be8fc52927761162a7535421991eb7bd791c82104b86b249	776	d6d5b1b873c2d238efd9103664500e2df766a4111f12657f55eaf586d1dda880	759
noStyles/edit-selection	4a446a372622444365c704e1ec4ef93515cba7b65d7b295881db5926201f43ad	968d6e96c6828bf2f3583e5d08ee6ebc520348787ca8f5c857a296392737454f	1121	1090d983febb38f6b4637a4c571a8cc46f6b568d2dba0e5ba41c850f624cabb3	1104
noStyles/question-about-selection	8e92fd68dcd9a419e8d6673e9b91028c669a16133df37bc4e0f99691d5bcdabf	035be327cf8cb278d5aaa7e9c95f9307a7237b907f170402850f459de1d93920	820	36416ffa931c39d90b2902d92190e4b9336e2f81ff1ac1770a2003906bdf5d55	803
threeOutputs/question	f08e33204e95bded1f27d28cd760dd395d2191a0bc2b152c37d8ebd6f6e4a102	81cc52d71928ca80be8fc52927761162a7535421991eb7bd791c82104b86b249	776	d6d5b1b873c2d238efd9103664500e2df766a4111f12657f55eaf586d1dda880	759
threeOutputs/edit-selection	4a446a372622444365c704e1ec4ef93515cba7b65d7b295881db5926201f43ad	968d6e96c6828bf2f3583e5d08ee6ebc520348787ca8f5c857a296392737454f	1121	1090d983febb38f6b4637a4c571a8cc46f6b568d2dba0e5ba41c850f624cabb3	1104
threeOutputs/question-about-selection	8e92fd68dcd9a419e8d6673e9b91028c669a16133df37bc4e0f99691d5bcdabf	035be327cf8cb278d5aaa7e9c95f9307a7237b907f170402850f459de1d93920	820	36416ffa931c39d90b2902d92190e4b9336e2f81ff1ac1770a2003906bdf5d55	803
"""

private struct PerAppAccGoldenRow {
    var structure: String
    var anthropic: (sha: String, length: Int)
    var openai: (sha: String, length: Int)
}

private let perAppAccGoldens: [String: PerAppAccGoldenRow] = {
    var rows: [String: PerAppAccGoldenRow] = [:]
    for line in perAppAccGoldenTable.split(separator: "\n") {
        let f = line.split(separator: "\t").map(String.init)
        guard f.count == 6 else { continue }
        rows[f[0]] = PerAppAccGoldenRow(structure: f[1], anthropic: (f[2], Int(f[3])!), openai: (f[4], Int(f[5])!))
    }
    return rows
}()

struct PerAppAcceptanceTests {
    let at = KeyEvent(keyCode: 0x13, characters: "@", charactersIgnoringModifiers: "@", modifiers: .shift)
    let tab = KeyEvent(keyCode: VirtualKey.tab, characters: "\t")

    static let mail = "com.apple.mail"
    static let slack = "com.tinyspeck.slackmacgap"
    static let bank = "com.example.bank"
    static let refusalNotice = "AI is off in this app"

    func decode(_ json: String) throws -> Config {
        try JSONDecoder().decode(Config.self, from: Data(json.utf8))
    }

    func encodeObject(_ config: Config) throws -> [String: Any] {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        return try #require(JSONSerialization.jsonObject(with: encoder.encode(config)) as? [String: Any])
    }

    func base(_ profiles: [String: AppProfile] = [:]) -> Config {
        var config = Config.default
        config.inputLanguages = [.chinese, .english]
        config.defaultInput = .chinese
        config.typeOut = false
        config.rewriteStyles = RewriteStyle.defaultNames
        config.outputLanguages = [.english, .chinese]
        config.improveTranslates = false
        config.appProfiles = profiles
        return config
    }

    func field(_ app: String?, _ config: Config, usable: [Language] = [.chinese, .english],
               commands: [Command] = Command.builtins) -> (Composer, FakeEngine) {
        let engine = FakeEngine()
        let c = Composer(engine: engine, actionKey: .enter)
        c.commands = commands
        c.inputLanguages = usable
        c.setInputMode(config.startingInput(in: app, among: usable))
        c.typesResults = config.applying(app: app).typeOut
        c.aiAllowed = { config.allowsAI(in: app) }
        c.aiRefusal = { config.allowsAI(in: app) ? nil : Self.refusalNotice }
        return (c, engine)
    }

    func typeKeys(_ text: String, _ c: Composer) {
        for ch in text { _ = c.handleKeyDown(ch == "@" ? at : ch == " " ? spaceKey : k(String(ch))) }
    }

    func shiftTap(_ c: Composer, at t: Double) -> [Composer.Effect] {
        _ = c.handleFlagsChanged(keyCode: VirtualKey.leftShift, modifiers: .shift, timestamp: t)
        return c.handleFlagsChanged(keyCode: VirtualKey.leftShift, modifiers: [], timestamp: t + 0.1)
    }

    func sendsToAI(_ effects: [Composer.Effect]) -> Bool {
        effects.contains { effect in
            switch effect {
            case .startConversion, .startCommand, .startPlan, .runInTerminal, .startBackgroundAgent: return true
            default: return false
            }
        }
    }

    func notices(_ effects: [Composer.Effect]) -> [String] {
        effects.compactMap { if case let .notice(s) = $0 { return s } else { return nil } }
    }

    static let reply = PerAppAccGolden.reply
    static let catalog = Command.catalog([CustomCommand(name: "respond", type: .prompt, prompt: "Write a polite reply.")])

    func send(_ run: PerAppAccGolden.Run, config: Config, app: String?, provider: Provider = .anthropic,
              converter existing: (Converter, String)? = nil) async -> (bodies: [Data], error: Error?) {
        let host = existing?.1 ?? "h\(UUID().uuidString.lowercased().prefix(12)).perapp-acc.test"
        let converter = existing?.0 ?? makeConverter(config, host: host, provider: provider)
        let stream: AsyncThrowingStream<ConversionUpdate, Error>
        switch run {
        case let .convert(text, mode): stream = converter.convert(text, mode: mode, app: app)
        case let .generate(command, input): stream = converter.generate(command, input: input, app: app)
        }
        var failure: Error?
        do { for try await _ in stream {} } catch { failure = error }
        return (PerAppAccRecorder.bodies(host), failure)
    }

    func makeConverter(_ config: Config, host: String, provider: Provider = .anthropic) -> Converter {
        let pointed = PerAppAccGolden.pointed(config, at: host, provider: provider)
        return Converter(client: BedrockClient(session: PerAppAccRecorder.session()), loadConfig: { pointed },
                         loadCredentials: { _ in throw ProviderError.missingKey(.anthropic) },
                         loadKey: { _, _ in "sk-test" }, loadJargon: { _ in [] })
    }

    func newHost() -> String { "h\(UUID().uuidString.lowercased().prefix(12)).perapp-acc.test" }

    @Test func eachOverrideIsIndependentAndUnsetOnesFallBack() throws {
        var global = base()
        global.typeOut = true
        global.defaultInput = .english
        global.rewriteStyles = ["简洁"]
        global.appProfiles = [
            "a.lang": AppProfile(inputLanguage: .chinese),
            "a.styles": AppProfile(rewriteStyles: ["口语"]),
            "a.typeout": AppProfile(typeOut: false),
            "a.noai": AppProfile(noAI: true),
            "a.empty": AppProfile(),
        ]
        let usable: [Language] = [.chinese, .english]
        #expect(global.startingInput(in: "a.lang", among: usable) == .chinese)
        #expect(global.applying(app: "a.lang").rewriteStyles == ["简洁"] && global.applying(app: "a.lang").typeOut)
        #expect(global.allowsAI(in: "a.lang"))
        #expect(global.startingInput(in: "a.styles", among: usable) == .english)
        #expect(global.applying(app: "a.styles").rewriteStyles == ["简洁"] && global.applying(app: "a.styles").typeOut)
        #expect(global.allowsAI(in: "a.styles"))
        #expect(global.startingInput(in: "a.typeout", among: usable) == .english)
        #expect(global.applying(app: "a.typeout").rewriteStyles == ["简洁"] && !global.applying(app: "a.typeout").typeOut)
        #expect(global.allowsAI(in: "a.typeout"))
        #expect(global.startingInput(in: "a.noai", among: usable) == .english)
        #expect(global.applying(app: "a.noai").rewriteStyles == ["简洁"] && global.applying(app: "a.noai").typeOut)
        #expect(!global.allowsAI(in: "a.noai"))
        for app in ["a.empty", "com.unknown.app", nil] as [String?] {
            #expect(global.startingInput(in: app, among: usable) == .english)
            var expected = global
            expected.appProfiles = global.appProfiles
            #expect(global.applying(app: app) == expected, "\(app ?? "nil")")
            #expect(global.allowsAI(in: app))
        }
    }

    @Test func anAppWithoutAProfileBehavesExactlyLikeTheGlobalSettings() {
        let config = base(["com.other.app": AppProfile(inputLanguage: .english, rewriteStyles: [], typeOut: true, noAI: true)])
        #expect(config.applying(app: Self.mail) == config)
        #expect(config.startingInput(in: Self.mail, among: [.chinese, .english]) == .chinese)
        #expect(config.allowsAI(in: Self.mail))
        let (c, _) = field(Self.mail, config)
        #expect(c.inputLanguage == .chinese && !c.typesResults)
        c.setInputMode(.english)
        typeKeys("@improve hello", c)
        #expect(sendsToAI(c.handleKeyDown(enterKey).effects))
    }

    @Test func aFieldStartsInTheAppsLanguage() {
        let config = base([Self.slack: AppProfile(inputLanguage: .english)])
        let (slack, _) = field(Self.slack, config)
        #expect(slack.inputLanguage == .english)
        let (mail, _) = field(Self.mail, config)
        #expect(mail.inputLanguage == .chinese)
        var four = base([Self.mail: AppProfile(inputLanguage: .french)])
        four.inputLanguages = [.english, .chinese, .french, .korean]
        four.defaultInput = .english
        #expect(four.startingInput(in: Self.mail, among: [.english, .chinese, .french, .korean]) == .french)
        #expect(four.startingInput(in: Self.slack, among: [.english, .chinese, .french, .korean]) == .english)
    }

    @Test func aShiftSwitchInTheSameFieldSticks() {
        let config = base([Self.slack: AppProfile(inputLanguage: .english)])
        let (c, engine) = field(Self.slack, config)
        #expect(c.inputLanguage == .english)
        let effects = shiftTap(c, at: 1)
        #expect(effects.contains(.inputLanguageChanged(.chinese)) && c.inputLanguage == .chinese)
        typeKeys("nihao", c)
        #expect(commits(c.handleKeyDown(spaceKey)) == ["你好"])
        #expect(c.inputLanguage == .chinese && !engine.ascii)
        typeKeys("wo", c)
        _ = c.handleKeyDown(spaceKey)
        #expect(c.inputLanguage == .chinese)
    }

    @Test func aLanguageThatIsNotAmongTheInputLanguagesFallsBack() {
        let config = base([Self.mail: AppProfile(inputLanguage: .korean)])
        #expect(config.startingInput(in: Self.mail, among: [.chinese, .english]) == .chinese)
        let (c, _) = field(Self.mail, config)
        #expect(c.inputLanguage == .chinese)
        var withKorean = config
        withKorean.inputLanguages = [.chinese, .english, .korean]
        #expect(withKorean.startingInput(in: Self.mail, among: [.chinese, .english]) == .chinese)
        var englishDefault = base([Self.mail: AppProfile(inputLanguage: .hindi)])
        englishDefault.defaultInput = .french
        #expect(englishDefault.startingInput(in: Self.mail, among: [.english, .chinese]) == .english)
        #expect(englishDefault.startingInput(in: Self.slack, among: [.english, .chinese]) == .english)
        #expect(withKorean.startingInput(in: Self.mail, among: [.chinese, .english, .korean]) == .korean)
    }

    @Test func legacyPerAppStylesDoNotChangeImproveRequest() async throws {
        let config = try decode(#"{"appProfiles":{"com.tinyspeck.slackmacgap":{"rewriteStyles":["口语"]}}}"#)
        let run = PerAppAccGolden.Run.convert("this sentence has an error", .improve)
        let slack = try #require(await send(run, config: config, app: Self.slack).bodies.first)
        let mail = try #require(await send(run, config: config, app: Self.mail).bodies.first)
        #expect(slack == mail)
    }

    @Test func theAppsTypeOutSettingDecides() {
        var on = base([Self.slack: AppProfile(typeOut: false), Self.mail: AppProfile(inputLanguage: .english)])
        on.typeOut = true
        #expect(!on.applying(app: Self.slack).typeOut)
        #expect(on.applying(app: Self.mail).typeOut)
        #expect(on.applying(app: nil).typeOut)
        var off = base([Self.slack: AppProfile(typeOut: true)])
        off.typeOut = false
        #expect(off.applying(app: Self.slack).typeOut && !off.applying(app: Self.mail).typeOut)

        func pick(_ app: String, _ config: Config) -> [Composer.Effect] {
            let (c, _) = field(app, config)
            c.setInputMode(.english)
            typeKeys("@improve hello", c)
            let start = c.handleKeyDown(enterKey).effects
            #expect(start.contains(.startConversion(input: "hello", id: 1)))
            _ = c.receive(ConversionResult(versions: [CandidateLine("Greetings, friend.")]), isFinal: true, id: 1)
            return c.handleKeyDown(k("1")).effects
        }
        let typed = pick(Self.slack, off), inserted = pick(Self.mail, off)
        #expect(typed.contains(.typeOut("Greetings, friend.")) && commits(typed).isEmpty, "\(typed)")
        #expect(inserted.contains(.commit("Greetings, friend.")) && !inserted.contains(.typeOut("Greetings, friend.")))
        let notTyped = pick(Self.slack, on)
        #expect(notTyped.contains(.commit("Greetings, friend.")) && !notTyped.contains(.typeOut("Greetings, friend.")))
    }

    @Test func aiCommandsAreRefusedWithANoticeNothingStartsAndTheDraftStays() {
        let config = base([Self.bank: AppProfile(noAI: true)])
        let cases: [(String, String)] = [
            ("@improve hello world", "@improve hello world"),
            ("@translate hello world", "@translate hello world"),
            ("@translate @improve hello", "@translate @improve hello"),
            ("@question what is this", "@question what is this"),
            ("@respond thanks a lot", "@respond thanks a lot"),
            ("@agent fix the bug", "@agent fix the bug"),
            ("@improve total @js 2*3", "@improve total @js 2*3"),
        ]
        for (typed, draft) in cases {
            let (c, _) = field(Self.bank, config, commands: Self.catalog)
            c.setInputMode(.english)
            typeKeys(typed, c)
            #expect(c.draft == draft, "\(typed)")
            let effects = c.handleKeyDown(enterKey).effects
            #expect(!sendsToAI(effects), "\(typed): \(effects)")
            #expect(notices(effects).contains(Self.refusalNotice), "\(typed): \(effects)")
            #expect(c.draft == draft && !c.isLevelTwo && c.phase == .drafting, "\(typed)")
            #expect(commits(effects).isEmpty, "\(typed)")
            let (other, _) = field(Self.mail, config, commands: Self.catalog)
            other.setInputMode(.english)
            typeKeys(typed, other)
            #expect(sendsToAI(other.handleKeyDown(enterKey).effects), "\(typed) in another app")
        }
    }

    @Test func claudeInTheBackgroundIsRefusedToo() {
        let config = base([Self.bank: AppProfile(noAI: true)])
        let (c, _) = field(Self.bank, config)
        c.claudeInBackground = true
        c.setInputMode(.english)
        typeKeys("@agent fix the bug", c)
        let effects = c.handleKeyDown(enterKey).effects
        #expect(!sendsToAI(effects) && notices(effects).contains(Self.refusalNotice) && c.draft == "@agent fix the bug")
    }

    @Test func claudeIsNoLongerAnAICommandToRefuse() {
        let config = base([Self.bank: AppProfile(noAI: true)])
        let (c, _) = field(Self.bank, config)
        c.claudeInBackground = true
        c.setInputMode(.english)
        typeKeys("@claude fix the bug", c)
        let effects = c.handleKeyDown(enterKey).effects
        #expect(!sendsToAI(effects) && !notices(effects).contains(Self.refusalNotice), "\(effects)")
    }

    @Test func noAIRefusesCommandsOnASelection() {
        let config = base([Self.bank: AppProfile(noAI: true)])
        for instruction in ["", "more formal"] {
            for command in ["i", "t"] {
                let (c, _) = field(Self.bank, config)
                c.setInputMode(.english)
                c.readSelection = { Composer.Selection(text: "this sentance have a error", range: 11..<37) }
                _ = c.handleKeyDown(at)
                typeKeys(command, c)
                _ = c.handleKeyDown(tab)
                #expect(c.selectionInUse == "this sentance have a error")
                typeKeys(instruction, c)
                let effects = c.handleKeyDown(enterKey).effects
                #expect(!sendsToAI(effects), "\(command) \(instruction): \(effects)")
                #expect(notices(effects).contains(Self.refusalNotice), "\(command) \(instruction)")
                #expect(!effects.contains { effect in
                    switch effect {
                    case .replaceSelection, .commit, .typeOut, .updateMarkedText: return true
                    default: return false
                    }
                }, "\(effects)")
                #expect(c.selection?.text == "this sentance have a error" && c.draft.hasPrefix("@"))
            }
        }
        let (q, _) = field(Self.bank, config)
        q.setInputMode(.english)
        q.readSelection = { Composer.Selection(text: "line one\nline two") }
        _ = q.handleKeyDown(at)
        typeKeys("q", q)
        _ = q.handleKeyDown(tab)
        typeKeys("summarize", q)
        let effects = q.handleKeyDown(enterKey).effects
        #expect(!sendsToAI(effects) && notices(effects).contains(Self.refusalNotice))
    }

    @Test func nonAICommandsAndPlainTypingStillWork() {
        let config = base([Self.bank: AppProfile(noAI: true)])
        let (typing, _) = field(Self.bank, config)
        typeKeys("nihao", typing)
        #expect(commits(typing.handleKeyDown(spaceKey)) == ["你好"])
        let (js, _) = field(Self.bank, config)
        typeKeys("@js 23*17", js)
        let jsEffects = js.handleKeyDown(enterKey).effects
        #expect(jsEffects.first == .startRun(.js, input: "23*17", id: 1))
        #expect(!notices(jsEffects).contains(Self.refusalNotice))
        let (open, _) = field(Self.bank, config)
        open.setInputMode(.english)
        typeKeys("@open notes", open)
        #expect(open.handleKeyDown(enterKey).effects.contains(.search(query: "notes", id: 1)))
        let script = ScriptCommand(file: URL(fileURLWithPath: "/x/hello.sh"), name: "hello", arguments: [.init(placeholder: "who")])
        let (s, _) = field(Self.bank, config, commands: Command.catalog([], scripts: [script]))
        s.setInputMode(.english)
        typeKeys("@hello world", s)
        #expect(s.draft == "@hello world")
        let scriptEffects = s.handleKeyDown(enterKey).effects
        #expect(scriptEffects.contains { if case .startScript = $0 { return true } else { return false } }, "\(scriptEffects)")
        #expect(!notices(scriptEffects).contains(Self.refusalNotice))
        let (note, _) = field(Self.bank, config)
        note.setInputMode(.english)
        typeKeys("@note buy milk", note)
        #expect(note.handleKeyDown(enterKey).effects.contains(.saveNote(text: "buy milk")))
        let (report, _) = field(Self.bank, config)
        report.setInputMode(.english)
        typeKeys("@reportissue it broke", report)
        _ = report.handleKeyDown(enterKey)
        #expect(report.pendingIssue != nil)
        let run = CustomCommand(name: "upper", type: .run, argv: ["tr", "a-z", "A-Z"])
        let (r, _) = field(Self.bank, config, commands: Command.catalog([run]))
        r.setInputMode(.english)
        typeKeys("@upper hi", r)
        #expect(r.handleKeyDown(enterKey).effects.contains { if case .startRun = $0 { return true } else { return false } })
    }

    @Test func noAIDoesNotBlockTheCommandList() {
        let config = base([Self.bank: AppProfile(noAI: true)])
        let (c, _) = field(Self.bank, config, commands: Self.catalog)
        c.setInputMode(.english)
        let effects = c.handleKeyDown(at).effects
        #expect(effects.contains(.showPanel))
        #expect(!notices(effects).contains(Self.refusalNotice))
        #expect(c.paletteMatches.contains(.js) && c.paletteMatches.contains(.open))
        typeKeys("i", c)
        let picked = c.handleKeyDown(tab).effects
        #expect(c.draft == "@improve " && !notices(picked).contains(Self.refusalNotice))
    }

    @Test func theConverterSendsNothingForAnAppWithNoAI() async throws {
        let config = base([Self.bank: AppProfile(noAI: true)])
        for (name, run) in PerAppAccGolden.runs {
            for provider in [Provider.anthropic, .openai] {
                let refused = await send(run, config: config, app: Self.bank, provider: provider)
                #expect(refused.bodies.isEmpty, "\(name) sent \(refused.bodies.count) request(s)")
                #expect(refused.error != nil, "\(name) wasn't refused")
                let allowed = await send(run, config: config, app: Self.mail, provider: provider)
                #expect(allowed.bodies.count == 1 && allowed.error == nil, "\(name)")
            }
        }
    }

    @Test func aCachedAnswerIsNotHandedToAnAppWithNoAI() async throws {
        let config = base([Self.bank: AppProfile(noAI: true)])
        let host = newHost()
        let converter = makeConverter(config, host: host)
        for run in [PerAppAccGolden.Run.convert("hello there", .improve), .generate(.question, "what is swift")] {
            let before = PerAppAccRecorder.bodies(host).count
            let first = await send(run, config: config, app: Self.mail, converter: (converter, host))
            #expect(first.error == nil && first.bodies.count == before + 1)
            let refused = await send(run, config: config, app: Self.bank, converter: (converter, host))
            #expect(refused.error != nil && refused.bodies.count == before + 1)
        }
    }

    @Test func appProfilesDecodeFromConfigJSON() throws {
        let config = try decode("""
        {"rewriteStyles": ["简洁"], "typeOut": true,
         "appProfiles": {
           "com.tinyspeck.slackmacgap": {"inputLanguage": "en", "rewriteStyles": ["口语", "委婉"], "typeOut": false, "noAI": false},
           "com.example.bank": {"noAI": true}
         }}
        """)
        #expect(config.rewriteStyles == ["简洁"] && config.typeOut)
        #expect(config.appProfiles[Self.slack] == AppProfile(inputLanguage: .english, rewriteStyles: ["口语", "委婉"], typeOut: false, noAI: false))
        #expect(config.appProfiles[Self.bank] == AppProfile(noAI: true))
        #expect(config.appProfiles.count == 2)
        #expect(try decode("{}").appProfiles.isEmpty)
        #expect(try decode(#"{"appProfiles": {}}"#).appProfiles.isEmpty)
    }

    @Test func garbageIsIgnoredAndNeverLosesTheRestOfTheConfig() throws {
        let rest = #""rewriteStyles": ["简洁"], "typeOut": true, "defaultInput": "en", "outputLanguages": ["en", "zh"], "useSelection": false"#
        for garbage in [#""garbage""#, "42", "null", "[]", "[{\"noAI\": true}]", "true", "{\"a\": 1}", #"{"": {"noAI": true}}"#] {
            let config = try decode("{\(rest), \"appProfiles\": \(garbage)}")
            #expect(config.appProfiles.isEmpty, "\(garbage)")
            #expect(config.rewriteStyles == ["简洁"] && config.typeOut && config.defaultInput == .english && !config.useSelection, "\(garbage)")
        }
        let config = try decode("""
        {\(rest), "appProfiles": {
          "ok.app": {"noAI": true, "colour": "red", "future": {"nested": [1, 2, 3]}},
          "string.app": "noAI",
          "number.app": 7,
          "array.app": [true],
          "null.app": null,
          "types.app": {"noAI": "yes", "typeOut": "on", "rewriteStyles": "正式", "inputLanguage": 7},
          "half.app": {"noAI": "yes", "typeOut": true, "rewriteStyles": ["正式", 3], "inputLanguage": "xx"},
          "lang.app": {"inputLanguage": "ja", "typeOut": false},
          "case.app": {"inputLanguage": "EN"}
        }}
        """)
        #expect(config.rewriteStyles == ["简洁"] && config.typeOut && config.defaultInput == .english && !config.useSelection)
        #expect(config.appProfiles["ok.app"] == AppProfile(noAI: true))
        for app in ["string.app", "number.app", "array.app", "null.app"] {
            #expect(config.appProfiles[app] == nil, "\(app)")
            #expect(config.allowsAI(in: app) && config.applying(app: app) == config, "\(app)")
        }
        let types = config.appProfiles["types.app"]
        #expect(types == nil || types == AppProfile(), "\(String(describing: types))")
        #expect(config.allowsAI(in: "types.app") && config.applying(app: "types.app").typeOut)
        #expect(config.appProfiles["half.app"]?.typeOut == true && config.appProfiles["half.app"]?.noAI == nil)
        #expect(config.appProfiles["half.app"]?.inputLanguage == nil)
        #expect(config.allowsAI(in: "half.app"))
        #expect(config.appProfiles["lang.app"] == AppProfile(typeOut: false))
        #expect(config.startingInput(in: "lang.app", among: [.chinese, .english]) == .english)
        #expect(config.appProfiles["case.app"]?.inputLanguage == nil)
    }

    @Test func emptyAndInvalidBundleIDsAreIgnored() throws {
        let config = try decode(#"""
        {"appProfiles": {
          "": {"noAI": true},
          " ": {"noAI": true},
          "com.example app": {"noAI": true},
          "com.example.tab\t": {"noAI": true},
          "com.example.line\n": {"noAI": true},
          "com.example.valid": {"noAI": true}
        }}
        """#)
        #expect(Array(config.appProfiles.keys) == ["com.example.valid"])
        var programmatic = base(["": AppProfile(inputLanguage: .english, rewriteStyles: [], typeOut: true, noAI: true)])
        programmatic.typeOut = false
        for app in [nil, ""] as [String?] {
            #expect(programmatic.allowsAI(in: app))
            #expect(!programmatic.applying(app: app).typeOut && programmatic.applying(app: app).rewriteStyles == RewriteStyle.defaultNames)
            #expect(programmatic.startingInput(in: app, among: [.chinese, .english]) == .chinese)
        }
        let exact = base([Self.mail: AppProfile(noAI: true)])
        #expect(!exact.allowsAI(in: Self.mail))
        #expect(exact.allowsAI(in: " " + Self.mail) && exact.allowsAI(in: "com.apple.mail.compose"))
    }

    @Test func hugeConfigValuesDecodeWithoutCrashing() throws {
        var entries: [String] = []
        for i in 0..<5000 { entries.append("\"com.example.app\(i)\": {\"noAI\": \(i % 2 == 0), \"typeOut\": true}") }
        let longID = "com." + String(repeating: "x", count: 100_000)
        entries.append("\"\(longID)\": {\"noAI\": true}")
        let manyStyles = (0..<10_000).map { "\"s\($0)\"" }.joined(separator: ",")
        entries.append("\"styles.app\": {\"rewriteStyles\": [\(manyStyles), \"口语\"]}")
        let longString = String(repeating: "垃", count: 50_000)
        entries.append("\"long.app\": {\"inputLanguage\": \"\(longString)\", \"rewriteStyles\": [\"\(longString)\"]}")
        entries.append("\"deep.app\": {\"noAI\": true, \"x\": " + String(repeating: "[", count: 200) + String(repeating: "]", count: 200) + "}")
        let config = try decode("{\"rewriteStyles\": [\"简洁\"], \"appProfiles\": {\(entries.joined(separator: ","))}}")
        #expect(config.rewriteStyles == ["简洁"])
        #expect(config.appProfiles.count == 5004)
        #expect(!config.allowsAI(in: "com.example.app0") && config.allowsAI(in: "com.example.app1"))
        #expect(!config.allowsAI(in: longID))
        #expect(config.appProfiles["deep.app"] == AppProfile(noAI: true))
        #expect(config.appProfiles["long.app"]?.inputLanguage == nil)
        let plan = WritingPlan.make(.improve, text: "hello", config: config.applying(app: "styles.app"))
        #expect(plan.styles.isEmpty)
        let longPlan = WritingPlan.make(.improve, text: "hello", config: config.applying(app: "long.app"))
        #expect(longPlan.styles.isEmpty)
        let again = try JSONDecoder().decode(Config.self, from: JSONEncoder().encode(config))
        #expect(again == config)
    }

    @Test func itRoundTripsWithoutAddingUnsetKeys() throws {
        let config = base([
            Self.bank: AppProfile(noAI: true),
            Self.slack: AppProfile(inputLanguage: .english, rewriteStyles: ["口语"]),
            Self.mail: AppProfile(typeOut: false),
            "com.example.styles": AppProfile(rewriteStyles: []),
            "com.example.allowed": AppProfile(noAI: false),
        ])
        let object = try encodeObject(config)
        let profiles = try #require(object["appProfiles"] as? [String: [String: Any]])
        #expect(Set(profiles.keys) == [Self.bank, Self.slack, Self.mail, "com.example.styles"])
        #expect(Set(profiles[Self.bank]!.keys) == ["noAI"])
        #expect(Set(profiles[Self.slack]!.keys) == ["inputLanguage", "rewriteStyles"])
        #expect(profiles[Self.slack]!["inputLanguage"] as? String == "en")
        #expect(Set(profiles[Self.mail]!.keys) == ["typeOut"])
        #expect(Set(profiles["com.example.styles"]!.keys) == ["rewriteStyles"])
        #expect((profiles["com.example.styles"]!["rewriteStyles"] as? [Any])?.isEmpty == true)
        #expect(profiles["com.example.allowed"] == nil)
        let again = try JSONDecoder().decode(Config.self, from: JSONEncoder().encode(config))
        var expected = config
        expected.appProfiles["com.example.allowed"] = nil
        #expect(again == expected)
        #expect(try JSONDecoder().decode(Config.self, from: JSONEncoder().encode(again)) == expected)
        let written = #"{"appProfiles": {"com.example.bank": {"noAI": true}, "com.example.x": {"typeOut": true, "unknown": 1}}}"#
        let loaded = try decode(written)
        let out = try #require(try encodeObject(loaded)["appProfiles"] as? [String: [String: Any]])
        #expect(Set(out["com.example.bank"]!.keys) == ["noAI"] && Set(out["com.example.x"]!.keys) == ["typeOut"])
        var plain = config
        plain.appProfiles = [:]
        var withoutKey = try encodeObject(config), plainObject = try encodeObject(plain)
        withoutKey["appProfiles"] = nil
        plainObject["appProfiles"] = nil
        #expect(NSDictionary(dictionary: withoutKey).isEqual(to: plainObject))
    }

    @Test func theIssueReportCountsProfilesButNeverNamesThem() throws {
        let apps = [Self.slack, "com.secretcompany.InternalTool", "org.example.MyDiary", "com.example.bank"]
        var config = base()
        for (i, app) in apps.enumerated() {
            config.appProfiles[app] = AppProfile(inputLanguage: i == 0 ? .english : nil, rewriteStyles: ["口语"], typeOut: true, noAI: i % 2 == 0)
        }
        let diagnostics = IssueReport.Diagnostics(config: config, appVersion: "0.6.3", macOS: "26.1", architecture: "arm64",
                                                  interfaceLanguage: "en", languagePacks: [], plugins: 0, extensions: 0)
        let report = IssueReport(title: "typing is slow", diagnostics: diagnostics)
        let everything = ([report.title, report.body(lines: report.lines), report.url.absoluteString,
                           report.url.absoluteString.removingPercentEncoding ?? ""] + report.lines).joined(separator: "\n")
        for app in apps {
            #expect(!everything.lowercased().contains(app.lowercased()), "\(app) is in the report")
            for part in app.split(separator: ".") where part.count > 3 && !["com", "org", "example"].contains(part.lowercased()) {
                #expect(!everything.lowercased().contains(part.lowercased()), "\(part) of \(app) is in the report")
            }
        }
        #expect(report.lines.contains { $0.contains("4") && $0.lowercased().contains("app") })
        let (c, _) = field(Self.mail, config)
        c.issueDiagnostics = { diagnostics }
        c.setInputMode(.english)
        typeKeys("@reportissue slow", c)
        _ = c.handleKeyDown(enterKey)
        let issue = try #require(c.pendingIssue)
        for app in apps { #expect(!issue.url.absoluteString.lowercased().contains(app.lowercased())) }
    }

    @Test func oldGoldensCoverEveryUnchangedCase() {
        let unchanged = Set(PerAppAccGolden.cases.map(\.name).filter(Self.unchangedPrompt))
        #expect(unchanged.count == 12 && Set(perAppAccGoldens.keys) == unchanged)
    }

    @Test func questionAndEditPromptStructuresStayByteIdentical() throws {
        for c in PerAppAccGolden.cases where Self.unchangedPrompt(c.name) {
            let row = try #require(perAppAccGoldens[c.name])
            let question = c.name.split(separator: "/").last?.hasPrefix("question") == true
            #expect(PerAppAccGolden.sha256(AcceptanceLiveRule.strip(try PerAppAccGolden.structure(c), question: question)) == row.structure, "\(c.name)")
            var profiled = c
            profiled.config.appProfiles = [Self.slack: AppProfile(inputLanguage: .english, rewriteStyles: ["口语"], typeOut: true, noAI: true)]
            #expect(PerAppAccGolden.sha256(AcceptanceLiveRule.strip(try PerAppAccGolden.structure(profiled), question: question)) == row.structure, "\(c.name) with profiles")
        }
    }

    @Test func questionAndEditProviderBodiesStayByteIdentical() async throws {
        let others: [String: AppProfile] = [
            Self.slack: AppProfile(inputLanguage: .english, rewriteStyles: ["口语"], typeOut: true, noAI: false),
            Self.bank: AppProfile(noAI: true),
            "com.example.empty": AppProfile(rewriteStyles: []),
        ]
        let variants: [(String, [String: AppProfile], String?)] = [
            ("no profiles, no app", [:], nil),
            ("no profiles, an app", [:], Self.mail),
            ("other apps' profiles", others, Self.mail),
            ("other apps' profiles, no app", others, nil),
            ("a profile that sets no styles", others.merging([Self.mail: AppProfile(inputLanguage: .english, typeOut: true, noAI: false)]) { $1 }, Self.mail),
            ("an empty profile", [Self.mail: AppProfile()], Self.mail),
            ("an empty bundle id", ["": AppProfile(rewriteStyles: ["口语"], noAI: true)], ""),
        ]
        for c in PerAppAccGolden.cases where Self.unchangedPrompt(c.name) {
            let row = try #require(perAppAccGoldens[c.name])
            for (label, profiles, app) in variants {
                var config = c.config
                config.appProfiles = profiles
                for provider in [Provider.anthropic, .openai] {
                    let sent = await send(c.run, config: config, app: app, provider: provider)
                    #expect(sent.error == nil, "\(c.name), \(label): \(String(describing: sent.error))")
                    let body = AcceptanceLiveRule.strip(try #require(sent.bodies.first, "\(c.name), \(label)"),
                                                        question: c.name.split(separator: "/").last?.hasPrefix("question") == true)
                    let want = provider == .anthropic ? row.anthropic : row.openai
                    #expect(sent.bodies.count == 1)
                    #expect(PerAppAccGolden.sha256(body) == want.sha && body.count == want.length,
                            "\(c.name) via \(provider.rawValue), \(label): \(body.count) bytes, golden \(want.length)")
                }
            }
        }
    }

    private static func unchangedPrompt(_ name: String) -> Bool {
        name.hasSuffix("/question") || name.hasSuffix("/question-about-selection") || name.hasSuffix("/edit-selection")
    }

    @Test func switchingAppsAppliesEachAppsOwnSettings() {
        var config = base([
            Self.slack: AppProfile(inputLanguage: .english, rewriteStyles: ["口语"], typeOut: true),
            Self.bank: AppProfile(noAI: true),
        ])
        config.typeOut = false
        let sequence = [Self.slack, Self.mail, Self.bank, Self.slack, Self.bank, Self.mail, Self.slack]
        for (i, app) in sequence.enumerated() {
            let (c, _) = field(app, config)
            switch app {
            case Self.slack:
                #expect(c.inputLanguage == .english && c.typesResults, "#\(i)")
                #expect(config.applying(app: app).rewriteStyles == RewriteStyle.defaultNames && config.allowsAI(in: app))
            case Self.bank:
                #expect(c.inputLanguage == .chinese && !c.typesResults && !config.allowsAI(in: app), "#\(i)")
                #expect(config.applying(app: app).rewriteStyles == RewriteStyle.defaultNames)
            default:
                #expect(c.inputLanguage == .chinese && !c.typesResults && config.allowsAI(in: app), "#\(i)")
                #expect(config.applying(app: app) == config)
            }
            c.setInputMode(.english)
            typeKeys("@question why", c)
            let effects = c.handleKeyDown(enterKey).effects
            #expect(sendsToAI(effects) == (app != Self.bank), "#\(i) \(app)")
        }
    }

    @Test func twoAppsAlternatingThroughOneConverter() async throws {
        let golden = PerAppAccGolden.configs.first { $0.0 == "default" }!.1
        var config = golden
        config.appProfiles = [
            Self.slack: AppProfile(rewriteStyles: PerAppAccGolden.configs.first { $0.0 == "styles" }!.1.rewriteStyles),
            Self.bank: AppProfile(noAI: true),
        ]
        let host = newHost()
        let converter = makeConverter(config, host: host)
        let run = PerAppAccGolden.Run.convert("今天天气很好，我们出去玩吧", .improve)
        var sentCount = 0
        for app in [Self.slack, Self.mail, Self.bank, Self.slack, Self.mail, Self.bank, Self.mail] {
            let before = PerAppAccRecorder.bodies(host).count
            let sent = await send(run, config: config, app: app, converter: (converter, host))
            let new = sent.bodies.dropFirst(before)
            if app == Self.bank {
                #expect(sent.error != nil && new.isEmpty, "the bank app sent something")
                continue
            }
            #expect(sent.error == nil)
            sentCount += new.count
        }
        let shas = PerAppAccRecorder.bodies(host).map(PerAppAccGolden.sha256)
        #expect(shas.count == sentCount && !shas.isEmpty)
        #expect(Set(shas).count == 1)
    }

    @Test func aProfileWithOnlyNoAI() async throws {
        let config = try decode(#"{"rewriteStyles": ["正式"], "typeOut": true, "defaultInput": "en", "appProfiles": {"com.example.bank": {"noAI": true}}}"#)
        #expect(config.startingInput(in: Self.bank, among: [.chinese, .english]) == .english)
        #expect(config.applying(app: Self.bank).typeOut && config.applying(app: Self.bank).rewriteStyles == ["正式"])
        #expect(!config.allowsAI(in: Self.bank))
        let (c, _) = field(Self.bank, config)
        #expect(c.inputLanguage == .english && c.typesResults)
        typeKeys("@improve hello", c)
        let effects = c.handleKeyDown(enterKey).effects
        #expect(!sendsToAI(effects) && notices(effects).contains(Self.refusalNotice) && c.draft == "@improve hello")
        let run = PerAppAccGolden.Run.convert("hello", .improve)
        #expect(await send(run, config: config, app: Self.bank).bodies.isEmpty)
        #expect(await send(run, config: config, app: Self.mail).bodies.count == 1)
    }

    @Test func appProfilesIsWrittenOnlyWhenSomeAppSetsSomething() throws {
        #expect(try encodeObject(base())["appProfiles"] == nil)
        let old = try decode(#"{"typeOut": true, "rewriteStyles": ["简洁"]}"#)
        #expect(try encodeObject(old)["appProfiles"] == nil)
        let nothing = base(["com.example.empty": AppProfile(), "com.example.allowed": AppProfile(noAI: false)])
        #expect(try encodeObject(nothing)["appProfiles"] == nil)
        let reloaded = try JSONDecoder().decode(Config.self, from: JSONEncoder().encode(nothing))
        #expect(reloaded.appProfiles.isEmpty)
        let file = try decode("""
        {"typeOut": false, "appProfiles": {
          "com.example.empty": {},
          "com.example.allowed": {"noAI": false},
          "com.example.unknownonly": {"noAI": false, "colour": "red", "inputLanguage": "xx"},
          "com.example.nostyles": {"rewriteStyles": []},
          "com.example.typer": {"noAI": false, "typeOut": true}
        }}
        """)
        for app in ["com.example.empty", "com.example.allowed", "com.example.unknownonly"] {
            #expect(file.allowsAI(in: app) && file.applying(app: app) == file, "\(app)")
            #expect(file.startingInput(in: app, among: [.chinese, .english]) == file.startingInput(in: nil, among: [.chinese, .english]))
        }
        let saved = try #require(try encodeObject(file)["appProfiles"] as? [String: [String: Any]])
        #expect(Set(saved.keys) == ["com.example.nostyles", "com.example.typer"])
        #expect((saved["com.example.nostyles"]?["rewriteStyles"] as? [Any])?.isEmpty == true)
        #expect(saved["com.example.typer"]?["typeOut"] as? Bool == true)
        let again = try JSONDecoder().decode(Config.self, from: JSONEncoder().encode(file))
        for app in ["com.example.empty", "com.example.allowed", "com.example.unknownonly", "com.example.nostyles", "com.example.typer",
                    Self.mail] {
            #expect(again.allowsAI(in: app) == file.allowsAI(in: app), "\(app)")
            #expect(again.applying(app: app).typeOut == file.applying(app: app).typeOut, "\(app)")
            #expect(again.applying(app: app).rewriteStyles == file.applying(app: app).rewriteStyles, "\(app)")
        }
        #expect(again.applying(app: "com.example.nostyles").rewriteStyles == RewriteStyle.defaultNames)
        #expect(again.applying(app: "com.example.typer").typeOut && !again.applying(app: Self.mail).typeOut)
    }

    @Test func bundleIDsMatchIgnoringCase() async throws {
        var config = base([
            "com.apple.Mail": AppProfile(inputLanguage: .english, rewriteStyles: ["口语"], typeOut: true),
            "com.example.Bank": AppProfile(noAI: true),
            "com.tinyspeck.slackmacgap": AppProfile(rewriteStyles: []),
        ])
        config.typeOut = false
        for app in ["com.apple.mail", "COM.APPLE.MAIL", "com.apple.Mail", "Com.Apple.Mail"] {
            #expect(config.profile(for: app) == AppProfile(inputLanguage: .english, rewriteStyles: ["口语"], typeOut: true), "\(app)")
            #expect(config.startingInput(in: app, among: [.chinese, .english]) == .english, "\(app)")
            #expect(config.applying(app: app).typeOut && config.applying(app: app).rewriteStyles == RewriteStyle.defaultNames, "\(app)")
        }
        for app in ["com.example.bank", "COM.EXAMPLE.BANK", "com.example.Bank"] {
            #expect(!config.allowsAI(in: app), "\(app)")
        }
        #expect(config.applying(app: "COM.TINYSPECK.SLACKMACGAP").rewriteStyles == RewriteStyle.defaultNames)
        for app in ["com.apple.mail2", "com.apple", "com.apple.mail.compose", " com.apple.mail", "com.example.bank "] {
            #expect(config.profile(for: app) == nil && config.allowsAI(in: app), "\(app)")
        }
        let file = try decode(#"{"appProfiles": {"COM.Example.Bank": {"noAI": true}}}"#)
        #expect(!file.allowsAI(in: "com.example.bank") && file.allowsAI(in: "com.example.bank2"))
        let (c, _) = field("com.example.bank", config)
        c.setInputMode(.english)
        typeKeys("@improve hello", c)
        let effects = c.handleKeyDown(enterKey).effects
        #expect(!sendsToAI(effects) && notices(effects).contains(Self.refusalNotice))
        let run = PerAppAccGolden.Run.convert("hello", .improve)
        #expect(await send(run, config: config, app: "COM.EXAMPLE.BANK").bodies.isEmpty)
        var styled = PerAppAccGolden.configs.first { $0.0 == "default" }!.1
        styled.appProfiles = ["COM.TINYSPECK.SlackMacGap": AppProfile(rewriteStyles: PerAppAccGolden.configs.first { $0.0 == "styles" }!.1.rewriteStyles)]
        let zh = PerAppAccGolden.Run.convert("今天天气很好，我们出去玩吧", .improve)
        let body = try #require(await send(zh, config: styled, app: Self.slack).bodies.first)
        let globalBody = try #require(await send(zh, config: styled, app: nil).bodies.first)
        #expect(body == globalBody)
    }

    @Test func duplicateIDsDifferingOnlyInCaseResolveDeterministically() throws {
        let variants = ["com.apple.Mail": #"{"noAI": true}"#, "com.apple.mail": #"{"typeOut": true}"#,
                        "COM.APPLE.MAIL": #"{"inputLanguage": "en"}"#]
        let orders = [["com.apple.Mail", "com.apple.mail", "COM.APPLE.MAIL"], ["COM.APPLE.MAIL", "com.apple.mail", "com.apple.Mail"],
                      ["com.apple.mail", "COM.APPLE.MAIL", "com.apple.Mail"]]
        var winners: Set<String> = [], profiles: [AppProfile] = []
        for _ in 0..<5 {
            for order in orders {
                let entries = order.map { "\"\($0)\": \(variants[$0]!)" } + [#""com.other.app": {"noAI": true}"#]
                let config = try decode("{\"appProfiles\": {\(entries.joined(separator: ", "))}}")
                let mailKeys = config.appProfiles.keys.filter { $0.lowercased() == "com.apple.mail" }
                #expect(mailKeys.count == 1, "\(order): \(mailKeys)")
                #expect(config.appProfiles["com.other.app"] == AppProfile(noAI: true))
                winners.formUnion(mailKeys)
                let profile = try #require(config.profile(for: "com.apple.mail"))
                profiles.append(profile)
                for app in ["com.apple.mail", "COM.APPLE.MAIL", "com.apple.Mail", "Com.apple.mail"] {
                    #expect(config.profile(for: app) == profile, "\(app)")
                    #expect(config.allowsAI(in: app) == (profile.noAI != true))
                    #expect(config.applying(app: app).typeOut == (profile.typeOut ?? config.typeOut))
                }
                let again = try JSONDecoder().decode(Config.self, from: JSONEncoder().encode(config))
                #expect(again.appProfiles.keys.filter { $0.lowercased() == "com.apple.mail" }.count == 1)
                #expect(again.profile(for: "com.apple.mail") == profile)
            }
        }
        #expect(winners.count == 1, "\(winners)")
        #expect(Set(profiles.map { "\($0)" }).count == 1)
        var answers: Set<String> = []
        for order in orders {
            var config = base()
            for key in order { config.appProfiles[key] = try JSONDecoder().decode(AppProfile.self, from: Data(variants[key]!.utf8)) }
            for _ in 0..<20 { answers.insert("\(String(describing: config.profile(for: "Com.Apple.Mail")))") }
        }
        #expect(answers.count == 1, "\(answers)")
    }

    @Test func theReportCountsOnlyProfilesThatSetSomething() throws {
        func report(_ config: Config) -> IssueReport {
            IssueReport(title: "x", diagnostics: IssueReport.Diagnostics(config: config, appVersion: "0.6.3", macOS: "26.1",
                                                                          architecture: "arm64", interfaceLanguage: "en",
                                                                          languagePacks: [], plugins: 0, extensions: 0))
        }
        let config = base([
            "com.secret.one": AppProfile(noAI: true),
            "com.secret.two": AppProfile(rewriteStyles: []),
            "com.secret.three": AppProfile(typeOut: false),
            "com.secret.empty": AppProfile(),
            "com.secret.allowed": AppProfile(noAI: false),
        ])
        let three = report(config)
        #expect(three.diagnostics.appProfiles == 3)
        let appLines = three.lines.filter { $0.lowercased().contains("app") && !$0.hasPrefix("AllInOneIME:") }
        #expect(appLines.count == 1 && appLines[0].hasSuffix("3") && !appLines[0].contains("5"), "\(three.lines)")
        #expect(!three.url.absoluteString.lowercased().contains("secret"))
        let none = report(base(["com.secret.empty": AppProfile(), "com.secret.allowed": AppProfile(noAI: false)]))
        #expect(none.diagnostics.appProfiles == 0 && none.lines == report(base()).lines)
        let file = try decode(#"{"appProfiles": {"com.apple.Mail": {"noAI": true}, "com.apple.mail": {"noAI": true}, "x.y": {}}}"#)
        #expect(report(file).diagnostics.appProfiles == 1)
    }

    @Test func aCaseDuplicateThatSetsNothingNeverHidesOneThatDoes() throws {
        let empties = ["{}", #"{"noAI": false}"#, #"{"noAI": false, "colour": "red", "inputLanguage": "xx"}"#, #"{"typeOut": "yes"}"#]
        let spellings = ["COM.APPLE.MAIL", "com.apple.Mail", "Com.Apple.Mail"]
        for empty in empties {
            for spelling in spellings {
                for setFirst in [true, false] {
                    let entries = [(spelling, empty), ("com.apple.mail", #"{"noAI": true}"#)]
                    let ordered = setFirst ? entries.reversed() : entries
                    let text = "{\"appProfiles\": {" + ordered.map { "\"\($0.0)\": \($0.1)" }.joined(separator: ", ") + "}}"
                    let config = try decode(text)
                    let label = "\(spelling): \(empty)"
                    #expect(config.appProfiles.keys.filter { $0.lowercased() == "com.apple.mail" } == ["com.apple.mail"], "\(label)")
                    for app in ["com.apple.mail", spelling, "COM.apple.MAIL"] {
                        #expect(!config.allowsAI(in: app), "\(label), asked as \(app)")
                    }
                    let again = try JSONDecoder().decode(Config.self, from: JSONEncoder().encode(config))
                    #expect(!again.allowsAI(in: "com.apple.mail") && again.appProfiles.count == 1, "\(label)")
                }
            }
        }
        var winners: Set<String> = []
        for order in [[0, 1, 2], [2, 1, 0], [1, 2, 0]] {
            let entries = [("COM.APPLE.MAIL", "{}"), ("com.apple.Mail", #"{"typeOut": true}"#), ("com.apple.mail", #"{"noAI": true}"#)]
            let text = "{\"appProfiles\": {" + order.map { "\"\(entries[$0].0)\": \(entries[$0].1)" }.joined(separator: ", ") + "}}"
            let config = try decode(text)
            let kept = config.appProfiles.filter { $0.key.lowercased() == "com.apple.mail" }
            #expect(kept.count == 1 && kept.values.first?.isEmpty == false, "\(kept)")
            winners.formUnion(kept.keys)
        }
        #expect(winners.count == 1, "\(winners)")
        let other = try decode(#"{"appProfiles": {"com.example.empty": {}, "com.apple.mail": {"noAI": true}}}"#)
        #expect(other.appProfiles.count == 2 && !other.allowsAI(in: "COM.APPLE.MAIL"))
    }

    @Test func addingASecondSpellingUpdatesTheExistingEntry() {
        func spellings(_ c: Config) -> [String] { c.appProfiles.keys.filter { $0.lowercased() == "com.apple.mail" }.sorted() }
        var config = base(["com.apple.Mail": AppProfile(noAI: true)])
        config.changeProfile(for: "com.apple.mail") { $0.typeOut = true }
        #expect(spellings(config) == ["com.apple.Mail"])
        #expect(config.appProfiles["com.apple.Mail"] == AppProfile(typeOut: true, noAI: true))
        config.changeProfile(for: "COM.APPLE.MAIL") { $0.inputLanguage = .english }
        #expect(spellings(config) == ["com.apple.Mail"] && config.profile(for: "com.apple.mail")?.inputLanguage == .english)
        #expect(!config.allowsAI(in: "com.apple.mail") && config.applying(app: "COM.apple.mail").typeOut)
        config.changeProfile(for: "com.example.New") { $0.noAI = true }
        #expect(config.appProfiles["com.example.New"] == AppProfile(noAI: true) && config.appProfiles.count == 2)
        var two = base(["COM.APPLE.MAIL": AppProfile(), "com.apple.mail": AppProfile(noAI: true)])
        for app in ["COM.APPLE.MAIL", "com.apple.mail", "com.apple.Mail"] {
            #expect(two.profile(for: app) == AppProfile(noAI: true) && !two.allowsAI(in: app), "\(app)")
        }
        two.changeProfile(for: "COM.APPLE.MAIL") { $0.typeOut = false }
        #expect(spellings(two).count == 1 && two.profile(for: "com.apple.mail") == AppProfile(typeOut: false, noAI: true))
        var many = base(["com.apple.Mail": AppProfile(noAI: true), "com.apple.mail": AppProfile(typeOut: true),
                         "COM.APPLE.MAIL": AppProfile(), Self.slack: AppProfile(noAI: true)])
        many.removeProfile(for: "Com.Apple.Mail")
        #expect(spellings(many).isEmpty && many.allowsAI(in: "com.apple.mail") && many.appProfiles.keys.sorted() == [Self.slack])
        var off = base(["com.apple.Mail": AppProfile(noAI: true), "com.apple.mail": AppProfile()])
        off.changeProfile(for: "com.apple.mail", dropsEmpty: true) { $0.noAI = false }
        #expect(spellings(off).isEmpty && off.allowsAI(in: "com.apple.mail"))
    }
}
