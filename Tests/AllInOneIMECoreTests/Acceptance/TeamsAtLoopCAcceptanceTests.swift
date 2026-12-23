import Foundation
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

@Suite(.serialized)
struct TeamsAtLoopCAcceptanceTests {
    typealias Base = TeamsAtAccessibilityCaretTests
    typealias Magic = TeamsAt.Magic
    typealias Backspace = TeamsAt.Backspace
    typealias Typist = TeamsAt.Typist
    typealias Shows = TeamsAt.Shows

    static let commandV = TeamsAtAccessibilityCaretAsyncTests.commandV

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

    @Test(arguments: Backspace.reads, Shows.behind)
    func anAnswerAskedAtAPasteIsNotUsedWithinTheWindow(field: Magic.Field, shows: Shows) throws {
        for (trigger, typist) in try pasted(field, shows) {
            typist.magicKey()
            #expect(typist.host.document.hasPrefix("bob") && TeamsAt.typedItsOwn(typist, trigger, .english),
                    "\(field), \(shows): ⌘V bob, answer 0, at once, \(trigger): \(typist.state)")
        }
    }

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

    private func focusedByAClick(_ field: Magic.Field, _ shows: Shows, trigger: String, answer: Int?,
                                 letGoAfter wait: TimeInterval = 0) throws -> Typist {
        let typist = try TeamsAt.typist(field, shows, trigger: trigger, input: .chinese, there: "测试")
        Base.accessibility(answer, in: typist)
        typist.rig.world.button()
        TeamsAt.takeFocus(typist)
        try #require(!typist.host.caretOffsetReads.isEmpty, "the premise (a read is asked as the field takes the focus): \(typist.state)")
        guard wait > 0 else {
            typist.rig.world.button()
            return typist
        }
        Thread.sleep(forTimeInterval: wait)
        typist.rig.world.buttonJustBeforeTheNextKey()
        return typist
    }

    @Test(arguments: Backspace.reads, Shows.behind)
    func theButtonUpOfTheClickThatBroughtTheFocusKeepsTheAnswer(field: Magic.Field, shows: Shows) throws {
        for trigger in Magic.allTriggers {
            let typist = try focusedByAClick(field, shows, trigger: trigger, answer: 0)
            typist.magicKey()
            #expect(typist.listOpen && typist.host.document == "测试",
                    "\(field), \(shows): click unheard, focus, button-up, 测试 told, answer 0, \(trigger): \(typist.state)")
        }
    }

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

    @Test(arguments: Backspace.reads, Shows.behind)
    func aButtonLongAfterTheFocusAskDropsTheAnswer(field: Magic.Field, shows: Shows) throws {
        let typist = try focusedByAClick(field, shows, trigger: "@", answer: 0, letGoAfter: LastTyped.clickLetGo + 0.1)
        typist.magicKey()
        #expect(TeamsAt.typedItsOwn(typist, "@", .chinese) && typist.host.document.hasPrefix("测试"),
                "\(field), \(shows): focus, a button \(LastTyped.clickLetGo + 0.1) s after the ask, answer 0, @: \(typist.state)")
    }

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

    @Test(arguments: Backspace.reads, Shows.behind)
    func aButtonAfterTheAnswerDropsItWhereButtonsAreTold(field: Magic.Field, shows: Shows) throws {
        let typist = try TeamsAt.typist(field, shows, trigger: "@", input: .english, there: "测试")
        Base.accessibility(0, in: typist)
        typist.type("a")
        typist.backspace()
        try #require(!typist.host.caretOffsetReads.isEmpty, "the premise (a read was asked at the ⌫): \(typist.state)")
        typist.rig.world.buttonJustBeforeTheNextKey()
        typist.magicKey()
        #expect(TeamsAt.typedItsOwn(typist, "@", .english) && typist.host.document.hasPrefix("测试"),
                "\(field), \(shows): 测试 told, a ⌫, answer 0, a button, @: \(typist.state)")
    }
}
