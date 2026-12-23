import AllInOneIMETestSupport
import Foundation
import Testing
@testable import AllInOneIMECore

@Suite(.serialized, FrontContextOn())
struct SelectionReadFrontAcceptanceTests {
    typealias Rows = AskRowsRig
    typealias Chrome = FollowUpFront078ChromeSelectionAcceptanceTests
    typealias Suite = FrontContextAcceptanceTests
    typealias Field = FrontContextAcceptanceTests.Field
    typealias Shell = FrontContextAcceptanceTests.Shell

    enum Words: CaseIterable, Sendable {
        case chinese, english

        var typed: String { self == .chinese ? "总结这个" : "summarize this page" }

        func type(_ field: Field) {
            if self == .chinese { field.write(pinyin: "zongjiezhege") } else { field.type(typed) }
        }

        func pointAtTheWindow(_ field: Field) async {
            if self == .english { await field.settle { Rows.secondIndex(field) == 0 } }
        }
    }

    static func reading(_ words: Words, selected: Bool, command: String = "") -> Field {
        let field = Field(Shell(Suite.window), app: Chrome.chrome, english: words == .english,
                          selected: selected ? Chrome.selected : nil) { $0.selectionReadsWait = true }
        Chrome.at(field)
        #expect(field.host.composer.selectionPending, "the premise: a read goes on")
        if !command.isEmpty { field.type(command + " ") }
        words.type(field)
        #expect(field.host.composer.selectionPending, "typing ended the read: \(Rows.shown(field))")
        return field
    }

    @Test(arguments: Words.allCases)
    func withAnEmptyRangeToldTheWindowsRowIsFirstAtOnceAndReturnAsksWithIt(words: Words) async {
        let usual = Field(Shell(Suite.window), app: Chrome.chrome, english: words == .english)
        usual.press(FakeHost.at)
        words.type(usual)
        let field = Self.reading(words, selected: false)
        #expect(Rows.secondIndex(field) != nil && Rows.texts(field) == Rows.texts(usual), "at once: \(Rows.shown(field))")
        await words.pointAtTheWindow(usual)
        await words.pointAtTheWindow(field)
        #expect(field.host.composer.selectionPending, "\(Rows.shown(field))")
        #expect(Rows.secondIndex(field) == 0 && Rows.highlighted(field) == Rows.second, "\(Rows.shown(field))")
        #expect(Rows.texts(field) == Rows.texts(usual), "reading: \(Rows.shown(field)); without a read: \(Rows.shown(usual))")
        field.press(FakeHost.enter)
        field.host.answerFieldReads()
        let sent = await Rows.sent(field)
        #expect(sent?.contains(Rows.windowLine) == true, "\(sent ?? "nothing sent")")
        await field.wait(0.5)
        #expect(field.model.requests.count == 1, "\(field.model.requests.count) requests")
        #expect(field.host.document.isEmpty, "\(field.host.document)")
    }

    @Test(arguments: Words.allCases)
    func withATextSelectedTheWindowsRowIsNotOfferedAndReturnAsksAboutTheText(words: Words) async {
        let field = Self.reading(words, selected: true)
        await field.wait(Rows.quiet)
        #expect(!Rows.everShownSecond(field), "offered while reading: \(Rows.shown(field))")
        #expect(field.shell.reads == 0, "the window was read")
        field.press(FakeHost.enter)
        field.host.answerFieldReads()
        _ = await Rows.sent(field)
        await field.wait(0.5)
        #expect(field.model.requests.count == 1 && Chrome.sentTheSelection(field), "\(Rows.prompts(field))")
        #expect(!Rows.sentTheWindow(field) && !Rows.everShownSecond(field), "\(Rows.prompts(field))")
        #expect(field.host.document == Chrome.selected)
    }

    @Test(arguments: [Rows.plain, Rows.second])
    func aClickedRowOfTheQuestionsDraftIsDoneAtOnceAndTheLateAnswerLeavesItAlone(row: String) async throws {
        let field = Self.reading(.english, selected: false, command: "question")
        let index = try #require(Rows.index(of: row, in: field), "no \"\(row)\" row: \(Rows.shown(field))")
        field.host.send(.pick(index))
        let sent = await Rows.sent(field)
        #expect(sent != nil, "the click waited for the read: \(Rows.shown(field))")
        #expect(sent?.contains(Rows.windowLine) == (row == Rows.second), "\(sent ?? "nothing sent")")
        let (draft, panel) = (field.host.composer.draft, field.host.panel)
        field.host.selection = nil
        for id in field.host.selectionReads { field.host.send(.selection(Composer.Selection(text: Chrome.selected), id: id)) }
        field.host.answerFieldReads()
        await field.wait(0.5)
        #expect(field.model.requests.count == 1, "\(Rows.prompts(field))")
        #expect(field.host.composer.selection == nil && field.host.composer.isLevelTwo, "the late answer touched the request")
        #expect(field.host.composer.draft == draft && field.host.document.isEmpty && panel != nil && field.host.panel != nil)
    }
}
