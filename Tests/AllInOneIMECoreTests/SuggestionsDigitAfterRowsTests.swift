import Foundation
import Testing
@testable import AllInOneIMECore

@Suite(.serialized, SuggestionsOneAtATime())
struct SuggestionsDigitAfterRowsTests {
    func inEnglish(_ body: () throws -> Void) async rethrows { try await withInterfaceLanguage("en", body) }

    static let order = [23, 22, 21, 17, 20, 15, 19, 18, 14, 16, 12, 13, 11, 10, 9, 8, 7, 6, 5, 4, 3, 2, 1]

    static func list(with17: Bool) -> [CompletionItem] {
        order.filter { with17 || $0 != 17 }.map { SuggestionsItems.issue($0, "Issue \($0)") }
    }

    struct Case: CustomStringConvertible, Sendable {
        var code: Bool
        var app: String
        var with17: Bool
        var heldQuery: Bool
        var queryFrom: Int
        var description: String {
            "\(code ? "Code" : "English") in \(app), #17 \(with17 ? "listed" : "not listed"), query from \(queryFrom)"
                + (heldQuery ? ", answered late" : "")
        }
    }

    static let cases: [Case] = [false, true].flatMap { code in
        ["com.apple.Notes", SuggestionsApps.chrome].flatMap { app in
            [false, true].flatMap { with17 in
                [false, true].flatMap { heldQuery in
                    [2, 1].map { Case(code: code, app: app, with17: with17, heldQuery: heldQuery, queryFrom: $0) }
                }
            }
        }
    }

    static func waitUntilHeld(_ text: String, _ field: SuggestionsField, _ runtime: FakeCompletionRuntime) {
        field.settle(timeout: 60) { runtime.waiting.contains(text) }
    }

    @Test(arguments: cases)
    func aDigitTypedWhileRowsShowExtendsTheToken(_ c: Case) async throws {
        try await inEnglish {
            let world = SuggestionsWorld()
            let manifest = SuggestionsPlugins.githubManifest().replacingOccurrences(of: "\"queryMinChars\": 2",
                                                                                     with: "\"queryMinChars\": \(c.queryFrom)")
            try world.github(items: Self.list(with17: c.with17), manifest: manifest)
            world.runtime.query("1", items: [SuggestionsItems.issue(1, "Issue 1")])
            world.runtime.query("17", items: [SuggestionsItems.issue(17, "Issue 17")])
            world.addCode("python", packs: [try SuggestionsCodingPacksTests.shipped("python")])
            let field = c.code ? world.codeField(app: c.app) : world.field(app: c.app)
            field.host.readsWhatIsWanted = true
            field.type("#1")
            #expect(field.settle(timeout: 20) { field.issuesShown.count == 5 && field.issuesShown.allSatisfy { $0.hasPrefix("#1") } },
                    "\(c): \(field.issuesShown)")
            if c.queryFrom == 1 {
                #expect(field.settle(timeout: 60) { world.runtime.queries.contains("1") }, "\(c): \(world.runtime.queries)")
            }
            world.runtime.holdQueries = c.heldQuery
            defer { world.runtime.releaseAll() }
            field.type("7")
            #expect(field.document == "#17", "\(c): \(field.document.debugDescription)")
            if c.heldQuery {
                field.idle(0.2)
                if !c.with17 { Self.waitUntilHeld("17", field, world.runtime) }
                world.runtime.release("17")
            }
            #expect(field.settle(timeout: 60) { field.issuesShown == ["#17"] }, "\(c): \(field.issuesShown), queries \(world.runtime.queries)")
            #expect(c.with17 || world.runtime.queries.last == "17", "\(c): \(world.runtime.queries)")
        }
    }
}

extension SuggestionsDigitAfterRowsTests {
    @Test(arguments: [false, true].flatMap { code in
        ["com.apple.Notes", SuggestionsApps.chrome].flatMap { app in [false, true].map { (code, app, $0) } }
    })
    func aKeyDownHandedOverTwiceIsTypedOnce(_ code: Bool, _ app: String, _ late: Bool) async throws {
        try await inEnglish {
            let world = SuggestionsWorld()
            try world.github(items: Self.list(with17: true))
            world.runtime.query("1", items: [SuggestionsItems.issue(1, "Issue 1")])
            world.runtime.query("17", items: [SuggestionsItems.issue(17, "Issue 17")])
            world.addCode("python", packs: [try SuggestionsCodingPacksTests.shipped("python")])
            let field = code ? world.codeField(app: app) : world.field(app: app)
            field.host.readsWhatIsWanted = true
            let keys = KeyFeed(field)
            let label = "\(code ? "Code" : "English") in \(app)\(late ? ", the copy after the rows" : "")"
            keys.type("#1")
            if !late { #expect(keys.again() == false, "\(label): the copy answered as the first (the app's)") }
            #expect(field.settle { field.issuesShown.count == 5 && field.issuesShown.allSatisfy { $0.hasPrefix("#1") } },
                    "\(label): \(field.issuesShown)")
            if late { #expect(keys.again(after: 0.3) == false, "\(label): the copy answered as the first (the app's)") }
            keys.type("7")
            #expect(field.document == "#17" && keys.reached == 3, "\(label): \(field.document.debugDescription), \(keys.reached) keys")
            #expect(field.settle { field.issuesShown == ["#17"] }, "\(label): \(field.issuesShown), queries \(world.runtime.queries)")
            #expect(!world.runtime.queries.contains { $0.hasPrefix("11") }, "\(label): queries \(world.runtime.queries)")
        }
    }
}

extension SuggestionsDigitAfterRowsTests {
    @Test(arguments: [false, true].flatMap { code in ["com.apple.Notes", SuggestionsApps.chrome].map { (code, $0) } })
    func aKeyAtTheTapHandedOverAgainIsTypedOnce(_ code: Bool, _ app: String) async throws {
        try await inEnglish {
            let world = SuggestionsWorld()
            try world.github(items: Self.list(with17: true))
            world.runtime.query("1", items: [SuggestionsItems.issue(1, "Issue 1")])
            world.runtime.query("17", items: [SuggestionsItems.issue(17, "Issue 17")])
            world.addCode("python", packs: [try SuggestionsCodingPacksTests.shipped("python")])
            let field = code ? world.codeField(app: app) : world.field(app: app)
            field.host.readsWhatIsWanted = true
            let keys = KeyFeed(field)
            let label = "\(code ? "Code" : "English") in \(app)"
            keys.type("#1")
            #expect(field.settle { field.issuesShown.count == 5 && field.issuesShown.allSatisfy { $0.hasPrefix("#1") } },
                    "\(label): \(field.issuesShown)")
            #expect(keys.atTap(SuggestionKeys.key("7")) == false, "\(label): the tap's answer, the app's")
            #expect(field.document == "#17" && keys.reached == 3, "\(label): \(field.document.debugDescription), \(keys.reached) keys")
            #expect(field.settle { field.issuesShown == ["#17"] }, "\(label): \(field.issuesShown), queries \(world.runtime.queries)")
            #expect(!world.runtime.queries.contains("177"), "\(label): queries \(world.runtime.queries)")
        }
    }
}
