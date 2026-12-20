import Foundation
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

@Suite("Voice input hands-free: the length limit with other recordings, other ends and silence")
struct VoiceLimitEdgesAcceptanceTests {
    typealias Limit = VoiceLimitAcceptanceTests
}

extension VoiceLimitEdgesAcceptanceTests {
    enum EarlierEnd: String, CaseIterable, Sendable {
        case tappedAgain
        case esc
        case stoppedAndTheNextStartsWhileItIsRecognized
        case itsLimit
    }

    enum Fired: String, CaseIterable, Sendable {
        case whenDue, lateAfter1s, lateAfter25s, lateAfter59s

        var lateAfter: TimeInterval? {
            switch self {
            case .whenDue: nil
            case .lateAfter1s: 1
            case .lateAfter25s: 25
            case .lateAfter59s: 59
            }
        }
    }

    @Test(arguments: EarlierEnd.allCases, VoiceStart.allCases)
    func anEarlierRecordingsLimitNeverEndsALaterOne(_ end: EarlierEnd, _ later: VoiceStart) throws {
        for fired in Fired.allCases { try earlierLimit(end, later, fired) }
    }

    private func earlierLimit(_ end: EarlierEnd, _ later: VoiceStart, _ fired: Fired) throws {
        let rig = Limit.rig(minutes: 1), clock = VoiceRig.Clock(rig)
        let earlier = try clock.listenHandsFree(heard: "hello")
        let what = "\(end), \(later), \(fired)"
        switch end {
        case .tappedAgain, .esc, .stoppedAndTheNextStartsWhileItIsRecognized:
            let heard = Limit.talk(clock, earlier, for: 45, heard: "hello")
            if end == .esc { rig.host.press(FakeHost.escape) } else { clock.tapPair() }
            if end == .tappedAgain { rig.host.send(.voice(.finished(heard, id: earlier))) }
            clock.advance(end == .stoppedAndTheNextStartsWhileItIsRecognized ? 2 : 5)
        case .itsLimit:
            let heard = Limit.talk(clock, earlier, for: 60, heard: "hello")
            #expect(rig.stops == 1 && rig.host.platformActions.last == .stopVoice(id: earlier), "\(what): \(rig.host.platformActions)")
            rig.host.send(.voice(.finished(heard, id: earlier)))
            clock.advance(10)
        }
        let late = fired.lateAfter == nil ? [] : clock.takePending()
        let next = try later == .pair ? clock.listenHandsFree(heard: "again") : clock.listen()
        if later == .hold { rig.host.send(.voice(.text("again", id: next))) }
        #expect(next != earlier, "\(what): \(rig.host.platformActions)")
        let ended = { rig.host.platformActions.filter { $0 == .stopVoice(id: next) || $0 == .cancelVoice(id: next) }.count }
        var heard = "again", elapsed: TimeInterval = 0
        if let after = fired.lateAfter {
            heard = Limit.talk(clock, next, for: after, heard: heard)
            elapsed = after
            for timer in late { rig.host.send(.timer(timer)) }
            #expect(rig.host.composer.voice == .listening(id: next, text: heard) && ended() == 0, "\(what): \(rig.host.platformActions)")
        }
        heard = Limit.talk(clock, next, for: 59.5 - elapsed, heard: heard)
        #expect(rig.host.composer.voice == .listening(id: next, text: heard) && ended() == 0,
                "\(what): 59.5 s into the later: \(rig.host.platformActions)")
        #expect(rig.host.composer.listensHandsFree == (later == .pair), "\(what)")
        switch later {
        case .pair:
            clock.advance(0.5)
            #expect(ended() == 1 && rig.host.platformActions.last == .stopVoice(id: next), "\(what): \(rig.host.platformActions)")
            clock.advance(120)
            #expect(ended() == 1, "\(what): \(rig.host.platformActions)")
        case .hold:
            heard = Limit.talk(clock, next, for: 3600, heard: heard)
            #expect(rig.host.composer.voice == .listening(id: next, text: heard) && ended() == 0, "\(what): \(rig.host.platformActions)")
            rig.releaseFn()
            #expect(ended() == 1 && rig.host.platformActions.last == .stopVoice(id: next), "\(what): \(rig.host.platformActions)")
        }
    }

    @Test func eachRecordingCountsFromItsOwnStart() throws {
        let rig = Limit.rig(minutes: 1), clock = VoiceRig.Clock(rig)
        for (index, pause) in [13.0, 0.5, 37.25].enumerated() {
            let id = try clock.listenHandsFree(heard: "take \(index)")
            let heard = Limit.talk(clock, id, for: 59.5, heard: "take \(index)")
            #expect(rig.host.composer.voice == .listening(id: id, text: heard) && rig.stops == index,
                    "take \(index), 59.5 s: \(rig.host.platformActions)")
            clock.advance(0.5)
            #expect(rig.stops == index + 1 && rig.host.platformActions.last == .stopVoice(id: id),
                    "take \(index), 60 s: \(rig.host.platformActions)")
            rig.host.send(.voice(.finished(heard, id: id)))
            clock.advance(pause)
        }
        #expect(rig.starts == 3 && rig.cancels == 0, "\(rig.host.platformActions)")
    }
}

extension VoiceLimitEdgesAcceptanceTests {
    enum OtherEnd: String, CaseIterable, Sendable {
        case esc, tappedAgain
        case tappedAgainStillRecognizedAtTheLimit
        case focusLost, away, clickInTheField
        case anotherKey
        case silence
    }

    @Test(arguments: OtherEnd.allCases)
    func aRecordingEndedOtherwiseIsNotTouchedByItsLimit(_ end: OtherEnd) throws {
        let rig = Limit.rig(minutes: 1), clock = VoiceRig.Clock(rig)
        let id = try clock.listenHandsFree(heard: "hello")
        var heard = "hello"
        if end != .silence { heard = Limit.talk(clock, id, for: 45, heard: heard) }
        switch end {
        case .esc: rig.host.press(FakeHost.escape)
        case .tappedAgain, .tappedAgainStillRecognizedAtTheLimit: clock.tapPair()
        case .focusLost: rig.host.send(.blur)
        case .away: rig.host.userAway()
        case .clickInTheField:
            rig.world.clickedMeanwhile = true
            rig.host.send(.pointerDown)
            rig.world.clickedMeanwhile = false
        case .anotherKey: rig.host.press(KeyEvent(keyCode: VirtualKey.left, characters: "\u{F702}"))
        case .silence: clock.advance(30)
        }
        #expect(rig.dictationEnded && rig.stops + rig.cancels == 1, "\(end): \(rig.host.platformActions)")
        if end == .tappedAgain || end == .silence {
            clock.advance(0.25)
            rig.host.send(.voice(.finished(heard, id: id)))
        }
        if end != .focusLost && end != .tappedAgainStillRecognizedAtTheLimit { rig.host.type("ni") }
        let outputs = rig.host.outputs.count, actions = rig.host.platformActions
        let (voice, document, preedit, draft) = (rig.host.composer.voice, rig.host.document, rig.host.preedit,
                                                 rig.host.composer.draft)
        clock.advance(60)
        if end == .tappedAgainStillRecognizedAtTheLimit {
            #expect(rig.host.composer.voice == .finishing(id: id, text: heard), "\(rig.host.composer.voice)")
            #expect(rig.host.platformActions == actions, "a second stop: \(rig.host.platformActions)")
            rig.host.send(.voice(.finished(heard, id: id)))
            #expect(rig.host.document == document + heard, "\(rig.host.document)")
            return
        }
        clock.advance(3600)
        #expect(rig.host.platformActions == actions, "\(end): \(rig.host.platformActions)")
        #expect(rig.host.composer.voice == voice, "\(end): \(rig.host.composer.voice)")
        #expect(rig.host.document == document && rig.host.preedit == preedit && rig.host.composer.draft == draft,
                "\(end): \(rig.host.document) \(rig.host.preedit) \(rig.host.composer.draft)")
        #expect(rig.noticesAlone(since: outputs).isEmpty, "\(end): \(rig.noticesAlone(since: outputs))")
    }
}

extension VoiceLimitEdgesAcceptanceTests {
    enum Race: String, CaseIterable, Sendable {
        case silenceFirst
        case silenceFirstNothingHeard
        case silenceAfterLaterWords
        case limitFirst
        case bothAtOnce

        var heard: String { self == .silenceFirstNothingHeard ? "" : "hello" }
        var wordsAt: [TimeInterval] {
            switch self {
            case .silenceFirst, .silenceFirstNothingHeard: []
            case .silenceAfterLaterWords: [20]
            case .limitFirst: [20, 40]
            case .bothAtOnce: [15, 30]
            }
        }

        var end: TimeInterval {
            switch self {
            case .silenceFirst, .silenceFirstNothingHeard: 30
            case .silenceAfterLaterWords: 50
            case .limitFirst, .bothAtOnce: 60
            }
        }
    }

    @Test(arguments: Race.allCases)
    func whicheverComesFirstEndsItOnce(_ race: Race) throws {
        let rig = Limit.rig(minutes: 1), clock = VoiceRig.Clock(rig)
        let start = rig.host.outputs.count
        let id = try clock.listenHandsFree(heard: race.heard), started = rig.world.now
        var heard = race.heard
        for at in race.wordsAt {
            clock.advance(started + at - rig.world.now)
            heard = "words at \(Int(at))"
            rig.host.send(.voice(.text(heard, id: id)))
        }
        clock.advance(started + race.end - 0.5 - rig.world.now)
        #expect(rig.host.composer.voice == .listening(id: id, text: heard) && !rig.dictationEnded,
                "\(race): 0.5 s before \(race.end) s: \(rig.host.platformActions)")
        clock.advance(0.5)
        if heard.isEmpty {
            #expect(rig.cancels == 1 && rig.stops == 0 && rig.host.composer.voice == .off, "\(race): \(rig.host.platformActions)")
        } else {
            #expect(rig.stops == 1 && rig.cancels == 0 && rig.host.platformActions.last == .stopVoice(id: id),
                    "\(race): \(rig.host.platformActions)")
            #expect(rig.host.composer.voice == .finishing(id: id, text: heard), "\(race): \(rig.host.composer.voice)")
            clock.advance(0.25)
            rig.host.send(.voice(.finished(heard, id: id)))
            #expect(rig.host.document == heard, "\(race): \(rig.host.document)")
        }
        clock.advance(3600)
        #expect(rig.starts == 1 && rig.stops + rig.cancels == 1, "\(race): \(rig.host.platformActions)")
        #expect(rig.host.document == heard && rig.host.composer.voice == .off, "\(race): \(rig.host.document)")
        #expect(rig.noticesAlone(since: start).isEmpty, "\(race): \(rig.noticesAlone(since: start))")
    }
}

@Suite("Voice input hands-free: the log says a recording ended at its limit", .serialized)
struct VoiceLimitLogAcceptanceTests {
    typealias Limit = VoiceLimitAcceptanceTests

    static let heard = "nimble wombats juggle saffron kumquats gently"
    static let before = ["nimble wombats", "nimble wombats juggle"]

    static func leaks(_ lines: [String]) -> [String] {
        let words = Set((before + [heard]).flatMap { $0.split(separator: " ") })
        return lines.filter { line in words.contains { line.contains($0) } }
    }

    static func record(_ clock: VoiceRig.Clock, _ texts: [String]) throws -> Int {
        let id = try clock.listenHandsFree(), started = clock.rig.world.now
        for (at, text) in zip([10.0, 35, 50], texts) {
            clock.advance(started + at - clock.rig.world.now)
            clock.rig.host.send(.voice(.text(text, id: id)))
        }
        clock.advance(started + 59.5 - clock.rig.world.now)
        #expect(clock.rig.host.composer.voice == .listening(id: id, text: texts.last ?? ""),
                "59.5 s: \(clock.rig.host.platformActions)")
        return id
    }

    @Test func atTheLimitTheLogSaysStoppedWithTheCharactersHeard() throws {
        #expect(Self.heard.count == 45)
        let rig = Limit.rig(minutes: 1), clock = VoiceRig.Clock(rig)
        var id = -1, atTheLimit: [String] = []
        let lines = try VoiceEndLogAcceptanceTests.logged {
            id = try Self.record(clock, Self.before + [Self.heard])
            atTheLimit = VoiceEndLogAcceptanceTests.logged { clock.advance(0.5) }
            clock.advance(0.5)
            rig.host.send(.voice(.finished(Self.heard, id: id)))
            clock.advance(3600)
        }
        #expect(rig.stops == 1 && rig.host.document == Self.heard, "\(rig.host.platformActions) \(rig.host.document)")
        let line = "voice \(id) stopped (limit, 45 chars)"
        #expect(atTheLimit.filter { $0.hasSuffix(" 45 chars)") } == [line], "as it ended: \(atTheLimit)")
        #expect(lines.filter { $0.hasPrefix("voice ") && $0.hasSuffix(" 45 chars)") } == [line], "\(lines)")
        #expect(Self.leaks(lines).isEmpty, "the words heard logged: \(Self.leaks(lines))")
    }

    @Test(arguments: VoiceLimitAcceptanceTests.Blank.allCases)
    func atTheLimitWithNothingHeardTheLogSaysCancelledWithNoCharacters(_ blank: VoiceLimitAcceptanceTests.Blank) throws {
        let rig = Limit.rig(minutes: 1), clock = VoiceRig.Clock(rig)
        for _ in 1...30 {
            let id = try clock.listen()
            rig.host.send(.voice(.text("ok", id: id)))
            rig.releaseFn()
            rig.host.send(.voice(.finished("ok", id: id)))
            clock.advance(1)
        }
        let document = rig.host.document
        var id = -1
        let lines = try VoiceEndLogAcceptanceTests.logged {
            id = try Self.record(clock, Self.before + [blank.text])
            clock.advance(0.5)
            clock.advance(0.5)
            rig.host.send(.voice(.finished(Self.heard, id: id)))
            clock.advance(3600)
        }
        #expect(id > 30, "\(id)")
        #expect(rig.cancels == 1 && rig.host.document == document, "\(rig.host.platformActions) \(rig.host.document)")
        let about = lines.filter { $0.hasPrefix("voice \(id) ") }
        #expect(about == ["voice \(id) cancelled (limit, 0 chars)"], "\(blank): \(about)")
        #expect(Self.leaks(lines).isEmpty, "\(blank): the words heard logged: \(Self.leaks(lines))")
    }
}
