import Foundation
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

@Suite(.serialized, SuggestionsOneAtATime())
struct SuggestionsTokenAcceptanceTests {
    func inEnglish(_ body: () throws -> Void) async rethrows { try await withInterfaceLanguage("en", body) }

    @Test func aPrefixAndDigitsTypedInEnglishModeShowTheSourcesRows() async throws {
        try await inEnglish {
            let world = SuggestionsWorld()
            try world.github()
            let field = world.field()
            field.type("#7")
            #expect(field.waitForIssues(["#7001", "#7002", "#7090", "#7100", "#789"]), "\(field.issuesShown)")
            #expect(field.document == "#7", "the keys went to the app (\(field.document))")
            #expect(field.footer.contains("GitHub issues"), "the footer names the source (\(field.footer))")
            field.type("0")
            #expect(field.waitForIssues(["#7001", "#7002", "#7090"]), "#70: \(field.issuesShown)")
            field.type("0")
            #expect(field.waitForIssues(["#7001", "#7002"]), "#700: \(field.issuesShown)")
            field.type("9")
            #expect(field.waitForIssues([]), "#7009 matches nothing: \(field.issuesShown)")
            #expect(field.document == "#7009")
        }
    }

    @Test func aPrefixTypedWhilePinyinIsComposedStartsAToken() async throws {
        try await inEnglish {
            let world = SuggestionsWorld(input: .chinese)
            try world.github()
            let field = world.field()
            field.type("nihao")
            #expect(field.host.composes("nihao"), "pinyin is composed, in the panel (\(field.host.composing))")
            field.type("#")
            #expect(field.document == "你好#" && field.host.marked.isEmpty, "the composition ended (\(field.document))")
            field.type("7")
            #expect(field.waitForIssues(["#7001", "#7002", "#7090", "#7100", "#789"]), "\(field.issuesShown)")
            #expect(!field.host.composer.isComposing && field.host.marked.isEmpty)
            field.type("0")
            #expect(field.waitForIssues(["#7001", "#7002", "#7090"]), "#70: \(field.issuesShown)")
            #expect(field.document == "你好#70")
        }
    }

    @Test func aPrefixTypedInPinyinModeWithNothingComposedStartsAToken() async throws {
        try await inEnglish {
            let world = SuggestionsWorld(input: .chinese)
            try world.github()
            let field = world.field()
            field.type("#7")
            #expect(field.waitForIssues(["#7001", "#7002", "#7090", "#7100", "#789"]), "\(field.issuesShown)")
        }
    }

    @Test func aFullWidthHashCountsAsTheHash() async throws {
        try await inEnglish {
            let world = SuggestionsWorld(input: .chinese)
            try world.github()
            let pinyin = world.field(engine: PunctuatingEngine(fullWidth: true))
            pinyin.type("nihao")
            pinyin.type("#")
            #expect(pinyin.document == "你好＃", "\(pinyin.document)")
            pinyin.type("7")
            #expect(pinyin.waitForIssues(["#7001", "#7002", "#7090", "#7100", "#789"]), "\(pinyin.issuesShown)")
            pinyin.type("0")
            #expect(pinyin.waitForIssues(["#7001", "#7002", "#7090"]))
            #expect(pinyin.press(SuggestionKeys.tab), "Tab takes the first row")
            #expect(pinyin.document == "你好＃7001", "only what wasn't typed goes in (\(pinyin.document))")

            world.config.defaultInput = .english
            let english = world.field()
            english.type("＃7")
            #expect(english.waitForIssues(["#7001", "#7002", "#7090", "#7100", "#789"]), "\(english.issuesShown)")
        }
    }

    @Test func textTheInputMethodDidntSeeIsNoToken() async throws {
        try await inEnglish {
            let world = SuggestionsWorld()
            try world.github()
            let warm = world.field()
            warm.type("#7")
            #expect(warm.waitForIssues(["#7001", "#7002", "#7090", "#7100", "#789"]), "the list is there")

            let host = FakeHost(services: world.services(engine: PunctuatingEngine()))
            host.document = "see #7"
            host.focus()
            let field = SuggestionsField(host: host, world: world)
            field.type("0")
            field.idle()
            #expect(field.issuesShown.isEmpty, "\(field.issuesShown)")
        }
    }

    enum Boundary: String, CaseIterable, Sendable {
        case space, comma, semicolon, slash, returnKey, click, anotherField, paste, left, right, home, end
    }

    @Test(arguments: Boundary.allCases)
    func aBoundaryEndsTheToken(_ boundary: Boundary) async throws {
        try await inEnglish {
            let world = SuggestionsWorld()
            try world.github()
            let field = world.field()
            field.type("#7")
            #expect(field.waitForIssues(["#7001", "#7002", "#7090", "#7100", "#789"]), "\(field.issuesShown)")
            switch boundary {
            case .space: field.type(" ")
            case .comma: field.type(",")
            case .semicolon: field.type(";")
            case .slash: field.type("/")
            case .returnKey: field.press(SuggestionKeys.enter)
            case .click:
                world.pointerUsed = true
                field.host.send(.commit)
            case .anotherField:
                field.host.send(.blur)
                field.host.focus()
            case .paste: field.press(SuggestionKeys.commandV)
            case .left: field.press(SuggestionKeys.left)
            case .right:
                #expect(field.press(SuggestionKeys.right), "→ hides the rows")
                #expect(!field.press(SuggestionKeys.right), "the next → moves the caret")
            case .home: field.press(SuggestionKeys.home)
            case .end: field.press(SuggestionKeys.end)
            }
            if boundary != .click { #expect(field.issuesShown.isEmpty, "\(boundary): the rows go (\(field.issuesShown))") }
            field.type("0")
            field.idle()
            #expect(field.issuesShown.isEmpty, "\(boundary): \"0\" is a token of its own (\(field.issuesShown))")
        }
    }

    @Test func aNewTokenStartsAfterABoundary() async throws {
        try await inEnglish {
            let world = SuggestionsWorld()
            try world.github()
            let field = world.field()
            field.type("#7")
            #expect(field.waitForIssues(["#7001", "#7002", "#7090", "#7100", "#789"]))
            field.type(" #8")
            #expect(field.waitForIssues(["#8001"]), "\(field.issuesShown)")
        }
    }

    @Test func atFirstIsTheCommandListsNeverAToken() async throws {
        try await inEnglish {
            let world = SuggestionsWorld()
            try world.github()
            let field = world.field()
            field.press(SuggestionKeys.key("@"))
            #expect(field.host.composer.draft == "@", "the command list opened (\(field.host.composer.draft))")
            #expect(Command.builtins.map(\.name).contains(field.rows.first?.text ?? ""), "its rows are commands (\(field.rows.map(\.text)))")
            field.type("#7")
            field.idle()
            #expect(field.issuesShown.isEmpty, "\(field.issuesShown)")
            field.press(SuggestionKeys.escape)
            field.type(" #7")
            #expect(field.waitForIssues(["#7001", "#7002", "#7090", "#7100", "#789"]), "the same after a space: \(field.issuesShown)")
        }
    }

    @Test func minCharsCountsTheCharactersAfterThePrefix() async throws {
        try await inEnglish {
            let world = SuggestionsWorld()
            try world.github(manifest: SuggestionsPlugins.githubManifest(minChars: 2))
            let field = world.field()
            field.type("#")
            field.idle()
            #expect(field.issuesShown.isEmpty)
            field.type("7")
            field.idle()
            #expect(field.issuesShown.isEmpty, "one character after the prefix: none yet (\(field.issuesShown))")
            field.type("0")
            #expect(field.waitForIssues(["#7001", "#7002", "#7090"]), "\(field.issuesShown)")
        }
    }

    @Test func aTokenThatDoesntStartWithThePrefixIsntTheSources() async throws {
        try await inEnglish {
            let world = SuggestionsWorld()
            try world.github()
            let field = world.field()
            field.type("fix#7")
            field.idle()
            #expect(field.issuesShown.isEmpty, "\(field.issuesShown)")
            field.type(" 7")
            field.idle()
            #expect(field.issuesShown.isEmpty, "\(field.issuesShown)")
            field.type(" #7")
            #expect(field.waitForIssues(["#7001", "#7002", "#7090", "#7100", "#789"]), "with the prefix: \(field.issuesShown)")
        }
    }

    @Test func aSourceWithoutPrefixShowsOnlyAWholeMatch() async throws {
        try await inEnglish {
            let world = SuggestionsWorld()
            try world.aws()
            let field = world.field()
            let accounts = SuggestionsItems.accounts.map(\.match)
            field.type("12345678901")
            field.idle()
            #expect(field.shown(accounts).filter { $0 != "?" }.isEmpty, "a partial id: \(field.rows.map(\.text))")
            field.type("2")
            #expect(field.settle { field.shown(accounts) == ["123456789012"] }, "\(field.rows.map(\.text))")
            #expect(field.rows.contains { $0.text.contains("prod") || $0.comment.contains("prod") }, "its title")
            field.type("0")
            field.idle()
            #expect(field.shown(accounts).filter { $0 != "?" }.isEmpty, "13 digits match nothing")
        }
    }

    @Test func thePartAfterThePrefixIsComparedWithoutCase() async throws {
        try await inEnglish {
            let world = SuggestionsWorld()
            try world.github(items: [CompletionItem(match: "#Docs-42", title: "Docs"), CompletionItem(match: "#dev-7", title: "Dev")])
            let field = world.field()
            field.type("#docs")
            #expect(field.settle { field.shown(["#Docs-42", "#dev-7"]) == ["#Docs-42"] }, "\(field.rows.map(\.text))")
        }
    }

    static let tickets = [CompletionItem(match: "PROJ-1201", title: "Login page"), CompletionItem(match: "PROJ-1234", title: "Export"),
                          CompletionItem(match: "PROJ-77", title: "Docs")]

    @Test func thePrefixIsComparedWithoutCaseToo() async throws {
        try await inEnglish {
            let world = SuggestionsWorld()
            let plugin = try #require(try SuggestionsPlugins.install(SuggestionsPlugins.trackerManifest, in: world.folder))
            world.plugins = [plugin]
            world.runtime.list("tickets", items: Self.tickets)
            world.enable(plugin, "tickets")
            let matches = Self.tickets.map(\.match)
            let field = world.field()
            field.type("proj-12")
            #expect(field.settle { field.shown(matches) == ["PROJ-1201", "PROJ-1234"] }, "\(field.rows.map(\.text))")
            field.type(" Proj-7")
            #expect(field.settle { field.shown(matches) == ["PROJ-77"] }, "\(field.rows.map(\.text))")
            field.type(" PROJ-12")
            #expect(field.settle { field.shown(matches) == ["PROJ-1201", "PROJ-1234"] }, "as declared: \(field.rows.map(\.text))")
        }
    }

    @Test func aSourceWithoutPrefixIsOnlyForTokensOfDigits() async throws {
        try await inEnglish {
            let world = SuggestionsWorld()
            try world.aws()
            world.runtime.list("accounts", items: SuggestionsItems.accounts + [CompletionItem(match: "dev456789012", title: "lettered"),
                                                                               CompletionItem(match: "4444-5555-6666", title: "dashed")])
            let candidates = ["dev456789012", "4444-5555-6666", "123456789012"]
            let field = world.field()
            field.type("dev456789012")
            field.idle()
            #expect(field.shown(candidates).filter { $0 != "?" }.isEmpty, "letters: \(field.rows.map(\.text))")
            field.type(" 4444-5555-6666")
            field.idle()
            #expect(field.shown(candidates).filter { $0 != "?" }.isEmpty, "a dash: \(field.rows.map(\.text))")
            field.type(" 123456789012")
            #expect(field.settle { field.shown(candidates) == ["123456789012"] }, "digits: \(field.rows.map(\.text))")
        }
    }
}
