import Foundation
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

@Suite(.serialized)
struct AtRecognisesSessionAcceptanceTests {
    static let bankApp = "com.example.bank"

    private func host(app: String = "com.example.editor", secure: Bool = false, stats: WeekStats? = nil) -> FakeHost {
        var config = Config.default
        config.setOrder([Language.chinese, .english])
        config.appProfiles = [Self.bankApp: AppProfile(noAI: true)]
        let fixed = config
        var services = SessionServices(loadSettings: { fixed })
        services.levelOne = { .engine(FakeEngine()) }
        services.secureInputActive = { secure }
        if let stats { services.weekStats = stats }
        let composer = Composer()
        composer.setInputMode(.english)
        let host = FakeHost(services: services, composer: composer)
        host.app = app
        host.focus()
        return host
    }

    private func typed(_ text: String, in host: FakeHost) -> FakeHost {
        host.type("@" + text)
        return host
    }

    private func choose(_ row: String, in host: FakeHost) -> Bool {
        guard let index = host.panel?.rows.firstIndex(where: { $0.text == row }) else { return false }
        for _ in 0..<20 where host.panel?.highlighted != index { host.press(FakeHost.down) }
        return host.panel?.highlighted == index
    }

    private static func glyph(_ row: PanelModel.Row) -> String? {
        if case let .emoji(glyph, _)? = row.icon?.glyph { return glyph }
        return nil
    }

    private static func longDate() -> String {
        let format = DateFormatter()
        format.locale = Locale(identifier: "en_US_POSIX")
        format.dateFormat = "MMMM d, yyyy"
        return format.string(from: Date())
    }

    @Test func returnPutsTheAmountInCapitals() async {
        await withInterfaceLanguage("en") {
            let h = typed("12345.6", in: host())
            #expect(h.panel?.rows.prefix(2).map(\.text) == ["壹万贰仟叁佰肆拾伍元陆角", "12,345.60"], "\(h.panel?.rows.map(\.text) ?? [])")
            h.press(FakeHost.enter)
            #expect(h.document == "壹万贰仟叁佰肆拾伍元陆角", "\(h.document)")
        }
    }

    @Test func tabClickAndTheSecondFormOfADate() async {
        await withInterfaceLanguage("en") {
            let second = typed("today", in: host())
            second.press(FakeHost.down)
            second.press(FakeHost.enter)
            #expect(second.document == Self.longDate(), "\(second.document)")
            let tabbed = typed("100", in: host())
            tabbed.press(FakeHost.tab)
            #expect(tabbed.document == "壹佰元整", "\(tabbed.document)")
            let clicked = typed("100", in: host())
            AskRowsRig.waitForTheList(clicked)
            clicked.send(.pick(1))
            #expect(clicked.document == "100.00", "\(clicked.document)")
        }
    }

    @Test func theRowSaysWhatItIs() async {
        await withInterfaceLanguage("zh-Hans") {
            let amount = typed("100", in: host())
            #expect(amount.panel?.rows.prefix(2).map(\.comment) == ["大写金额", "千分位"])
            #expect(amount.panel?.rows.first?.action == "上屏")
            let day = typed("today", in: host())
            #expect(day.panel?.rows.first?.comment == "")
        }
        await withInterfaceLanguage("en") {
            let amount = typed("100", in: host())
            let comments = amount.panel?.rows.prefix(2).map(\.comment) ?? []
            #expect(comments.allSatisfy { !$0.isEmpty } && !comments.contains("大写金额") && !comments.contains("千分位"), "\(comments)")
        }
    }

    @Test func returnPutsInTheGlyphOnceTheTableIsLoaded() async {
        NamedGlyphs.load()
        await withInterfaceLanguage("en") {
            let h = typed("party", in: host())
            #expect(h.panel?.rows.first?.text == "party popper" && h.panel?.rows.first.flatMap(Self.glyph) == "🎉",
                    "\(h.panel?.rows.map(\.text) ?? [])")
            h.press(FakeHost.enter)
            #expect(h.document == "🎉", "\(h.document)")
        }
    }

    @Test func inAnAppWithNoAIAWeakWordIsStillTypedAsItIs() async {
        NamedGlyphs.load()
        await withInterfaceLanguage("en") {
            let h = typed("hello", in: host(app: Self.bankApp))
            h.press(FakeHost.enter)
            #expect(h.composer.draft == "@hello" && h.document.isEmpty, "\(h.composer.draft) | \(h.document)")
            h.press(FakeHost.enter)
            #expect(h.document == "@hello", "\(h.document)")
        }
    }

    @Test func aPickedGlyphIsRememberedAndIsNoCommandOfTheWeek() async {
        NamedGlyphs.load()
        await withInterfaceLanguage("en") {
            let stats = WeekStats(salt: Data(repeating: 7, count: 32))
            let h = typed("party", in: host(stats: stats))
            let second = h.panel?.rows.first { Self.glyph($0).map { $0 != "🎉" } == true }
            let other = second.flatMap(Self.glyph) ?? "-"
            #expect(choose(second?.text ?? "-", in: h), "a second glyph: \(h.panel?.rows.map(\.text) ?? [])")
            h.press(FakeHost.enter)
            #expect(h.document == other)
            #expect(h.composer.commandUsage.score("insert:" + other) > 0)
            #expect(!stats.hasCommands)
        }
    }

    @Test func inASecureFieldNothingIsRemembered() async {
        NamedGlyphs.load()
        await withInterfaceLanguage("en") {
            let h = typed("party", in: host(secure: true))
            h.press(FakeHost.enter)
            #expect(h.document == "🎉", "\(h.document)")
            #expect(h.composer.commandUsage.score("insert:🎉") == 0)
        }
    }

    @Test func theAmountTypedIsNowhereInTheUsage() async throws {
        try await withInterfaceLanguage("en") {
            let h = typed("70707.5", in: host())
            h.press(FakeHost.enter)
            #expect(h.composer.commandUsage.score("insert:capitals") > 0)
            let kept = String(decoding: try JSONEncoder().encode(h.composer.commandUsage), as: UTF8.self)
            for part in ["70707", "70,707", "柒"] { #expect(!kept.contains(part), "\(kept)") }
        }
    }
}
