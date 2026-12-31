import Foundation
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

@Suite(.serialized)
struct AtRecognisesOrderAcceptanceTests {
    typealias Suite = AtRecognisesOrderAcceptanceTests
    typealias Custom = OneAtCustomCommandsAcceptanceTests

    static let editor = "com.example.editor"
    static let bankApp = "com.example.bank"

    static let found = ["days", "recap", "jot", "digest", "agenda"]
    static let foundWithoutAI = ["days", "jot", "agenda"]

    static func commands(about word: String, _ more: [CustomCommand] = []) -> [Command] {
        let summary = "All about \(word) and more"
        let jot = CustomCommand(name: "jot", type: .snippet, summary: summary, text: "Jotted")
        let digest = CustomCommand(name: "digest", type: .prompt, summary: summary, prompt: "Sum it up.")
        let days = Custom.plugin("days", .script, title: LocalizedText(en: summary), script: "main.js")
        let recap = Custom.plugin("recap", .prompt, title: LocalizedText(en: summary), prompt: "Tell it again.")
        let agenda = ScriptCommand(file: URL(fileURLWithPath: "/tmp/stand-in-scripts/agenda.sh"), name: "agenda", title: summary)
        return Command.catalog(more + [jot, digest], plugins: [days, recap], scripts: [agenda])
    }

    static func ids(_ names: [String]) -> [String] { names.map { "command:" + $0 } }

    static func isDate(_ row: OneAt.Action) -> Bool {
        if case let .insert(insert) = row { return insert.kind == .date }
        return false
    }

    static func commandNames(_ rows: [OneAt.Action]) -> [String] {
        rows.compactMap { row in
            switch row {
            case let .command(command), let .write(command): return command.name
            default: return nil
            }
        }
    }

    static func typed(_ text: String, letters: String? = nil, _ commands: [Command]) -> OneAt.Input {
        let named = letters.map { Command.palette($0, in: commands, usage: CommandUsage(), limit: .max) } ?? []
        var input = OneAt.Input(text: text, letters: letters, commands: commands, named: named,
                                words: { Composer.words(of: $0).flatMap(OneAt.words) })
        input.inserts = OneAtInserts.rows(AtRecognises.query(text), glyphs: AtRecognisesRowsAcceptanceTests().glyphs)
        return input
    }

    @Test(arguments: ["today", "Tomorrow", "friday", "今天", "明天", "周五", "100", "2000", "rocket", "Party Popper", "箭头"])
    func aDateAnAmountOrASymbolStandsBeforeEveryCommandFoundByAWordOfItsDescription(_ text: String) {
        let input = Self.typed(text, Self.commands(about: text))
        let exact = input.inserts.filter(\.strong).map { OneAt.Action.insert($0).id }
        let rows = OneAt.actions(input).map(\.id)
        #expect(!exact.isEmpty && Array(rows.prefix(exact.count)) == exact, "\(text): \(rows)")
        #expect(Array(rows.dropFirst(exact.count).prefix(Self.found.count)) == Self.ids(Self.found), "\(text): \(rows)")
    }

    @Test func theCommandsNamedByTheLettersStandBeforeTheDate() {
        let named = [CustomCommand(name: "today", type: .snippet, summary: "What I do today", text: "Today: "),
                     CustomCommand(name: "todaylog", type: .snippet, summary: "The log of today", text: "Log: ")]
        let input = Self.typed("today", letters: "today", Self.commands(about: "today", named).filter { $0.name != "agenda" })
        let exact = input.inserts.filter(\.strong).map { OneAt.Action.insert($0).id }
        let rows = OneAt.actions(input)
        let expected = Self.ids(["today", "todaylog"]) + exact + Self.ids(["days", "recap", "jot", "digest"])
        #expect(exact.count == 4 && Array(rows.map(\.id).prefix(expected.count)) == expected, "\(rows.map(\.id))")
        #expect(Self.commandNames(rows).filter { $0 == "today" || $0 == "todaylog" }.count == 2, "\(rows.map(\.id))")
    }

    struct Sure: Sendable, CustomTestStringConvertible {
        let text: String
        var apps: [SearchResult] = []
        var reminder: ReminderDraft?
        let rows: [OneAt.Action]
        var ids: [String] { rows.map(\.id) }
        var testDescription: String { rows.isEmpty ? "nothing sure" : ids.joined(separator: " ") }
    }

    static let safari = SearchResult(name: "Safari", path: "/Applications/Safari.app")
    static let slack = SearchResult(name: "Slack", path: "/Applications/Slack.app")
    static let site = SearchResult(name: "github.com", path: "https://github.com")
    static let meeting = ReminderDraft(title: "开会", due: DateComponents(year: 2026, month: 12, day: 23, hour: 15))

    static let sure = [
        Sure(text: "party", rows: []),
        Sure(text: "3*7+2", rows: [.value("23")]),
        Sure(text: "github.com", rows: [.open(site)]),
        Sure(text: "sa", apps: [safari, slack], rows: [.open(safari), .open(slack)]),
        Sure(text: "明天开会", reminder: meeting, rows: [.reminder(meeting)]),
        Sure(text: "sa 明天开会", apps: [safari, slack], reminder: meeting, rows: [.open(safari), .open(slack), .reminder(meeting)]),
    ]

    static let strong = ["★", "☾"].map { AtRecognisesRowsAcceptanceTests.insert($0, strong: true) }
    static let weak = AtRecognisesRowsAcceptanceTests.insert("☁", strong: false)
    static let strongIDs = ["insert:★", "insert:☾"]

    static func input(_ sure: Sure, named: [Command] = [], found: Bool = true, inserts: [OneAtInsert] = [],
                      noAI: Bool = false) -> OneAt.Input {
        let keywords = sure.text.lowercased().split(separator: " ").map(String.init)
        var input = OneAt.Input(text: sure.text, commands: commands(about: "nothing"), named: named, noAI: noAI,
                                instant: { _ in sure.apps }, reminder: { _ in sure.reminder },
                                words: { found && Self.found.contains($0.name) ? keywords : [] })
        input.inserts = inserts
        return input
    }

    static func split(_ sure: Sure, named: [Command]) -> (first: [String], rest: [String]) {
        let plain = OneAt.actions(input(sure, named: named, found: false)).map(\.id)
        let first = ids(named.map(\.name)) + sure.ids
        #expect(Array(plain.prefix(first.count)) == first, "\(sure): \(plain)")
        return (first, Array(plain.dropFirst(first.count)))
    }

    func expectOnlyTheWeakRowIsNewAndAfterAskAI(_ input: OneAt.Input, _ sure: Sure) {
        var input = input
        let without = OneAt.actions(input).map(\.id)
        input.inserts += [Self.weak]
        let rows = OneAt.actions(input).map(\.id)
        #expect(rows.filter { $0 != "insert:☁" } == without, "\(sure): \(rows)")
        let ask = rows.lastIndex(of: "write:question")
        #expect(ask != nil && rows.firstIndex(of: "insert:☁") == ask.map { $0 + 1 }, "\(sure): \(rows)")
    }

    @Test(arguments: sure, [false, true])
    func theSumTheAddressTheAppsAndTheReminderKeepTheirPlacesBeforeTheExactRows(_ sure: Sure, named: Bool) {
        let named: [Command] = named ? [.translate] : []
        let (first, rest) = Self.split(sure, named: named)
        let input = Self.input(sure, named: named, inserts: Self.strong)
        let rows = OneAt.actions(input).map(\.id)
        #expect(rows == first + Self.strongIDs + Self.ids(Self.found) + rest, "\(sure): \(rows)")
        expectOnlyTheWeakRowIsNewAndAfterAskAI(input, sure)
    }

    @Test(arguments: sure, [false, true])
    func withoutAnExactRowTheCommandsFoundByAWordStayBeforeTheSumTheAddressTheAppsAndTheReminder(_ sure: Sure, named: Bool) {
        let named: [Command] = named ? [.translate] : []
        let (_, rest) = Self.split(sure, named: named)
        let input = Self.input(sure, named: named)
        let rows = OneAt.actions(input).map(\.id)
        #expect(rows == Self.ids(named.map(\.name)) + Self.ids(Self.found) + sure.ids + rest, "\(sure): \(rows)")
        expectOnlyTheWeakRowIsNewAndAfterAskAI(input, sure)
    }

    @Test(arguments: sure, [false, true])
    func withNoAIACommandThatUsesAIIsNotFoundByAWord(_ sure: Sure, exact: Bool) {
        let rows = OneAt.actions(Self.input(sure, inserts: exact ? Self.strong : [], noAI: true))
        let found = Self.ids(Self.foundWithoutAI)
        #expect(rows.map(\.id) == (exact ? sure.ids + Self.strongIDs + found : found + sure.ids), "\(sure): \(rows.map(\.id))")
        #expect(!rows.contains { $0.command?.usesAI == true }, "\(sure): \(rows.map(\.id))")
    }

    @Test(arguments: sure, [false, true])
    func noCommandIsListedTwice(_ sure: Sure, exact: Bool) {
        let named = Self.commands(about: "nothing").filter { ["translate", "jot", "digest"].contains($0.name) }
        let rows = OneAt.actions(Self.input(sure, named: named, inserts: exact ? Self.strong : []))
        let names = Self.commandNames(rows)
        #expect(named.count == 3 && Set(Self.found).isSubset(of: names), "\(sure): \(rows.map(\.id))")
        #expect(names.count == Set(names).count && Set(rows.map(\.id)).count == rows.count, "\(sure): \(rows.map(\.id))")
    }

    @Test(arguments: [false, true])
    func aWritingCommandUsedBeforeAndFoundByAWordIsListedOnce(exact: Bool) {
        var input = Self.input(Self.sure[0], inserts: exact ? Self.strong : [])
        input.usage.record("digest")
        let rows = OneAt.actions(input)
        #expect(rows.filter { $0.command?.name == "digest" }.map(\.id) == ["command:digest"], "the command itself: \(rows.map(\.id))")
    }

    static func days() throws -> InstalledPlugin {
        let plugins = FileManager.default.temporaryDirectory.appendingPathComponent("order-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: plugins) }
        let folder = plugins.appendingPathComponent("days", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let manifest = """
            {"name": "days", "version": "1.0.0", "type": "script", "script": "main.js",
             "summary": {"en": "Count the days from today to a date", "zh": "算日子：从今天到某一天还有几天"}}
            """
        try Data(manifest.utf8).write(to: folder.appendingPathComponent("plugin.json"))
        try Data("function run(input) { return input; }".utf8).write(to: folder.appendingPathComponent("main.js"))
        return try #require(PluginStore.load(from: plugins).plugins.first)
    }

    private func host(_ trigger: String = "@", app: String = Suite.editor, custom: [CustomCommand] = [], plugins: [InstalledPlugin],
                      apps: [SearchResult] = [], english: Bool = true) -> FakeHost {
        var config = Config.default
        config.commandTrigger = trigger
        config.setOrder([Language.chinese, .english])
        config.appProfiles = [Self.bankApp: AppProfile(noAI: true)]
        config.customCommands = custom
        let (fixed, engine) = (config, FakeEngine())
        engine.dictionary["jintian"] = ["今天"]
        var services = SessionServices(loadSettings: { fixed })
        services.levelOne = { .engine(engine) }
        services.secureInputActive = { false }
        services.plugins = { _ in plugins }
        services.instantResults = { query, _ in apps.filter { $0.name.lowercased().hasPrefix(query.lowercased()) } }
        let composer = Composer()
        if english { composer.setInputMode(.english) }
        let host = FakeHost(services: services, composer: composer)
        host.app = app
        host.focus()
        return host
    }

    private static func thisDay() -> String {
        let format = DateFormatter()
        format.locale = Locale(identifier: "en_US_POSIX")
        format.dateFormat = "yyyy-MM-dd"
        return format.string(from: Date())
    }

    private func expectTheDateThenThePlugin(_ host: FakeHost, after first: [String] = []) {
        let rows = host.composer.oneAtRows
        #expect(Array(rows.map(\.id).prefix(first.count)) == first, "\(rows.map(\.id))")
        let dates = rows.dropFirst(first.count).prefix(4)
        #expect(dates.count == 4 && dates.allSatisfy(Self.isDate), "\(rows.map(\.id))")
        #expect(rows.dropFirst(first.count + 4).first?.id == "command:days", "\(rows.map(\.id))")
    }

    @Test(arguments: ["@", "~"], ["today", "jintian"])
    func returnPutsInTodaysDateThoughAPluginTellsOfTheDaysFromToday(trigger: String, typed: String) async throws {
        let days = try Self.days()
        await withInterfaceLanguage("en") {
            let h = host(trigger, plugins: [days], english: typed == "today")
            h.type(trigger + typed)
            expectTheDateThenThePlugin(h)
            #expect(h.panel?.highlighted == 0)
            if typed == "jintian" {
                h.press(FakeHost.space)
                #expect(h.composer.draft == trigger + "今天", "\(h.composer.draft)")
                expectTheDateThenThePlugin(h)
                #expect(h.panel?.highlighted == 0)
            }
            h.press(FakeHost.enter)
            #expect(h.document == Self.thisDay(), "\(h.document)")
        }
    }

    @Test func returnPutsInTheAmountThoughTheCurrencyPluginThatShipsHasAHundredInItsText() async throws {
        let shipped = PluginStore.load(from: Tool079.root.appendingPathComponent("Plugins"), appVersion: "0.7.9").plugins
        let xe = try #require(shipped.first { $0.name == "xe" })
        #expect(xe.manifest.summary?.en.contains(" 100 ") == true)
        await withInterfaceLanguage("en") {
            let h = host(plugins: shipped)
            h.type("@100")
            let rows = h.composer.oneAtRows.map(\.id)
            #expect(Array(rows.prefix(3)) == ["insert:壹佰元整", "insert:100.00", "command:xe"], "\(rows)")
            h.press(FakeHost.enter)
            #expect(h.document == "壹佰元整", "\(h.document)")
        }
    }

    @Test func theDateTakesTheFirstPlaceWithItsLastLetterAndThePluginIsStillPicked() async throws {
        let days = try Self.days()
        await withInterfaceLanguage("en") {
            let h = host(plugins: [days])
            h.type("@toda")
            #expect(h.composer.oneAtRows.first?.id == "command:days", "\(h.composer.oneAtRows.map(\.id))")
            h.type("y")
            expectTheDateThenThePlugin(h)
            for _ in 0..<4 { h.press(FakeHost.down) }
            h.press(FakeHost.enter)
            #expect(h.composer.draftCommand?.name == "days" && h.document.isEmpty, "\(h.composer.draft)")
        }
    }

    @Test func aCommandOfThatNameIsStillFirst() async throws {
        let days = try Self.days()
        await withInterfaceLanguage("en") {
            let named = CustomCommand(name: "today", type: .snippet, summary: "My day, today", text: "My day: ")
            let h = host(custom: [named], plugins: [days])
            h.type("@today")
            expectTheDateThenThePlugin(h, after: ["command:today"])
            h.press(FakeHost.enter)
            #expect(h.document == "My day: ", "\(h.document)")
        }
    }

    @Test func anAppOfThatNameKeepsItsPlaceBeforeTheDate() async throws {
        let days = try Self.days()
        await withInterfaceLanguage("en") {
            let h = host(plugins: [days], apps: [SearchResult(name: "Today", path: "/Applications/Today.app")])
            h.type("@today")
            expectTheDateThenThePlugin(h, after: ["open:/Applications/Today.app"])
        }
    }

    @Test func withoutAnExactRowThePluginStaysBeforeTheApp() async throws {
        let days = try Self.days()
        await withInterfaceLanguage("en") {
            let h = host(plugins: [days], apps: [SearchResult(name: "Counter", path: "/Applications/Counter.app")])
            h.type("@count")
            let rows = h.composer.oneAtRows.map(\.id)
            #expect(Array(rows.prefix(2)) == ["command:days", "open:/Applications/Counter.app"], "\(rows)")
            h.press(FakeHost.enter)
            #expect(h.composer.draftCommand?.name == "days", "\(h.composer.draft)")
        }
    }

    @Test(arguments: ["today", "count"])
    func inAnAppWithNoAIAWritingCommandIsNotFoundByAWord(_ text: String) async throws {
        let days = try Self.days()
        await withInterfaceLanguage("en") {
            let digest = CustomCommand(name: "digest", type: .prompt, summary: "Count what I did today", prompt: "Sum it up.")
            for (app, found) in [(Self.editor, ["days", "digest"]), (Self.bankApp, ["days"])] {
                let h = host(app: app, custom: [digest], plugins: [days])
                h.type("@" + text)
                let names = Self.commandNames(h.composer.oneAtRows)
                #expect(names.filter { ["days", "digest"].contains($0) } == found, "\(app): \(h.composer.oneAtRows.map(\.id))")
            }
        }
    }
}
