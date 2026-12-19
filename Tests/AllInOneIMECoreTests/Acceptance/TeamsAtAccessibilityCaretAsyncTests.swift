import Foundation
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

// No key waits for Accessibility: the magic key in a Microsoft Teams box that is really empty while the input client still
// tells deleted characters (0.7.9, "teams-at-ax", DESIGN.md item 1). Acceptance tests written by an author other than the
// fix's (AGENTS.md rule 11), from this spec. The first version of the fix (PR #27) asked a synchronous hook on the key's
// thread (`SessionServices.caretOffsetFromAccessibility`), against the core's rule that no key waits for Accessibility; the
// hook is gone from the core.
//
// The spec:
//   - `SessionOutput.readCaretOffset(id:focus:)`: the session asks the shell for the number of characters before the caret in
//     the field that has the focus, as the host's own Accessibility tells it, OFF the key's path (it may take a quarter of a
//     second). The shell hands it back as `SessionEvent.caretOffset(Int?, id:focus:)` (nil: can't be told).
//   - It asks ONLY where `services.staleAfterBackspace(app)` is true, and at most once per event, after: a key passed on to
//     the app that typed nothing (⌫, ⌘⌫, ⌘X, ⌃U, ⌘V), once that key is answered; a click the session hears of
//     (`SessionEvent.pointerDown`); a field taking the focus (also the app coming back). NOT after letters typed or text put
//     in by the session. Never during secure input, never in a field told to be a password field, never where the field's
//     text stays here (a terminal).
//   - The magic key uses an answer only if it is still current: it answers the LAST ask (`id`), for the field that has the
//     focus (`focus`), no key was handled after the ask, and no mouse-button use the session did not hear as an event
//     happened since. 0: the list opens. Any other number, nil, or no current answer: as release-0.7.9 before #27, the
//     field's character stands (no wait, no parked key). An answer that arrives late (after a later key, or after the magic
//     key) is dropped.
//
// Model: as TeamsAtAccessibilityCaretTests. Where a test hands over an answer itself, it builds the event from the ask
// (`FakeHost.caretOffsetReads`: the id and focus of each read asked, in order) with no stand-in set
// (`FakeHost.accessibilityCaretOffset` nil: the shell answers nothing); where the stand-in is set it answers 0 (or what the
// test says) before the next key, as the shell does off the key's path.
//   a. With NO answer delivered (the shell never answers) the magic key gives today's pre-#27 result, the key's own
//      character after the field's text, no list, and it is handled at once (nothing parked).
//   b. An answer that is not current is not used: for an older id, for another focus, after a later key, after the magic key,
//      after a mouse button used unheard. Each has a control where the answer is current and opens the list, so the test can
//      tell the answer from the rule.
//   c. When the read is asked, and when it never is.
// Today's code (no `readCaretOffset`, no `caretOffset`): none of this compiles, so every test here fails on that.
@Suite(.serialized)
struct TeamsAtAccessibilityCaretAsyncTests {
    typealias Magic = TeamsAt.Magic
    typealias Backspace = TeamsAt.Backspace
    typealias Typist = TeamsAt.Typist
    typealias Shows = TeamsAt.Shows
    typealias Tests = TeamsAtAccessibilityCaretTests
    typealias Keys = TeamsAtAccessibilityCaretBeforeRunTests

    static let commandV = KeyEvent(keyCode: 0x09, characters: "v", charactersIgnoringModifiers: "v", modifiers: .command)

    /// The keys passed on to the app that type nothing (and what they are called): each leaves the field stale.
    static let passedOn: [(name: String, key: KeyEvent)] = [
        ("⌫", Backspace.backspace), ("⌘⌫", Keys.commandBackspace), ("⌘X", Keys.commandX), ("⌃U", Keys.controlU), ("⌘V", commandV),
    ]

    /// The last read asked.
    private static func lastAsk(_ typist: Typist, sourceLocation: SourceLocation = #_sourceLocation) throws -> (id: Int, focus: Int) {
        try #require(typist.host.caretOffsetReads.last, "no read of the caret offset was asked: \(typist.state)", sourceLocation: sourceLocation)
    }

    /// The shell answers `offset` to the read `ask`, now.
    private static func answer(_ offset: Int?, _ ask: (id: Int, focus: Int), in typist: Typist) {
        typist.host.send(.caretOffset(offset, id: ask.id, focus: ask.focus))
    }

    // MARK: - a. The magic key never calls the shell

    /// a. A new session, the client tells "测试", the box is really empty, the field took the focus (a read was asked) and the
    /// shell NEVER answers: the key gives today's pre-#27 result, its own character after 测试, no list, and is done at once.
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

    /// a. The same where the read was asked after a click and a ⌫ ("@" there, the client still tells it): no answer, the key's
    /// own character, no list, nothing parked.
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

    // MARK: - b. An answer that is not current is not used

    /// b, control. The answer to the focus's read arrives with no key between, for the field that has the focus: current, 0
    /// opens the list (so that the tests below tell the rule from the answer).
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

    /// b. Two reads asked (a ⌫, then a click that is heard); the answer to the OLDER one, 0, arrives: dropped, the key's own
    /// character. (No key was handled after the older ask, so only the id says it is old.) The control gives the 0 to the last.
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

    /// b. An answer for another focus than the field's (its id the last ask's): dropped, the key's own character.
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

    /// b. The field lost the focus and took it again (a new ask, a new focus); an answer for the OLD focus arrives (its id the
    /// last ask's): dropped. The control answers for the new focus.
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

    /// b. The focus's read is asked, then a key is handled (pinyin typed and cancelled with Esc, nothing passed on, nothing
    /// more asked), then the answer 0 arrives, then the magic key: the answer is late, not used, the key's own character.
    @Test(arguments: Backspace.reads, Shows.behind)
    func anAnswerAfterALaterKeyIsNotUsed(field: Magic.Field, shows: Shows) throws {
        for trigger in Magic.allTriggers {
            let typist = try TeamsAt.typist(field, shows, trigger: trigger, input: .chinese, there: "测试")
            TeamsAt.takeFocus(typist)
            let ask = try Self.lastAsk(typist)
            typist.rig.type("ni")
            typist.rig.press(FakeHost.escape)
            try #require(typist.host.caretOffsetReads.count == 1 && typist.host.document == "测试" && typist.rig.idle,
                         "the premise (keys handled, none passed on, nothing more asked): \(typist.host.caretOffsetReads): \(typist.state)")
            Self.answer(0, ask, in: typist)
            typist.magicKey()
            #expect(TeamsAt.typedItsOwn(typist, trigger, .chinese), "\(field), \(shows): 测试, ask, ni Esc, the answer 0, \(trigger): \(typist.state)")
        }
    }

    /// b. A late answer after the magic key does nothing to that key, nor to anything after: the document, the panel and the
    /// session's outputs stay as the key left them.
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

    /// b. A mouse button used since the ask that the session did not hear as an event (the system tells it, no
    /// `SessionEvent.pointerDown`): the caret may have moved, the answer is not current, the key's own character. The control
    /// is the same with no button used: the answer 0 opens the list.
    @Test(arguments: Backspace.reads, Shows.behind)
    func anAnswerBeforeAnUnheardClickIsNotUsed(field: Magic.Field, shows: Shows) throws {
        for trigger in Magic.allTriggers {
            let typist = try TeamsAt.typist(field, shows, trigger: trigger, input: .chinese, there: "@")
            typist.backspace()
            Self.answer(0, try Self.lastAsk(typist), in: typist)
            typist.rig.world.button()
            typist.magicKey()
            #expect(TeamsAt.typedItsOwn(typist, trigger, .chinese), "\(field), \(shows): @, ⌫, answer 0, a button used unheard, \(trigger): \(typist.state)")

            let control = try TeamsAt.typist(field, shows, trigger: trigger, input: .chinese, there: "@")
            control.backspace()
            Self.answer(0, try Self.lastAsk(control), in: control)
            control.magicKey()
            #expect(control.listOpen, "\(field), \(shows): @, ⌫, answer 0, \(trigger): \(control.state)")
        }
    }

    // MARK: - c. When the read is asked

    /// A stale host, English input, "hello" typed (asks nothing), the stand-in answering 0.
    private func staleBox(_ field: Magic.Field, _ shows: Shows, there: String = "测试") throws -> (typist: Typist, spy: Tests.Spy) {
        let typist = try TeamsAt.typist(field, shows, trigger: "@", input: .english, there: there)
        let spy = Tests.accessibility(0, in: typist)
        return (typist, spy)
    }

    /// c. After a key passed on to the app that typed nothing (⌫, ⌘⌫, ⌘X, ⌃U, ⌘V): exactly one read, once the key is answered.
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

    /// c. After a click the session hears of: exactly one read.
    @Test(arguments: Backspace.reads, Shows.behind)
    func aReadIsAskedAfterAClickHeardAsAnEvent(field: Magic.Field, shows: Shows) throws {
        let (typist, spy) = try staleBox(field, shows)
        typist.rig.clickInTheField()
        #expect(spy.count == 1, "\(field), \(shows): a click asked \(spy.count) reads, exactly one: \(typist.state)")
    }

    /// c. When a field takes the focus, and when the app comes back to it: exactly one read each.
    @Test(arguments: Backspace.reads, Shows.behind)
    func aReadIsAskedWhenAFieldTakesTheFocus(field: Magic.Field, shows: Shows) throws {
        let (typist, spy) = try staleBox(field, shows)
        typist.host.focus()
        #expect(spy.count == 1, "\(field), \(shows): a field took the focus, asked \(spy.count) reads, exactly one: \(typist.state)")
        typist.host.send(.blur)
        typist.host.focus()
        #expect(spy.count == 2, "\(field), \(shows): the app came back, asked \(spy.count) reads in all, two: \(typist.state)")
    }

    /// c. Not after letters typed or text the session put in (pinyin picked, the magic key's own character, a ⌫ the session
    /// takes itself to edit pinyin): no read at all.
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

    /// c. Never in a host that is not stale: no read for any event.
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

    /// c. Never during secure input: once the field is focused (a read may be asked as it takes the focus, before the shell
    /// can tell), no event asks.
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

    /// c. Never in a field the shell told to be a password field: once that is told, no event asks.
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

    /// c. Never where the field's text stays here (a terminal): no read for any event, the focus included.
    @Test(arguments: [Magic.Field.terminal, .terminalMacReads], Shows.behind)
    func noReadWhereTheTextStaysHere(field: Magic.Field, shows: Shows) throws {
        let (typist, spy) = try staleBox(field, shows, there: "")
        typist.host.focus()
        typist.rig.clickInTheField()
        for (_, key) in Self.passedOn { typist.rig.press(key) }
        #expect(spy.count == 0, "\(field), \(shows): a terminal asked \(spy.count) reads: \(typist.state)")
    }
}
