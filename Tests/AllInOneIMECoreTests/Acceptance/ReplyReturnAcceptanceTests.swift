import AllInOneIMETestSupport
import Foundation
import Testing
@testable import AllInOneIMECore

private struct ReplyReturnRig {
    enum Kind: String, CaseIterable, Sendable { case reply, edit }

    static let at = KeyEvent(keyCode: 0x13, characters: "@", charactersIgnoringModifiers: "@", modifiers: .shift)
    static let tab = KeyEvent(keyCode: VirtualKey.tab, characters: "\t")
    static let keypad = KeyEvent(keyCode: VirtualKey.keypadEnter, characters: "\u{3}")
    static let shiftReturn = KeyEvent(keyCode: VirtualKey.returnKey, characters: "\r", modifiers: .shift)
    static let held = KeyEvent(keyCode: VirtualKey.returnKey, characters: "\r", isRepeat: true)
    static let answers = ConversionResult(versions: ["One fine day", "Two", "Three"].map { CandidateLine($0) })

    let composer: Composer
    let engine: any PinyinEngine

    init(_ kind: Kind, actionKey: ActionKey = .enter, engine: any PinyinEngine = FakeEngine()) throws {
        self.engine = engine
        composer = Composer(engine: engine, actionKey: .enter)
        composer.inputLanguages = [.chinese, .english, .korean]
        composer.hangulTables = PackData.hangul
        composer.setInputMode(.english)
        let id = try #require(Self.started(kind == .reply ? askForReplies() : askForARewrite()))
        _ = composer.receive(Self.answers, isFinal: true, id: id)
        composer.actionKey = actionKey
        try #require(composer.canRefine && !composer.isQuestionChat)
    }

    private func askForReplies() -> [Composer.Effect] {
        command("reply")
        type("say yes")
        return press(enterKey)
    }

    private func askForARewrite() -> [Composer.Effect] {
        composer.readSelection = { Composer.Selection(text: "it have errors", range: 0..<14) }
        command("i")
        type("formal")
        return press(enterKey)
    }

    private func command(_ name: String) {
        press(Self.at)
        type(name)
        press(Self.tab)
    }

    private static func started(_ effects: [Composer.Effect]) -> Int? {
        effects.lazy.compactMap { if case let .startCommand(_, _, id) = $0 { id } else { nil } }.first
    }

    @discardableResult func press(_ event: KeyEvent) -> [Composer.Effect] { composer.handleKeyDown(event).effects }

    func type(_ text: String) {
        for letter in text { press(letter == " " ? spaceKey : k(String(letter))) }
    }

    func sent(_ effects: [Composer.Effect]) -> (instruction: String?, id: Int)? {
        effects.lazy.compactMap { if case let .startRefine(refinement, id) = $0 { (refinement.turns.last?.instruction, id) } else { nil } }.first
    }

    func sentInstruction(_ event: KeyEvent = enterKey) -> String? {
        let effects = press(event)
        return inserted(effects).isEmpty ? sent(effects)?.instruction : nil
    }

    func panel(_ language: String = "en") -> PanelModel {
        PanelPresenter(config: .default, language: language).model(for: composer)
    }
}

private func inserted(_ effects: [Composer.Effect]) -> [String] {
    commits(effects) + effects.compactMap { if case let .replaceSelection(text, _) = $0 { text } else { nil } }
}

private let replyReturnActionKeys: [ActionKey] = [
    .enter, .optionSpace, .optionTap, .space, .shortcut(KeyShortcut(keyCode: 0x26, modifiers: .command, name: "⌘J")),
]

@Suite(MacTerms())
struct ReplyReturnAcceptanceTests {
    @Test(arguments: ReplyReturnRig.Kind.allCases, replyReturnActionKeys)
    private func returnSendsTheInstruction(_ kind: ReplyReturnRig.Kind, _ actionKey: ActionKey) throws {
        for key in [enterKey, ReplyReturnRig.keypad, ReplyReturnRig.shiftReturn] {
            let rig = try ReplyReturnRig(kind, actionKey: actionKey)
            rig.type("say it is late")
            #expect(rig.sentInstruction(key) == "say it is late", "\(key)")
            #expect(rig.composer.isRefining)
        }
    }

    @Test(arguments: ReplyReturnRig.Kind.allCases, replyReturnActionKeys)
    private func withNothingTypedReturnInsertsTheHighlightedOne(_ kind: ReplyReturnRig.Kind, _ actionKey: ActionKey) throws {
        for key in [enterKey, ReplyReturnRig.keypad] {
            let rig = try ReplyReturnRig(kind, actionKey: actionKey)
            #expect(inserted(rig.press(key)) == ["One fine day"])
        }
        let second = try ReplyReturnRig(kind, actionKey: actionKey)
        second.press(KeyEvent(keyCode: VirtualKey.down, characters: ""))
        #expect(inserted(second.press(enterKey)) == ["Two"])
    }

    @Test(arguments: ReplyReturnRig.Kind.allCases)
    private func spaceDigitsAndShiftReturnAreAsBefore(_ kind: ReplyReturnRig.Kind) throws {
        #expect(inserted(try ReplyReturnRig(kind).press(spaceKey)) == ["One fine day"])
        #expect(inserted(try ReplyReturnRig(kind).press(k("2"))) == ["Two"])
        #expect(!inserted(try ReplyReturnRig(kind).press(ReplyReturnRig.shiftReturn)).contains("One fine day"))
        let typing = try ReplyReturnRig(kind)
        typing.type("in 2 lines")
        #expect(typing.composer.refineText == "in 2 lines")
    }

    @Test(arguments: ReplyReturnRig.Kind.allCases)
    private func escClearsTheInstructionFirst(_ kind: ReplyReturnRig.Kind) throws {
        let rig = try ReplyReturnRig(kind)
        rig.type("shorter")
        rig.press(escKey)
        #expect(rig.composer.phase == .choosing && rig.composer.refineLine == nil)
        #expect(inserted(rig.press(enterKey)) == ["One fine day"])
    }

    @Test(arguments: ReplyReturnRig.Kind.allCases, replyReturnActionKeys)
    private func pinyinNotPickedGoesInAsLettersFirst(_ kind: ReplyReturnRig.Kind, _ actionKey: ActionKey) throws {
        let rig = try ReplyReturnRig(kind, actionKey: actionKey)
        rig.composer.setInputMode(.chinese)
        rig.type("nihao")
        #expect(rig.panel().footer.contains("⏎ letters as typed") && rig.panel().footer.contains("⇧⏎ refine"))
        let first = rig.press(enterKey)
        #expect(inserted(first).isEmpty && rig.sent(first) == nil && rig.composer.refineText == "nihao")
        #expect(rig.sentInstruction() == "nihao")
    }

    @Test(arguments: ReplyReturnRig.Kind.allCases)
    private func zhuyinNotPickedIsNotSentByTheFirstReturn(_ kind: ReplyReturnRig.Kind) throws {
        let rig = try ReplyReturnRig(kind, engine: FollowUpZhuyinTests.ZhuyinKeysEngine())
        rig.composer.setInputMode(.chinese)
        rig.composer.pinyinScheme = .zhuyin
        rig.type("5j/")
        try #require(rig.composer.refineIsComposing)
        let first = rig.press(enterKey)
        #expect(inserted(first).isEmpty && rig.sent(first) == nil && rig.composer.canRefine)
    }

    @Test(arguments: ReplyReturnRig.Kind.allCases)
    private func aKoreanSyllableHalfTypedGoesWithTheInstruction(_ kind: ReplyReturnRig.Kind) throws {
        let rig = try ReplyReturnRig(kind)
        rig.composer.setInputMode(.korean)
        for (letter, code) in [("d", 0x02), ("k", 0x28), ("s", 0x01)] as [(String, UInt16)] {
            rig.press(KeyEvent(keyCode: code, characters: letter))
        }
        #expect(rig.panel().footer.hasPrefix("⏎ refine"))
        #expect(rig.sentInstruction() == "안")
    }

    @Test(arguments: ReplyReturnRig.Kind.allCases)
    private func aHeldReturnSendsOnceAndInsertsNothing(_ kind: ReplyReturnRig.Kind) throws {
        let rig = try ReplyReturnRig(kind)
        rig.type("shorter")
        let id = try #require(rig.sent(rig.press(enterKey))?.id)
        #expect(rig.press(ReplyReturnRig.held).isEmpty)
        _ = rig.composer.receive(ReplyReturnRig.answers, isFinal: true, id: id)
        let after = rig.press(ReplyReturnRig.held)
        #expect(inserted(after).isEmpty && rig.sent(after) == nil && rig.composer.phase == .choosing)
    }

    @Test(arguments: ReplyReturnRig.Kind.allCases)
    private func aRefusalKeepsTheInstruction(_ kind: ReplyReturnRig.Kind) throws {
        let rig = try ReplyReturnRig(kind)
        rig.type("shorter")
        rig.composer.aiRefusal = { "no AI here" }
        let effects = rig.press(enterKey)
        #expect(inserted(effects).isEmpty && rig.sent(effects) == nil)
        #expect(rig.composer.refineText == "shorter" && rig.composer.refineError == "no AI here")
        rig.composer.aiRefusal = { nil }
        #expect(rig.sentInstruction() == "shorter")
    }

    @Test(arguments: ReplyReturnRig.Kind.allCases)
    private func aFailedRewriteCanBeSentAgain(_ kind: ReplyReturnRig.Kind) throws {
        let rig = try ReplyReturnRig(kind)
        rig.type("shorter")
        let id = try #require(rig.sent(rig.press(enterKey))?.id)
        _ = rig.composer.fail("offline", id: id)
        #expect(rig.composer.choices.contains { $0.text == "One fine day" })
        #expect(rig.sentInstruction() == "shorter")
    }

    @Test(arguments: ReplyReturnRig.Kind.allCases)
    private func severalRoundsEndWithAnInsert(_ kind: ReplyReturnRig.Kind) throws {
        let rig = try ReplyReturnRig(kind)
        for round in ["shorter", "warmer", "with thanks"] {
            rig.type(round)
            let id = try #require(rig.sent(rig.press(enterKey))?.id)
            _ = rig.composer.receive(ConversionResult(versions: [CandidateLine("after " + round)]), isFinal: true, id: id)
        }
        #expect(rig.composer.refineHistory == ["shorter", "warmer", "with thanks"])
        #expect(inserted(rig.press(enterKey)) == ["after with thanks"])
    }

    @Test(arguments: ReplyReturnRig.Kind.allCases)
    private func theFooterAndTheHintsSayWhatReturnDoes(_ kind: ReplyReturnRig.Kind) throws {
        let rig = try ReplyReturnRig(kind)
        #expect(rig.panel().footer.contains("Type, ⏎ refine") && rig.panel().footer.contains("Space / ⏎ insert"))
        rig.type("shorter")
        for (language, does, inserts) in [("en", "⏎ refine", "insert"), ("zh-Hans", "⏎ 修改", "上屏")] {
            let panel = rig.panel(language)
            #expect(panel.footer.hasPrefix(does) && !panel.footer.contains(inserts) && !panel.footer.contains("⇧"), "\(panel.footer)")
            #expect(panel.hints.first?.key == "⏎" && !panel.hints.contains { $0.text == inserts }, "\(panel.hints)")
        }
    }

    @Test func everyLanguageHasTheNewTexts() throws {
        let data = try Data(contentsOf: InterfaceTextTests.root.appendingPathComponent("Resources/Localizable.xcstrings"))
        for language in ["de", "es", "fr", "ja", "ko", "pt-BR", "zh-Hant"] {
            let table = try StringCatalog.table(language, from: data)
            let footer = try #require(InterfaceText.translate("\("⏎") refine · \("⌫") delete · Esc clear · ↑↓ choose", in: table))
            #expect(footer.hasPrefix("⏎ ") && footer.components(separatedBy: " · ").count == 4 && !footer.contains("⇧"), "\(footer)")
            #expect(table["clear"]?.isEmpty == false)
        }
    }

    @Test func aQuestionsConversationAndAnImproveAreAsBefore() throws {
        for name in ["question", "improve", "translate"] {
            let composer = try conversation(name)
            #expect(inserted(composer.handleKeyDown(ReplyReturnRig.shiftReturn).effects).count == 1, "\(name)")
            let asked = try conversation(name)
            for letter in "again" { _ = asked.handleKeyDown(k(String(letter))) }
            let effects = asked.handleKeyDown(enterKey).effects
            #expect(inserted(effects).isEmpty && asked.isRefining, "\(name): \(effects)")
        }
    }

    private func conversation(_ name: String) throws -> Composer {
        let composer = Composer(engine: FakeEngine(), actionKey: .enter)
        composer.remembersQuestions = false
        composer.setInputMode(.english)
        _ = composer.handleKeyDown(ReplyReturnRig.at)
        for letter in name { _ = composer.handleKeyDown(k(String(letter))) }
        _ = composer.handleKeyDown(ReplyReturnRig.tab)
        for letter in "hello" { _ = composer.handleKeyDown(k(String(letter))) }
        _ = composer.handleKeyDown(enterKey)
        _ = composer.receive(ConversionResult(versions: [CandidateLine("An answer")]), isFinal: true, id: 1)
        try #require(composer.isQuestionChat, "\(name)")
        return composer
    }
}
