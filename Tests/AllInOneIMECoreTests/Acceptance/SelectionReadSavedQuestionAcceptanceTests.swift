import AllInOneIMETestSupport
import Foundation
import Testing
@testable import AllInOneIMECore

@Suite(.serialized, FrontContextOn())
struct SelectionReadSavedQuestionAcceptanceTests {
    typealias Rows = AskRowsRig
    typealias Suite = FrontContextAcceptanceTests

    enum Way: CaseIterable, Sendable {
        case click, optionDigit

        func pick(_ row: Int, _ field: Suite.Field, _ context: FieldContext) {
            if self == .click { field.host.send(.pick(row)) } else { field.host.press(Rows.optionDigit(row + 1), with: context) }
        }
    }

    static let saved = ["bread recipe one", "bread recipe two", "bread recipe three"]

    static func reading(_ told: SelectionReadRig.Told, typed: String) -> Suite.Field {
        let history = QuestionHistory(entries: saved.map { QuestionHistory.Entry(question: $0, answer: "answer to " + $0, date: Date()) })
        let field = Suite.Field(Suite.Shell(Suite.window), app: FollowUpFront078ChromeSelectionAcceptanceTests.chrome, english: true,
                                selected: told == .empty ? nil : SelectionReadRig.selected, history: history) { $0.selectionReadsWait = true }
        field.host.press(FakeHost.at, with: context(field, told, follows: true))
        #expect(field.host.composer.selectionPending, "the premise: a read goes on")
        for character in "question " + typed {
            field.host.press(character == " " ? FakeHost.space : k(String(character)), with: context(field, told, follows: false))
        }
        #expect(field.host.composer.selectionPending && field.host.composer.draftCommand == .question, "\(Rows.shown(field))")
        return field
    }

    static func context(_ field: Suite.Field, _ told: SelectionReadRig.Told, follows: Bool) -> FieldContext {
        var context = field.host.context
        (context.selection, context.selectionFollows) = (nil, follows)
        if told == .untold { context.selectedRange = nil }
        return context
    }

    static func expectOpens(_ question: String, _ told: SelectionReadRig.Told, typed: String, by way: Way) async throws {
        try await withInterfaceLanguage("en") {
            let note = "told \(told), typed \"\(typed)\""
            let field = reading(told, typed: typed)
            let row = try #require(Rows.index(of: question, in: field), "\(note): \(Rows.shown(field))")
            let document = field.host.document
            way.pick(row, field, context(field, told, follows: false))
            expectOpen(question, field, note)
            field.host.answerFieldReads()
            expectOpen(question, field, "\(note), the late answer")
            #expect(field.host.document == document, "\(note): \(field.host.document)")
        }
    }

    static func expectOpen(_ question: String, _ field: Suite.Field, _ note: String) {
        let (draft, isOpen, asked) = (field.host.composer.draft, field.host.composer.isLevelTwo, field.model.requests.count)
        #expect(isOpen && draft == "@question " + question, "\(note): \(draft); \(Rows.shown(field))")
        #expect(asked == 0, "\(note): it asked instead")
    }

    @Test(arguments: saved, ["", "bread recipe"])
    func theQuestionThatWasClickedIsTheOneThatOpens(question: String, typed: String) async throws {
        for told in SelectionReadRig.Told.allCases { try await Self.expectOpens(question, told, typed: typed, by: .click) }
    }

    @Test(arguments: saved)
    func optionDigitOpensTheNumberedQuestion(question: String) async throws {
        try await Self.expectOpens(question, .empty, typed: "bread recipe", by: .optionDigit)
    }

    @Test(arguments: saved, [SelectionReadRig.Told.untold, .notEmpty])
    func optionDigitOpensTheQuestionAlsoWhenItBringsTheAskRows(question: String, told: SelectionReadRig.Told) async throws {
        try await Self.expectOpens(question, told, typed: "bread recipe", by: .optionDigit)
    }

    @Test(arguments: saved.indices, SelectionReadRig.Told.allCases)
    func aDigitWithNothingTypedOpensItsQuestion(index: Int, told: SelectionReadRig.Told) async {
        await withInterfaceLanguage("en") {
            let field = Self.reading(told, typed: "")
            field.host.press(k(String(index + 1)), with: Self.context(field, told, follows: false))
            Self.expectOpen(Self.saved[index], field, "told \(told)")
        }
    }
}
