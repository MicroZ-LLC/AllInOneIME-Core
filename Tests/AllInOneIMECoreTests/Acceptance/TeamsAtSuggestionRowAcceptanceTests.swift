import Foundation
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

// The suggestion-row half of maintainer decision c of round 2 (AGENTS.md rule 1; see TeamsAtInsertedTextAcceptanceTests): the
// text a suggestion row puts in is remembered like a pinyin pick: ⌫ goes back through it, and the magic key in a Microsoft
// Teams box emptied that way opens the list. Written by an author other than the fix's (rule 11).
//
// The rig is `SuggestionsAcceptanceTests`' (`SuggestionsWorld`, the GitHub plugin's issues): "#70" typed, its rows shown, Tab
// puts the first row in: "#7001" (the row's text after the typed token, "01", goes in).
//
// Assumptions where the spec leaves room:
//   - "⌫ through all of it" is five ⌫: the typed "#70" and the "01" the row put in are one run (as a pick after typed
//     characters is: TeamsAtMixedRunsAcceptanceTests). One ⌫ is the partial case: "#700" is left, the key's own
//     character after "0", no list.
//   - The field is behind the ⌫ in the `stale` and `lagging` kinds (`WebViewApps079BackspaceAcceptanceTests.Shows`, modelled
//     here with the same rule: stale shows no ⌫ until a character is typed, lagging one ⌫ behind), `truthful` shows each at once.
//   - Only @ is the magic key (the suggestions' token is "#"); English input.
@Suite(.serialized, SuggestionsOneAtATime())
struct TeamsAtSuggestionRowAcceptanceTests {
    typealias Shows = TeamsAt.Shows

    /// "#70" typed, Tab puts the first row in ("#7001"), ⌫×5, the magic key in a field behind the ⌫ (stale, lagging): the
    /// list opens; one ⌫ short ("#700" left, ⌫×4... here ⌫×1): the key's own character after "0", no list (control, passes
    /// today). The truthful field decides: ⌫×5 opens, ⌫×1 the key's own character after "0".
    @Test(arguments: Shows.allCases)
    func aSuggestionRowBackspacedOutTheListOpens(shows: Shows) async throws {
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
                try #require(field.press(SuggestionKeys.tab) && field.document == "#7001", "\(field.document)")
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
                let said = "\(shows): #70 Tab ⌫×\(count) @: document \(String(reflecting: field.document)), draft \(String(reflecting: field.host.composer.draft)), rows \(field.rows.map(\.text))"
                if opens {
                    #expect(field.host.composer.draft == "@" && !field.rows.isEmpty, "\(said)")
                } else {
                    #expect(field.host.composer.draft.isEmpty && field.document.hasSuffix("@"), "\(said)")
                }
            }
        }
    }
}
