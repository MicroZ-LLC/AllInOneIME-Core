import AllInOneIMETestSupport
import Foundation
import Testing
@testable import AllInOneIMECore

struct EmptyFrontWindowTests {
    let t = FrontContextAskRowsTests()

    static let nothing = "Nothing in this window"
    static let nothingChinese = "这个窗口里没有内容"
    static let cantRead = "Can't read this app"
    static let second = "Ask AI · with what's in front"

    static let empty = [
        FrontContext(app: "TextEdit", source: .window(title: "Untitled", lines: [])),
        FrontContext(app: "TextEdit", source: .window(title: nil, lines: [])),
    ]

    enum Unread: CaseIterable, Sendable {
        case nothingTold, privateField, passwordField, failed
    }

    func answer(_ unread: Unread, _ c: Composer, id: Int) {
        switch unread {
        case .nothingTold: _ = c.frontContextRead(nil, id: id)
        case .privateField: _ = c.frontContextRefused(.privateField, id: id)
        case .passwordField: _ = c.frontContextRefused(.passwordField, id: id)
        case .failed: _ = c.frontContextFailed("too long", id: id)
        }
    }

    func list(_ letters: String) throws -> (Composer, Int) {
        let c = t.composer(mode: .chinese)
        _ = c.handleKeyDown(t.at)
        return (c, try t.pause(after: t.write(pinyin: letters, c), c))
    }

    func draft(_ text: String) throws -> (Composer, Int) {
        let c = t.composer()
        let effects = c.handleKeyDown(t.at).effects + t.type("question", c) + c.handleKeyDown(t.tab).effects + t.type(text, c)
        return (c, try t.pause(after: effects, c))
    }

    func press(_ c: Composer, row: OneAt.Action, in rows: [OneAt.Action], highlighted: Int?) throws -> [Composer.Effect] {
        let target = try #require(rows.firstIndex(of: row), "\(rows)")
        for _ in 0..<max(0, target - (highlighted ?? 0)) { _ = c.handleKeyDown(downKey) }
        return c.handleKeyDown(enterKey).effects
    }

    @Test(arguments: [("zongjiexia", false), ("zongjiezhege", true)], empty)
    func anEmptyWindowSaysSoOnTheAtList(request: (String, Bool), context: FrontContext) throws {
        let (letters, pointed) = request
        let (c, id) = try list(letters)
        let rows = c.oneAtRows
        _ = c.frontContextRead(context, id: id)
        #expect(c.oneAtRows == rows && c.aheadUnreadable, "\(c.oneAtRows)")
        var model = t.panel(c)
        #expect(t.row(Self.second, in: model)?.comment == Self.nothing, "\(model.rows)")
        #expect((model.status == .hint(Self.nothing)) == pointed, "\(String(describing: model.statusText))")
        #expect(!(model.statusText?.contains(Self.cantRead) ?? false), "\(String(describing: model.statusText))")
        let pressed = try press(c, row: t.withFront, in: c.oneAtRows, highlighted: c.oneAtHighlighted)
        #expect(t.started(pressed) == nil && t.asks(pressed).isEmpty && t.pauses(pressed).isEmpty, "\(pressed)")
        model = t.panel(c)
        #expect(model.status == .hint(Self.nothing), "\(String(describing: model.statusText))")
        #expect(c.oneAtRows == rows && t.pauses(t.type("a", c)).isEmpty)
    }

    @Test(arguments: [("summarize briefly", false), ("summarize this page", true)], empty)
    func anEmptyWindowSaysSoOnAQuestionDraft(request: (String, Bool), context: FrontContext) throws {
        let (text, pointed) = request
        let (c, id) = try draft(text)
        let rows = c.questionAskRows
        _ = c.frontContextRead(context, id: id)
        #expect(c.questionAskRows == rows && rows.contains(t.withFront) && c.aheadUnreadable, "\(c.questionAskRows)")
        var model = t.panel(c)
        #expect(t.row(Self.second, in: model)?.comment == Self.nothing, "\(model.rows)")
        #expect((model.status == .hint(Self.nothing)) == pointed, "\(String(describing: model.statusText))")
        let pressed = try press(c, row: t.withFront, in: c.questionAskRows, highlighted: c.questionAskHighlighted)
        #expect(t.started(pressed) == nil && t.asks(pressed).isEmpty, "\(pressed)")
        model = t.panel(c)
        #expect(model.status == .hint(Self.nothing), "\(String(describing: model.statusText))")
    }

    @Test(arguments: Unread.allCases)
    func aWindowThatCannotBeReadKeepsItsText(unread: Unread) throws {
        let line = FrontContext.cantRead(InterfaceWords(language: "en"))
        let (atList, listID) = try list("zongjiezhege")
        let (question, questionID) = try draft("summarize this page")
        for (c, id) in [(atList, listID), (question, questionID)] {
            answer(unread, c, id: id)
            let model = t.panel(c)
            #expect(t.row(Self.second, in: model)?.comment == Self.cantRead, "\(model.rows)")
            #expect(model.status == .hint(line), "\(String(describing: model.statusText))")
        }
    }

    @Test(arguments: empty)
    func theChineseInterfaceSaysItInChinese(context: FrontContext) throws {
        let (c, id) = try list("zongjiezhege")
        _ = c.frontContextRead(context, id: id)
        let model = t.panel(c, "zh-Hans")
        #expect(model.rows.contains { $0.comment == Self.nothingChinese }, "\(model.rows)")
        #expect(model.status == .hint(Self.nothingChinese), "\(String(describing: model.statusText))")
    }

    @Test func everyLanguageThatSaysCantReadSaysNothingInThisWindow() throws {
        let data = try Data(contentsOf: InterfaceTextTests.root.appendingPathComponent("Resources/Localizable.xcstrings"))
        let catalog = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        let entries = try #require(catalog["strings"] as? [String: [String: Any]])
        let languages = try #require(entries[Self.cantRead]?["localizations"] as? [String: Any]).keys
        let found = entries[Self.nothing]?["localizations"] as? [String: [String: Any]]
        for language in languages {
            let unit = found?[language]?["stringUnit"] as? [String: String]
            let value = unit?["value"] ?? ""
            #expect(unit?["state"] == "translated" && !value.isEmpty && value != Self.nothing, "\(language): \(value)")
        }
    }
}
