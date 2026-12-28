import AllInOneIMETestSupport
import Foundation
import Testing
@testable import AllInOneIMECore

@Suite(MacTerms())
struct MagicKeyOneRowAcceptanceTests {
    typealias Rig = SelectionReadRig
    typealias Field = MagicKeyTypingAcceptanceTests.Field

    enum Opening: CaseIterable, Sendable {
        case pause, down, up

        func open(_ field: Field) {
            switch self {
            case .pause: field.pause()
            case .down: field.press(FakeHost.down)
            case .up: field.press(FakeHost.up)
            }
        }
    }

    enum FirstRow: CaseIterable, Sendable {
        case enter, optionOne, click

        func take(_ field: Field) {
            switch self {
            case .enter: field.press(FakeHost.enter)
            case .optionOne: field.press(AskRowsRig.optionDigit(1))
            case .click: field.host.send(.pick(0))
            }
        }
    }

    static func named(_ letters: String = "re", _ magicKey: Rig.MagicKey = .at) throws -> Field {
        let field = Field(magicKey, english: true)
        field.command(letters)
        let rows = field.composer.oneAtRows
        try #require(rows.count > 1 && rows.first == .command(.reply), "the premise: \(rows.map(\.id))")
        return field
    }

    static func expectOneRow(_ field: Field, _ note: String, sourceLocation: SourceLocation = #_sourceLocation) {
        #expect(field.shown.rows.count == 1 && field.shown.highlighted == 0, "\(note): \(field.rows)", sourceLocation: sourceLocation)
    }

    static func done(_ field: Field) -> [String] {
        [field.composer.draft, field.composer.draftCommand?.name ?? "-", field.composer.activeCommand?.name ?? "-", field.host.document]
    }

    @Test(arguments: Rig.MagicKey.allCases, Opening.allCases)
    func inEnglishACommandsFirstLettersShowWhatReturnDoesUntilTheRestIsAskedFor(magicKey: Rig.MagicKey, opening: Opening) async throws {
        try await withInterfaceLanguage("en") {
            let field = Field(magicKey, english: true)
            field.command()
            #expect(field.listOpen, "the magic key alone: \(field.rows)")
            field.host.type("r")
            Self.expectOneRow(field, "r")
            opening.open(field)
            #expect(field.listOpen, "\(opening): \(field.rows)")
            field.host.type("e")
            try #require(field.composer.oneAtRows.count > 1, "the premise: \(field.composer.oneAtRows.map(\.id))")
            Self.expectOneRow(field, "typing on")
            #expect(field.rows == ["reply"], "\(field.rows)")
            #expect(field.host.timerDelays.filter { Field.isPause($0.key) }.values.max() == 0.5, "\(field.host.timerDelays)")
            opening.open(field)
            #expect(field.listOpen, "\(opening) again: \(field.rows)")
            if opening == .down { #expect(field.shown.highlighted == 1, "\(field.rows)") }
            field.expectOnly("re", "nothing runs")
        }
    }

    @Test(arguments: Rig.MagicKey.allCases, FirstRow.allCases)
    func theOneRowIsDoneAtOnce(magicKey: Rig.MagicKey, way: FirstRow) async throws {
        try await withInterfaceLanguage("en") {
            let command = try Self.named("re", magicKey)
            Self.expectOneRow(command, "re")
            way.take(command)
            #expect(command.composer.draftCommand == .reply && command.host.document.isEmpty, "\(command.composer.draft)")

            let sentence = Field(magicKey, english: true)
            sentence.command("good morning")
            Self.expectOneRow(sentence, "good morning")
            way.take(sentence)
            sentence.expectAsked("good morning", "\(way)")
        }
    }

    @Test(arguments: 2...9, ["re", "good morning", "nihao "])
    func anotherNumberOnlyListsTheRest(place: Int, typed: String) async throws {
        try await withInterfaceLanguage("en") {
            let chinese = typed.hasSuffix(" "), field = Field(english: !chinese)
            field.command(typed)
            Self.expectOneRow(field, typed)
            let rows = field.composer.oneAtRows
            try #require(rows.count > 1, "the premise: \(rows.map(\.id))")
            field.press(AskRowsRig.optionDigit(place))
            field.expectOnly(chinese ? "你好" : typed, "⌥\(place)")
            #expect(field.listOpen && field.composer.oneAtRows == rows && field.shown.highlighted == 0, "⌥\(place) lists them: \(field.rows)")
        }
    }

    @Test func aSecondPressPicksTheRowOnScreen() async throws {
        try await withInterfaceLanguage("en") {
            let twice = try Self.named(), clicked = try Self.named()
            twice.press(AskRowsRig.optionDigit(2), AskRowsRig.optionDigit(2))
            clicked.pause()
            let before = Self.done(clicked)
            clicked.host.send(.pick(1))
            #expect(Self.done(clicked) != before, "the premise: the second row was taken: \(before)")
            #expect(Self.done(twice) == Self.done(clicked), "\(Self.done(twice)), clicked \(Self.done(clicked))")
        }
    }

    @Test(arguments: [1, 2, 3])
    func whilePinyinIsComposedANumberPicksTheCandidateThoughTheLettersNameACommand(place: Int) async throws {
        try await withInterfaceLanguage("en") {
            let field = Field(), words = ["热", "惹", "喏"]
            field.engine.dictionary["re"] = words
            field.command("re")
            try #require(field.composer.oneAtRows.first == .command(.reply), "the premise: \(field.composer.oneAtRows.map(\.id))")
            #expect(field.rows == words, "\(field.rows)")
            field.press(AskRowsRig.optionDigit(place))
            field.expectOnly(words[place - 1], "⌥\(place)")
        }
    }

    static func answered() throws -> Field {
        let field = Field()
        field.command("question")
        field.press(FakeHost.tab)
        field.host.type("nihao ")
        field.press(FakeHost.enter)
        try #require(field.host.settle { field.composer.isQuestionChat && field.composer.canRefine }, "\(field.composer.draft)")
        try #require(field.model.requests.count == 1, "the premise: one question was asked")
        return field
    }

    @Test(arguments: [("wo", "我"), ("jintian wo", "今天我")])
    func commandReturnPicksTheWordsOfAFollowUpAndAsksAtOnce(typed: String, words: String) async throws {
        try await withInterfaceLanguage("en") {
            let field = try Self.answered()
            field.host.type(typed)
            try #require(field.composer.engineState.isComposing, "the premise: pinyin not picked yet")
            field.press(Rig.commandReturn)
            #expect(!field.composer.showsHandoff, "it showed where to go on instead")
            field.host.settle(timeout: 5) { field.model.requests.count == 2 }
            let sent = field.model.requests.map { YourNameAcceptanceTests.texts($0).joined(separator: "\n") }
            #expect(sent.count == 2 && sent.last?.contains(words) == true, "\(sent)")
            #expect(field.host.document.isEmpty && field.composer.isQuestionChat, "\(field.host.document)")
        }
    }

    @Test(arguments: ["", "wo "])
    func commandReturnWithNothingComposedShowsWhereToGoOn(typed: String) async throws {
        try await withInterfaceLanguage("en") {
            let field = try Self.answered()
            field.host.type(typed)
            try #require(!field.composer.engineState.isComposing, "the premise: nothing is composed")
            field.press(Rig.commandReturn)
            #expect(field.composer.showsHandoff && field.host.panel?.handoff != nil, "\(field.composer.handoffShown)")
            field.host.settle(timeout: 0.3) { field.model.requests.count > 1 }
            #expect(field.model.requests.count == 1 && field.host.document.isEmpty, "\(field.model.requests.count) requests")
        }
    }
}
