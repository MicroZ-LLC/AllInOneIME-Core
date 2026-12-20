import Foundation
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

@Suite(.serialized, SuggestionsOneAtATime())
struct SuggestionsPerformanceTests {
    func inEnglish(_ body: () throws -> Void) async rethrows { try await withInterfaceLanguage("en", body) }

    #if DEBUG
    static let bound: Duration = .milliseconds(12)
    #else
    static let bound: Duration = .milliseconds(3)
    #endif

    static let items = (1...CompletionList.maxItems).map { number in
        CompletionItem(match: "#\(number)", title: "#\(number) Issue number \(number)", subtitle: "octo-org/octo-repo · open",
                       arg: "#\(number)", variables: ["url": "https://github.com/octo-org/octo-repo/issues/\(number)"])
    }

    func timed(_ keys: [KeyEvent], in field: SuggestionsField) -> [Duration] {
        let clock = ContinuousClock()
        return keys.map { key in
            var handled = false
            let duration = clock.measure { handled = field.press(key) }
            if !handled, key == SuggestionKeys.backspace, !field.host.document.isEmpty { field.host.document.removeLast() }
            return duration
        }
    }

    static func median(_ durations: [Duration]) -> Duration { durations.sorted()[durations.count / 2] }

    @Test func keysStayQuickWithTheLargestList() async throws {
        try await inEnglish {
            let world = SuggestionsWorld()
            try world.github(items: Self.items, manifest: SuggestionsPlugins.githubManifest(query: false))
            world.picks = [SuggestionPick(plugin: "github", source: "issues", match: "#19998"),
                           SuggestionPick(plugin: "github", source: "issues", match: "#1500")]
            let field = world.field()
            field.type("#1")
            #expect(field.settle { field.rows.count == 5 }, "\(field.rows.map(\.text))")
            #expect(field.issuesShown == ["#1500", "#19998", "#1", "#10", "#11"], "picked first: \(field.issuesShown)")
            #expect(field.footer.hasSuffix("1–5 / 100"), "100 rows made, 5 shown: \(field.footer)")
            let moves = timed(Array(repeating: SuggestionKeys.down, count: 120), in: field)
            #expect(field.footer.hasSuffix("17–21 / 100") && field.host.panel?.highlighted == 4, "the 21st chosen: \(field.footer)")

            var keys: [KeyEvent] = []
            for digit in "0123456789" { keys += [SuggestionKeys.key(digit), SuggestionKeys.backspace] }
            let many = timed(keys, in: field)
            field.type("9999")
            let none = timed(Array(repeating: [SuggestionKeys.key("9"), SuggestionKeys.backspace], count: 5).flatMap { $0 }, in: field)
                .enumerated().filter { $0.offset.isMultiple(of: 2) }.map(\.element)
            #expect(field.document == "#19999" && field.issuesShown == ["#19999"], "\(field.document): \(field.issuesShown)")
            func shown(_ durations: [Duration]) -> [String] { durations.map { $0.formatted(.units(allowed: [.milliseconds], fractionalPart: .show(length: 1))) } }
            #expect(Self.median(many) < Self.bound, "many matching: \(shown(many))")
            #expect(Self.median(moves) < Self.bound, "↓: \(shown(moves))")
            #expect(Self.median(none) < Self.bound, "none matching: \(shown(none))")
        }
    }

    @Test func aTemplateThatNeverFitsCostsAKeyLittle() async throws {
        try await inEnglish {
            let world = SuggestionsWorld()
            try world.github(items: Self.items, manifest: SuggestionsPlugins.githubManifest(
                query: false, insert: #"{ "default": "{link}", "chat": "{link}", "terminal": "{match}" }"#))
            let field = world.field()
            field.type("#1")
            #expect(field.settle { world.lastStatus?.items == CompletionList.maxItems }, "loaded: \(String(describing: world.lastStatus))")
            var keys: [KeyEvent] = []
            for digit in "0123456789" { keys += [SuggestionKeys.key(digit), SuggestionKeys.backspace] }
            let durations = timed(keys, in: field)
            #expect(field.rows.isEmpty, "\(field.rows.map(\.text))")
            let shown = durations.map { $0.formatted(.units(allowed: [.milliseconds], fractionalPart: .show(length: 1))) }
            #expect(Self.median(durations) < Self.bound, "\(shown)")
        }
    }

    @Test func theRowsAreTheFirstFiveMatching() async throws {
        try await inEnglish {
            let world = SuggestionsWorld()
            try world.github(items: Self.items, manifest: SuggestionsPlugins.githubManifest(query: false))
            world.picks = [SuggestionPick(plugin: "github", source: "issues", match: "#1977")]
            let field = world.field()
            field.type("#19")
            #expect(field.settle { field.issuesShown == ["#1977", "#19", "#190", "#191", "#192"] }, "\(field.issuesShown)")
            field.type("7")
            #expect(field.settle { field.issuesShown == ["#1977", "#197", "#1970", "#1971", "#1972"] }, "\(field.issuesShown)")
        }
    }
}
