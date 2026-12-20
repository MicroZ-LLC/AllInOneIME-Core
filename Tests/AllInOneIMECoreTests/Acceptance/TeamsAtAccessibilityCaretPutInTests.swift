import Foundation
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

@Suite(.serialized)
struct TeamsAtAccessibilityCaretPutInTests {
    typealias Base = TeamsAtAccessibilityCaretTests
    typealias Magic = TeamsAt.Magic
    typealias Backspace = TeamsAt.Backspace
    typealias Typist = TeamsAt.Typist
    typealias Shows = TeamsAt.Shows

    final class Clock: @unchecked Sendable { var now: TimeInterval = 100 }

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
