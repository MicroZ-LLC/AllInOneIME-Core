import Foundation
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

@Suite(.serialized, FrontContextOn())
struct YourNameAcceptanceTests {
    typealias Rig = AskRowsRig
    typealias Suite = FrontContextAcceptanceTests
    typealias Field = FrontContextAcceptanceTests.Field
    typealias Shell = FrontContextAcceptanceTests.Shell
    typealias Request = AskRowsRig.Request

    static let names = "Alex Example, alexe"
    static let selected = "The board meets on Thursday."

    static func line(_ names: String, asReply: Bool = false) -> String {
        if asReply {
            return "The user is: \(names). Messages signed with any of these names are the user's own; write the replies as the user."
        }
        return "The user is: \(names). Messages signed with any of these names are the user's own. "
            + "In your answer, call the user \"you\", never by these names (text you translate, rewrite or quote keeps them)."
    }

    static func config(_ name: String?, uiLanguage: String = "en") -> Config {
        var config = Suite.config()
        config.uiLanguage = uiLanguage
        if let name { config.yourName = name }
        return config
    }

    static func texts(_ request: AppleModelRequest) -> [String] {
        [request.instructions] + request.examples.flatMap { [$0.prompt, $0.response] } + [request.prompt]
    }

    static func occurrences(of line: String, in request: AppleModelRequest) -> Int {
        texts(request).reduce(0) { $0 + $1.components(separatedBy: line).count - 1 }
    }

    static func carriesAName(_ request: AppleModelRequest) -> Bool {
        texts(request).contains { text in ["The user is:", "Alex Example", "alexe"].contains { text.contains($0) } }
    }

    static func without(_ line: String, _ request: AppleModelRequest) -> [String] {
        texts(request).map { $0.replacingOccurrences(of: line, with: " ").split(whereSeparator: \.isWhitespace).joined(separator: " ") }
    }

    static func shown(_ request: AppleModelRequest?) -> String {
        guard let request else { return "nothing sent" }
        return texts(request).joined(separator: "\n---\n")
    }

    static func ask(_ request: Request, row: String, config: Config) async throws -> AppleModelRequest? {
        let field = Field(Shell(Suite.window), config: config, english: request.english)
        request.write(field)
        #expect(field.host.composer.draft == request.draft, "\(field.host.composer.draft)")
        try #require(Rig.secondIndex(field) != nil, "no \"\(Rig.second)\" row: \(Rig.shown(field))")
        #expect(await field.settle { field.shell.reads == 1 && Rig.comment(field).contains(Rig.windowChip) }, "\(Rig.shown(field))")
        Rig.move(field, to: try #require(Rig.index(of: row, in: field), "no \"\(row)\" row: \(Rig.shown(field))"))
        #expect(Rig.highlighted(field) == row, "\(Rig.shown(field))")
        return await field.returnSends()
    }

    static let askRequests = [Request("", "总结这个", pinyin: "zongjiezhege"), Request("question", "总结下", pinyin: "zongjiexia")]

    @Test(arguments: askRequests)
    func withWhatsInFront_carriesTheLineOnce(request: Request) async throws {
        let today = try #require(try await Self.ask(request, row: Rig.second, config: Self.config(nil)), "no name: nothing sent")
        let named = try #require(try await Self.ask(request, row: Rig.second, config: Self.config(Self.names)), "named: nothing sent")
        let line = Self.line(Self.names)
        #expect(Self.occurrences(of: line, in: named) == 1, "the line \(Self.occurrences(of: line, in: named)) times: \(Self.shown(named))")
        #expect(named.prompt.contains(Rig.windowLine), "the window's text didn't go: \(Self.shown(named))")
        #expect(named.prompt.contains(request.text), "the typed words didn't go: \(Self.shown(named))")
        #expect(Self.without(line, named) == Self.without(line, today),
                "more changed than the line: \(Self.shown(named))\n=== with no name ===\n\(Self.shown(today))")
    }

    @Test(arguments: [("alexe", "alexe"), ("Alex Example,alexe", "Alex Example,alexe"),
                      ("  Alex Example, alexe \n", "Alex Example, alexe")])
    func withWhatsInFront_theNamesAsEntered(setting: String, names: String) async throws {
        let request = Request("", "总结这个", pinyin: "zongjiezhege")
        let named = try #require(try await Self.ask(request, row: Rig.second, config: Self.config(setting)), "nothing sent")
        let line = Self.line(names)
        #expect(Self.occurrences(of: line, in: named) == 1,
                "\"\(setting)\": the line \(Self.occurrences(of: line, in: named)) times: \(Self.shown(named))")
        #expect(Self.occurrences(of: "The user is:", in: named) == 1, "\"\(setting)\": \(Self.shown(named))")
    }

    @Test func withWhatsInFront_theLineIsInEnglishWhateverTheInterfaceLanguage() async throws {
        let field = Field(Shell(Suite.window), config: Self.config(Self.names, uiLanguage: "zh"))
        Request("", "总结下这个", pinyin: "zongjiexiazhege").write(field)
        try #require(Rig.texts(field).first == "问 AI · 带上眼前的内容", "not first: \(Rig.shown(field))")
        #expect(await field.settle { field.shell.reads == 1 }, "the window wasn't read")
        Rig.move(field, to: 0)
        field.press(FakeHost.enter)
        await field.settle { !field.model.requests.isEmpty }
        let named = try #require(field.model.requests.first, "nothing sent: \(Rig.shown(field))")
        #expect(named.prompt.contains(Rig.windowLine), "the window's text didn't go: \(Self.shown(named))")
        #expect(Self.occurrences(of: Self.line(Self.names), in: named) == 1, "\(Self.shown(named))")
    }

    struct Taking: Sendable, CustomTestStringConvertible {
        var request: Request
        var context: FrontContext
        var chip: String
        var app: String
        var asReply = false
        var testDescription: String { request.draft }
    }

    static let taking = [
        Taking(request: Request("reply", "这个怎么回", pinyin: "zhegezenmehui"), context: Suite.conversation,
               chip: "Slack: conversation, 3 messages", app: Suite.slackApp, asReply: true),
        Taking(request: Request("translate", "这个", pinyin: "zhege"), context: Suite.window, chip: Rig.windowChip, app: Suite.editor),
    ]

    static func send(_ taking: Taking, config: Config) async -> AppleModelRequest? {
        let field = Field(Shell(taking.context), config: config, app: taking.app)
        taking.request.write(field)
        #expect(await field.settle { field.header.contains(taking.chip) }, "\(taking.request.draft): \(field.header)")
        return await field.returnSends()
    }

    @Test(arguments: taking)
    func commandsThatTakeTheWindow_carryTheLineOnce(taking: Taking) async throws {
        let today = try #require(await Self.send(taking, config: Self.config(nil)), "no name: nothing sent")
        let named = try #require(await Self.send(taking, config: Self.config(Self.names)), "named: nothing sent")
        let line = Self.line(Self.names, asReply: taking.asReply)
        #expect(named.prompt.contains(Suite.marker), "the window's text didn't go: \(Self.shown(named))")
        if taking.asReply {
            #expect(!named.prompt.contains("call the user \"you\""), "@reply says \"you\": \(Self.shown(named))")
        }
        #expect(Self.occurrences(of: line, in: named) == 1, "the line \(Self.occurrences(of: line, in: named)) times: \(Self.shown(named))")
        #expect(Self.without(line, named) == Self.without(line, today),
                "more changed than the line: \(Self.shown(named))\n=== with no name ===\n\(Self.shown(today))")
    }

    @Test(arguments: askRequests)
    func plainAskAI_carriesNoName(request: Request) async throws {
        let today = try #require(try await Self.ask(request, row: Rig.plain, config: Self.config(nil)), "no name: nothing sent")
        let named = try #require(try await Self.ask(request, row: Rig.plain, config: Self.config(Self.names)), "named: nothing sent")
        #expect(!Self.carriesAName(named), "a name went: \(Self.shown(named))")
        #expect(!named.prompt.contains(Suite.marker), "the window went: \(Self.shown(named))")
        #expect(named == today, "\(Self.shown(named))\n=== with no name ===\n\(Self.shown(today))")
    }

    enum Elsewhere: String, CaseIterable, Sendable, CustomTestStringConvertible {
        case selection = "@总结这个 on a selection"
        case screenshot = "@question 总结这个 with a screenshot pasted (⌃V)"
        case typed = "@translate good morning"
        var testDescription: String { rawValue }

        var carries: String {
            switch self {
            case .selection: YourNameAcceptanceTests.selected
            case .screenshot: "Invoice 2291"
            case .typed: "good morning"
            }
        }

        func field(_ config: Config) -> Field {
            switch self {
            case .selection: return Field(Shell(Suite.window), config: config, selected: YourNameAcceptanceTests.selected)
            case .screenshot:
                let field = Field(Shell(Suite.window), config: config, recognizer: Suite.Recognizer())
                field.host.clipboard = .image(Data([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]))
                return field
            case .typed: return Field(Shell(Suite.window), config: config, english: true)
            }
        }

        func send(_ config: Config) async throws -> AppleModelRequest? {
            let field = self.field(config)
            switch self {
            case .selection: Request("", "总结这个", pinyin: "zongjiezhege").write(field)
            case .screenshot:
                Request("question", "总结这个", pinyin: "zongjiezhege").write(field)
                field.press(FakeHost.controlV)
                let attached = await field.settle {
                    field.headersShown.contains { $0.contains("Screenshot") } && !field.host.composer.readingScreenshot
                }
                try #require(attached, "the screenshot wasn't attached: \(field.header)")
            case .typed: Request("translate", "good morning").write(field)
            }
            await field.wait(Rig.quiet)
            return await field.returnSends()
        }
    }

    @Test(arguments: Elsewhere.allCases)
    func withoutTheWindow_carriesNoName(elsewhere: Elsewhere) async throws {
        let today = try #require(try await elsewhere.send(Self.config(nil)), "no name: nothing sent")
        let named = try #require(try await elsewhere.send(Self.config(Self.names)), "named: nothing sent")
        #expect(named.prompt.contains(elsewhere.carries), "what it works on didn't go: \(Self.shown(named))")
        #expect(!named.prompt.contains(Suite.marker), "the window went: \(Self.shown(named))")
        #expect(!Self.carriesAName(named), "a name went: \(Self.shown(named))")
        #expect(named == today, "\(Self.shown(named))\n=== with no name ===\n\(Self.shown(today))")
    }

    @Test(arguments: ["", "   ", " \t\n "])
    func noName_theRequestIsAsToday(setting: String) async throws {
        let request = Request("", "总结这个", pinyin: "zongjiezhege")
        let today = try #require(try await Self.ask(request, row: Rig.second, config: Self.config(nil)), "untouched: nothing sent")
        let blank = try #require(try await Self.ask(request, row: Rig.second, config: Self.config(setting)), "blank: nothing sent")
        #expect(blank.prompt.contains(Rig.windowLine), "the window's text didn't go: \(Self.shown(blank))")
        #expect(Self.occurrences(of: "The user is:", in: blank) == 0, "\"\(setting)\": \(Self.shown(blank))")
        #expect(blank == today, "\"\(setting)\": \(Self.shown(blank))\n=== untouched ===\n\(Self.shown(today))")
    }

    @Test func config_yourNameIsEmptyByDefaultAndRoundTrips() throws {
        #expect(Config.default.yourName == "", "\(Config.default.yourName)")
        #expect(Config.fresh(preferring: ["en-US", "zh-Hans-CN"]).yourName == "", "filled in for a new user")
        #expect(try JSONDecoder().decode(Config.self, from: Data("{}".utf8)).yourName == "")
        var config = Config.default
        config.yourName = Self.names
        let data = try JSONEncoder().encode(config)
        let object = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any], "not a JSON object")
        #expect(object["yourName"] as? String == Self.names, "\(String(decoding: data, as: UTF8.self))")
        let decoded = try JSONDecoder().decode(Config.self, from: data)
        #expect(decoded.yourName == Self.names, "\(decoded.yourName)")
        #expect(decoded == config)
        let file = try JSONDecoder().decode(Config.self, from: Data(#"{"yourName": "Alex Example, alexe"}"#.utf8))
        #expect(file.yourName == Self.names, "\(file.yourName)")
    }
}
