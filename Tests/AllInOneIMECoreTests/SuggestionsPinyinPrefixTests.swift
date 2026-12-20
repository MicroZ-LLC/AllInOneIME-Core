import Foundation
import Testing
@testable import AllInOneIMECore

@Suite(.serialized, SuggestionsOneAtATime())
struct SuggestionsPinyinPrefixTests {
    func inEnglish(_ body: () throws -> Void) async rethrows { try await withInterfaceLanguage("en", body) }

    static let tickets = [CompletionItem(match: "PROJ-1201", title: "Login page"), CompletionItem(match: "PROJ-1234", title: "Panel"),
                          CompletionItem(match: "PROJ-7", title: "Docs")]

    static func world(enable: Bool = true) throws -> SuggestionsWorld {
        let world = SuggestionsWorld(input: .chinese)
        let plugin = try #require(try SuggestionsPlugins.install(SuggestionsPlugins.trackerManifest, in: world.folder))
        world.plugins = [plugin]
        world.runtime.list("tickets", items: tickets)
        if enable { world.enable(plugin, "tickets") }
        return world
    }

    @Test func theDashThatFinishesAPrefixEndsPinyinAsTyped() async throws {
        try await inEnglish {
            let field = try Self.world().field()
            field.type("proj")
            #expect(field.host.preedit == "proj", "pinyin holds the letters (\(field.host.preedit))")
            field.type("-")
            #expect(field.document == "proj-" && field.host.preedit.isEmpty, "\(field.document.debugDescription), marked \(field.host.preedit)")
            field.type("12")
            #expect(field.document == "proj-12", "the digits are typed, not picks: \(field.document.debugDescription)")
            #expect(field.settle { field.shown(Self.tickets.map(\.match)) == ["PROJ-1201", "PROJ-1234"] }, "\(field.rows.map(\.text))")
            #expect(field.press(SuggestionKeys.tab))
            #expect(field.document == "proj-1201", "\(field.document.debugDescription)")
        }
    }

    @Test func afterChineseItStartsANewToken() async throws {
        try await inEnglish {
            let field = try Self.world().field()
            field.type("nihao ")
            #expect(field.document == "你好", "\(field.document.debugDescription)")
            field.type("proj-7")
            #expect(field.document == "你好proj-7", "\(field.document.debugDescription)")
            #expect(field.settle { field.shown(Self.tickets.map(\.match)) == ["PROJ-7"] }, "\(field.rows.map(\.text))")
        }
    }

    @Test func elsewhereThePinyinIsAsItWas() async throws {
        try await inEnglish {
            let off = try Self.world(enable: false).field()
            off.type("proj-")
            #expect(off.host.preedit == "proj" && off.document.isEmpty, "no source: \(off.document.debugDescription), \(off.host.preedit)")

            let world = try Self.world()
            let longer = world.field()
            longer.type("woproj-")
            #expect(longer.host.preedit == "woproj" && longer.document.isEmpty, "\(longer.document.debugDescription), \(longer.host.preedit)")

            let other = world.field()
            other.type("pro")
            other.type("-")
            #expect(other.host.preedit == "pro" && other.document.isEmpty, "\"pro-\" starts no prefix: \(other.host.preedit)")
        }
    }
}
