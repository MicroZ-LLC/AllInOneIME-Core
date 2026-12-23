import Foundation
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport
#if canImport(AppKit)
import AppKit
#endif

@Suite(.serialized)
struct DesignFixesAcceptanceTests {
    private func host() -> FakeHost {
        var config = Config.default
        config.setOrder([Language.chinese, .english])
        let fixed = config
        var services = SessionServices(loadSettings: { fixed })
        services.levelOne = { .engine(FakeEngine()) }
        let composer = Composer()
        composer.setInputMode(.english)
        let host = FakeHost(services: services, composer: composer)
        host.app = "com.example.editor"
        host.focus()
        return host
    }

    private func rows(_ typed: String) -> [PanelModel.Row] {
        let host = host()
        host.type("@" + typed)
        return host.panel?.rows ?? []
    }

    private static func drawn(_ row: PanelModel.Row) -> String? {
        if case let .emoji(glyph, _)? = row.icon?.glyph { return glyph }
        return nil
    }

    private static func symbol(_ row: PanelModel.Row) -> String? {
        switch row.icon?.glyph {
        case let .symbol(name, _)?: return name
        case let .builtin(builtin)?: return builtin.appleSymbol
        case let .emoji(text, _)?: return text
        default: return nil
        }
    }

    @Test func aGlyphIsTheIconAndItsNameTheText() async throws {
        NamedGlyphs.load()
        try await withInterfaceLanguage("en") {
            let h = host()
            h.type("@rocket")
            let row = try #require(h.panel?.rows.first { Self.drawn($0) == "🚀" }, "\(h.panel?.rows.map(\.text) ?? [])")
            #expect(row.text == "rocket" && row.comment.isEmpty, "\(row.text) / \(row.comment)")
            h.press(FakeHost.enter)
            #expect(h.document == "🚀", "\(h.document)")
        }
    }

    @Test func aSymbolIsDrawnInTheIconSlotToo() async throws {
        NamedGlyphs.load()
        await withInterfaceLanguage("zh-Hans") {
            let glyphs = rows("箭头").compactMap { row in Self.drawn(row).map { ($0, row.text) } }
            #expect(glyphs.map(\.0) == ["→", "←", "↑", "↓"], "\(glyphs)")
            #expect(glyphs.allSatisfy { !$0.1.isEmpty && $0.1 != $0.0 }, "the text is the name: \(glyphs)")
        }
    }

    #if canImport(AppKit)
    @Test func voiceOverReadsTheGlyphAndItsName() async throws {
        NamedGlyphs.load()
        var found: PanelModel.Row?
        await withInterfaceLanguage("en") { found = rows("rocket").first { Self.drawn($0) == "🚀" } }
        let row = try #require(found)
        let said = await MainActor.run { PanelAccessibility.label(row) }
        #expect(said.contains("🚀") && said.contains("rocket"), "\(said)")
    }
    #endif

    @Test func dateRowsHaveAGreyCalendarAndNoComment() async {
        for language in ["zh-Hans", "en"] {
            await withInterfaceLanguage(language) {
                let dates = rows("today").prefix(4)
                #expect(dates.count == 4)
                for row in dates {
                    #expect(Self.symbol(row) == "calendar" && row.icon?.color == .gray, "\(row.text): \(String(describing: row.icon))")
                    #expect(row.comment.isEmpty, "\(row.text): \(row.comment)")
                }
            }
        }
    }

    @Test(arguments: [("zh-Hans", ["大写金额", "千分位"]), ("en", ["Chinese capitals", "with commas"])])
    func amountRowsHaveAYuanSignAndKeepTheirComments(_ language: String, _ comments: [String]) async {
        await withInterfaceLanguage(language) {
            let amounts = Array(rows("100").prefix(2))
            #expect(amounts.map(\.comment) == comments)
            for row in amounts {
                let symbol = Self.symbol(row) ?? "-"
                #expect(symbol == "¥" || symbol.hasPrefix("yensign"), "\(row.text): \(symbol)")
            }
        }
    }

    private static let names = [
        AtRecognisesRowsAcceptanceTests.line("party popper", named: ["🎉"]),
        AtRecognisesRowsAcceptanceTests.line("partying face", named: ["🥳"]),
        AtRecognisesRowsAcceptanceTests.line("confetti ball", named: ["🎊"]),
        AtRecognisesRowsAcceptanceTests.line("artist palette", named: ["🎨"]),
        AtRecognisesRowsAcceptanceTests.line("party", also: ["🎊", "🎉", "🎂", "🥳", "🎈"]),
        AtRecognisesRowsAcceptanceTests.line("art", also: ["🎉", "🎨"]),
        AtRecognisesRowsAcceptanceTests.line("fun", also: ["🎊", "🎉", "🎂", "🎨", "🎈"]),
    ].joined(separator: "\n")

    private func named(_ term: String) -> [OneAtInsert] {
        OneAtInserts.rows(AtRecognises.query(term), glyphs: NamedGlyphs(table: Self.names, own: ""))
    }

    @Test func aNameWithAWordStartingAsTypedIsANameMatchAndKeywordOnlyOnesAreLeftOut() {
        #expect(Set(named("party").map(\.text)) == ["🎉", "🥳"] && named("party").count == 2, "\(named("party").map(\.text))")
        #expect(named("art").map(\.text) == ["🎨"], "the middle of party is no word's start: \(named("art").map(\.text))")
        #expect(named("party").map(\.strong) == [true, true])
    }

    @Test func keywordOnlyMatchesAreAtMostFour() {
        #expect(named("fun").count == 4 && named("fun").allSatisfy { !$0.strong }, "\(named("fun").map(\.text))")
    }

    private static func together(_ rows: [PanelModel.Row]) -> Bool {
        let places = rows.indices.filter { drawn(rows[$0]) != nil }
        guard let first = places.first, let last = places.last else { return false }
        return last - first + 1 == places.count
    }

    @Test func withANameMatchNothingStandsBetweenTheGlyphs() async {
        NamedGlyphs.load()
        await withInterfaceLanguage("en") {
            let found = rows("party")
            let glyphs = found.filter { Self.drawn($0) != nil }
            #expect(Self.together(found), "\(found.map(\.text))")
            #expect((2...4).contains(glyphs.count), "\(glyphs.map(\.text))")
            #expect(glyphs.allSatisfy { $0.text.split(separator: " ").contains { $0.hasPrefix("party") } }, "\(glyphs.map(\.text))")
        }
    }

    @Test func withKeywordMatchesOnlyAskAIIsFirstThenTheGlyphsTogether() async {
        NamedGlyphs.load()
        await withInterfaceLanguage("en") {
            let found = rows("celebrate")
            let glyphs = found.filter { Self.drawn($0) != nil }
            #expect(found.first?.text == "Ask AI", "\(found.map(\.text))")
            #expect(Self.together(found) && (1...4).contains(glyphs.count), "\(found.map(\.text))")
        }
    }

    @Test(arguments: [("lets go now", "Let's go now"), ("its ok", "It's OK."), ("i cant go", "I can't go."),
                      ("send an e mail today", "Send an email today."), ("we meet every day", "We meet everyday.")])
    func wordsThatDifferOnlyInCaseMarksOrSpacesAreNotUnderlined(_ original: String, _ rewrite: String) {
        let result = RewriteCheck.compare(original: original, rewrite: rewrite)
        #expect(result.changed.isEmpty, "\(result.changed.map { String(Array(rewrite)[$0]) })")
    }

    @Test(arguments: [("lets meet at the old place", "Let's meet at the new place", ["new"]),
                      ("its a red car", "It's a blue car.", ["blue"])])
    func onlyTheRealChangeIsUnderlined(_ original: String, _ rewrite: String, _ marked: [String]) {
        let result = RewriteCheck.compare(original: original, rewrite: rewrite)
        #expect(result.changed.map { String(Array(rewrite)[$0]) } == marked)
    }

    @Test(arguments: [("pay 3.5 dollars", "pay 35 dollars", "35"), ("set it to -5 today", "set it to 5 today", "5"),
                      ("meet at 3 pm", "Meet at 4 pm.", "4")])
    func aChangedFactKeepsItsMark(_ original: String, _ rewrite: String, _ value: String) {
        let marked = RewriteCheck.compare(original: original, rewrite: rewrite).warnings.compactMap(\.range)
        #expect(marked.contains { String(Array(rewrite)[$0]).contains(value) }, "\(marked)")
    }

    @Test(arguments: [("can you sent me the file", "Could you send me the file, please?"),
                      ("i has went to home yesterday", "I went home yesterday."),
                      ("明天 我们 开 会", "明天下午我们一起开个会。"),
                      ("we should of checked it more better", "We should have checked it better.")])
    func anUnderlinedRunNeverStartsOrEndsWithASpace(_ original: String, _ rewrite: String) {
        let characters = Array(rewrite)
        for range in RewriteCheck.compare(original: original, rewrite: rewrite).changed {
            let run = characters[range]
            #expect(run.first?.isWhitespace == false && run.last?.isWhitespace == false, "「\(String(run))」")
        }
    }

    @Test(arguments: ["@improve see you at 3", "@translate 你好"])
    func aResultOpenedAgainShowsNoRequestTime(_ command: String) async throws {
        try await withInterfaceLanguage("en") {
            let rig = KRRig(KRWorld(language: "en"))
            try rig.ask(command)
            let time = try Regex(#"\d+\.\ds"#)
            let fresh = try #require(rig.host.panel)
            let said = try fresh.detail?.firstMatch(of: time)
            #expect(said != nil, "a new result says its time: \(fresh.detail ?? "-")")
            rig.leaveAndComeBack()
            rig.openList()
            try rig.reopen()
            let again = try #require(rig.host.panel)
            #expect(again.rows.count > 1)
            let saidAgain = try again.detail?.firstMatch(of: time)
            #expect(saidAgain == nil, "\(again.detail ?? "-")")
        }
    }
}
