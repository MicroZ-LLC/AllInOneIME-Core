import Foundation
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

@Suite(.serialized)
struct TeamsAtAccessibilityCaretAsyncTests {
    typealias Magic = TeamsAt.Magic
    typealias Backspace = TeamsAt.Backspace
    typealias Typist = TeamsAt.Typist
    typealias Shows = TeamsAt.Shows
    typealias Tests = TeamsAtAccessibilityCaretTests
    typealias Keys = TeamsAtAccessibilityCaretBeforeRunTests

    static let commandV = KeyEvent(keyCode: 0x09, characters: "v", charactersIgnoringModifiers: "v", modifiers: .command)

    static let passedOn: [(name: String, key: KeyEvent)] = [
        ("⌫", Backspace.backspace), ("⌘⌫", Keys.commandBackspace), ("⌘X", Keys.commandX), ("⌃U", Keys.controlU), ("⌘V", commandV),
    ]

    private static func lastAsk(_ typist: Typist, sourceLocation: SourceLocation = #_sourceLocation) throws -> (id: Int, focus: Int) {
        try #require(typist.host.caretOffsetReads.last, "no read of the caret offset was asked: \(typist.state)", sourceLocation: sourceLocation)
    }

    private static func answer(_ offset: Int?, _ ask: (id: Int, focus: Int), in typist: Typist) {
        typist.host.send(.caretOffset(offset, id: ask.id, focus: ask.focus))
    }

    @Test(arguments: Backspace.reads, Shows.behind)
    func neverAnsweredANewSessionTypesTheKeysOwnCharacter(field: Magic.Field, shows: Shows) throws {
        for trigger in Magic.allTriggers {
            let typist = try TeamsAt.typist(field, shows, trigger: trigger, input: .chinese, there: "测试")
            TeamsAt.takeFocus(typist)
            try #require(!typist.host.caretOffsetReads.isEmpty, "the premise (a read is asked as the field takes the focus): \(typist.state)")
            typist.magicKey()
            #expect(TeamsAt.typedItsOwn(typist, trigger, .chinese) && typist.host.document.hasPrefix("测试"),
                    "\(field), \(shows): 测试 told, no answer, \(trigger): \(typist.state)")
        }
    }

    @Test(arguments: Backspace.reads, Shows.behind)
    func neverAnsweredAClickAndBackspaceTypesTheKeysOwnCharacter(field: Magic.Field, shows: Shows) throws {
        for trigger in Magic.allTriggers {
            let typist = try TeamsAt.typist(field, shows, trigger: trigger, input: .chinese, there: "@")
            typist.rig.clickInTheField()
            typist.backspace()
            try #require(!typist.host.caretOffsetReads.isEmpty, "the premise (a read is asked after the ⌫): \(typist.state)")
            typist.magicKey()
            #expect(TeamsAt.typedItsOwn(typist, trigger, .chinese), "\(field), \(shows): @ there, click, ⌫, no answer, \(trigger): \(typist.state)")
        }
    }

    @Test(arguments: Backspace.reads, Shows.behind)
    func anAnswerWithNoKeyBetweenIsUsed(field: Magic.Field, shows: Shows) throws {
        for trigger in Magic.allTriggers {
            let typist = try TeamsAt.typist(field, shows, trigger: trigger, input: .chinese, there: "测试")
            TeamsAt.takeFocus(typist)
            Self.answer(0, try Self.lastAsk(typist), in: typist)
            typist.magicKey()
            #expect(typist.listOpen, "\(field), \(shows): 测试, the answer 0 then \(trigger): \(typist.state)")
        }
    }

    @Test(arguments: Backspace.reads, Shows.behind)
    func anAnswerForAnOlderAskIsDropped(field: Magic.Field, shows: Shows) throws {
        for trigger in Magic.allTriggers {
            let typist = try TeamsAt.typist(field, shows, trigger: trigger, input: .chinese, there: "@")
            typist.backspace()
            let older = try Self.lastAsk(typist)
            typist.rig.clickInTheField()
            let last = try Self.lastAsk(typist)
            try #require(older.id != last.id, "the premise (two asks, two ids): \(older), \(last): \(typist.state)")
            Self.answer(0, older, in: typist)
            typist.magicKey()
            #expect(TeamsAt.typedItsOwn(typist, trigger, .chinese), "\(field), \(shows): ⌫, click, the older ask answered 0, \(trigger): \(typist.state)")

            let control = try TeamsAt.typist(field, shows, trigger: trigger, input: .chinese, there: "@")
            control.backspace()
            control.rig.clickInTheField()
            Self.answer(0, try Self.lastAsk(control), in: control)
            control.magicKey()
            #expect(control.listOpen, "\(field), \(shows): ⌫, click, the last ask answered 0, \(trigger): \(control.state)")
        }
    }

    @Test(arguments: Backspace.reads, Shows.behind)
    func anAnswerForAnotherFocusIsDropped(field: Magic.Field, shows: Shows) throws {
        for trigger in Magic.allTriggers {
            let typist = try TeamsAt.typist(field, shows, trigger: trigger, input: .chinese, there: "测试")
            TeamsAt.takeFocus(typist)
            let ask = try Self.lastAsk(typist)
            Self.answer(0, (ask.id, ask.focus + 1), in: typist)
            typist.magicKey()
            #expect(TeamsAt.typedItsOwn(typist, trigger, .chinese), "\(field), \(shows): 测试, an answer for focus \(ask.focus + 1), \(trigger): \(typist.state)")
        }
    }

    @Test(arguments: Backspace.reads, Shows.behind)
    func anAnswerForAFocusThatIsGoneIsDropped(field: Magic.Field, shows: Shows) throws {
        for trigger in Magic.allTriggers {
            let typist = try TeamsAt.typist(field, shows, trigger: trigger, input: .chinese, there: "测试")
            TeamsAt.takeFocus(typist)
            let old = try Self.lastAsk(typist)
            typist.host.send(.blur)
            TeamsAt.takeFocus(typist)
            let now = try Self.lastAsk(typist)
            try #require(now.focus != old.focus && now.id != old.id, "the premise (a new focus and ask): \(old), \(now)")
            Self.answer(0, (now.id, old.focus), in: typist)
            typist.magicKey()
            #expect(TeamsAt.typedItsOwn(typist, trigger, .chinese), "\(field), \(shows): 测试, refocused, the old focus's answer, \(trigger): \(typist.state)")

            let control = try TeamsAt.typist(field, shows, trigger: trigger, input: .chinese, there: "测试")
            TeamsAt.takeFocus(control)
            control.host.send(.blur)
            TeamsAt.takeFocus(control)
            Self.answer(0, try Self.lastAsk(control), in: control)
            control.magicKey()
            #expect(control.listOpen, "\(field), \(shows): 测试, refocused, the new focus's answer 0, \(trigger): \(control.state)")
        }
    }

    struct Later {
        let name: String
        var input = Language.chinese
        let keys: [KeyEvent]
        var putsIn = ""
        var passedOn = false
        var tells: String?

        static func letters(_ text: String) -> [KeyEvent] { text.map { k(String($0)) } }

        static let changingTheBox = [
            Later(name: "ni ␣", keys: letters("ni") + [FakeHost.space], putsIn: "ni"),
            Later(name: "nihao ␣", keys: letters("nihao") + [FakeHost.space], putsIn: "你好"),
            Later(name: "ni ⏎", keys: letters("ni") + [FakeHost.enter], putsIn: "ni"),
            Later(name: "nihao ␣ ni ⎋", keys: letters("nihao") + [FakeHost.space] + letters("ni") + [FakeHost.escape], putsIn: "你好"),
            Later(name: "a", input: .english, keys: letters("a"), putsIn: "a"),
            Later(name: "⌫", keys: [Backspace.backspace], passedOn: true, tells: "测"),
            Later(name: "⌫ in English", input: .english, keys: [Backspace.backspace], passedOn: true, tells: "测"),
            Later(name: "⏎", keys: [FakeHost.enter], passedOn: true),
            Later(name: "⏎ in English", input: .english, keys: [FakeHost.enter], passedOn: true),
        ]
        static let takenByThePanel = [
            Later(name: "ni ⎋", keys: letters("ni") + [FakeHost.escape]),
            Later(name: "ni ⌫ ⌫", keys: letters("ni") + [Backspace.backspace, Backspace.backspace]),
            Later(name: "nihao ↓ ⎋ wo ⎋", keys: letters("nihao") + [FakeHost.down, FakeHost.escape] + letters("wo") + [FakeHost.escape]),
        ]
    }

    private func pressed(_ later: Later, _ field: Magic.Field, _ shows: Shows, trigger: String, answerFirst: Bool,
                         sourceLocation: SourceLocation = #_sourceLocation) throws -> Typist {
        let typist = try TeamsAt.typist(field, shows, trigger: trigger, input: later.input, there: "测试")
        TeamsAt.takeFocus(typist)
        let ask = try Self.lastAsk(typist, sourceLocation: sourceLocation)
        if answerFirst { Self.answer(0, ask, in: typist) }
        let handled = later.keys.map { typist.rig.press($0) }
        try #require(typist.host.caretOffsetReads.count == (later.passedOn ? 2 : 1) && typist.host.document == "测试" + later.putsIn && typist.rig.idle,
                     "the premise (\(later.name), asked again only after a key of the app's): \(typist.host.caretOffsetReads): \(typist.state)",
                     sourceLocation: sourceLocation)
        try #require(!later.passedOn || handled == [false], "the premise (\(later.name) is the app's): \(typist.state)", sourceLocation: sourceLocation)
        if !answerFirst { Self.answer(0, ask, in: typist) }
        return typist
    }

    @Test(arguments: Backspace.reads, Shows.behind)
    func anAnswerIsNotUsedOnceAKeyHasChangedTheBox(field: Magic.Field, shows: Shows) throws {
        for trigger in Magic.allTriggers {
            for later in Later.changingTheBox {
                for (answerFirst, tellsTheOldText) in [(false, false), (false, true), (true, false), (true, true)] {
                    let typist = try pressed(later, field, shows, trigger: trigger, answerFirst: answerFirst)
                    if tellsTheOldText { typist.host.document = "测试" } else if let tells = later.tells { typist.host.document = tells }
                    typist.magicKey()
                    #expect(TeamsAt.typedItsOwn(typist, trigger, later.input),
                            "\(field), \(shows): 测试, \(later.name), the answer 0 \(answerFirst ? "before" : "after") it, the old text told \(tellsTheOldText), \(trigger): \(typist.state)")
                }
            }
        }
    }

    @Test(arguments: Backspace.reads, Shows.behind)
    func anAnswerIsUsedWhenOnlyThePanelTookTheKeysSince(field: Magic.Field, shows: Shows) throws {
        for trigger in Magic.allTriggers {
            for later in Later.takenByThePanel {
                for answerFirst in [false, true] {
                    let typist = try pressed(later, field, shows, trigger: trigger, answerFirst: answerFirst)
                    typist.magicKey()
                    #expect(typist.listOpen && typist.host.document == "测试",
                            "\(field), \(shows): 测试, \(later.name), the answer 0 \(answerFirst ? "before" : "after") it, \(trigger): \(typist.state)")
                }
            }
        }
    }

    @Test(arguments: Backspace.reads, Shows.behind)
    func anAnswerAfterTheMagicKeyDoesNothing(field: Magic.Field, shows: Shows) throws {
        for trigger in Magic.allTriggers {
            let typist = try TeamsAt.typist(field, shows, trigger: trigger, input: .chinese, there: "测试")
            TeamsAt.takeFocus(typist)
            let ask = try Self.lastAsk(typist)
            typist.magicKey()
            try #require(TeamsAt.typedItsOwn(typist, trigger, .chinese), "the premise: \(field), \(shows), \(trigger): \(typist.state)")
            let (state, outputs) = (typist.state, typist.host.outputs.count)
            Self.answer(0, ask, in: typist)
            #expect(typist.state == state && !typist.listOpen && typist.host.outputs.count == outputs,
                    "\(field), \(shows), \(trigger): a late answer 0 changed what the key did: \(typist.state), \(typist.host.outputs.count - outputs) outputs")
        }
    }

    @Test(arguments: Backspace.reads, Shows.behind)
    func anAnswerBeforeAnUnheardClickIsNotUsed(field: Magic.Field, shows: Shows) throws {
        for trigger in Magic.allTriggers {
            let typist = try TeamsAt.typist(field, shows, trigger: trigger, input: .chinese, there: "@")
            typist.backspace()
            Self.answer(0, try Self.lastAsk(typist), in: typist)
            typist.rig.world.buttonJustBeforeTheNextKey()
            typist.magicKey()
            #expect(TeamsAt.typedItsOwn(typist, trigger, .chinese), "\(field), \(shows): @, ⌫, answer 0, a button used unheard, \(trigger): \(typist.state)")

            let control = try TeamsAt.typist(field, shows, trigger: trigger, input: .chinese, there: "@")
            control.backspace()
            Self.answer(0, try Self.lastAsk(control), in: control)
            control.magicKey()
            #expect(control.listOpen, "\(field), \(shows): @, ⌫, answer 0, \(trigger): \(control.state)")
        }
    }

    private func staleBox(_ field: Magic.Field, _ shows: Shows, there: String = "测试") throws -> (typist: Typist, spy: Tests.Spy) {
        let typist = try TeamsAt.typist(field, shows, trigger: "@", input: .english, there: there)
        let spy = Tests.accessibility(0, in: typist)
        return (typist, spy)
    }

    @Test(arguments: Backspace.reads, Shows.behind)
    func aReadIsAskedAfterAPassedOnKeyThatTypedNothing(field: Magic.Field, shows: Shows) throws {
        for (name, key) in Self.passedOn {
            let (typist, spy) = try staleBox(field, shows)
            typist.type("hello")
            try #require(spy.count == 0, "the premise (letters ask nothing): \(field), \(shows): \(typist.state)")
            typist.rig.press(key)
            try #require(typist.host.panel == nil && !typist.listOpen, "the premise (\(name) is the app's): \(field), \(shows): \(typist.state)")
            #expect(spy.count == 1, "\(field), \(shows): \(name) asked \(spy.count) reads, exactly one: \(typist.state)")
        }
    }

    @Test(arguments: Backspace.reads, Shows.behind)
    func aReadIsAskedAfterAClickHeardAsAnEvent(field: Magic.Field, shows: Shows) throws {
        let (typist, spy) = try staleBox(field, shows)
        typist.rig.clickInTheField()
        #expect(spy.count == 1, "\(field), \(shows): a click asked \(spy.count) reads, exactly one: \(typist.state)")
    }

    @Test(arguments: Backspace.reads, Shows.behind)
    func aReadIsAskedWhenAFieldTakesTheFocus(field: Magic.Field, shows: Shows) throws {
        let (typist, spy) = try staleBox(field, shows)
        typist.host.focus()
        #expect(spy.count == 1, "\(field), \(shows): a field took the focus, asked \(spy.count) reads, exactly one: \(typist.state)")
        typist.host.send(.blur)
        typist.host.focus()
        #expect(spy.count == 2, "\(field), \(shows): the app came back, asked \(spy.count) reads in all, two: \(typist.state)")
    }

    @Test(arguments: Backspace.reads, Shows.behind)
    func noReadAfterLettersOrTextPutInBySession(field: Magic.Field, shows: Shows) throws {
        let english = try staleBox(field, shows)
        english.typist.type("hello")
        english.typist.rig.press(FakeHost.space)
        english.typist.magicKey()
        #expect(english.spy.count == 0, "\(field), \(shows): English letters, Space, the key asked \(english.spy.count) reads: \(english.typist.state)")

        let typist = try TeamsAt.typist(field, shows, trigger: "@", input: .chinese, there: "测试")
        let spy = Tests.accessibility(0, in: typist)
        typist.type("nihao")
        typist.rig.press(FakeHost.space)
        try #require(typist.host.document == "测试你好", "the premise: \(field), \(shows): \(typist.state)")
        typist.type("nih")
        typist.rig.press(Backspace.backspace)
        #expect(spy.count == 0, "\(field), \(shows): pinyin picked and edited asked \(spy.count) reads: \(typist.state)")
    }

    @Test(arguments: Backspace.reads)
    func noReadInAHostThatIsNotStale(field: Magic.Field) throws {
        let typist = try TeamsAt.typist(field, .truthful, trigger: "@", input: .english, there: "测试")
        let spy = Tests.accessibility(0, in: typist)
        typist.host.focus()
        typist.host.send(.blur)
        typist.host.focus()
        typist.rig.clickInTheField()
        for (_, key) in Self.passedOn { typist.rig.press(key) }
        typist.magicKey()
        #expect(spy.count == 0, "\(field): a host that is not stale asked \(spy.count) reads: \(typist.state)")
    }

    @Test(arguments: Backspace.reads, Shows.behind)
    func noReadDuringSecureInput(field: Magic.Field, shows: Shows) throws {
        let (typist, spy) = try staleBox(field, shows)
        typist.host.secure = true
        typist.host.focus()
        let atFocus = spy.count
        typist.rig.clickInTheField()
        for (_, key) in Self.passedOn { typist.rig.press(key) }
        #expect(spy.count == atFocus, "\(field), \(shows): secure input, asked \(spy.count - atFocus) reads: \(typist.state)")
    }

    @Test(arguments: Backspace.reads, Shows.behind)
    func noReadInAPasswordField(field: Magic.Field, shows: Shows) throws {
        let (typist, spy) = try staleBox(field, shows)
        typist.host.passwordField = true
        typist.host.focus()
        typist.host.send(.passwordField(true, focus: typist.host.session.fieldSession))
        let atFocus = spy.count
        typist.rig.clickInTheField()
        for (_, key) in Self.passedOn { typist.rig.press(key) }
        #expect(spy.count == atFocus, "\(field), \(shows): a password field, asked \(spy.count - atFocus) reads: \(typist.state)")
    }

    @Test(arguments: [Magic.Field.terminal, .terminalMacReads], Shows.behind)
    func noReadWhereTheTextStaysHere(field: Magic.Field, shows: Shows) throws {
        let (typist, spy) = try staleBox(field, shows, there: "")
        typist.host.focus()
        typist.rig.clickInTheField()
        for (_, key) in Self.passedOn { typist.rig.press(key) }
        #expect(spy.count == 0, "\(field), \(shows): a terminal asked \(spy.count) reads: \(typist.state)")
    }
}
