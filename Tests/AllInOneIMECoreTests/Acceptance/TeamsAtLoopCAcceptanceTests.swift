import Foundation
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

// The last loop of the Teams caret-offset round (0.7.9, "teams-at-ax", DESIGN.md "Loop C decisions", problems P1, P2, P6; P4's
// session-level tests are in TeamsAtUnheardClickAcceptanceTests). Acceptance tests written by an author other than the fix's
// (AGENTS.md rule 11), from that spec. Model: as TeamsAtAccessibilityCaretAsyncTests; the stand-in for Accessibility
// (`FakeHost.accessibilityCaretOffset`) answers before the next key. Real clock where the spec has times (the paste window
// 0.5 s, `LastTyped.clickLetGo`).
//
// P1: an answer asked within the paste window (0.5 s after a ⌘V the app took) is never used, even after the window: the ask
//     records that the paste was just seen (`CaretOffsetRead.ask(..., atPaste:)`) and `current` refuses it. Stale host, empty
//     box, ⌘V "bob" (the read asked at the paste is answered 0: Accessibility lags), 0.6 s later the magic key: "bob" and the
//     key's own character, no list. Today the list opens (`document "bob", draft "@", rows [...]`); 167d87d0 (a synchronous
//     read at the key) passed. Control (passes today): the key within the window.
// P2: the answer asked at the focus is not dropped by the button-up of the click that brought the focus (the mouse-down not
//     heard by this session, the button-up after the ask): a focus ask excuses button use within `LastTyped.clickLetGo` after
//     it, as a click ask does. A new session, the client tells "测试", the box is empty, answer 0: the list opens. Today the
//     button-up counts as a click since the ask: the answer is dropped, the key is literal (`document "测试！"`, draft "").
//     Controls: no button-up (passes today); a button used more than `clickLetGo` after the ask still drops the answer.
// P6: with a button teller set (`buttonUsedWithin`, as the Mac's), the wheel (pointer true, button false) after a current 0
//     answer does not drop it: the list opens. Today `current` asks `caretMayHaveMoved`, which counts the pointer too: dropped.
@Suite(.serialized)
struct TeamsAtLoopCAcceptanceTests {
    typealias Base = TeamsAtAccessibilityCaretTests
    typealias Magic = TeamsAt.Magic
    typealias Backspace = TeamsAt.Backspace
    typealias Typist = TeamsAt.Typist
    typealias Shows = TeamsAt.Shows

    static let commandV = TeamsAtAccessibilityCaretAsyncTests.commandV

    // MARK: - P1

    /// A stale host, an empty box, the shell told it is no password field, Accessibility answering 0, ⌘V of "bob" taken by the
    /// app (the field then tells "bob"): one typist for each magic key.
    private func pasted(_ field: Magic.Field, _ shows: Shows) throws -> [(trigger: String, typist: Typist)] {
        try Magic.allTriggers.map { trigger in
            let typist = try TeamsAt.typist(field, shows, trigger: trigger, input: .english)
            let host = typist.host
            host.send(.passwordField(false, focus: host.session.fieldSession))
            Base.accessibility(0, in: typist)
            typist.rig.press(Self.commandV)
            try #require(host.panel == nil && !typist.listOpen && !host.caretOffsetReads.isEmpty,
                         "the premise (the paste is the app's, a read was asked): \(field), \(shows): \(typist.state)")
            host.document += "bob"
            return (trigger, typist)
        }
    }

    /// P1. ⌘V "bob", the read asked at the paste answered 0, 0.6 s (past the paste window, real clock, once for all the keys),
    /// the key: "bob" and the key's own character, no list.
    @Test(arguments: Backspace.reads, Shows.behind)
    func anAnswerAskedAtAPasteIsNotUsedAfterTheWindow(field: Magic.Field, shows: Shows) throws {
        let typists = try pasted(field, shows)
        Thread.sleep(forTimeInterval: 0.6)
        for (trigger, typist) in typists {
            typist.magicKey()
            #expect(typist.host.document.hasPrefix("bob") && TeamsAt.typedItsOwn(typist, trigger, .english),
                    "\(field), \(shows): ⌘V bob, answer 0, 0.6 s, \(trigger): \(typist.state)")
        }
    }

    /// P1, control (passes today): the same within the window, with no wait.
    @Test(arguments: Backspace.reads, Shows.behind)
    func anAnswerAskedAtAPasteIsNotUsedWithinTheWindow(field: Magic.Field, shows: Shows) throws {
        for (trigger, typist) in try pasted(field, shows) {
            typist.magicKey()
            #expect(typist.host.document.hasPrefix("bob") && TeamsAt.typedItsOwn(typist, trigger, .english),
                    "\(field), \(shows): ⌘V bob, answer 0, at once, \(trigger): \(typist.state)")
        }
    }

    /// P1, control (passes today): ⌘⌫ is no paste (it empties the box); its answer 0, 0.6 s later, still opens the list.
    @Test(arguments: Backspace.reads, Shows.behind)
    func anAnswerAskedAtACommandBackspaceIsUsedAfterTheWindow(field: Magic.Field, shows: Shows) throws {
        let typist = try TeamsAt.typist(field, shows, trigger: "@", input: .english, there: "测试")
        Base.accessibility(0, in: typist)
        typist.rig.press(TeamsAtAccessibilityCaretBeforeRunTests.commandBackspace)
        try #require(!typist.host.caretOffsetReads.isEmpty, "the premise (a read was asked): \(typist.state)")
        Thread.sleep(forTimeInterval: 0.6)
        typist.magicKey()
        #expect(typist.listOpen, "\(field), \(shows): 测试, ⌘⌫, answer 0, 0.6 s, @: \(typist.state)")
    }

    // MARK: - P2

    /// A new session whose field the click brought the focus to: the button went down unheard (before the session knew of the
    /// field), the focus is asked about, then the button comes up (a button used just after the ask). The client tells "测试".
    private func focusedByAClick(_ field: Magic.Field, _ shows: Shows, trigger: String, answer: Int?,
                                 letGoAfter wait: TimeInterval = 0) throws -> Typist {
        let typist = try TeamsAt.typist(field, shows, trigger: trigger, input: .chinese, there: "测试")
        Base.accessibility(answer, in: typist)
        typist.rig.world.button()  // the mouse-down, not heard
        TeamsAt.takeFocus(typist)
        try #require(!typist.host.caretOffsetReads.isEmpty, "the premise (a read is asked as the field takes the focus): \(typist.state)")
        if wait > 0 { Thread.sleep(forTimeInterval: wait) }
        typist.rig.world.button()  // the button-up
        return typist
    }

    /// P2. The button-up of the click that brought the focus, right after the ask, does not drop the answer 0: the list opens.
    @Test(arguments: Backspace.reads, Shows.behind)
    func theButtonUpOfTheClickThatBroughtTheFocusKeepsTheAnswer(field: Magic.Field, shows: Shows) throws {
        for trigger in Magic.allTriggers {
            let typist = try focusedByAClick(field, shows, trigger: trigger, answer: 0)
            typist.magicKey()
            #expect(typist.listOpen && typist.host.document == "测试",
                    "\(field), \(shows): click unheard, focus, button-up, 测试 told, answer 0, \(trigger): \(typist.state)")
        }
    }

    /// P2, control (passes today): no button after the ask.
    @Test(arguments: Backspace.reads, Shows.behind)
    func aFocusWithNoButtonAfterTheAskKeepsTheAnswer(field: Magic.Field, shows: Shows) throws {
        for trigger in Magic.allTriggers {
            let typist = try TeamsAt.typist(field, shows, trigger: trigger, input: .chinese, there: "测试")
            Base.accessibility(0, in: typist)
            typist.rig.world.button()
            TeamsAt.takeFocus(typist)
            typist.magicKey()
            #expect(typist.listOpen, "\(field), \(shows): click unheard, focus, 测试 told, answer 0, \(trigger): \(typist.state)")
        }
    }

    /// P2, control (passes today and after): a button used MORE than `clickLetGo` after the ask is a click of its own: the
    /// caret may have moved, the answer is dropped, the key's own character.
    @Test(arguments: Backspace.reads, Shows.behind)
    func aButtonLongAfterTheFocusAskDropsTheAnswer(field: Magic.Field, shows: Shows) throws {
        let typist = try focusedByAClick(field, shows, trigger: "@", answer: 0, letGoAfter: LastTyped.clickLetGo + 0.1)
        typist.magicKey()
        #expect(TeamsAt.typedItsOwn(typist, "@", .chinese) && typist.host.document.hasPrefix("测试"),
                "\(field), \(shows): focus, a button \(LastTyped.clickLetGo + 0.1) s after the ask, answer 0, @: \(typist.state)")
    }

    // MARK: - P6

    /// P6. A shell that tells buttons (not the wheel): the wheel used after the current answer 0 does not drop it.
    @Test(arguments: Backspace.reads, Shows.behind)
    func theWheelAfterTheAnswerKeepsItWhereButtonsAreTold(field: Magic.Field, shows: Shows) throws {
        for trigger in Magic.allTriggers {
            let typist = try TeamsAt.typist(field, shows, trigger: trigger, input: .chinese, there: "测试")
            Base.accessibility(0, in: typist)
            TeamsAt.takeFocus(typist)
            let wheel = TeamsAtUnheardClickAcceptanceTests.Wheel()
            typist.host.session.services.buttonUsedWithin = { _ in false }
            typist.host.session.services.pointerUsedWithin = { wheel.used(within: $0) }
            wheel.turn()
            typist.magicKey()
            #expect(typist.listOpen && typist.host.document == "测试",
                    "\(field), \(shows): 测试 told, answer 0, the wheel, \(trigger): \(typist.state)")
        }
    }

    /// P6, control (passes today and after): with the button teller, a button used after a current answer drops it. The answer
    /// is asked at a ⌫ (no click grace there): "a" ⌫, the read answered 0, a button, then the key goes by the field's literal.
    @Test(arguments: Backspace.reads, Shows.behind)
    func aButtonAfterTheAnswerDropsItWhereButtonsAreTold(field: Magic.Field, shows: Shows) throws {
        let typist = try TeamsAt.typist(field, shows, trigger: "@", input: .english, there: "测试")
        Base.accessibility(0, in: typist)
        typist.type("a")
        typist.backspace()
        try #require(!typist.host.caretOffsetReads.isEmpty, "the premise (a read was asked at the ⌫): \(typist.state)")
        typist.rig.world.button()
        typist.magicKey()
        #expect(TeamsAt.typedItsOwn(typist, "@", .english) && typist.host.document.hasPrefix("测试"),
                "\(field), \(shows): 测试 told, a ⌫, answer 0, a button, @: \(typist.state)")
    }
}
