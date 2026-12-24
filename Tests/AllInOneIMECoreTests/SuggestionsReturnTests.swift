import Foundation
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

@Suite(.serialized, SuggestionsOneAtATime())
struct SuggestionsReturnTests {
    func inEnglish(_ body: () throws -> Void) async rethrows { try await withInterfaceLanguage("en", body) }

    static func coding() throws -> SuggestionsWorld {
        let world = SuggestionsWorld()
        world.addCode("python", packs: [try SuggestionsCodingPacksTests.shipped("python")])
        return world
    }

    static let enter = Platform.current.terms.enter
    static let notes = "com.apple.Notes"
    static let terminal = "com.apple.Terminal"

    static func moves(_ field: SuggestionsField, since start: Int) -> [Int] {
        field.host.outputs.dropFirst(start).compactMap { output -> Int? in
            if case let .moveCaret(back, _) = output { return back } else { return nil }
        }
    }

    @Test func returnPicksACodingRowAtOnceInOrdinaryApps() async throws {
        try await inEnglish {
            let world = try Self.coding()
            let field = world.codeField(app: Self.notes)
            field.type("ret")
            #expect(field.settle { field.rows.first?.text == "return" }, "\(field.rows.map(\.text))")
            #expect(field.press(SuggestionKeys.enter), "Return picks the keyword")
            #expect(field.document == "return", "\(field.document.debugDescription)")
            #expect(field.rows.isEmpty, "\(field.rows.map(\.text))")

            let snippet = world.codeField(app: Self.notes)
            snippet.type("pr")
            #expect(snippet.settle { snippet.rows.first?.text == "print" }, "\(snippet.rows.map(\.text))")
            let before = snippet.host.outputs.count
            #expect(snippet.press(SuggestionKeys.enter), "Return picks the snippet")
            #expect(snippet.document == "print()", "\(snippet.document.debugDescription)")
            #expect(Self.moves(snippet, since: before) == [1], "the caret at its $0: \(Self.moves(snippet, since: before))")

            let words = SuggestionsWorld()
            words.addCode("example", packs: [CodingLanguagePack(language: "example", title: "Example", version: "1.0.0", keywords: [],
                                                                snippets: [])])
            let word = words.codeField(app: Self.notes)
            word.host.document = "compute_total = 1\n"
            word.type("co")
            #expect(word.settle { word.rows.first?.text == "compute_total" }, "\(word.rows.map(\.text))")
            #expect(word.press(SuggestionKeys.enter), "Return picks the field's word")
            #expect(word.document == "compute_total = 1\ncompute_total", "\(word.document.debugDescription)")
        }
    }

    @Test func returnPicksTheFirstCodingRowInCodeEditors() async throws {
        try await inEnglish {
            let world = try Self.coding()
            let field = world.codeField(app: SuggestionsApps.vsCode)
            field.type("ret")
            #expect(field.settle { field.rows.first?.text == "return" }, "\(field.rows.map(\.text))")
            #expect(field.press(SuggestionKeys.enter), "Return picks the first row")
            #expect(field.document == "return", "\(field.document.debugDescription)")

            let typed = world.codeField(app: SuggestionsApps.vsCode)
            typed.type("def")
            #expect(typed.settle { typed.rows.first?.text == "def" }, "\(typed.rows.map(\.text))")
            #expect(!typed.press(SuggestionKeys.enter), "nothing to add: the editor's Return")
            #expect(typed.document == "def", "\(typed.document.debugDescription)")
        }
    }

    @Test(arguments: [(SuggestionsApps.slack, false), (SuggestionsApps.chrome, false), ("com.apple.Terminal", true)])
    func returnPicksCodingRowsInChatAppsAndTerminalsToo(_ app: String, _ terminal: Bool) async throws {
        try await inEnglish {
            let world = try Self.coding()
            let field = world.codeField(app: app, terminal: terminal)
            field.type("ret")
            #expect(field.settle { field.rows.first?.text == "return" }, "\(app): \(field.rows.map(\.text))")
            #expect(field.press(SuggestionKeys.enter), "\(app): Return picks the first row")
            #expect(field.document == "return", "\(app): \(field.document.debugDescription)")
        }
    }

    @Test func aPluginsRowsAreTakenByReturnAtOnce() async throws {
        try await inEnglish {
            let world = SuggestionsWorld()
            try world.github()
            world.addCode("python", packs: [try SuggestionsCodingPacksTests.shipped("python")])
            for field in [world.codeField(app: Self.notes), world.field(app: SuggestionsApps.slack)] {
                field.type("#7")
                #expect(field.waitForIssues(["#7001", "#7002", "#7090", "#7100", "#789"]), "\(field.issuesShown)")
                #expect(field.press(SuggestionKeys.enter), "Return takes the first row")
                #expect(field.document.hasPrefix("#7001"), "\(field.document)")
            }
        }
    }

    @Test func theFooterIsTheSameEverywhere() async throws {
        try await inEnglish {
            let footer = "Tab or \(Self.enter) insert · ↑↓ choose · → or Esc close"
            let world = try Self.coding()
            for (app, terminal) in [(Self.notes, false), (SuggestionsApps.slack, false), (SuggestionsApps.vsCode, false), (Self.terminal, true)] {
                let coding = world.codeField(app: app, terminal: terminal)
                coding.type("ret")
                #expect(coding.settle { !coding.rows.isEmpty })
                #expect(coding.host.panel?.footer == footer, "\(app): \(coding.footer)")
            }

            let plugins = SuggestionsWorld()
            try plugins.github()
            for (app, terminal) in [(Self.notes, false), (SuggestionsApps.chrome, false), (Self.terminal, true)] {
                let plugin = plugins.field(app: app, terminal: terminal)
                plugin.type("#7")
                #expect(plugin.waitForIssues(["#7001", "#7002", "#7090", "#7100", "#789"]), "\(app): \(plugin.issuesShown)")
                #expect(plugin.host.panel?.footer == footer, "\(app): \(plugin.footer)")
                #expect(plugin.press(SuggestionKeys.down))
                #expect(plugin.host.panel?.footer == footer, "\(app), moved: \(plugin.footer)")
            }
        }
    }

    @Test func theFirstRowIsChosenFromTheStartEverywhere() async throws {
        try await inEnglish {
            let all = ["#7001", "#7002", "#7090", "#7100", "#789"]
            let plugins = SuggestionsWorld()
            try plugins.github()
            for (app, terminal) in [(Self.notes, false), (SuggestionsApps.slack, false), (SuggestionsApps.vsCode, false), (Self.terminal, true)] {
                let plugin = plugins.field(app: app, terminal: terminal)
                plugin.type("#7")
                #expect(plugin.waitForIssues(all), "\(app): \(plugin.issuesShown)")
                #expect(plugin.host.panel?.highlighted == 0, "\(app): the first row chosen")
                #expect(plugin.press(SuggestionKeys.down))
                #expect(plugin.host.panel?.highlighted == 1, "\(app): ↓ moves at once")
                #expect(plugin.press(SuggestionKeys.up) && plugin.press(SuggestionKeys.up))
                #expect(plugin.host.panel?.highlighted == all.count - 1, "\(app): ↑ from the first goes round to the last")
            }

            let world = try Self.coding()
            for (app, terminal) in [(Self.notes, false), (SuggestionsApps.vsCode, false), (SuggestionsApps.slack, false), (Self.terminal, true)] {
                let coding = world.codeField(app: app, terminal: terminal)
                coding.type("ret")
                #expect(coding.settle { !coding.rows.isEmpty })
                #expect(coding.host.panel?.highlighted == 0, "\(app): a coding row, chosen")
            }
        }
    }
}
