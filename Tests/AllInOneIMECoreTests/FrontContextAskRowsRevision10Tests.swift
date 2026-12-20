import AllInOneIMETestSupport
import Foundation
import Testing
@testable import AllInOneIMECore

extension FrontContextAskRowsTests {
    static let dimmedText = "Ask AI · with what's in front"
    static let cantRead = "Can't read this app"

    func question(_ text: String, _ c: Composer) -> [Effect] {
        c.handleKeyDown(at).effects + type("question", c) + c.handleKeyDown(tab).effects + type(text, c)
    }

    func status(_ model: PanelModel) -> String {
        switch model.status {
        case let .hint(text), let .loading(text), let .error(text): return text
        default: return ""
        }
    }

    @Test func f1_oneAtReturnBeforeThePauseActsOnTheRowAsShown() throws {
        let twin = composer(reads: false)
        _ = twin.handleKeyDown(at)
        type("summarize this", twin)
        let expected = try #require(started(twin.handleKeyDown(enterKey).effects))
        let c = composer()
        _ = c.handleKeyDown(at)
        type("summarize this", c)
        let shown = c.oneAtRows
        #expect(shown.first != withFront && shown[c.oneAtHighlighted] != withFront, "\(shown)")
        let effects = c.handleKeyDown(enterKey).effects
        #expect(asks(effects).isEmpty, "the key read the window: \(effects)")
        let (command, input) = try #require(started(effects), "\(effects)")
        #expect(command == expected.0 && input == expected.1, "\(command) \(input); as shown: \(expected)")
        #expect(c.attachment == nil)
    }

    @Test func f1_questionReturnBeforeThePauseSendsWhatThePanelHighlighted() throws {
        let c = composer()
        _ = c.frontContextRead(slack, id: try pause(after: question("summarize all", c), c))
        for _ in 0..<3 { _ = c.handleKeyDown(backspaceKey) }
        type("this", c)
        #expect(panel(c).rows.first?.text == "Ask AI" && panel(c).highlighted == 0, "\(panel(c).rows)")
        let (command, input) = try #require(started(c.handleKeyDown(enterKey).effects))
        #expect(command == .question && input == "summarize this", "\(input)")
    }

    @Test func f1_questionWhileComposedTheKeyNeverTakesTheWindow() throws {
        let engine = FakeEngine()
        engine.dictionary = ["zongjiexia": ["总结下"], "zhege": ["这个"]]
        let c = Composer(engine: engine, actionKey: .optionSpace)
        c.setInputMode(.chinese)
        c.commands = Command.catalog([])
        c.readsFrontContext = { true }
        var effects = c.handleKeyDown(at).effects + type("question", c) + c.handleKeyDown(tab).effects
        effects += write(pinyin: "zongjiexia", c)
        _ = c.frontContextRead(slack, id: try pause(after: effects, c))
        type("zhege", c)
        #expect(c.engineState.isComposing && c.questionAskRows.isEmpty)
        let optionSpace = KeyEvent(keyCode: VirtualKey.space, characters: " ", charactersIgnoringModifiers: " ", modifiers: .option)
        let (command, input) = try #require(started(c.handleKeyDown(optionSpace).effects))
        #expect(command == .question && input == "总结下这个", "\(input)")
    }

    @Test func questionTabDoesTheHighlightedRow() throws {
        let c = composer()
        _ = c.frontContextRead(slack, id: try pause(after: question("summarize briefly", c), c))
        _ = c.handleKeyDown(downKey)
        let (command, input) = try #require(started(c.handleKeyDown(tab).effects))
        #expect(command == .question && input == withContext("summarize briefly", slack, c))
        let plain = composer()
        _ = question("summarize briefly", plain)
        let (_, typed) = try #require(started(plain.handleKeyDown(tab).effects))
        #expect(typed == "summarize briefly")
    }

    @Test func f3_nothingReadableDimsTheSecondRowInItsPlace() throws {
        let plain = composer(mode: .chinese)
        _ = plain.handleKeyDown(at)
        let id = try pause(after: write(pinyin: "zongjiexia", plain), plain)
        let before = plain.oneAtRows
        _ = plain.frontContextRead(nil, id: id)
        #expect(plain.oneAtRows == before && before == [ask, withFront, translate, improve], "\(plain.oneAtRows)")
        #expect(plain.oneAtHighlighted == 0)
        var model = panel(plain)
        let dimmed = try #require(row(Self.dimmedText, in: model))
        #expect(dimmed.comment == Self.cantRead && dimmed.kind == .original && dimmed.saysWhy, "\(dimmed)")
        #expect(!status(model).contains(Self.cantRead), "no pointer, no key: \(status(model))")
        try highlight(withFront, plain)
        let pressed = plain.handleKeyDown(enterKey).effects
        #expect(started(pressed) == nil && asks(pressed).isEmpty && plain.draft == "@总结下", "\(pressed)")
        model = panel(plain)
        #expect(status(model).contains(Self.cantRead) && status(model).contains("screenshot"), "\(status(model))")
        #expect(plain.oneAtRows == before && plain.oneAtRows[plain.oneAtHighlighted] == withFront)
        #expect(pauses(type("a", plain)).isEmpty, "read again")
        _ = plain.handleKeyDown(backspaceKey)
        try highlight(ask, plain)
        let (command, input) = try #require(started(plain.handleKeyDown(enterKey).effects))
        #expect(command == .question && input == "总结下")

        let pointed = composer(mode: .chinese)
        _ = pointed.handleKeyDown(at)
        _ = pointed.frontContextRead(nil, id: try pause(after: write(pinyin: "zongjiezhege", pointed), pointed))
        #expect(pointed.oneAtRows.prefix(2) == [withFront, ask] && pointed.oneAtHighlighted == 0, "\(pointed.oneAtRows)")
        #expect(status(panel(pointed)).contains(Self.cantRead), "\(status(panel(pointed)))")
        let tabbed = pointed.handleKeyDown(tab).effects
        #expect(started(tabbed) == nil && pointed.draft == "@总结这个")
    }

    @Test func f3_aTimeoutIsNothingReadable() throws {
        let c = composer(mode: .chinese)
        _ = c.handleKeyDown(at)
        write(pinyin: "zongjiezhege", c)
        let rows = c.oneAtRows
        let id = try #require(asks(c.handleKeyDown(enterKey).effects).first)
        let failed = c.frontContextFailed("too long", id: id)
        #expect(started(failed) == nil && !c.startsWhenFrontRead)
        #expect(c.oneAtRows == rows && c.oneAtRows.first == withFront && c.oneAtHighlighted == 0, "\(c.oneAtRows)")
        #expect(row(Self.dimmedText, in: panel(c))?.comment == Self.cantRead)
        #expect(status(panel(c)).contains(Self.cantRead))
        #expect(started(c.handleKeyDown(enterKey).effects) == nil, "the dimmed row sent")
    }

    @Test func f3_questionsDimmedRowOnlySaysWhy() throws {
        let c = composer()
        _ = c.frontContextRead(nil, id: try pause(after: question("summarize briefly", c), c))
        let model = panel(c)
        #expect(model.rows.map(\.text).prefix(2) == ["Ask AI", Self.dimmedText], "\(model.rows)")
        let dimmed = try #require(model.rows.dropFirst().first, "\(model.rows)")
        #expect(dimmed.comment == Self.cantRead && dimmed.saysWhy && model.highlighted == 0)
        let clicked = c.oneAtClicked(1)
        #expect(started(clicked) == nil && c.draft == "@question summarize briefly", "\(clicked)")
        #expect(status(panel(c)).contains(Self.cantRead))
        _ = c.handleKeyDown(downKey)
        #expect(started(c.handleKeyDown(enterKey).effects) == nil)
        _ = c.handleKeyDown(upKey)
        let (_, input) = try #require(started(c.handleKeyDown(enterKey).effects))
        #expect(input == "summarize briefly")
    }

    @Test func r10_3_aHeldPickMovedAwayAndBackSendsNothing() throws {
        let c = composer(mode: .chinese)
        _ = c.handleKeyDown(at)
        write(pinyin: "zongjiezhege", c)
        let id = try #require(asks(c.handleKeyDown(enterKey).effects).first)
        _ = c.handleKeyDown(downKey)
        _ = c.handleKeyDown(upKey)
        #expect(started(c.frontContextRead(slack, id: id)) == nil && !c.startsWhenFrontRead)
    }

    @Test func r10_3_aHeldPickInAnotherAppSendsNothing() throws {
        let c = composer(mode: .chinese)
        var app = "com.example.notes"
        c.appInUse = { app }
        _ = c.handleKeyDown(at)
        write(pinyin: "zongjiezhege", c)
        let id = try #require(asks(c.handleKeyDown(enterKey).effects).first)
        app = "com.example.other"
        #expect(started(c.frontContextRead(slack, id: id)) == nil)
    }

    @Test(arguments: [false, true])
    func r10_9_aHighlightMovedToTheSecondRowStaysOnIt(readable: Bool) throws {
        let c = composer(mode: .chinese)
        _ = c.handleKeyDown(at)
        let effects = write(pinyin: "zongjiexia", c)
        try highlight(withFront, c)
        _ = c.frontContextRead(readable ? slack : nil, id: try pause(after: effects, c))
        #expect(c.oneAtRows[c.oneAtHighlighted] == withFront, "\(c.oneAtRows) \(c.oneAtHighlighted)")
    }

    @Test func r10_9_theSecondRowGoneTheHighlightGoesToThePlainRow() throws {
        var reads = true
        let c = composer(mode: .chinese)
        c.readsFrontContext = { reads }
        _ = c.handleKeyDown(at)
        write(pinyin: "zongjiexia", c)
        try highlight(withFront, c)
        reads = false
        _ = c.aheadGateChanged()
        #expect(!c.oneAtRows.contains(withFront) && c.oneAtRows[c.oneAtHighlighted] == ask, "\(c.oneAtRows)")
    }

    @Test func f5_aPendingPauseOrReadIsDropped() throws {
        let c = composer(mode: .chinese)
        _ = c.handleKeyDown(at)
        let effects = write(pinyin: "zongjiexia", c)
        let pause = try #require(pauses(effects).last)
        c.dropAheadPending()
        #expect(asks(c.frontPaused(id: pause)).isEmpty)

        let held = composer(mode: .chinese)
        _ = held.handleKeyDown(at)
        write(pinyin: "zongjiezhege", held)
        let id = try #require(asks(held.handleKeyDown(enterKey).effects).first)
        held.dropAheadPending()
        #expect(started(held.frontContextRead(slack, id: id)) == nil && !held.startsWhenFrontRead)
    }

    @Test(arguments: [false, true])
    func f5_theSessionDropsThePauseOnBlurOrAway(away: Bool) {
        let asked = Locked(initialState: 0)
        var services = SessionServices(loadSettings: { Config.default })
        services.frontContext = { _ in { @Sendable in asked.withLock { $0 += 1 }; return nil } }
        services.frontPause = 0.1
        let host = FakeHost(services: services)
        host.focus()
        host.composer.setInputMode(.english)
        host.type("@summarize briefly")
        if away { host.userAway() } else { host.send(.blur) }
        _ = host.settle(timeout: 0.5) { false }
        #expect(asked.withLock { $0 } == 0)
    }

    @Test func f6_theRowsChecksAreWorkedOutOnceAText() {
        let calls = Locked(initialState: 0)
        let c = composer()
        c.readsFrontContext = { calls.withLock { $0 += 1 }; return true }
        _ = c.handleKeyDown(at)
        type("summarize briefly", c)
        let before = calls.withLock { $0 }
        for _ in 0..<10 { _ = c.oneAtRows; _ = panel(c) }
        #expect(calls.withLock { $0 } == before, "\(calls.withLock { $0 } - before) more checks for the same text")
    }

    @Test(arguments: ["john", "tr", "3*7", "john.doe", "Zoë"])
    func f7_oneLatinTokenOffersNoSecondRow(token: String) {
        let c = composer()
        _ = c.handleKeyDown(at)
        let effects = type(token, c)
        #expect(!c.oneAtRows.contains(withFront) && pauses(effects).isEmpty, "\(token): \(c.oneAtRows)")
    }

    @Test func f7_aSpaceOrAnotherScriptOffersIt() {
        let spaced = composer()
        _ = spaced.handleKeyDown(at)
        #expect(!pauses(type("john what does this mean", spaced)).isEmpty && spaced.oneAtRows.contains(withFront))
        let chinese = composer(mode: .chinese)
        _ = chinese.handleKeyDown(at)
        #expect(!pauses(write(pinyin: "zongjiexia", chinese)).isEmpty && chinese.oneAtRows.contains(withFront))
        let asked = composer()
        #expect(pauses(question("why", asked)).isEmpty && asked.questionAskRows.isEmpty)
        #expect(!pauses(type(" not", asked)).isEmpty && !asked.questionAskRows.isEmpty)
    }

    @Test func theSwitchOffOffersNoSecondRow() {
        Features.$frontContextInTests.withValue(false) {
            let c = composer()
            _ = c.handleKeyDown(at)
            #expect(pauses(type("summarize briefly", c)).isEmpty && !c.oneAtRows.contains(withFront))
            let asked = composer()
            #expect(pauses(question("summarize briefly", asked)).isEmpty && asked.questionAskRows.isEmpty)
        }
    }
}
