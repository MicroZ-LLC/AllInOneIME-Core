import Foundation
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

struct OneAtGlyphLoadReviewAcceptanceTests {
    private struct Outcome: Equatable {
        var document: String
        var draft: String
        var levelTwo: Bool

        init(_ host: FakeHost) {
            (document, draft, levelTwo) = (host.document, host.composer.draft, host.composer.isLevelTwo)
        }
    }

    private static func host() -> FakeHost {
        var config = Config.default
        config.setOrder([Language.chinese, .english])
        let fixed = config
        var services = SessionServices(loadSettings: { fixed })
        services.levelOne = { .engine(FakeEngine()) }
        services.secureInputActive = { false }
        let composer = Composer()
        composer.setInputMode(.english)
        let host = FakeHost(services: services, composer: composer)
        host.app = "com.example.editor"
        host.focus()
        return host
    }

    private static func texts(_ host: FakeHost) -> [String] { host.panel?.rows.map(\.text) ?? [] }

    private static func glyph(_ row: PanelModel.Row) -> String? {
        if case let .emoji(glyph, _)? = row.icon?.glyph { return glyph }
        return nil
    }

    private static func drawsParty(_ host: FakeHost) -> Bool {
        host.panel?.rows.contains { glyph($0) == "🎉" || $0.text == "party popper" || $0.text == "🎉" } == true
    }

    private static func firstIsParty(_ host: FakeHost) -> Bool {
        host.panel?.rows.first.map { glyph($0) == "🎉" && $0.text == "party popper" } == true
    }

    private static func typedBeforeTheTable(_ text: String) throws -> FakeHost {
        try #require(NamedGlyphs.loaded == nil, "a fresh process has no table")
        let host = host()
        host.type(text)
        try #require(!texts(host).isEmpty && !drawsParty(host), "\(texts(host))")
        return host
    }

    private static func pressedAsShown(_ press: (FakeHost) -> Void) throws {
        let without = try typedBeforeTheTable("@party")
        press(without)
        let loading = try typedBeforeTheTable("@party")
        NamedGlyphs.load()
        try #require(NamedGlyphs.loaded != nil)
        press(loading)
        #expect(Outcome(loading) == Outcome(without), "with the table: \(Outcome(loading)), without: \(Outcome(without))")
    }

    @Test func returnDoesTheRowShownWhenTheTableLoadsMeanwhile() async {
        await #expect(processExitsWith: .success) {
            try await withInterfaceLanguage("en") {
                try Self.pressedAsShown { $0.press(FakeHost.enter) }
            }
        }
    }

    @Test func tabDoesTheRowShownWhenTheTableLoadsMeanwhile() async {
        await #expect(processExitsWith: .success) {
            try await withInterfaceLanguage("en") {
                try Self.pressedAsShown { $0.press(FakeHost.tab) }
            }
        }
    }

    @Test func movingKeepsTheRowsShownForTheSameText() async {
        await #expect(processExitsWith: .success) {
            try await withInterfaceLanguage("en") {
                let h = try Self.typedBeforeTheTable("@party")
                let before = Self.texts(h)
                NamedGlyphs.load()
                h.press(FakeHost.down)
                #expect(Self.texts(h) == before, "\(Self.texts(h))")
            }
        }
    }

    @Test func theTableCountsAtTheNextChangeOfTheText() async {
        await #expect(processExitsWith: .success) {
            try await withInterfaceLanguage("en") {
                let h = try Self.typedBeforeTheTable("@part")
                NamedGlyphs.load()
                h.type("y")
                #expect(Self.firstIsParty(h), "\(String(describing: h.panel?.rows.first))")
                h.press(FakeHost.enter)
                #expect(h.document == "🎉", "\(h.document)")
            }
        }
    }

    @Test func theSameTextTypedAgainHasTheTable() async {
        await #expect(processExitsWith: .success) {
            try await withInterfaceLanguage("en") {
                let h = try Self.typedBeforeTheTable("@party")
                NamedGlyphs.load()
                h.press(KeyEvent(keyCode: VirtualKey.delete, characters: "\u{7F}"))
                h.type("y")
                #expect(Self.firstIsParty(h), "\(String(describing: h.panel?.rows.first))")
            }
        }
    }
}
