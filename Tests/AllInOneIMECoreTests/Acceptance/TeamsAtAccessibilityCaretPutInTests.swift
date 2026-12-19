import Foundation
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

// The Teams accessibility answer is never used for text the session put in itself, and no read is asked after it (0.7.9,
// "teams-at-ax"). Acceptance tests written by an author other than the fix's (AGENTS.md rule 11), from this spec.
//
// The seam is `SessionOutput.readCaretOffset` / `SessionEvent.caretOffset` (see TeamsAtAccessibilityCaretTests): in a host
// that stays behind a ⌫ (`staleAfterBackspace`: Teams), where the magic key would go by the client's character before the
// caret, the core uses the host's Accessibility answer (asked off the key's path after the events that can leave the field
// stale), and the answer 0 ("nothing before the caret") opens the command list.
//
// The bug the first version of the fix had: the check that "the session typed this character itself" (so Accessibility is not
// used) knew only the run of characters typed straight in or put in as pinyin (`LastTyped.runEnd`). Text the session puts in
// WITHOUT a run (dictation's words, a result typed out: `perform` -> `LastTyped.committed`, which clears the run) was asked
// about. Accessibility has not caught up with text just put in (it still says 0), so the list opened where the user meant
// text after what the recording put in ("hello" then "@" is "hello@": `Composer.afterPutting`).
//
// The rule: where the character before the caret is text the session itself put in and the caret did not move since, no
// read is asked after it and an answer from before it is not believed (a click since still allows the question). Model: the
// client (`FakeHost.document`) shows the put-in text, as the session sees it; Accessibility, the host's, still answers 0 (a
// `Spy`; the field's focus asked it before the text came in).
//   1. dictation heard "hello" hands-free and the magic key ends it: the field gets "hello@", no list, nothing asked after the text came in.
//   1b. the dictation finished before the key (its final text put in), then the key: the same.
//   2. a result typed out (a custom command's program printed "42"; `typeOut` on), then the key at once: "42@", no list, not
//      asked.
//   3. control: a click since the dictation was put in may have moved the caret: the click asks again, and its answer 0
//      opens the list (no regression of the click rule).
@Suite(.serialized)
struct TeamsAtAccessibilityCaretPutInTests {
    typealias Base = TeamsAtAccessibilityCaretTests
    typealias Magic = TeamsAt.Magic
    typealias Backspace = TeamsAt.Backspace
    typealias Typist = TeamsAt.Typist
    typealias Shows = TeamsAt.Shows

    /// The seconds the stand-in shell's clock tells (dictation's pair tap needs a moment between the keys).
    final class Clock: @unchecked Sendable { var now: TimeInterval = 100 }

    /// Dictation as the Mac shell drives it: fn and ⌃ tapped together start it hands-free; the same tap stops it.
    struct Voice {
        let typist: Typist
        let clock = Clock()
        private var held: Modifiers = []

        init(_ typist: Typist) {
            self.typist = typist
            let (host, clock) = (typist.host, clock)
            typist.rig.world.config.voiceInput = true
            host.session.services.voiceSupported = { true }
            host.session.services.isVoiceKeyHeld = { false }
            host.session.services.keyPressedWithin = { _ in false }
            host.session.services.pointerMovedWithin = { _ in false }
            host.session.services.uptime = { clock.now }
            host.send(.configChanged)
        }

        mutating func tapPair() {
            change(.function, down: true)
            change(.control, down: true)
            clock.now += 0.1
            typist.host.fireTimers { (typist.host.timerDelays[$0] ?? 0) <= 0.1 }
            change(.function, down: false)
            change(.control, down: false)
        }

        private mutating func change(_ key: Modifiers, down: Bool) {
            let (modifier, role): (Modifiers, Key) = key == .function ? (.function, .function)
                : ([.control, .leftControl], .modifier(.control, .left))
            if down { held.formUnion(modifier) } else { held.subtract(modifier) }
            if held.isDisjoint(with: Modifiers.sides(of: .control)) { held.remove(.control) }
            typist.host.modifiers(ModifierChange(key: role, modifiers: held, timestamp: clock.now))
        }

        var starts: [Int] { typist.host.platformActions.compactMap { if case let .startVoice(id, _) = $0 { id } else { nil } } }
    }

    /// A Teams box with nothing in it, English input, Accessibility answering 0 (asked as the field took the focus), dictation
    /// started hands-free and "hello" heard. `spy.count` is the reads asked so far, the focus's included.
    private func dictating(_ field: Magic.Field, _ shows: Shows, trigger: String) throws
        -> (typist: Typist, voice: Voice, spy: Base.Spy, id: Int) {
        let typist = try TeamsAt.typist(field, shows, trigger: trigger, input: .english)
        let spy = Base.accessibility(0, in: typist)
        TeamsAt.takeFocus(typist)
        var voice = Voice(typist)
        voice.tapPair()
        let id = try #require(voice.starts.last, "no dictation started: \(typist.host.platformActions)")
        typist.host.send(.voice(.text("hello", id: id)))
        return (typist, voice, spy, id)
    }

    private static func inEnglish(_ body: () throws -> Void) async rethrows { try await withInterfaceLanguage("en", body) }

    private func voiceOn<T>(_ body: () throws -> T) async rethrows -> T {
        try await Features.$voiceInputInTests.withValue(true) { try await withInterfaceLanguage("en") { try body() } }
    }

    // MARK: - 1. Dictation put in text, the key follows it

    /// 1. Dictation heard "hello", the magic key ends it (what was heard goes in first): "hello@", no list, nothing asked
    /// after the text came in.
    @Test(arguments: Backspace.reads, Shows.behind)
    func dictationEndedByTheKeyThenTheKeyTypesAfterIt(field: Magic.Field, shows: Shows) async throws {
        try await voiceOn {
            for trigger in Magic.allTriggers {
                let (typist, _, spy, _) = try dictating(field, shows, trigger: trigger)
                let asked = spy.count
                typist.magicKey()
                #expect(typist.host.document == "hello" + Magic.character(trigger, in: .english) && !typist.listOpen,
                        "\(field), \(shows), \(trigger): dictation heard hello, ended by the key: \(typist.state)")
                #expect(spy.count == asked, "\(field), \(shows), \(trigger): asked \(spy.count - asked) times, never after text put in: \(typist.state)")
            }
        }
    }

    /// 1b. Dictation stopped by its tap, its final text put in; then the magic key: "hello@", no list, nothing asked after.
    @Test(arguments: Backspace.reads, Shows.behind)
    func dictationFinishedThenTheKeyTypesAfterIt(field: Magic.Field, shows: Shows) async throws {
        try await voiceOn {
            for trigger in Magic.allTriggers {
                var (typist, voice, spy, id) = try dictating(field, shows, trigger: trigger)
                voice.tapPair()
                typist.host.send(.voice(.finished("hello", id: id)))
                try #require(typist.host.document == "hello", "the premise: \(field), \(shows), \(trigger): \(typist.state)")
                let asked = spy.count
                typist.magicKey()
                #expect(typist.host.document == "hello" + Magic.character(trigger, in: .english) && !typist.listOpen,
                        "\(field), \(shows), \(trigger): dictation finished, hello put in, then the key: \(typist.state)")
                #expect(spy.count == asked, "\(field), \(shows), \(trigger): asked \(spy.count - asked) times, never after text put in: \(typist.state)")
            }
        }
    }

    // MARK: - 2. A result typed out, the key follows it

    /// 2. A command's result (`@js` printing "42") typed out into the box (`typeOut` on: it reaches the field as
    /// `typeOut`, not as letters typed): the magic key at once types "@" after it, no list, Accessibility (still 0) not
    /// asked for it. The `@` that opened the list and the keys that ran the command are not what is tested: the count is taken
    /// after the result is in.
    @Test(arguments: Backspace.reads, Shows.behind)
    func aResultTypedOutThenTheKeyTypesAfterIt(field: Magic.Field, shows: Shows) async throws {
        try await Self.inEnglish {
            let typist = try TeamsAt.typist(field, shows, trigger: "@", input: .english)
            typist.rig.world.config.typeOut = true
            typist.host.session.services.programInstalled = { _ in true }
            typist.host.session.services.runProgram = { _, _ in
                AsyncThrowingStream { continuation in
                    continuation.yield(ConversionUpdate(result: ConversionResult(versions: [CandidateLine("42")]), rawText: "42",
                                                        isFinal: true, elapsed: 0.1, firstTokenLatency: nil, fromCache: false))
                    continuation.finish()
                }
            }
            typist.host.send(.configChanged)
            let spy = Base.accessibility(0, in: typist)
            TeamsAt.takeFocus(typist)
            typist.magicKey()
            typist.host.type("js")
            typist.rig.press(FakeHost.tab)
            typist.host.composer.setInputMode(.english)
            typist.host.type("6*7")
            typist.rig.press(FakeHost.enter)
            try #require(typist.host.settle { typist.host.composer.phase == .choosing }, "the premise: no result: \(typist.state)")
            typist.rig.press(FakeHost.enter)
            try #require(typist.host.document == "42" && typist.host.typedOut == ["42"],
                         "the premise: the result is typed out: \(typist.host.typedOut), \(typist.state)")
            let before = spy.count
            typist.magicKey()
            #expect(typist.host.document == "42@" && !typist.listOpen,
                    "\(field), \(shows): result 42 typed out, then the key: \(typist.state)")
            #expect(spy.count == before, "\(field), \(shows): asked \(spy.count - before) times after the result: \(typist.state)")
        }
    }

    // MARK: - 3. Control: a click since the text was put in

    /// 3. Dictation finished ("hello" in), then a click (the caret may be anywhere), then the key: the click asks again, its
    /// answer, 0, is current and opens the list (no regression of the click rule).
    @Test(arguments: Backspace.reads, Shows.behind)
    func aClickSinceThePutInTextAllowsAskingAgain(field: Magic.Field, shows: Shows) async throws {
        try await voiceOn {
            for trigger in Magic.allTriggers {
                var (typist, voice, spy, id) = try dictating(field, shows, trigger: trigger)
                voice.tapPair()
                typist.host.send(.voice(.finished("hello", id: id)))
                try #require(typist.host.document == "hello", "the premise: \(field), \(shows), \(trigger): \(typist.state)")
                let asked = spy.count
                typist.rig.clickInTheField()
                typist.magicKey()
                #expect(spy.count == asked + 1 && typist.listOpen,
                        "\(field), \(shows), \(trigger): a click since hello was put in, asked \(spy.count - asked) times: \(typist.state)")
            }
        }
    }
}
