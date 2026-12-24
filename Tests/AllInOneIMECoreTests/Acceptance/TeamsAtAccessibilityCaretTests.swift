import Foundation
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

@Suite(.serialized)
struct TeamsAtAccessibilityCaretTests {
    typealias Magic = TeamsAt.Magic
    typealias Backspace = TeamsAt.Backspace
    typealias Typist = TeamsAt.Typist
    typealias Shows = TeamsAt.Shows

    final class Spy: @unchecked Sendable {
        private let lock = NSLock()
        private var told: Int?
        private let host: FakeHost
        var answer: Int? {
            get { lock.lock(); defer { lock.unlock() }; return told }
            set { lock.lock(); defer { lock.unlock() }; told = newValue }
        }
        init(answering answer: Int?, host: FakeHost) { (told, self.host) = (answer, host) }
        var count: Int { host.caretOffsetReads.count }
    }

    @discardableResult
    static func accessibility(_ answer: Int?, in typist: Typist) -> Spy {
        let spy = Spy(answering: answer, host: typist.host)
        typist.host.accessibilityCaretOffset = { [spy] _ in spy.answer }
        return spy
    }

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

    @Test(arguments: Backspace.reads, Shows.behind)
    func aRunAfterTheClickThenEmptiedTheListOpens(field: Magic.Field, shows: Shows) throws {
        for trigger in Magic.allTriggers {
            let typist = try TeamsAt.typist(field, shows, trigger: trigger, input: .chinese, there: "@")
            Self.accessibility(0, in: typist)
            typist.rig.clickInTheField()
            typist.backspace()
            typist.rig.type("nihao")
            typist.rig.press(FakeHost.space)
            try #require(typist.host.document == "@你好", "the premise: \(field), \(shows): \(typist.state)")
            TeamsAt.backspace(3, in: typist)
            typist.magicKey()
            #expect(typist.listOpen,
                    "\(field), \(shows): @ there, click, ⌫, nihao ␣, ⌫ x3, accessibility 0, \(trigger): \(typist.state)")
        }
    }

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
