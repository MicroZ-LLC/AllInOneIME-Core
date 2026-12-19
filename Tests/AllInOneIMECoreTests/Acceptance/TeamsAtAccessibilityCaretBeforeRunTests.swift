import Foundation
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

// The Teams accessibility hook where the record of what came before the run decides (0.7.9, "teams-at-ax", round 3 of the
// review of PR #27, review-27-r3.md). Acceptance tests written by an author other than the fix's (AGENTS.md rule 11).
//
// The bug: the hook `SessionServices.caretOffsetFromAccessibility` is asked only when the client's character is believed
// as it is. When the client tells a character ⌫ took out, the core goes by `LastTyped.beforeRun`, which in a stale host
// was itself copied from the stale client when the run started (a new session; a click and a ⌫). The hook is never asked,
// the stale character decides, and the magic key types a literal "@" in a box that is really empty.
//
// The decided fix: in a stale host also ask the hook (once per key) when the believed character comes from `beforeRun`
// and not from text the session typed or put in. Only an answer of 0 counts; any other answer keeps the mid-line rule.
//
//   1. New session, the client tells "测试" while the box is empty (Accessibility 0): "a", ⌫, the key opens the list.
//   2. Test (c) of TeamsAtAccessibilityCaretTests with ⌫ x2 (exactly the 你好 put in): the list opens.
//   3. Control: text the session did not put in (a ⌃V the app takes, "bob" pasted), the key at once, Accessibility still
//      says 0 (it lags): the key's own character after "bob", no list.
//   4. Controls: real text "x" before the run (Accessibility 1): "a", ⌫, the key is the mid-line rule, the key's own
//      character. At most one question per key.
//   5-7. Follow-up (review of 4f0c6c2f): "hello", then a shortcut the app takes that empties the box (⌘⌫, ⌘X, ⌃U), the
//      client still tells "hello" (stale or lagging), Accessibility 0, the key: the list opens, the hook asked once. Only a
//      paste (3) may keep the key's own character.
// Assumptions: 1 and 4 type in English input (a letter goes straight to the app, as the reviewer's reproduction); 2 in
// Chinese input as test (c); 3 in English input with clipboard history off so that ⌃V is passed to the app.
@Suite(.serialized)
struct TeamsAtAccessibilityCaretBeforeRunTests {
    typealias Magic = TeamsAt.Magic
    typealias Backspace = TeamsAt.Backspace
    typealias Typist = TeamsAt.Typist
    typealias Shows = TeamsAt.Shows
    typealias Tests = TeamsAtAccessibilityCaretTests

    /// 1. A new session, the client tells "测试", the box is empty (Accessibility 0): "a" ⌫ then the key opens the list,
    /// nothing literal typed, the hook asked exactly once.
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
            #expect(spy.count == 1, "\(field), \(shows), \(trigger): asked \(spy.count) times, exactly once: \(typist.state)")
        }
    }

    /// 2. Test (c) with ⌫ x2, exactly the 你好 that was put in: the list opens, the hook asked exactly once.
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
            #expect(spy.count == 1, "\(field), \(shows), \(trigger): asked \(spy.count) times, exactly once: \(typist.state)")
        }
    }

    /// 3. Control: "bob" put in by the app (⌃V passed through; the session did not put it in), the key at once, Accessibility
    /// still 0 (it lags): the key's own character after "bob", no list. The hook may be asked at most once.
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
            typist.magicKey()
            #expect(TeamsAt.typedItsOwn(typist, trigger, .english) && host.document.hasPrefix("bob"),
                    "\(field), \(shows): ⌃V bob, accessibility 0, \(trigger): \(typist.state)")
            #expect(spy.count <= 1, "\(field), \(shows), \(trigger): asked \(spy.count) times, at most once: \(typist.state)")
        }
    }

    /// 4. Control: real text "x" before the run (the client tells it; Accessibility 1): "a" ⌫ then the key is the mid-line
    /// rule, the key's own character, no list; the hook asked at most once.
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
            #expect(spy.count <= 1, "\(field), \(shows), \(trigger): asked \(spy.count) times, at most once: \(typist.state)")
        }
    }

    /// 4. Control: two key presses ask at most once each (here the second key is typed after the first one's literal).
    @Test(arguments: Backspace.reads, Shows.behind)
    func atMostOneQuestionPerKey(field: Magic.Field, shows: Shows) throws {
        for trigger in Magic.allTriggers {
            let typist = try TeamsAt.typist(field, shows, trigger: trigger, input: .english, there: "x")
            let spy = Tests.accessibility(1, in: typist)
            typist.magicKey()
            let first = spy.count
            typist.magicKey()
            #expect(first <= 1 && spy.count - first <= 1,
                    "\(field), \(shows), \(trigger): asked \(first) then \(spy.count - first) times: \(typist.state)")
        }
    }

    // MARK: - 5-7: a shortcut that empties the box is not a paste

    static let commandBackspace = KeyEvent(keyCode: VirtualKey.delete, characters: "\u{7F}", modifiers: .command)
    static let commandX = KeyEvent(keyCode: 0x07, characters: "x", charactersIgnoringModifiers: "x", modifiers: .command)
    static let controlU = KeyEvent(keyCode: 0x20, characters: "\u{15}", charactersIgnoringModifiers: "u", modifiers: .control)

    /// "hello" typed, `shortcut` passed on to the app which empties the box with it (the client still tells "hello": the
    /// document is left as it is), Accessibility 0, the key: the list opens, nothing literal, the hook asked exactly once.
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
            #expect(spy.count == 1, "\(field), \(shows), \(trigger): asked \(spy.count) times, exactly once: \(typist.state)")
        }
    }

    /// 5. ⌘⌫ empties the box.
    @Test(arguments: Backspace.reads, Shows.behind)
    func commandBackspaceEmptiesTheBoxTheListOpens(field: Magic.Field, shows: Shows) throws {
        try aShortcutEmptiesTheBox(Self.commandBackspace, "⌘⌫", field: field, shows: shows)
    }

    /// 6. ⌘X empties the box (the app cuts all of it).
    @Test(arguments: Backspace.reads, Shows.behind)
    func commandXEmptiesTheBoxTheListOpens(field: Magic.Field, shows: Shows) throws {
        try aShortcutEmptiesTheBox(Self.commandX, "⌘X", field: field, shows: shows)
    }

    /// 7. A ⌃ shortcut that is no paste (⌃U, kill the line) empties the box.
    @Test(arguments: Backspace.reads, Shows.behind)
    func controlUEmptiesTheBoxTheListOpens(field: Magic.Field, shows: Shows) throws {
        try aShortcutEmptiesTheBox(Self.controlU, "⌃U", field: field, shows: shows)
    }
}
