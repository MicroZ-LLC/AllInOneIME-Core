import Foundation
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

@Suite(.serialized)
struct TeamsAtAccessibilityCaretBeforeRunTests {
    typealias Magic = TeamsAt.Magic
    typealias Backspace = TeamsAt.Backspace
    typealias Typist = TeamsAt.Typist
    typealias Shows = TeamsAt.Shows
    typealias Tests = TeamsAtAccessibilityCaretTests

    @Test(arguments: Backspace.reads, Shows.behind)
    func aTypedLetterBackspacedOutOfANewSessionTheListOpens(field: Magic.Field, shows: Shows) throws {
        for trigger in Magic.allTriggers {
            let typist = try TeamsAt.typist(field, shows, trigger: trigger, input: .english, there: "测试")
            let spy = Tests.accessibility(0, in: typist)
            typist.type("a")
            typist.backspace()
            typist.magicKey()
            let literal = Magic.character(trigger, in: .english)
            #expect(typist.listOpen && !typist.host.document.hasSuffix(literal),
                    "\(field), \(shows): 测试 told, a ⌫, accessibility 0, \(trigger): \(typist.state)")
            #expect(spy.count >= 1, "\(field), \(shows), \(trigger): nothing asked before the key: \(typist.state)")
        }
    }

    @Test(arguments: Backspace.reads, Shows.behind)
    func theRunBackspacedExactlyTheListOpens(field: Magic.Field, shows: Shows) throws {
        for trigger in Magic.allTriggers {
            let typist = try TeamsAt.typist(field, shows, trigger: trigger, input: .chinese, there: "@")
            let spy = Tests.accessibility(0, in: typist)
            typist.rig.clickInTheField()
            typist.backspace()
            typist.rig.type("nihao")
            typist.rig.press(FakeHost.space)
            try #require(typist.host.document == "@你好", "the premise: \(field), \(shows): \(typist.state)")
            TeamsAt.backspace(2, in: typist)
            typist.magicKey()
            #expect(typist.listOpen,
                    "\(field), \(shows): @ there, click, ⌫, nihao ␣, ⌫ x2, accessibility 0, \(trigger): \(typist.state)")
            #expect(spy.count >= 1, "\(field), \(shows), \(trigger): nothing asked before the key: \(typist.state)")
        }
    }

    @Test(arguments: Backspace.reads, Shows.behind)
    func aPasteTheSessionDidNotPutInThenTheKeyIsItsOwn(field: Magic.Field, shows: Shows) throws {
        for trigger in Magic.allTriggers {
            let typist = try TeamsAt.typist(field, shows, trigger: trigger, input: .english)
            let host = typist.host
            host.send(.passwordField(false, focus: host.session.fieldSession))
            host.clipboardNow = Date(timeIntervalSince1970: 1_000_000)
            host.clipboard = .text("bob")
            let spy = Tests.accessibility(0, in: typist)
            typist.rig.press(FakeHost.controlV)
            try #require(host.panel == nil && !typist.listOpen,
                         "the premise (clipboard history off: ⌃V is the app's): \(field), \(shows): \(typist.state)")
            host.document += "bob"
            let afterPaste = spy.count
            typist.magicKey()
            #expect(TeamsAt.typedItsOwn(typist, trigger, .english) && host.document.hasPrefix("bob"),
                    "\(field), \(shows): ⌃V bob, accessibility 0, \(trigger): \(typist.state)")
            #expect(afterPaste <= 1 && spy.count - afterPaste <= 1,
                    "\(field), \(shows), \(trigger): asked \(afterPaste) then \(spy.count - afterPaste) times, at most once per event: \(typist.state)")
        }
    }

    @Test(arguments: Backspace.reads, Shows.behind)
    func realTextBeforeTheRunKeepsTheMidLineRule(field: Magic.Field, shows: Shows) throws {
        for trigger in Magic.allTriggers {
            let typist = try TeamsAt.typist(field, shows, trigger: trigger, input: .english, there: "x")
            let spy = Tests.accessibility(1, in: typist)
            typist.type("a")
            typist.backspace()
            typist.magicKey()
            #expect(TeamsAt.typedItsOwn(typist, trigger, .english) && typist.host.document.hasPrefix("x"),
                    "\(field), \(shows): x told, a ⌫, accessibility 1, \(trigger): \(typist.state)")
            #expect(spy.count <= 1, "\(field), \(shows), \(trigger): asked \(spy.count) times, at most once per event: \(typist.state)")
        }
    }

    @Test(arguments: Backspace.reads, Shows.behind)
    func atMostOneQuestionPerKey(field: Magic.Field, shows: Shows) throws {
        for trigger in Magic.allTriggers {
            let typist = try TeamsAt.typist(field, shows, trigger: trigger, input: .english, there: "x")
            let spy = Tests.accessibility(1, in: typist)
            TeamsAt.takeFocus(typist)
            let atFocus = spy.count
            typist.magicKey()
            let first = spy.count - atFocus
            typist.magicKey()
            #expect(atFocus <= 1 && first <= 1 && spy.count - atFocus - first <= 1,
                    "\(field), \(shows), \(trigger): asked \(atFocus), \(first), then \(spy.count - atFocus - first) times: \(typist.state)")
        }
    }

    static let commandBackspace = KeyEvent(keyCode: VirtualKey.delete, characters: "\u{7F}", modifiers: .command)
    static let commandX = KeyEvent(keyCode: 0x07, characters: "x", charactersIgnoringModifiers: "x", modifiers: .command)
    static let controlU = KeyEvent(keyCode: 0x20, characters: "\u{15}", charactersIgnoringModifiers: "u", modifiers: .control)

    private func aShortcutEmptiesTheBox(_ shortcut: KeyEvent, _ name: String, field: Magic.Field, shows: Shows) throws {
        for trigger in Magic.allTriggers {
            let typist = try TeamsAt.typist(field, shows, trigger: trigger, input: .english)
            let spy = Tests.accessibility(0, in: typist)
            typist.type("hello")
            typist.rig.press(shortcut)
            try #require(typist.host.panel == nil && !typist.listOpen && typist.host.document == "hello",
                         "the premise (the shortcut is the app's): \(field), \(shows), \(name): \(typist.state)")
            typist.magicKey()
            let literal = Magic.character(trigger, in: .english)
            #expect(typist.listOpen && !typist.host.document.hasSuffix(literal),
                    "\(field), \(shows): hello, \(name), accessibility 0, \(trigger): \(typist.state)")
            #expect(spy.count >= 1, "\(field), \(shows), \(trigger): nothing asked before the key: \(typist.state)")
        }
    }

    @Test(arguments: Backspace.reads, Shows.behind)
    func commandBackspaceEmptiesTheBoxTheListOpens(field: Magic.Field, shows: Shows) throws {
        try aShortcutEmptiesTheBox(Self.commandBackspace, "⌘⌫", field: field, shows: shows)
    }

    @Test(arguments: Backspace.reads, Shows.behind)
    func commandXEmptiesTheBoxTheListOpens(field: Magic.Field, shows: Shows) throws {
        try aShortcutEmptiesTheBox(Self.commandX, "⌘X", field: field, shows: shows)
    }

    @Test(arguments: Backspace.reads, Shows.behind)
    func controlUEmptiesTheBoxTheListOpens(field: Magic.Field, shows: Shows) throws {
        try aShortcutEmptiesTheBox(Self.controlU, "⌃U", field: field, shows: shows)
    }
}
