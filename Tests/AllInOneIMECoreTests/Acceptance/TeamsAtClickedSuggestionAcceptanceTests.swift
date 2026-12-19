import Foundation
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

// Round 3, finding S5, the suggestion row (see TeamsAtClickedRowsAcceptanceTests): "#70" typed, its first row ("#7001")
// CLICKED instead of Tab, then ⌫ through all of it: in the Teams model (stale, lagging; the flag `staleAfterBackspace`
// true) the magic key opens the list, as after Tab (TeamsAtSuggestionRowAcceptanceTests); one ⌫ short is the key's own
// character after "0", no list. Truthful field: the field decides (control, passes on release-0.7.9 and eff34839).
// Fails on eff34839 for the Teams model: a clicked row is only the last character put in, ⌫ has nothing to go back through.
// The rig is SuggestionsAcceptanceTests': `SuggestionsWorld`, the GitHub plugin; the click is `SessionEvent.pick(0)`
// with the buttons used before and after it (`world.pointerUsed`). English input, @ the magic key.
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
