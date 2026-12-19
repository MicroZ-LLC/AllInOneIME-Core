import Foundation
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

// The magic key in a Microsoft Teams box that is really empty while the input client still tells deleted characters
// (0.7.9, "teams-at-ax"). Acceptance tests written by an author other than the fix's (AGENTS.md rule 11), from this spec.
//
// The bug: in a stale-after-backspace host (`SessionServices.staleAfterBackspace`: Teams's web view) the client keeps telling
// characters ⌫ took out. With no record of what was deleted (a new session; a click and a ⌫ that forgot the record; a run
// whose starting character was copied from the stale client) the core believes that character, so the magic key in the EMPTY
// box types a literal "@" (the mid-line rule) and the list does not open.
//
// The decided fix (DESIGN.md, item 1; the first version of these tests used a synchronous hook on the services, which waited
// on the key's thread and is gone): in a stale host the core asks `SessionOutput.readCaretOffset(id:focus:)` OFF the key's
// path after the events that can leave the field stale (a passed-on key that typed nothing, a click heard, a field taking the
// focus), and the shell answers `SessionEvent.caretOffset(Int?, id:focus:)`: the number of characters before the caret as
// the host's Accessibility tells, nil unknown. The magic key uses an answer that is still current (see
// TeamsAtAccessibilityCaretAsyncTests): 0, the list opens; any other answer, nil, or none: the field's character stands.
// Never asked in a host that is not stale, and not after letters typed or text put in by the session.
//
// Model: a stale client is a `FakeHost` whose `document` is what the CLIENT tells ("测试"), while the truth is an empty
// box; the stand-in for Accessibility is `FakeHost.accessibilityCaretOffset`, which answers each read asked before the next
// key (as the shell does, off the key's path). Where a test has no ask to answer yet (a new session), the field takes the
// focus again (`TeamsAt.takeFocus`), the ask a stale host makes then.
//   a. a new session, the client tells "测试", Accessibility 0: the key opens the list, nothing typed.
//   b. the box holds "@" (the client tells it), a click, ⌫ (the client still tells "@"), Accessibility 0: the list opens.
//      (The "@" is put in as text of its own the input method never saw.)
//   c. from b: "nihao" (the stand-in engine's word for ceshi), Space (你好 put in), ⌫ x3, Accessibility 0: the list opens.
// Controls (pass today and after):
//   d. real text "ab", Accessibility 2: "ab@", no list. e. Accessibility nil, or a number other than 0 while the client
//   tells a character: today's result, the key's own character. f. a host that is not stale: never asked (spy count 0),
//   the mid-line rule as today. g. ordinary letters never ask (spy count 0).
@Suite(.serialized)
struct TeamsAtAccessibilityCaretTests {
    typealias Magic = TeamsAt.Magic
    typealias Backspace = TeamsAt.Backspace
    typealias Typist = TeamsAt.Typist
    typealias Shows = TeamsAt.Shows

    /// Counts how often the core asks (`SessionOutput.readCaretOffset`), and has the stand-in answer `answer` each time.
    final class Spy: @unchecked Sendable {
        private let lock = NSLock()
        private var told: Int?
        private let host: FakeHost
        var answer: Int? {
            get { lock.lock(); defer { lock.unlock() }; return told }
            set { lock.lock(); defer { lock.unlock() }; told = newValue }
        }
        init(answering answer: Int?, host: FakeHost) { (told, self.host) = (answer, host) }
        /// The reads asked so far.
        var count: Int { host.caretOffsetReads.count }
    }

    @discardableResult
    static func accessibility(_ answer: Int?, in typist: Typist) -> Spy {
        let spy = Spy(answering: answer, host: typist.host)
        typist.host.accessibilityCaretOffset = { [spy] _ in spy.answer }
        return spy
    }

    // MARK: - a, b, c: the box is empty, Accessibility says 0, the list opens

    /// a. New session, the client tells "测试" before the caret, Accessibility 0: the list opens, nothing typed.
    @Test(arguments: Backspace.reads, Shows.behind)
    func aNewSessionTheListOpens(field: Magic.Field, shows: Shows) throws {
        for trigger in Magic.allTriggers {
            let typist = try TeamsAt.typist(field, shows, trigger: trigger, input: .chinese, there: "测试")
            Self.accessibility(0, in: typist)
            TeamsAt.takeFocus(typist)
            typist.magicKey()
            #expect(typist.listOpen && typist.host.document == "测试",
                    "\(field), \(shows): new session, client tells 测试, accessibility 0, \(trigger): \(typist.state)")
        }
    }

    /// b. "@" in the box, a click, ⌫ (the client still tells "@"), Accessibility 0: the list opens.
    @Test(arguments: Backspace.reads, Shows.behind)
    func aClickAndBackspaceTheListOpens(field: Magic.Field, shows: Shows) throws {
        for trigger in Magic.allTriggers {
            let typist = try TeamsAt.typist(field, shows, trigger: trigger, input: .chinese, there: "@")
            Self.accessibility(0, in: typist)
            typist.rig.clickInTheField()
            typist.backspace()
            typist.magicKey()
            #expect(typist.listOpen && typist.host.document == "@",
                    "\(field), \(shows): @ there, click, ⌫, accessibility 0, \(trigger): \(typist.state)")
        }
    }

    /// c. From b: "nihao", Space (你好 put in), ⌫ x3, Accessibility 0: the list opens.
    @Test(arguments: Backspace.reads, Shows.behind)
    func aRunAfterTheClickThenEmptiedTheListOpens(field: Magic.Field, shows: Shows) throws {
        for trigger in Magic.allTriggers {
            let typist = try TeamsAt.typist(field, shows, trigger: trigger, input: .chinese, there: "@")
            Self.accessibility(0, in: typist)
            typist.rig.clickInTheField()
            typist.backspace()
            // The field does not catch up with the ⌫ before the run (Teams stays behind for minutes): the run is put in
            // after the stale "@" (`typist.type` would make the field catch up first), so the run's starting character,
            // as the client tells it, is the stale "@".
            typist.rig.type("nihao")
            typist.rig.press(FakeHost.space)
            try #require(typist.host.document == "@你好", "the premise: \(field), \(shows): \(typist.state)")
            TeamsAt.backspace(3, in: typist)
            typist.magicKey()
            #expect(typist.listOpen,
                    "\(field), \(shows): @ there, click, ⌫, nihao ␣, ⌫ x3, accessibility 0, \(trigger): \(typist.state)")
        }
    }

    // MARK: - Controls

    /// d. Real text "ab", Accessibility 2: the key's own character after it, no list (the mid-line rule is unchanged).
    @Test(arguments: Backspace.reads, Shows.behind)
    func realTextAccessibilityNotZeroKeepsTheMidLineRule(field: Magic.Field, shows: Shows) throws {
        for trigger in Magic.allTriggers {
            let typist = try TeamsAt.typist(field, shows, trigger: trigger, input: .chinese, there: "ab")
            Self.accessibility(2, in: typist)
            TeamsAt.takeFocus(typist)
            typist.magicKey()
            #expect(TeamsAt.typedItsOwn(typist, trigger, .chinese) && typist.host.document.hasPrefix("ab"),
                    "\(field), \(shows): ab there, accessibility 2, \(trigger): \(typist.state)")
        }
    }

    /// e. Accessibility unknown (nil): today's result in the stale scenarios (a, b), the key's own character, no list. A number
    /// other than 0 (here 3, while the client tells a character) is the same.
    @Test(arguments: Backspace.reads, Shows.behind)
    func accessibilityUnknownOrNotZeroIsAsToday(field: Magic.Field, shows: Shows) throws {
        for answer in [Int?.none, 3] {
        for trigger in Magic.allTriggers {
            let a = try TeamsAt.typist(field, shows, trigger: trigger, input: .chinese, there: "测试")
            Self.accessibility(answer, in: a)
            TeamsAt.takeFocus(a)
            a.magicKey()
            #expect(TeamsAt.typedItsOwn(a, trigger, .chinese),
                    "\(field), \(shows), accessibility \(String(describing: answer)): new session, 测试, \(trigger): \(a.state)")

            let b = try TeamsAt.typist(field, shows, trigger: trigger, input: .chinese, there: "@")
            Self.accessibility(answer, in: b)
            b.rig.clickInTheField()
            b.backspace()
            b.magicKey()
            #expect(TeamsAt.typedItsOwn(b, trigger, .chinese),
                    "\(field), \(shows), accessibility \(String(describing: answer)): @ there, click, ⌫, \(trigger): \(b.state)")
        }
        }
    }

    /// f. A host that is not stale (`staleAfterBackspace` false), Accessibility would say 0: no read is ever asked (not at the
    /// focus, after a ⌫, a click), the mid-line rule as today (the client tells a character: the key's own character).
    @Test(arguments: Backspace.reads)
    func aHostThatIsNotStaleNeverAsks(field: Magic.Field) throws {
        for trigger in Magic.allTriggers {
            let typist = try TeamsAt.typist(field, .truthful, trigger: trigger, input: .chinese, there: "测试")
            let spy = Self.accessibility(0, in: typist)
            TeamsAt.takeFocus(typist)
            typist.backspace()
            typist.rig.clickInTheField()
            typist.magicKey()
            #expect(spy.count == 0, "\(field): not asked in a host that is not stale, \(trigger), asked \(spy.count) times")
            #expect(TeamsAt.typedItsOwn(typist, trigger, .chinese), "\(field): 测试 there, \(trigger): \(typist.state)")
        }
    }

    /// g. Ordinary letters (pinyin and English, with Space) never ask, in a stale host; the ⌫ and the click that follow ask at
    /// most once each (the events that can leave the field stale), and the letter after them asks nothing.
    @Test(arguments: Backspace.reads, Shows.behind)
    func ordinaryLettersNeverAsk(field: Magic.Field, shows: Shows) throws {
        for input in Magic.inputs {
            let typist = try TeamsAt.typist(field, shows, trigger: "@", input: input, there: "测试")
            let spy = Self.accessibility(0, in: typist)
            typist.type("nihao")
            typist.rig.press(FakeHost.space)
            typist.type("hello")
            #expect(spy.count == 0, "\(field), \(shows), \(input): letters asked \(spy.count) times: \(typist.state)")
            typist.backspace()
            #expect(spy.count <= 1, "\(field), \(shows), \(input): ⌫ asked \(spy.count) times, at most once: \(typist.state)")
            let afterBackspace = spy.count
            typist.rig.clickInTheField()
            #expect(spy.count - afterBackspace <= 1,
                    "\(field), \(shows), \(input): a click asked \(spy.count - afterBackspace) times, at most once: \(typist.state)")
            let afterClick = spy.count
            typist.type("a")
            #expect(spy.count == afterClick, "\(field), \(shows), \(input): a letter asked: \(typist.state)")
        }
    }

    // MARK: - Round 2: asked at most once per key press (P1), never where the session itself typed the character (P2)

    /// P1. One event asks at most once, though the magic key's read loop reads more than once (a selection is wanted too when
    /// the answer is 0; `Composer.magicKeyAtStart` decides again): scenarios a and b, Accessibility 0, the list opens (an
    /// answer was asked and handed over before the key), and the magic key itself asks nothing more than once.
    @Test(arguments: Backspace.reads, Shows.behind)
    func oneKeyPressAsksAtMostOnceWhenTheListOpens(field: Magic.Field, shows: Shows) throws {
        for trigger in Magic.allTriggers {
            let a = try TeamsAt.typist(field, shows, trigger: trigger, input: .chinese, there: "测试")
            let spyA = Self.accessibility(0, in: a)
            TeamsAt.takeFocus(a)
            let askedA = spyA.count
            a.magicKey()
            #expect(a.listOpen, "\(field), \(shows): new session, 测试, accessibility 0, \(trigger): \(a.state)")
            #expect(askedA == 1, "\(field), \(shows): new session, \(trigger): the focus asked \(askedA) times, once: \(a.state)")
            #expect(spyA.count - askedA <= 1, "\(field), \(shows): new session, \(trigger): the key asked \(spyA.count - askedA) times, at most once: \(a.state)")

            let b = try TeamsAt.typist(field, shows, trigger: trigger, input: .chinese, there: "@")
            let spyB = Self.accessibility(0, in: b)
            b.rig.clickInTheField()
            b.backspace()
            let askedB = spyB.count
            b.magicKey()
            #expect(b.listOpen, "\(field), \(shows): @, click, ⌫, accessibility 0, \(trigger): \(b.state)")
            #expect(askedB >= 1, "\(field), \(shows): @, click, ⌫, \(trigger): nothing was asked before the key: \(b.state)")
            #expect(spyB.count - askedB <= 1, "\(field), \(shows): @, click, ⌫, \(trigger): the key asked \(spyB.count - askedB) times, at most once: \(b.state)")
        }
    }

    /// P1. Accessibility not 0 (3: a stale client character): asked, answered, today's result (the key's own character).
    @Test(arguments: Backspace.reads, Shows.behind)
    func oneKeyPressAsksAtMostOnceWhenAccessibilityIsNotZero(field: Magic.Field, shows: Shows) throws {
        for trigger in Magic.allTriggers {
            let a = try TeamsAt.typist(field, shows, trigger: trigger, input: .chinese, there: "测试")
            let spyA = Self.accessibility(3, in: a)
            TeamsAt.takeFocus(a)
            let askedA = spyA.count
            a.magicKey()
            #expect(TeamsAt.typedItsOwn(a, trigger, .chinese), "\(field), \(shows): new session, accessibility 3, \(trigger): \(a.state)")
            #expect(askedA == 1, "\(field), \(shows): new session, accessibility 3, \(trigger): the focus asked \(askedA) times, once: \(a.state)")
            #expect(spyA.count - askedA <= 1, "\(field), \(shows): new session, accessibility 3, \(trigger): the key asked \(spyA.count - askedA) times, at most once: \(a.state)")

            let b = try TeamsAt.typist(field, shows, trigger: trigger, input: .chinese, there: "@")
            let spyB = Self.accessibility(3, in: b)
            b.rig.clickInTheField()
            b.backspace()
            let askedB = spyB.count
            b.magicKey()
            #expect(TeamsAt.typedItsOwn(b, trigger, .chinese), "\(field), \(shows): @, click, ⌫, accessibility 3, \(trigger): \(b.state)")
            #expect(askedB >= 1, "\(field), \(shows): @, click, ⌫, accessibility 3, \(trigger): nothing was asked before the key: \(b.state)")
            #expect(spyB.count - askedB <= 1, "\(field), \(shows): @, click, ⌫, accessibility 3, \(trigger): the key asked \(spyB.count - askedB) times, at most once: \(b.state)")
        }
    }

    /// h. Stale host, empty box, the field takes the focus (asks; Accessibility, 0, is handed over before the first key), the
    /// session types "ab" (English letters; the client tells "ab"), then the magic key: the session typed the character itself,
    /// so nothing more is asked and the answer is not believed (it is old: keys were handled since); the key's own character
    /// follows (mid-line rule).
    @Test(arguments: Backspace.reads, Shows.behind)
    func hTypedLettersThenTheKeyNeverAsks(field: Magic.Field, shows: Shows) throws {
        for trigger in Magic.allTriggers {
            let typist = try TeamsAt.typist(field, shows, trigger: trigger, input: .english)
            let spy = Self.accessibility(0, in: typist)
            TeamsAt.takeFocus(typist)
            let atFocus = spy.count
            typist.type("ab")
            try #require(typist.host.document == "ab", "the premise: \(field), \(shows): \(typist.state)")
            typist.magicKey()
            #expect(spy.count == atFocus, "\(field), \(shows), \(trigger): typed ab, asked \(spy.count - atFocus) times: \(typist.state)")
            #expect(TeamsAt.typedItsOwn(typist, trigger, .english) && typist.host.document.hasPrefix("ab"),
                    "\(field), \(shows), \(trigger): typed ab: \(typist.state)")
        }
    }

    /// h (Chinese). The same focus, the session commits 你好 (nihao, Space), then the key: nothing more asked, the key's own
    /// character after 你好.
    @Test(arguments: Backspace.reads, Shows.behind)
    func hCommittedWordThenTheKeyNeverAsks(field: Magic.Field, shows: Shows) throws {
        for trigger in Magic.allTriggers {
            let typist = try TeamsAt.typist(field, shows, trigger: trigger, input: .chinese)
            let spy = Self.accessibility(0, in: typist)
            TeamsAt.takeFocus(typist)
            let atFocus = spy.count
            typist.type("nihao")
            typist.rig.press(FakeHost.space)
            try #require(typist.host.document == "你好", "the premise: \(field), \(shows): \(typist.state)")
            typist.magicKey()
            #expect(spy.count == atFocus, "\(field), \(shows), \(trigger): committed 你好, asked \(spy.count - atFocus) times: \(typist.state)")
            #expect(TeamsAt.typedItsOwn(typist, trigger, .chinese) && typist.host.document.hasPrefix("你好"),
                    "\(field), \(shows), \(trigger): committed 你好: \(typist.state)")
        }
    }

    /// i. Stale host, the focus asked (Accessibility 0, handed over before the first key), one letter "a", the key at once:
    /// nothing more asked, "a@" typed, no list.
    @Test(arguments: Backspace.reads, Shows.behind)
    func iOneLetterThenTheKeyNeverAsks(field: Magic.Field, shows: Shows) throws {
        for trigger in Magic.allTriggers {
            let typist = try TeamsAt.typist(field, shows, trigger: trigger, input: .english)
            let spy = Self.accessibility(0, in: typist)
            TeamsAt.takeFocus(typist)
            let atFocus = spy.count
            typist.type("a")
            typist.magicKey()
            #expect(spy.count == atFocus, "\(field), \(shows), \(trigger): typed a, asked \(spy.count - atFocus) times: \(typist.state)")
            #expect(TeamsAt.typedItsOwn(typist, trigger, .english) && typist.host.document.hasPrefix("a"),
                    "\(field), \(shows), \(trigger): typed a, accessibility 0: \(typist.state)")
        }
    }
}
