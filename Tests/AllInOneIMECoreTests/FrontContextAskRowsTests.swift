import AllInOneIMETestSupport
import Foundation
import Testing
@testable import AllInOneIMECore

struct FrontContextAskRowsTests {
    typealias Effect = Composer.Effect
    let at = KeyEvent(keyCode: 0x13, characters: "@", charactersIgnoringModifiers: "@", modifiers: .shift)
    let tab = KeyEvent(keyCode: VirtualKey.tab, characters: "\t")
    let controlV = KeyEvent(keyCode: 0x09, characters: "\u{16}", charactersIgnoringModifiers: "v", modifiers: .control)
    let slack = FrontContext(app: "Slack", source: .conversation(name: "general", messages: ["Alice: lunch at 12?", "Bob: ok"]))
    let later = FrontContext(app: "Slack", source: .conversation(name: "general", messages: ["Alice: lunch at 12?", "Bob: ok",
                                                                                             "Carol: me too"]))
    let ask = OneAt.Action.write(.question)
    let withFront = OneAt.Action.askFront
    let improve = OneAt.Action.write(.improve)
    let translate = OneAt.Action.write(.translate)

    func composer(reads: Bool = true, mode: Language = .english) -> Composer {
        let engine = FakeEngine()
        engine.dictionary["zongjiexia"] = ["总结下"]
        engine.dictionary["zongjiezhege"] = ["总结这个"]
        engine.dictionary["zongjiexiazhege"] = ["总结下这个"]
        engine.dictionary["deyaodian"] = ["的要点"]
        engine.dictionary["zhejiadiandecaihenhaochi"] = ["这家店的菜很好吃"]
        engine.dictionary["zhegeshishenme"] = ["这个是什么"]
        let c = Composer(engine: engine, actionKey: .enter)
        c.setInputMode(mode)
        c.commands = Command.catalog([])
        c.readsFrontContext = { reads }
        return c
    }

    @discardableResult
    func type(_ text: String, _ c: Composer) -> [Effect] {
        text.flatMap { c.handleKeyDown($0 == " " ? spaceKey : k(String($0))).effects }
    }

    @discardableResult
    func write(pinyin letters: String, _ c: Composer) -> [Effect] {
        type(letters, c) + c.handleKeyDown(spaceKey).effects
    }

    func asks(_ effects: [Effect]) -> [Int] {
        effects.compactMap { if case let .readFrontContext(id) = $0 { id } else { nil } }
    }

    func pauses(_ effects: [Effect]) -> [Int] {
        effects.compactMap { if case let .frontPause(id) = $0 { id } else { nil } }
    }

    func started(_ effects: [Effect]) -> (Command, String)? {
        for effect in effects {
            switch effect {
            case let .startCommand(command, input, _): return (command, input)
            case let .startConversion(input, _): return (.translate, input)
            default: continue
            }
        }
        return nil
    }

    func pause(after effects: [Effect], _ c: Composer) throws -> Int {
        let id = try #require(pauses(effects).last, "no pause waited for: \(effects)")
        return try #require(asks(c.frontPaused(id: id)).first, "no read after the pause")
    }

    func withContext(_ typed: String, _ front: FrontContext, _ c: Composer) -> String {
        Prompt.withFrontContext(typed, front, limit: FrontContext.limit(c.provider))
    }

    func panel(_ c: Composer, _ language: String = "en") -> PanelModel {
        PanelPresenter(config: .default, language: language).model(for: c)
    }

    func row(_ text: String, in model: PanelModel) -> PanelModel.Row? { model.rows.first { $0.text == text } }

    func optionDigit(_ n: Int) -> KeyEvent {
        let codes: [UInt16] = [0x12, 0x13, 0x14, 0x15, 0x17, 0x16, 0x1A, 0x1C, 0x19]
        return KeyEvent(keyCode: codes[n - 1], characters: String(n), charactersIgnoringModifiers: String(n), modifiers: .option)
    }

    func highlight(_ action: OneAt.Action, _ c: Composer) throws {
        let index = try #require(c.oneAtRows.firstIndex(of: action), "\(c.oneAtRows)")
        while c.oneAtHighlighted < index { _ = c.handleKeyDown(downKey) }
    }

    final class Clock {
        var now = Date(timeIntervalSince1970: 1_800_000_000)
    }

    func clocked(_ c: Composer) -> Clock {
        let clock = Clock()
        c.now = { clock.now }
        return clock
    }

    @Test func noPointerTheRowsKeepTheirOrderTheSecondRightAfterAskAI() throws {
        let c = composer(mode: .chinese)
        _ = c.handleKeyDown(at)
        let effects = write(pinyin: "zongjiexia", c)
        #expect(c.draft == "@总结下" && c.oneAtRows == [ask, withFront, translate, improve], "\(c.oneAtRows)")
        #expect(c.oneAtHighlighted == 0)
        #expect(row("Ask AI · with what's in front", in: panel(c))?.comment == "Reading…")
        let id = try pause(after: effects, c)
        _ = c.frontContextRead(slack, id: id)
        #expect(c.oneAtRows == [ask, withFront, translate, improve] && c.oneAtHighlighted == 0, "\(c.oneAtRows)")
        let model = panel(c)
        #expect(row("Ask AI · with what's in front", in: model)?.comment == "Slack: conversation, 2 messages", "\(model.rows)")
        #expect(row("Ask AI", in: model)?.comment == "Only what you typed · @question", "\(model.rows)")
        let zh = panel(c, "zh-Hans")
        #expect(row("问 AI · 带上眼前的内容", in: zh)?.comment == "Slack：对话，2 条消息", "\(zh.rows)")
        #expect(zh.highlighted == 0 && zh.rows.map(\.text).prefix(2) == ["问 AI", "问 AI · 带上眼前的内容"], "\(zh.rows)")
        #expect(model.header.isEmpty && c.attachment == nil)
    }

    @Test func aPointerPutsTheRowWithWhatIsInFrontFirst() throws {
        let c = composer(mode: .chinese)
        _ = c.handleKeyDown(at)
        let effects = write(pinyin: "zongjiezhege", c)
        #expect(c.oneAtRows == [withFront, ask, translate, improve] && c.oneAtHighlighted == 0, "\(c.oneAtRows)")
        _ = c.frontContextRead(slack, id: try pause(after: effects, c))
        #expect(c.oneAtRows == [withFront, ask, translate, improve] && c.oneAtHighlighted == 0, "\(c.oneAtRows)")
        #expect(panel(c).rows.first?.text == "Ask AI · with what's in front" && panel(c).highlighted == 0)
    }

    @Test func theOwnersRequestTakesTheWindowWithOneKey() throws {
        let c = composer(mode: .chinese)
        _ = c.handleKeyDown(at)
        let effects = write(pinyin: "zongjiexiazhege", c)
        #expect(c.draft == "@总结下这个" && c.oneAtRows == [withFront, ask, translate, improve], "\(c.oneAtRows)")
        #expect(c.oneAtHighlighted == 0 && panel(c, "zh-Hans").rows.prefix(2).map(\.text) == ["问 AI · 带上眼前的内容", "问 AI"])
        _ = c.frontContextRead(slack, id: try pause(after: effects, c))
        let (command, input) = try #require(started(c.handleKeyDown(enterKey).effects))
        #expect(command == .question && input == withContext("总结下这个", slack, c))
    }

    @Test func aSpacedPointerCountsAfterThePause() throws {
        let c = composer()
        _ = c.handleKeyDown(at)
        let effects = type("summarize this", c)
        #expect(c.oneAtRows == [ask, withFront, translate, improve], "still being typed: \(c.oneAtRows)")
        _ = try pause(after: effects, c)
        #expect(c.oneAtRows == [withFront, ask, translate, improve], "after the pause: \(c.oneAtRows)")
    }

    @Test func aQuestionPutsAskAIFirstTheSecondRowNext() {
        let c = composer()
        _ = c.handleKeyDown(at)
        type("what is the capital of France", c)
        #expect(c.oneAtRows == [ask, withFront, translate, improve] && c.oneAtHighlighted == 0, "\(c.oneAtRows)")
        let pointed = composer(mode: .chinese)
        _ = pointed.handleKeyDown(at)
        write(pinyin: "zhegeshishenme", pointed)
        #expect(pointed.oneAtRows.prefix(2) == [withFront, ask], "\(pointed.oneAtRows)")
    }

    @Test func japaneseTextPutsAskAIFirstThenTranslate() {
        let c = composer()
        _ = c.handleKeyDown(at)
        type("東京駅で待ってます", c)
        #expect(c.draft == "@東京駅で待ってます" && c.oneAtRows == [ask, withFront, translate, improve], "\(c.oneAtRows)")
        #expect(c.oneAtHighlighted == 0)
    }

    @Test func anOrdinarySentencePutsAskAIFirstThenTheWritingActions() {
        let statement = composer(mode: .chinese)
        _ = statement.handleKeyDown(at)
        write(pinyin: "zhejiadiandecaihenhaochi", statement)
        #expect(statement.oneAtRows == [ask, withFront, translate, improve], "\(statement.oneAtRows)")
        #expect(statement.oneAtHighlighted == 0)
        let polish = CustomCommand(name: "polish", type: .prompt, summary: "Polish", prompt: "Polish it.")
        let learned = composer(mode: .chinese)
        learned.commands = Command.catalog([polish])
        learned.appInUse = { "com.example.notes" }
        learned.commandUsage.record("polish", in: "com.example.notes")
        _ = learned.handleKeyDown(at)
        write(pinyin: "zhejiadiandecaihenhaochi", learned)
        #expect(learned.oneAtRows.map(\.id) == ["write:question", "askFront", "write:polish", "write:translate", "write:improve"],
                "\(learned.oneAtRows.map(\.id))")
    }

    @Test func aSumOrACommandsLettersKeepTheirRowFirst() {
        let sum = composer()
        _ = sum.handleKeyDown(at)
        type("3 * 7", sum)
        #expect(sum.oneAtRows.first == .value("21") && sum.oneAtHighlighted == 0, "\(sum.oneAtRows)")
        #expect(sum.oneAtRows.suffix(2) == [ask, withFront], "\(sum.oneAtRows)")
        let name = composer()
        _ = name.handleKeyDown(at)
        type("transl", name)
        #expect(name.oneAtRows.first == .command(.translate), "\(name.oneAtRows)")
    }

    @Test func aScopedPageNamesItsThreadOrPane() throws {
        for pane in [false, true] {
            let page = FrontContext(app: "Chrome", source: .page(PageContext(url: "https://mail.example.com", title: "Inbox",
                                                                             visible: "the whole page", thread: "Ann: lunch?",
                                                                             threadPane: pane, scoped: true)))
            let c = composer(mode: .chinese)
            _ = c.handleKeyDown(at)
            _ = c.frontContextRead(page, id: try pause(after: write(pinyin: "zongjiezhege", c), c))
            let (en, zh) = (panel(c).rows.first?.comment, panel(c, "zh-Hans").rows.first?.comment)
            #expect(en == (pane ? "Page: Inbox · this pane" : "Page: Inbox · this thread"), "\(String(describing: en))")
            #expect(zh == (pane ? "网页：Inbox · 这一栏" : "网页：Inbox · 这段对话"), "\(String(describing: zh))")
            let (_, input) = try #require(started(c.handleKeyDown(enterKey).effects))
            #expect(input.contains("Ann: lunch?") && !input.contains("the whole page"), "\(input)")
        }
    }

    @Test func oneKeySendsWithTheWindow() throws {
        let c = composer(mode: .chinese)
        _ = c.handleKeyDown(at)
        let effects = write(pinyin: "zongjiezhege", c)
        _ = c.frontContextRead(slack, id: try pause(after: effects, c))
        let sent = c.handleKeyDown(enterKey).effects
        let (command, input) = try #require(started(sent), "\(sent)")
        #expect(command == .question && input == withContext("总结这个", slack, c))
        #expect(sent.contains(.commandUsed("question")), "a with-context ask counts as Ask AI")
        #expect(!sent.contains(.notice(FrontContext.sendAgain(InterfaceWords(language: c.messages.language)))))
    }

    @Test func thePlainRowSendsOnlyWhatWasTyped() throws {
        let c = composer(mode: .chinese)
        _ = c.handleKeyDown(at)
        let effects = write(pinyin: "zongjiezhege", c)
        _ = c.frontContextRead(slack, id: try pause(after: effects, c))
        _ = c.handleKeyDown(downKey)
        #expect(c.oneAtRows[c.oneAtHighlighted] == ask)
        let sent = c.handleKeyDown(enterKey).effects
        let (command, input) = try #require(started(sent))
        #expect(command == .question && input == "总结这个" && !input.contains("Alice"))
        #expect(sent.contains(.commandUsed("question")))
    }

    @Test func theRowsDigitAndAClickPickIt() throws {
        for click in [false, true] {
            let c = composer(mode: .chinese)
            _ = c.handleKeyDown(at)
            let effects = write(pinyin: "zongjiexia", c)
            _ = c.frontContextRead(slack, id: try pause(after: effects, c))
            let index = try #require(c.oneAtRows.firstIndex(of: withFront))
            #expect(index == 1, "\(c.oneAtRows)")
            if !click { #expect(started(c.handleKeyDown(optionDigit(index + 1)).effects) == nil, "the first lists the rows") }
            let sent = click ? c.choose(index: index) : c.handleKeyDown(optionDigit(index + 1)).effects
            let (command, input) = try #require(started(sent), "click: \(click): \(sent)")
            #expect(command == .question && input == withContext("总结下", slack, c))
        }
    }

    @Test func tabDoesTheRow() throws {
        let c = composer(mode: .chinese)
        _ = c.handleKeyDown(at)
        let effects = write(pinyin: "zongjiezhege", c)
        _ = c.frontContextRead(slack, id: try pause(after: effects, c))
        let (_, input) = try #require(started(c.handleKeyDown(tab).effects))
        #expect(input == withContext("总结这个", slack, c))
    }

    @Test func pickedWhileReadingItWaitsThenSends() throws {
        let c = composer(mode: .chinese)
        _ = c.handleKeyDown(at)
        write(pinyin: "zongjiezhege", c)
        let pressed = c.handleKeyDown(enterKey).effects
        let id = try #require(asks(pressed).first, "the read starts at the key: \(pressed)")
        #expect(started(pressed) == nil && c.oneAt != nil && c.draft == "@总结这个")
        #expect(row("Ask AI · with what's in front", in: panel(c))?.comment == "Reading…")
        let read = c.frontContextRead(slack, id: id)
        let (command, input) = try #require(started(read), "\(read)")
        #expect(command == .question && input == withContext("总结这个", slack, c))
    }

    @Test func pickedWhileThePausesReadRunsItWaitsForIt() throws {
        let c = composer(mode: .chinese)
        _ = c.handleKeyDown(at)
        let id = try pause(after: write(pinyin: "zongjiezhege", c), c)
        let pressed = c.handleKeyDown(enterKey).effects
        #expect(asks(pressed).isEmpty && started(pressed) == nil)
        #expect(started(c.frontContextRead(slack, id: id)) != nil)
    }

    @Test func anEditWithinTenSecondsKeepsTheRead() throws {
        let c = composer(mode: .chinese)
        let clock = clocked(c)
        _ = c.handleKeyDown(at)
        _ = c.frontContextRead(slack, id: try pause(after: write(pinyin: "zongjiezhege", c), c))
        clock.now += 9
        let typed = write(pinyin: "deyaodian", c)
        #expect(c.draft == "@总结这个的要点" && asks(typed).isEmpty)
        if let id = pauses(typed).last { #expect(asks(c.frontPaused(id: id)).isEmpty, "the pause reads nothing") }
        #expect(row("Ask AI · with what's in front", in: panel(c))?.comment == "Slack: conversation, 2 messages")
        try highlight(withFront, c)
        let pressed = c.handleKeyDown(enterKey).effects
        let (_, input) = try #require(started(pressed), "\(pressed)")
        #expect(input == withContext("总结这个的要点", slack, c) && asks(pressed).isEmpty)
    }

    @Test func typingOnAfterTenSecondsReadsAgainOnThePause() throws {
        let c = composer(mode: .chinese)
        let clock = clocked(c)
        _ = c.handleKeyDown(at)
        _ = c.frontContextRead(slack, id: try pause(after: write(pinyin: "zongjiezhege", c), c))
        clock.now += 10
        let id = try pause(after: write(pinyin: "deyaodian", c), c)
        #expect(row("Ask AI · with what's in front", in: panel(c))?.comment == "Reading…")
        _ = c.frontContextRead(later, id: id)
        try highlight(withFront, c)
        let (_, input) = try #require(started(c.handleKeyDown(enterKey).effects))
        #expect(input == withContext("总结这个的要点", later, c) && input.contains("Carol: me too"))
    }

    @Test func theActionKeyReadsAgainOnlyAfterTenSeconds() throws {
        let c = composer(mode: .chinese)
        let clock = clocked(c)
        _ = c.handleKeyDown(at)
        _ = c.frontContextRead(slack, id: try pause(after: write(pinyin: "zongjiezhege", c), c))
        clock.now += 11
        let pressed = c.handleKeyDown(enterKey).effects
        let id = try #require(asks(pressed).first, "read again at the key: \(pressed)")
        #expect(started(pressed) == nil && row("Ask AI · with what's in front", in: panel(c))?.comment == "Reading…")
        let (_, input) = try #require(started(c.frontContextRead(later, id: id)))
        #expect(input == withContext("总结这个", later, c))
    }

    @Test func anotherAppReadsAgain() throws {
        let c = composer(mode: .chinese)
        var app = "com.tinyspeck.slackmacgap"
        c.appInUse = { app }
        _ = c.handleKeyDown(at)
        _ = c.frontContextRead(slack, id: try pause(after: write(pinyin: "zongjiezhege", c), c))
        app = "com.apple.mail"
        let pressed = c.handleKeyDown(enterKey).effects
        let id = try #require(asks(pressed).first, "\(pressed)")
        #expect(started(pressed) == nil)
        let (_, input) = try #require(started(c.frontContextRead(later, id: id)))
        #expect(input == withContext("总结这个", later, c))
    }

    @Test func pickedThenEditedSendsNothing() throws {
        let c = composer(mode: .chinese)
        _ = c.handleKeyDown(at)
        write(pinyin: "zongjiezhege", c)
        let id = try #require(asks(c.handleKeyDown(enterKey).effects).first)
        _ = c.handleKeyDown(backspaceKey)
        let read = c.frontContextRead(slack, id: id)
        #expect(started(read) == nil && c.oneAt != nil && c.draft == "@总结这", "\(read)")
    }

    @Test func pickedThenMovedSendsNothing() throws {
        let c = composer(mode: .chinese)
        _ = c.handleKeyDown(at)
        write(pinyin: "zongjiezhege", c)
        let id = try #require(asks(c.handleKeyDown(enterKey).effects).first)
        _ = c.handleKeyDown(downKey)
        #expect(started(c.frontContextRead(slack, id: id)) == nil)
    }

    @Test func aTimeoutDimsTheRow() throws {
        let c = composer(mode: .chinese)
        _ = c.handleKeyDown(at)
        write(pinyin: "zongjiezhege", c)
        let id = try #require(asks(c.handleKeyDown(enterKey).effects).first)
        let failed = c.frontContextFailed("too long", id: id)
        #expect(started(failed) == nil && !c.startsWhenFrontRead)
        #expect(c.oneAtRows.prefix(2) == [withFront, ask] && c.oneAtHighlighted == 0 && c.aheadUnreadable, "\(c.oneAtRows)")
        #expect(started(c.handleKeyDown(enterKey).effects) == nil)
        _ = c.handleKeyDown(downKey)
        let (_, input) = try #require(started(c.handleKeyDown(enterKey).effects))
        #expect(input == "总结这个")
        let quiet = composer(mode: .chinese)
        _ = quiet.handleKeyDown(at)
        let read = try pause(after: write(pinyin: "zongjiexia", quiet), quiet)
        _ = quiet.frontContextFailed("too long", id: read)
        #expect(quiet.oneAtRows == [ask, withFront, translate, improve] && quiet.aheadUnreadable, "\(quiet.oneAtRows)")
    }

    @Test func nothingReadableDimsTheRowInItsPlace() throws {
        let line = FrontContext.cantRead(InterfaceWords(language: "en"))
        for (letters, pointed) in [("zongjiexia", false), ("zongjiezhege", true)] {
            for answer in [nil, FrontContext(app: "WeChat", source: .window(title: "WeChat", lines: []))] {
                let c = composer(mode: .chinese)
                _ = c.handleKeyDown(at)
                let id = try pause(after: write(pinyin: letters, c), c)
                let rows = c.oneAtRows
                _ = c.frontContextRead(answer, id: id)
                let shown = answer == nil ? "Can't read this app" : "Nothing in this window"
                #expect(c.oneAtRows == rows && c.oneAtRows.contains(withFront) && c.aheadUnreadable, "\(c.oneAtRows)")
                let model = panel(c)
                #expect(row("Ask AI · with what's in front", in: model)?.comment == shown, "\(model.rows)")
                #expect((model.statusText?.contains(answer == nil ? line : shown) ?? false) == pointed, "\(String(describing: model.statusText))")
                #expect(pauses(type("a", c)).isEmpty && c.oneAtRows.contains(withFront))
            }
        }
    }

    @Test func aSelectionOrAnAttachmentHasNoSecondRow() throws {
        let selected = composer()
        selected.readSelection = { .init(text: "hello there") }
        _ = selected.handleKeyDown(at)
        let effects = type("explain", selected)
        #expect(!selected.oneAtRows.contains(withFront) && pauses(effects).isEmpty && asks(effects).isEmpty)
        let pasted = composer()
        _ = pasted.handleKeyDown(at)
        type("what", pasted)
        guard case let .readClipboard(id)? = pasted.handleKeyDown(controlV).effects.last,
              case let .recognizeText(_, recognition)? = pasted.pasted(.image(Data([1, 2, 3])), id: id).last else {
            Issue.record("no screenshot read")
            return
        }
        _ = pasted.recognized(ScreenText(transcript: ChatTranscript(messages: [.init(speaker: .unknown, text: "Error 42")],
                                                                    labelled: false)), id: recognition)
        let more = type(" is it", pasted)
        #expect(!pasted.oneAtRows.contains(withFront) && pasted.oneAtRows.first == ask && asks(more).isEmpty)
    }

    @Test func theSwitchOffSecureInputOrNoAIReadNothing() {
        let off = composer(reads: false)
        let secure = composer()
        secure.secureInputActive = { true }
        let noAI = composer()
        noAI.aiAllowed = { false }
        let on = composer()
        _ = on.handleKeyDown(at)
        type("summarize this", on)
        for c in [off, secure, noAI] {
            _ = c.handleKeyDown(at)
            let typed = type("summarize this", c)
            #expect(!c.oneAtRows.contains(withFront))
            if c === off {
                #expect(c.oneAtRows == on.oneAtRows.filter { $0 != withFront }, "one order, the switch on or off: \(c.oneAtRows)")
            }
            let effects = typed + c.handleKeyDown(enterKey).effects
            #expect(pauses(effects).isEmpty && asks(effects).isEmpty, "\(effects)")
        }
    }

    @Test func readOncePerPauseNotPerKey() throws {
        let c = composer()
        _ = c.handleKeyDown(at)
        let effects = type("summarize briefly", c)
        #expect(asks(effects).isEmpty && pauses(effects).count > 1)
        let ids = pauses(effects)
        #expect(asks(c.frontPaused(id: ids[0])).isEmpty, "an earlier pause ends unheard")
        let id = try #require(asks(c.frontPaused(id: ids[ids.count - 1])).first)
        #expect(asks(c.frontPaused(id: ids[ids.count - 1])).isEmpty, "once")
        let typedOn = type(" please", c)
        let again = try #require(pauses(typedOn).last)
        #expect(asks(c.frontPaused(id: again)).isEmpty, "one read at a time")
        let answered = c.frontContextRead(slack, id: id)
        #expect(asks(answered).isEmpty, "the read just in stands for the text typed on: \(answered)")
        let more = type(" now", c)
        let next = try #require(pauses(more).last)
        #expect(asks(more).isEmpty && asks(c.frontPaused(id: next)).isEmpty)
    }

    @Test func atQuestionOffersTheTwoRows() throws {
        let c = composer()
        var effects = c.handleKeyDown(at).effects
        effects += type("question", c) + c.handleKeyDown(tab).effects
        effects += type("summarize briefly", c)
        #expect(c.draftCommand == .question)
        #expect(panel(c).rows.map(\.text) == ["Ask AI", "Ask AI · with what's in front"], "\(panel(c).rows)")
        #expect(panel(c).highlighted == 0)
        _ = c.frontContextRead(slack, id: try pause(after: effects, c))
        #expect(panel(c).rows.last?.comment == "Slack: conversation, 2 messages")
        _ = c.handleKeyDown(downKey)
        #expect(panel(c).highlighted == 1)
        let (command, input) = try #require(started(c.handleKeyDown(enterKey).effects))
        #expect(command == .question && input == withContext("summarize briefly", slack, c))
    }

    @Test func atQuestionWithAPointerSendsWithTheWindowAtOnce() throws {
        let c = composer(mode: .chinese)
        var effects = c.handleKeyDown(at).effects
        effects += type("question", c) + c.handleKeyDown(tab).effects
        effects += write(pinyin: "zongjiezhege", c)
        #expect(panel(c).rows.first?.text == "Ask AI · with what's in front" && panel(c).highlighted == 0)
        _ = c.frontContextRead(slack, id: try pause(after: effects, c))
        let (_, input) = try #require(started(c.handleKeyDown(enterKey).effects))
        #expect(input == withContext("总结这个", slack, c))
    }

    @Test func atQuestionWithNothingTypedHasNoRows() {
        let c = composer()
        let effects = c.handleKeyDown(at).effects + type("question", c) + c.handleKeyDown(tab).effects
        #expect(panel(c).rows.isEmpty && pauses(effects).isEmpty)
    }

    @Test func translateImproveAndReplyAreAsBefore() {
        for command in ["translate", "improve", "reply"] {
            let c = composer()
            var effects = c.handleKeyDown(at).effects
            effects += type(command, c) + c.handleKeyDown(tab).effects
            effects += type("this?", c)
            #expect(asks(effects).count == 1 && c.attachment == .front(.reading), "@\(command)")
            #expect(SessionText.attachmentHeader(c, language: "en") == ["Reading…"])
            let plain = composer()
            var none = plain.handleKeyDown(at).effects
            none += type(command, plain) + plain.handleKeyDown(tab).effects
            none += type("hello world", plain)
            if command == "reply" {
                #expect(asks(none).count == 1 && plain.attachment == .front(.reading), "@\(command)")
            } else {
                #expect(asks(none).isEmpty && pauses(none).isEmpty && plain.attachment == nil, "@\(command)")
            }
        }
    }

    @Test func otherRowsNeverTakeTheWindow() throws {
        let c = composer(mode: .chinese)
        _ = c.handleKeyDown(at)
        let effects = write(pinyin: "zongjiezhege", c)
        _ = c.frontContextRead(slack, id: try pause(after: effects, c))
        let rows = c.oneAtRows
        let translate = try #require(rows.firstIndex(of: .write(.translate)), "\(rows)")
        for _ in 0..<translate { _ = c.handleKeyDown(downKey) }
        let sent = c.handleKeyDown(enterKey).effects
        let (command, input) = try #require(started(sent), "\(sent)")
        #expect(command == .translate && input == "总结这个" && asks(sent).isEmpty)
    }

    @MainActor
    @Test func voiceOverSaysTheRowWithItsComment() throws {
        let c = composer(mode: .chinese)
        _ = c.handleKeyDown(at)
        _ = c.frontContextRead(slack, id: try pause(after: write(pinyin: "zongjiezhege", c), c))
        let model = panel(c)
        let first = try #require(model.rows.first)
        #if canImport(AppKit)
        #expect(PanelAccessibility.label(first).contains("Ask AI · with what's in front Slack: conversation, 2 messages"))
        #endif
        #expect(first.comment == "Slack: conversation, 2 messages")
    }

    @Test func theSessionReadsOnThePauseNeverInAPasswordField() throws {
        for password in [false, true] {
            let asked = Locked(initialState: 0)
            var services = SessionServices(loadSettings: { Config.default })
            let read = slack
            services.frontContext = { _ in
                { @Sendable in
                    asked.withLock { $0 += 1 }
                    return read
                }
            }
            services.frontPause = 0.05
            let host = FakeHost(services: services)
            host.passwordField = password
            host.focus()
            host.composer.setInputMode(.english)
            host.type("@summarize briefly")
            if password {
                _ = host.settle(timeout: 0.5) { false }
                let second = ["Ask AI · with what's in front", "问 AI · 带上眼前的内容"]
                #expect(asked.withLock { $0 } == 0 && !(host.panel?.rows.contains { second.contains($0.text) } ?? false))
                continue
            }
            let named = ["Slack: conversation, 2 messages", "Slack：对话，2 条消息"]
            #expect(host.settle { host.panel?.rows.contains { named.contains($0.comment) } == true })
            #expect(asked.withLock { $0 } == 1)
        }
    }

    @Test func aShellWithNoReaderListsNoSecondRow() {
        let host = FakeHost(services: SessionServices(loadSettings: { Config.default }))
        host.focus()
        host.composer.setInputMode(.english)
        host.type("@summarize this")
        #expect(!host.composer.oneAtRows.contains(withFront) && host.composer.oneAtRows.first == ask, "\(host.composer.oneAtRows)")
        #expect(!(host.panel?.rows.contains { $0.text == "Ask AI · with what's in front" } ?? true))
    }

    @Test func theSessionReadsOnceARequestWithinTenSeconds() async throws {
        let asked = Locked(initialState: 0)
        var services = SessionServices(loadSettings: { Config.default })
        let read = slack
        services.frontContext = { _ in
            { @Sendable in
                asked.withLock { $0 += 1 }
                return read
            }
        }
        services.frontPause = 0.05
        let host = FakeHost(services: services)
        _ = clocked(host.composer)
        host.focus()
        host.composer.setInputMode(.english)
        host.type("@summarize it")
        #expect(await host.settled { host.composer.aheadContext != nil })
        host.composer.replyState.ahead.read?.id = -1
        for word in [" the", " thread", " briefly"] {
            host.type(word)
            #expect(await host.settled {
                host.composer.replyState.ahead.paused == host.composer.askText && host.composer.replyState.ahead.reading == nil
            }, "the pause after \(word) wasn't handled")
        }
        #expect(asked.withLock { $0 } == 1, "read once: \(asked.withLock { $0 })")
        let index = try #require(host.composer.oneAtRows.firstIndex(of: withFront))
        while host.composer.oneAtHighlighted < index { host.press(FakeHost.down) }
        host.press(FakeHost.enter)
        #expect(await host.settled { host.composer.isLevelTwo })
        #expect(asked.withLock { $0 } == 1)
    }
}
