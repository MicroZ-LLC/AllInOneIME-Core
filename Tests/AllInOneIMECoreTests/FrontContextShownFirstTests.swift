import AllInOneIMETestSupport
import Foundation
import Testing
@testable import AllInOneIMECore

@Suite(FrontContextSwitchedOn())
struct FrontContextShownFirstTests {
    typealias Effect = Composer.Effect
    let at = KeyEvent(keyCode: 0x13, characters: "@", charactersIgnoringModifiers: "@", modifiers: .shift)
    let tab = KeyEvent(keyCode: VirtualKey.tab, characters: "\t")
    let slack = FrontContext(app: "Slack", source: .conversation(name: "general", messages: ["Alice: lunch at 12?", "Bob: ok"]))

    func sendAgain(_ c: Composer) -> Effect { .notice(FrontContext.sendAgain(InterfaceWords(language: c.messages.language))) }

    static let explain = CustomCommand(name: "explain", type: .prompt, prompt: "Explain it.")

    func composer() -> Composer {
        let c = Composer(engine: FakeEngine(), actionKey: .enter)
        c.setInputMode(.english)
        c.commands = Command.catalog([Self.explain])
        c.readsFrontContext = { true }
        return c
    }

    @discardableResult
    func type(_ text: String, _ c: Composer) -> [Effect] {
        text.flatMap { c.handleKeyDown($0 == " " ? spaceKey : k(String($0))).effects }
    }

    @discardableResult
    func draft(_ c: Composer, _ command: String, _ text: String) -> [Effect] {
        var effects = c.handleKeyDown(at).effects
        effects += type(command, c)
        effects += c.handleKeyDown(tab).effects
        return effects + type(text, c)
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

    @Test func aPauseOnTheLastWordAsksForTheWindow() throws {
        let c = composer()
        let typed = draft(c, "explain", "summarize this")
        #expect(asks(typed).isEmpty && c.attachment == nil)
        let pause = try #require(pauses(typed).last)
        let effects = c.frontPaused(id: pause)
        #expect(asks(effects).count == 1 && c.attachment == .front(.reading) && effects.contains(.showPanel))
        #expect(c.frontPaused(id: pause).isEmpty)
    }

    @Test func theNextKeyOrTheDraftsEndCancelsThePause() throws {
        let c = composer()
        let first = try #require(pauses(draft(c, "explain", "summarize this")).last)
        #expect(pauses(type("t", c)).isEmpty)
        #expect(c.frontPaused(id: first).isEmpty && c.attachment == nil)
        let second = try #require(pauses(c.handleKeyDown(backspaceKey).effects).last)
        #expect(second != first)
        #expect(c.frontPaused(id: first).isEmpty)
        _ = c.handleKeyDown(escKey)
        #expect(c.draft.isEmpty && c.frontPaused(id: second).isEmpty)
        let d = composer()
        let pause = try #require(pauses(draft(d, "explain", "summarize this")).last)
        let moved = try #require(pauses(d.handleKeyDown(KeyEvent(keyCode: VirtualKey.left, characters: "\u{F702}")).effects).last)
        #expect(d.frontPaused(id: pause).isEmpty)
        #expect(asks(d.frontPaused(id: moved)).count == 1)
    }

    @Test func noPauseWhereItChangesNothing() {
        for (command, text) in [("explain", "summarize this?"), ("explain", "please improve this sentence")] {
            let c = composer()
            let typed = draft(c, command, String(text.dropLast()))
            #expect(pauses(type(String(text.last ?? " "), c)).isEmpty, "\(text)")
            for pause in pauses(typed) { #expect(asks(c.frontPaused(id: pause)).isEmpty, "\(text)") }
        }
        #expect(pauses(draft(composer(), "note", "remember this")).isEmpty)
        let off = composer()
        off.readsFrontContext = { false }
        #expect(pauses(draft(off, "explain", "summarize this")).isEmpty)
    }

    @Test func aPauseBringsTheWindowBackFromAside() throws {
        let c = composer()
        let id = try #require(asks(draft(c, "explain", "summarize this?")).first)
        _ = c.frontContextRead(slack, id: id)
        #expect(c.attachment == .front(.ready(slack)))
        let pause = try #require(pauses(c.handleKeyDown(backspaceKey).effects).last)
        #expect(c.attachment == nil)
        #expect(c.frontPaused(id: pause).contains(.showPanel) && c.attachment == .front(.ready(slack)))
        type("x", c)
        #expect(c.attachment == nil)
        _ = c.handleKeyDown(backspaceKey)
        #expect(c.attachment == .front(.ready(slack)))
    }

    @Test func theChipShownBeforeTheKeyGoesWithIt() throws {
        let c = composer()
        let pause = try #require(pauses(draft(c, "explain", "summarize this")).last)
        let id = try #require(asks(c.frontPaused(id: pause)).first)
        _ = c.frontContextRead(slack, id: id)
        let (_, input) = try #require(started(c.handleKeyDown(enterKey).effects))
        #expect(input == Prompt.withFrontContext("summarize this", slack, limit: FrontContext.limit(c.provider)))
    }

    @Test func theWindowBackWithTheKeyIsShownNotSent() throws {
        let c = composer()
        let id = try #require(asks(draft(c, "explain", "summarize this?")).first)
        _ = c.frontContextRead(slack, id: id)
        _ = c.handleKeyDown(backspaceKey)
        #expect(c.attachment == nil)
        let held = c.handleKeyDown(enterKey).effects
        #expect(started(held) == nil && !c.isLevelTwo && c.attachment == .front(.ready(slack)))
        #expect(held.contains(sendAgain(c)))
        #expect(started(c.handleKeyDown(enterKey).effects)?.0.name == "explain")
    }

    @Test func aSecondKeyDuringTheReadSendsNothing() throws {
        let c = composer()
        draft(c, "explain", "summarize this")
        let id = try #require(asks(c.handleKeyDown(enterKey).effects).first)
        #expect(c.startsWhenFrontRead)
        let second = c.handleKeyDown(enterKey).effects
        #expect(started(second) == nil && asks(second).isEmpty && !c.isLevelTwo)
        #expect(second.contains(.notice(FrontContext.reading(InterfaceWords(language: c.messages.language)))))
        let effects = c.frontContextRead(slack, id: id)
        #expect(started(effects) == nil && effects.contains(sendAgain(c)) && c.attachment == .front(.ready(slack)))
        let (_, input) = try #require(started(c.handleKeyDown(enterKey).effects))
        #expect(input == Prompt.withFrontContext("summarize this", slack, limit: FrontContext.limit(c.provider)))
    }

    @Test func nothingReadableAfterTheKeySendsAtOnce() throws {
        let c = composer()
        draft(c, "explain", "summarize this")
        let id = try #require(asks(c.handleKeyDown(enterKey).effects).first)
        let effects = c.frontContextRead(nil, id: id)
        let (_, input) = try #require(started(effects))
        #expect(input == "summarize this" && c.attachment == nil)
        #expect(effects.contains(.notice(FrontContext.nothingReadable(InterfaceWords(language: c.messages.language)))))
    }

    @Test(arguments: [true, false])
    func nothingReadableSendsOnlyTheTextTheKeyWasPressedOn(edited: Bool) throws {
        let c = composer()
        let id = try #require(asks(draft(c, "explain", "summarize this?")).first)
        #expect(started(c.handleKeyDown(enterKey).effects) == nil && c.readingFrontContext)
        if edited {
            for _ in 0..<"this?".count { _ = c.handleKeyDown(backspaceKey) }
            type("the news", c)
        }
        let effects = c.frontContextRead(nil, id: id)
        #expect(effects.contains(.notice(FrontContext.nothingReadable(InterfaceWords(language: c.messages.language)))))
        guard edited else {
            #expect(started(effects)?.1 == "summarize this?", "\(effects)")
            return
        }
        #expect(started(effects) == nil && c.draft == "@explain summarize the news" && c.attachment == nil, "\(effects)")
        #expect(started(c.handleKeyDown(enterKey).effects)?.1 == "summarize the news")
    }

    @Test func theNoticeIsSaidOnce() throws {
        let c = composer()
        draft(c, "explain", "summarize this")
        let id = try #require(asks(c.handleKeyDown(enterKey).effects).first)
        #expect(c.frontContextRead(slack, id: id).filter { $0 == sendAgain(c) }.count == 1)
        for _ in 0..<4 { _ = c.handleKeyDown(backspaceKey) }
        type("these", c)
        #expect(c.attachment == nil)
        let again = c.handleKeyDown(enterKey).effects
        #expect(started(again) == nil && c.attachment == .front(.ready(slack)) && !again.contains(sendAgain(c)))
    }

    @Test func iKnowThatIsAsBefore() throws {
        let c = composer()
        let typed = draft(c, "improve", "I know that")
        #expect(asks(typed).isEmpty && pauses(typed).isEmpty)
        let effects = c.handleKeyDown(enterKey).effects
        #expect(asks(effects).isEmpty)
        #expect(started(effects)?.1 == "I know that")
    }

    @Test func theSessionAsksOnceTypingPauses() throws {
        let asked = Locked(initialState: 0)
        var config = Config.default
        config.customCommands = [Self.explain]
        var services = SessionServices(loadSettings: { config })
        let read = slack
        services.frontContext = { _ in
            asked.withLock { $0 += 1 }
            return { read }
        }
        services.frontPause = 0.05
        let host = FakeHost(services: services)
        host.focus()
        host.composer.setInputMode(.english)
        host.type("@explain")
        _ = host.press(tab)
        host.type("summarize this")
        #expect(asked.withLock { $0 } == 0 && host.composer.attachment == nil)
        #expect(host.settle { host.composer.attachment == .front(.ready(read)) })
        #expect(asked.withLock { $0 } == 1)
        _ = host.press(enterKey)
        #expect(host.composer.isLevelTwo)
    }

    @Test func theSessionsActionKeyAtOnceShowsTheWindowFirst() throws {
        let asked = Locked(initialState: 0)
        var config = Config.default
        config.customCommands = [Self.explain]
        var services = SessionServices(loadSettings: { config })
        let read = slack
        services.frontContext = { _ in
            asked.withLock { $0 += 1 }
            return { read }
        }
        services.frontPause = 60
        let host = FakeHost(services: services)
        host.focus()
        host.composer.setInputMode(.english)
        host.type("@explain")
        _ = host.press(tab)
        host.type("summarize this")
        _ = host.press(enterKey)
        #expect(asked.withLock { $0 } == 1 && !host.composer.isLevelTwo)
        #expect(host.settle { host.composer.attachment == .front(.ready(read)) })
        #expect(!host.composer.isLevelTwo)
        #expect(host.panel?.header.contains("Slack: conversation, 2 messages") == true, "\(host.panel?.header ?? [])")
        _ = host.press(enterKey)
        #expect(host.composer.isLevelTwo)
    }

    @Test func reaskingASavedQuestionNeverReadsTheWindow() throws {
        let c = composer()
        let entry = QuestionHistory.Entry(question: "what does this mean", answer: "It means hello.", date: Date(timeIntervalSince1970: 1))
        c.questionHistory = QuestionHistory(entries: [entry])
        _ = c.handleKeyDown(at)
        type("q", c)
        _ = c.handleKeyDown(tab)
        _ = c.handleKeyDown(k("1"))
        #expect(c.showsSavedAnswer)
        let effects = c.handleKeyDown(k("r", mods: .command)).effects
        #expect(asks(effects).isEmpty && c.attachment == nil)
        #expect(effects.contains { if case .reask(.question, "what does this mean", _) = $0 { true } else { false } }, "\(effects)")
    }
}
