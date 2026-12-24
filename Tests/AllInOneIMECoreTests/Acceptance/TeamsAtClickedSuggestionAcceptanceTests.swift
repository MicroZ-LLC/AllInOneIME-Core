import Foundation
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

@Suite(.serialized, SuggestionsOneAtATime())
struct TeamsAtClickedSuggestionAcceptanceTests {
    typealias Shows = TeamsAt.Shows

    @Test(arguments: Shows.allCases)
    func aClickedSuggestionRowBackspacedOutTheListOpens(shows: Shows) async throws {
        try await withInterfaceLanguage("en") {
            for (count, opens) in [(5, true), (1, false)] {
                let world = SuggestionsWorld()
                try world.github()
                let field = world.field()
                if shows != .truthful {
                    let app = field.host.app
                    field.host.session.services.staleAfterBackspace = { $0 == app }
                }
                field.type("#70")
                try #require(field.waitForIssues(["#7001", "#7002", "#7090"]), "\(field.issuesShown)")
                world.pointerUsed = true
                field.host.send(.pick(0))
                world.pointerUsed = false
                try #require(field.document == "#7001", "\(shows): \(field.document)")
                var unshown = 0
                func catchUp() {
                    for _ in 0..<unshown where !field.host.document.isEmpty { field.host.document.removeLast() }
                    unshown = 0
                }
                for _ in 0..<count {
                    if shows == .lagging { catchUp() }
                    field.host.press(SuggestionKeys.backspace)
                    unshown += 1
                    if shows == .truthful { catchUp() }
                }
                field.idle()
                field.press(SuggestionKeys.key("@"))
                let said = "\(shows): #70 [click row] ⌫×\(count) @: document \(String(reflecting: field.document)), draft \(String(reflecting: field.host.composer.draft)), rows \(field.rows.map(\.text))"
                if opens {
                    #expect(field.host.composer.draft == "@" && !field.rows.isEmpty, "\(said)")
                } else {
                    #expect(field.host.composer.draft.isEmpty && field.document.hasSuffix("@"), "\(said)")
                }
            }
        }
    }
}
