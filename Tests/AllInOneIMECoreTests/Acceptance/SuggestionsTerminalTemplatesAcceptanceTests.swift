import Foundation
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

@Suite(.serialized, SuggestionsOneAtATime())
struct SuggestionsTerminalTemplatesAcceptanceTests {
    func inEnglish(_ body: () throws -> Void) async rethrows { try await withInterfaceLanguage("en", body) }

    static let url = "https://github.com/octo-org/octo-repo/issues/7781"

    static let issue = CompletionItem(match: "#7781", title: "One", arg: "#7781-one", variables: ["title": "One", "url": url])

    static let places: [(app: String, terminal: Bool)] = [("com.apple.Terminal", true), (SuggestionsApps.vsCode, false)]

    func put(insert: String, app: String, terminal: Bool, choose: (SuggestionsWorld) -> Void = { _ in }) throws -> String {
        let world = SuggestionsWorld()
        choose(world)
        try world.github(items: [Self.issue], manifest: SuggestionsPlugins.githubManifest(query: false, insert: insert))
        let field = world.field(app: app, terminal: terminal)
        field.type("#7")
        #expect(field.waitForIssues(["#7781"]), "\(app): \(field.issuesShown)")
        #expect(field.press(SuggestionKeys.tab), "\(app): Tab picks the row")
        return field.document
    }

    @Test func aPluginsTerminalTemplateGoesIn() async throws {
        try await inEnglish {
            let insert = #"{ "default": "{match}", "terminal": "{arg}" }"#
            for place in Self.places {
                let got = try put(insert: insert, app: place.app, terminal: place.terminal)
                #expect(got == "#7781-one", "\(place.app): \(got)")
            }
            let elsewhere = try put(insert: insert, app: SuggestionsApps.editor, terminal: false)
            #expect(elsewhere == "#7781", "elsewhere: the default: \(elsewhere)")
        }
    }

    @Test func theFirstTerminalTemplateTheItemHasGoesIn() async throws {
        try await inEnglish {
            let insert = #"{ "default": "{match}", "terminal": ["{arg} {branch}", "{arg} {url}"] }"#
            for place in Self.places {
                let got = try put(insert: insert, app: place.app, terminal: place.terminal)
                #expect(got == "#7781-one \(Self.url)", "\(place.app): \(got)")
            }
        }
    }

    @Test func withoutATerminalKeyTheMatchGoesIn() async throws {
        try await inEnglish {
            let insert = #"{ "default": "{arg} {url}" }"#
            for place in Self.places {
                let got = try put(insert: insert, app: place.app, terminal: place.terminal)
                #expect(got == "#7781", "\(place.app): \(got)")
            }
            let elsewhere = try put(insert: insert, app: SuggestionsApps.editor, terminal: false)
            #expect(elsewhere == "#7781-one \(Self.url)", "elsewhere: the default: \(elsewhere)")
        }
    }

    @Test func theUsersChoiceWins() async throws {
        try await inEnglish {
            let insert = #"{ "default": "{match}", "terminal": "{arg} {url}" }"#
            for place in Self.places {
                let titled = try put(insert: insert, app: place.app, terminal: place.terminal) { $0.switches.insert = .title }
                #expect(titled == "#7781-one One", "\(place.app), With title: \(titled)")
                let id = try put(insert: insert, app: place.app, terminal: place.terminal) { $0.switches.appInserts = [place.app: .id] }
                #expect(id == "#7781-one", "\(place.app), ID only for the app: \(id)")
            }
        }
    }

    @Test func aReplacingTerminalTemplateIsSkippedWhereTheFieldDoesNotTell() async throws {
        try await inEnglish {
            let insert = #"{ "default": "{match}", "terminal": ["[{title}]({url})", "{arg}"] }"#
            let terminal = try put(insert: insert, app: "com.apple.Terminal", terminal: true)
            #expect(terminal == "#7781-one", "a terminal: the next: \(terminal)")
            let editor = try put(insert: insert, app: SuggestionsApps.vsCode, terminal: false)
            #expect(editor == "[One](\(Self.url))", "a code editor that tells: the link: \(editor)")
        }
    }
}
