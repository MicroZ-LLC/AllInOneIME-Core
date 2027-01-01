@testable import AllInOneIMECore
@testable import AllInOneIMEWire
import AllInOneIMETestSupport
import Foundation
import Testing

private final class Tickets: CommandCompletionRuntime {
    let items: [CompletionItem]

    init(_ items: [CompletionItem]) { self.items = items }

    func list(_ command: CustomCommand) async throws -> Data { try JSONEncoder().encode(CompletionList(items: items)) }
    func query(_ text: String, _ command: CustomCommand) async throws -> Data { try await list(command) }
}

private final class Settings: @unchecked Sendable {
    var config = Config.default
    var packs: [CodingLanguagePack] = []
    var picks: [SuggestionPick] = []

    init() {
        config.uiLanguage = "en"
        config.setOrder([Language.english])
        config.autocomplete = false
        config.customCommands = [CustomCommand(name: "jira", type: .suggestions, summary: "Jira issues", argv: ["jira"], prefix: "JIRA-")]
    }
}

@Suite(.serialized)
struct SuggestionRowsWireTests {
    static let down = WireKey(vk: 0x28, scan: 0x50, extended: true)
    static let up = WireKey(vk: 0x26, scan: 0x48, extended: true)
    static let enter = WireKey(vk: 0x0D, scan: 0x1C, text: "\r")
    static let example = CodingLanguagePack(language: "example", title: "Example", version: "1.0.0", keywords: ["compute_total", "const"], snippets: [])

    static func ticket(_ number: Int, _ title: String) -> CompletionItem {
        CompletionItem(match: "JIRA-\(number)", title: title, variables: ["url": "https://jira.example.com/JIRA-\(number)", "title": title])
    }

    private func field(_ settings: Settings, _ wire: WireField = GoldenWriter.notepad, more: Int = 0) throws
        -> (app: WireAutocompleteApp, session: ComposerSession) {
        let app = try WireAutocompleteApp(offers: false, field: wire)
        let session = try #require(app.host.session)
        var suggestions = SuggestionsServices()
        let items = [Self.ticket(12, "Fix login"), Self.ticket(123, "Slow search"), Self.ticket(17, "Dark mode")]
        suggestions.commandRuntime = Tickets(items + (0..<more).map { Self.ticket(1000 + $0, "More \($0)") })
        suggestions.settings = { settings.config.suggestionsSettings() }
        suggestions.codingPacks = { settings.packs }
        suggestions.recordPick = { settings.picks.append($0) }
        let (clock, store) = (app.host.clock, app.host.store)
        var services = SessionServices.forTests(
            ScriptedCloud.converter(nil, settings.config), { settings.config }, store: store, clock: clock)
        services.suggestions = suggestions
        session.uses(services)
        try app.send(.blur(sid: 1))
        try app.focus()
        return (app, session)
    }

    private func shown(_ session: ComposerSession) -> [String] { session.input.shownPanel()?.rows.map(\.text) ?? [] }

    private func listed(_ app: WireAutocompleteApp, _ session: ComposerSession, _ count: Int = 3) async throws {
        try #require(try await app.settle { shown(session).count == count }, "\(shown(session))")
        #expect(app.panelShown)
    }

    private func outputs(_ app: WireAutocompleteApp, _ key: WireKey) throws -> [Output] {
        let context = app.context(limit: 256)
        return try outputs(app, .keyDown(KeyFrame(sid: 1, t: 90_000, key: key, ctx: context)))
    }

    private func outputs(_ app: WireAutocompleteApp, _ message: ClientMessage) throws -> [Output] {
        try app.send(message).flatMap { message -> [Output] in
            if case let .result(_, _, outputs) = message { outputs } else { [] }
        }
    }

    @Test func aPrefixListsTheUsersOwnProgramsRows() async throws {
        let (app, session) = try field(Settings())
        try app.type("See JIRA-1")
        try await listed(app, session)
        #expect(shown(session) == ["JIRA-12", "JIRA-123", "JIRA-17"] && app.commits.isEmpty)
        #expect(app.before == "See JIRA-1", "the letters go into the field")
        try app.type("2")
        #expect(shown(session) == ["JIRA-12", "JIRA-123"])
    }

    @Test(arguments: [true, false])
    func rowsStayWhereALetterIsSlowToArriveAndGoWhereTheCaretLeft(_ arrives: Bool) async throws {
        let (app, session) = try field(Settings())
        try app.type("See JIRA-1")
        try await listed(app, session)
        app.readsBeforeAKeyArrives = arrives ? 2 : 0
        try app.type("2")
        if !arrives { (app.before, app.after) = ("Se", "e JIRA-12") }
        try app.send(.caret(sid: 1, rect: [10, 10, 11, 30], hwnd: nil, exact: true))
        try app.handlePushes()
        app.pass(0.5)
        #expect(shown(session) == (arrives ? ["JIRA-12", "JIRA-123"] : []) && app.panelShown == arrives)
    }

    @Test func tabPutsInTheRestOfTheFirstRow() async throws {
        let settings = Settings(), (app, session) = try field(settings)
        try app.type("JIRA-1")
        try await listed(app, session)
        #expect(try app.press(WireAutocompleteApp.tab))
        #expect(app.before == "JIRA-12" && settings.picks.count == 1)
    }

    @Test func theArrowsPickAndEscapeGivesTheKeysBack() async throws {
        let (app, session) = try field(Settings())
        try app.type("JIRA-1")
        try await listed(app, session)
        #expect(try app.press(Self.down) && app.press(Self.down))
        #expect(session.input.shownPanel()?.highlighted == 2)
        #expect(try app.press(Self.up) && session.input.shownPanel()?.highlighted == 1)
        #expect(try app.press(Self.enter) && app.before == "JIRA-123")
        try app.type(" JIRA-1")
        try await listed(app, session)
        #expect(try app.press(WireAutocompleteApp.escape) && !app.panelShown && shown(session).isEmpty)
        #expect(try !app.press(Self.down))
    }

    @Test func aTemplateTakesTheTokensPlace() async throws {
        let settings = Settings()
        settings.config.customCommands[0].insert = .object(["default": .string("{title}")])
        let (app, session) = try field(settings)
        try app.type("JIRA-1")
        try await listed(app, session)
        let put = try outputs(app, WireAutocompleteApp.tab)
        #expect(put.contains { if case let .commit(text, 6, 0, false) = $0 { text == "Fix login" } else { false } }, "\(put)")
    }

    @Test func aClickPicksAndTheWheelMoves() async throws {
        let (app, session) = try field(Settings())
        try app.type("JIRA-1")
        try await listed(app, session)
        session.told(.scroll(1))
        try app.handlePushes()
        #expect(session.input.shownPanel()?.highlighted == 1)
        session.choose(row: 2)
        try app.handlePushes()
        #expect(app.before == "JIRA-17" && !app.panelShown)
    }

    @Test func leavingTheFieldOrTheSwitchEndsThem() async throws {
        let settings = Settings(), (app, session) = try field(settings)
        try app.type("JIRA-1")
        try await listed(app, session)
        let left = try outputs(app, .blur(sid: 1))
        #expect(shown(session).isEmpty && left.contains { if case .panel(false) = $0 { true } else { false } }, "\(left)")
        try app.focus()
        settings.config.suggestions = false
        try app.type(" JIRA-1")
        _ = try await app.settle(0.3) { false }
        #expect(shown(session).isEmpty && session.input.shownPanel() == nil)
    }

    @Test func noneInAPasswordOrWithoutTheRows() async throws {
        var secure = GoldenWriter.notepad
        secure.secure = true
        let (app, session) = try field(Settings(), secure)
        try app.type("JIRA-1")
        _ = try await app.settle(0.3) { false }
        #expect(shown(session).isEmpty && !app.panelShown)
    }

    @Test func codeHoldsTheWordAndOffersTheLanguagesOwn() async throws {
        let settings = Settings()
        (settings.packs, settings.config.codingLanguage) = ([Self.example], "example")
        let (app, session) = try field(settings)
        session.composer.engine = FakeEngine()
        session.composer.hasCode = true
        session.composer.setInput(.code)
        #expect(session.composer.coding)
        try app.type("co")
        try await listed(app, session, 2)
        #expect(session.composer.codeWord == "co" && app.before.isEmpty)
        #expect(shown(session) == ["compute_total", "const"], "\(shown(session))")
        #expect(try app.press(Self.down) && app.press(Self.enter))
        #expect(app.before == "const" && session.composer.codeWord == nil && !app.panelShown, "\(app.before)")
        try app.type(" ab")
        #expect(app.panelShown && session.input.panelUp()?.input != nil && app.before == "const ")
        try app.type(" ")
        _ = try await app.settle(0.5) { !app.panelShown }
        #expect(app.before == "const ab " && !app.panelShown, "\(app.before)")
    }

    @Test func aWordInCodeHalfTypedGoesInWhenTheFieldIsLeft() async throws {
        let settings = Settings()
        (settings.packs, settings.config.codingLanguage) = ([Self.example], "example")
        let (app, session) = try field(settings)
        session.composer.engine = FakeEngine()
        session.composer.hasCode = true
        session.composer.setInput(.code)
        try app.type("ab")
        try app.send(.blur(sid: 1))
        #expect(session.input.shownPanel() == nil)
    }
}
