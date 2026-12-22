import Foundation
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

@Suite struct AtRecognisesRowsAcceptanceTests {
    static func line(_ term: String, named: [String] = [], also: [String] = []) -> String {
        term + "\t" + (named.map { "=" + $0 } + also).joined(separator: " ")
    }

    static let nine = ["🌀", "🌁", "🌂", "🌃", "🌄", "🌅", "🌆", "🌇", "🌈"]
    static let table = [
        line("party popper", named: ["🎉"]),
        line("party", also: ["🥳", "🎊", "🎂", "🍾", "🎈"]),
        line("rocket", named: ["🚀"]),
        line("派对", also: ["🥳"]),
        line("women", also: ["👭"]),
        line("我们", also: []),
        line("weather", also: nine),
        line("sky", also: Array(nine.dropLast())),
        line("music", also: nine),
    ].joined(separator: "\n")
    static let own = "party 🎉\n派对 🎉\n箭头 → ← ↑ ↓\nmusic 🎵"

    var glyphs: NamedGlyphs { NamedGlyphs(table: Self.table, own: Self.own) }

    func rows(_ query: OneAtInserts.Query) -> [OneAtInsert] { OneAtInserts.rows(query, glyphs: glyphs) }
    func texts(_ query: OneAtInserts.Query) -> [String] { rows(query).map(\.text) }

    @Test func aNameIsStrongAndAKeywordWeak() {
        #expect(glyphs.find("rocket").map(\.glyph) == ["🚀"])
        #expect(glyphs.find("rocket").map(\.strong) == [true])
        #expect(glyphs.find("rocket").map(\.name) == ["rocket"])
        #expect(glyphs.find("sky").map(\.strong) == Array(repeating: false, count: 8), "eight glyphs still count")
        #expect(glyphs.find("weather").isEmpty, "nine glyphs and not ours")
    }

    @Test func ourOwnListIsStrongAndInItsOrder() {
        let arrows = glyphs.find("箭头")
        #expect(arrows.map(\.glyph) == ["→", "←", "↑", "↓"] && arrows.allSatisfy(\.strong))
        #expect(glyphs.find("music").first?.glyph == "🎵" && glyphs.find("music").first?.strong == true)
        #expect(glyphs.find("party").first == NamedGlyphs.Found(glyph: "🎉", name: "party popper", strong: true))
    }

    @Test(arguments: ["part", "parties", "party tonight", "a party", "rock", "rockets", "红烧肉", "这个派对几点开始", "箭头函数是什么",
                      "谢谢你的礼物", "what is a party wall", "party at 8 tonight", "weather", ""])
    func onlyTheWholeTextMatches(_ text: String) {
        #expect(glyphs.find("rocket").map(\.glyph) == ["🚀"], "the table is read")
        #expect(rows(AtRecognises.query(text)).isEmpty, "\(text)")
    }

    @Test func caseWidthAndOuterSpacesDoNotMatter() {
        for text in ["ROCKET", "Rocket", " rocket ", "ｒｏｃｋｅｔ"] {
            #expect(texts(AtRecognises.query(text)) == ["🚀"], "\(text)")
        }
    }

    @Test func atMostFourStrongFirst() {
        let rows = rows(AtRecognises.query("party"))
        #expect(rows.count == OneAtInserts.limit && OneAtInserts.limit == 4)
        #expect(rows.first?.text == "🎉" && rows.map(\.strong) == [true, false, false, false], "\(rows.map(\.text))")
        #expect(rows.first?.kind == .glyph(name: "party popper") && rows.first?.usageName == "insert:🎉")
    }

    @Test func usedOnesFirstWithinTheirStrength() {
        var usage = CommandUsage()
        usage.record("insert:🎂", now: AtRecognises.now)
        let used = rows(AtRecognises.query("party", usage: usage))
        #expect(used.prefix(2).map(\.text) == ["🎉", "🎂"], "used weak stays behind strong: \(used.map(\.text))")
        #expect(used.map(\.strong) == [true, false, false, false])

        var arrows = CommandUsage()
        arrows.record("insert:↓", now: AtRecognises.now)
        arrows.record("insert:↓", now: AtRecognises.now)
        arrows.record("insert:↑", in: "com.example.notes", now: AtRecognises.now)
        #expect(texts(AtRecognises.query("箭头", usage: arrows)) == ["↓", "↑", "→", "←"])
        #expect(texts(AtRecognises.query("箭头", app: "com.example.notes", usage: arrows)) == ["↑", "↓", "→", "←"])
    }

    @Test func whilePinyinIsTypedTheCandidateIsLookedUp() {
        #expect(texts(AtRecognises.query("派对", letters: "paidui", composing: true)).first == "🎉")
        #expect(texts(AtRecognises.query("怕人体", letters: "party", composing: true)).first == "🎉")
        #expect(rows(AtRecognises.query("我们", letters: "women", composing: true)).isEmpty, "women is whole syllables")
        #expect(texts(AtRecognises.query("women", letters: "women")) == ["👭"], "typed in English")
    }

    @Test func amountsFollowTheFirstLanguage() {
        let chinese = rows(AtRecognises.query("12345.6"))
        #expect(chinese.map(\.text) == ["壹万贰仟叁佰肆拾伍元陆角", "12,345.60"])
        #expect(chinese.map(\.kind) == [.capitals, .grouped] && chinese.allSatisfy(\.strong))
        #expect(chinese.map(\.usageName) == ["insert:capitals", "insert:grouped"])
        #expect(texts(AtRecognises.query("12345.6", chineseFirst: false)) == ["12,345.60", "壹万贰仟叁佰肆拾伍元陆角"])
        #expect(texts(AtRecognises.query("12345.6", traditional: true)).first == "壹萬貳仟參佰肆拾伍元陸角")
        #expect(texts(AtRecognises.query("12,345.60")) == ["壹万贰仟叁佰肆拾伍元陆角"], "no row equal to what was typed")
    }

    @Test func datesAreStrongAndCountedByTheirForm() {
        let rows = rows(AtRecognises.query("今天", chineseFirst: false))
        #expect(rows.map(\.text) == ["2026-12-22", "2026年12月22日", "12月22日星期二", "2026/12/22"], "Chinese word, Chinese forms")
        #expect(rows.allSatisfy { $0.kind == .date && $0.strong && $0.usageName.hasPrefix("insert:date.") })
        #expect(Set(rows.map(\.usageName)).count == 4)
        #expect(texts(AtRecognises.query("today")) == ["2026-12-22", "December 22, 2026", "Tuesday, December 22, 2026", "Dec 22, 2026"])
        guard rows.count == 4 else { return }
        var usage = CommandUsage()
        usage.record(rows[2].usageName, now: AtRecognises.now)
        #expect(texts(AtRecognises.query("今天", usage: usage)).first == "12月22日星期二")
    }

    @Test func nothingTypedIsKeptInAUsageName() {
        for text in ["12345.6", "2026-12-22", "¥99"] {
            let rows = rows(AtRecognises.query(text))
            #expect(!rows.isEmpty, "\(text)")
            for row in rows { #expect(!row.usageName.contains(text) && !row.usageName.contains(row.text), "\(row.usageName)") }
        }
    }

    @Test func amountsAndDatesNeedNoTable() {
        #expect(!OneAtInserts.rows(AtRecognises.query("100"), glyphs: nil).isEmpty)
        #expect(!OneAtInserts.rows(AtRecognises.query("today"), glyphs: nil).isEmpty)
        #expect(OneAtInserts.rows(AtRecognises.query("party"), glyphs: nil).isEmpty)
    }

    static func editorInput(_ text: String) -> OneAt.Input { OneAt.Input(text: text, commands: Command.builtins) }

    static func insert(_ text: String, strong: Bool) -> OneAtInsert {
        OneAtInsert(text: text, kind: .glyph(name: text), strong: strong, usageName: "insert:" + text)
    }

    func checkStrong(_ input: OneAt.Input, after other: (OneAt.Action) -> Bool, _ label: String) {
        var input = input
        let without = OneAt.actions(input)
        let strong = Self.insert("★", strong: true)
        input.inserts = [strong]
        let rows = OneAt.actions(input)
        let at = rows.firstIndex(of: .insert(strong))
        #expect(at != nil, "\(label): \(rows.map(\.id))")
        #expect(rows.filter { $0 != .insert(strong) } == without, "\(label): the rest stays as it was")
        guard let at else { return }
        #expect(rows.firstIndex(where: other).map { $0 < at } == true, "\(label): \(rows.map(\.id))")
        #expect(rows.firstIndex(of: .write(.question)).map { at < $0 } == true, "\(label): \(rows.map(\.id))")
    }

    @Test func strongRowsComeAfterWhatIsAlreadySure() {
        var named = Self.editorInput("tr")
        named.named = [.translate]
        checkStrong(named, after: { $0 == .command(.translate) }, "a named command")
        checkStrong(Self.editorInput("3*7+2"), after: { $0 == .value("23") }, "a sum")
        var app = Self.editorInput("saf")
        app.instant = { _ in [SearchResult(name: "Safari", path: "/Applications/Safari.app")] }
        checkStrong(app, after: { if case .open = $0 { true } else { false } }, "an app")
        checkStrong(Self.editorInput("github.com"), after: { if case .open = $0 { true } else { false } }, "an address")
        var reminder = Self.editorInput("明天开会")
        let draft = ReminderDraft(title: "开会", due: DateComponents(year: 2026, month: 12, day: 23, hour: 15))
        reminder.reminder = { _ in draft }
        checkStrong(reminder, after: { if case .reminder = $0 { true } else { false } }, "a reminder")
    }

    @Test func strongRowsComeBeforeAskAI() {
        var input = Self.editorInput("party")
        let (first, second) = (Self.insert("🎉", strong: true), Self.insert("🎊", strong: true))
        input.inserts = [first, second]
        #expect(Array(OneAt.actions(input).prefix(3)) == [.insert(first), .insert(second), .write(.question)])
        input.noAI = true
        #expect(Array(OneAt.actions(input).prefix(2)) == [.insert(first), .insert(second)])
    }

    @Test func weakRowsComeRightAfterAskAIAndOnlyWithIt() {
        var input = Self.editorInput("汇率")
        let weak = Self.insert("💱", strong: false)
        let without = OneAt.actions(input)
        input.inserts = [weak]
        let rows = OneAt.actions(input)
        #expect(Array(rows.prefix(2)) == [.write(.question), .insert(weak)], "\(rows.map(\.id))")
        #expect(rows.filter { $0 != .insert(weak) } == without)
        input.noAI = true
        #expect(!OneAt.actions(input).contains(.insert(weak)))
    }

    @Test func theRequestPointingAtTheWindowStaysFirst() {
        var input = Self.editorInput("party")
        (input.front, input.pointed) = (true, true)
        let strong = Self.insert("🎉", strong: true)
        input.inserts = [strong]
        let rows = OneAt.actions(input)
        #expect(Array(rows.prefix(2)) == [.askFront, .write(.question)] && rows.contains(.insert(strong)), "\(rows.map(\.id))")
    }

    @Test func noNewRowsWithASelection() {
        var input = Self.editorInput("party")
        input.selection = "some words"
        input.inserts = [Self.insert("🎉", strong: true), Self.insert("🎊", strong: false)]
        #expect(!OneAt.actions(input).contains { if case .insert = $0 { true } else { false } })
    }

    @Test func theRowsIdAndCommand() {
        let action = OneAt.Action.insert(Self.insert("🎉", strong: true))
        #expect(action.id == "insert:🎉" && action.command == nil)
    }
}
