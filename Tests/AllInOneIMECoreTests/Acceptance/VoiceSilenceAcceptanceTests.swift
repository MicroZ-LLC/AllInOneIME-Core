import Foundation
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

@Suite("Voice input hands-free: 30 seconds with no new words end it")
struct VoiceSilenceAcceptanceTests {
    static let didNotHear = ["zh": "没听清", "en": "Didn't catch that"]

    @Test(arguments: ["en", "zh"])
    func thirtySecondsWithNoNewWordsStopItOnceAndTheFinalTextGoesIn(_ ui: String) throws {
        let rig = VoiceRig(ui: ui), clock = VoiceRig.Clock(rig)
        let start = rig.host.outputs.count
        let id = try clock.listenHandsFree(heard: "hello world")
        clock.advance(29.5)
        #expect(rig.host.composer.voice == .listening(id: id, text: "hello world"), "\(rig.host.composer.voice)")
        #expect(rig.host.composer.listensHandsFree && !rig.dictationEnded, "29.5 s: \(rig.host.platformActions)")
        clock.advance(0.5)
        #expect(rig.stops == 1 && rig.cancels == 0, "30 s: \(rig.host.platformActions)")
        #expect(rig.host.platformActions.last == .stopVoice(id: id), "\(rig.host.platformActions)")
        #expect(rig.host.composer.voice == .finishing(id: id, text: "hello world"), "\(rig.host.composer.voice)")
        #expect(!rig.host.composer.actsAfterVoice, "set to send once recognized")
        clock.advance(0.5)
        rig.host.send(.voice(.finished("Hello world, again.", id: id)))
        #expect(rig.host.document == "Hello world, again." && rig.host.composer.voice == .off, "\(rig.host.document)")
        clock.advance(3600)
        #expect(rig.starts == 1 && rig.stops == 1 && rig.cancels == 0, "\(rig.host.platformActions)")
        #expect(rig.host.document == "Hello world, again.", "\(rig.host.document)")
        #expect(rig.noticesAlone(since: start).isEmpty && rig.notices(since: start).isEmpty,
                "\(rig.noticesAlone(since: start))")
        #expect(!rig.said(Self.didNotHear[ui] ?? "", since: start))
    }

    @Test(arguments: [false, true])
    func theStopAtThirtySecondsIsThePairsTapAgain(_ withCommand: Bool) throws {
        let silent = VoiceRig(), tapped = VoiceRig()
        let silentClock = VoiceRig.Clock(silent), tappedClock = VoiceRig.Clock(tapped)
        if withCommand { silent.improveDraft(); tapped.improveDraft() }
        let start = silent.host.outputs.count
        let id = try silentClock.listenHandsFree(heard: "hello world")
        #expect(try tappedClock.listenHandsFree(heard: "hello world") == id)
        silentClock.advance(30)
        tappedClock.advance(29.5)
        tappedClock.tapPair()
        tappedClock.advance(30 - 29.5 - 3 / 16)
        #expect(silent.world.now == tapped.world.now)
        #expect(silent.host.platformActions == tapped.host.platformActions && silent.stops == 1,
                "silent \(silent.host.platformActions), tapped \(tapped.host.platformActions)")
        #expect(silent.host.composer.voice == tapped.host.composer.voice, "\(silent.host.composer.voice)")
        #expect(silent.host.composer.actsAfterVoice == tapped.host.composer.actsAfterVoice && !silent.host.composer.actsAfterVoice)
        #expect(silent.host.comparablePanel == tapped.host.comparablePanel, "the panels differ")
        for (rig, clock) in [(silent, silentClock), (tapped, tappedClock)] {
            clock.advance(1)
            rig.host.send(.voice(.finished("hello world", id: id)))
            clock.advance(60)
        }
        #expect(silent.host.document == tapped.host.document && silent.host.composer.draft == tapped.host.composer.draft,
                "silent \(silent.host.document) \(silent.host.composer.draft), tapped \(tapped.host.document)")
        if withCommand {
            #expect(silent.host.composer.draftCommand != nil && silent.host.composer.draft.contains("hello world"),
                    "\(silent.host.composer.draft)")
            #expect(silent.host.document.isEmpty, "\(silent.host.document)")
            silent.host.settle(timeout: 0.3) { !silent.model.requests.isEmpty }
            #expect(silent.model.requests.isEmpty, "the command ran on the stop")
        } else {
            #expect(silent.host.document == "hello world", "\(silent.host.document)")
        }
        #expect(silent.host.composer.voice == .off && silent.host.platformActions == tapped.host.platformActions)
        #expect(silent.noticesAlone(since: start).isEmpty, "\(silent.noticesAlone(since: start))")
    }

    @Test(arguments: [29.5, 29.875], [false, true])
    func justBeforeThirtySecondsItStillRecords(_ seconds: TimeInterval, _ heardSomething: Bool) throws {
        let rig = VoiceRig(), clock = VoiceRig.Clock(rig)
        let heard = heardSomething ? "hello world" : ""
        let start = rig.host.outputs.count
        let id = try clock.listenHandsFree(heard: heard)
        clock.advance(seconds)
        #expect(rig.host.composer.voice == .listening(id: id, text: heard), "\(seconds) s: \(rig.host.composer.voice)")
        #expect(rig.host.composer.listensHandsFree && rig.starts == 1 && !rig.dictationEnded,
                "\(seconds) s: \(rig.host.platformActions)")
        #expect(rig.noticesAlone(since: start).isEmpty, "\(rig.noticesAlone(since: start))")
    }
}

extension VoiceSilenceAcceptanceTests {
    @Test func newWordsStartTheThirtySecondsAgainEachTime() throws {
        let rig = VoiceRig(), clock = VoiceRig.Clock(rig)
        let id = try clock.listenHandsFree(heard: "hello")
        clock.advance(20)
        rig.host.send(.voice(.text("hello world", id: id)))
        clock.advance(29.5)
        #expect(rig.host.composer.voice == .listening(id: id, text: "hello world") && !rig.dictationEnded,
                "\(rig.host.platformActions)")
        rig.host.send(.voice(.text("hello world again", id: id)))
        clock.advance(29.5)
        #expect(rig.host.composer.voice == .listening(id: id, text: "hello world again") && !rig.dictationEnded,
                "\(rig.host.platformActions)")
        clock.advance(0.5)
        #expect(rig.stops == 1 && rig.cancels == 0, "\(rig.host.platformActions)")
        #expect(rig.host.composer.voice == .finishing(id: id, text: "hello world again"), "\(rig.host.composer.voice)")
        rig.host.send(.voice(.finished("hello world again", id: id)))
        #expect(rig.host.document == "hello world again", "\(rig.host.document)")
    }

    @Test func theFirstWordsHeardLateStartTheThirtySecondsAgain() throws {
        let rig = VoiceRig(), clock = VoiceRig.Clock(rig)
        let id = try clock.listenHandsFree()
        clock.advance(25)
        rig.host.send(.voice(.text("hello", id: id)))
        clock.advance(29.5)
        #expect(rig.host.composer.voice == .listening(id: id, text: "hello") && !rig.dictationEnded,
                "\(rig.host.platformActions)")
        clock.advance(0.5)
        #expect(rig.stops == 1 && rig.cancels == 0, "\(rig.host.platformActions)")
    }

    enum Change: String, CaseIterable, Sendable {
        case grown, corrected, revisedShorter

        var texts: (before: String, after: String) {
            switch self {
            case .grown: ("hello", "hello world")
            case .corrected: ("hello word", "hello world")
            case .revisedShorter: ("hello world", "Hello.")
            }
        }
    }

    @Test(arguments: Change.allCases)
    func theTextChangingIsNewWordsTheSameToldAgainIsNot(_ change: Change) throws {
        let rig = VoiceRig(), clock = VoiceRig.Clock(rig)
        let (before, after) = change.texts
        let id = try clock.listenHandsFree(heard: before)
        clock.advance(10)
        rig.host.send(.voice(.text(after, id: id)))
        for _ in 0..<5 {
            clock.advance(5)
            rig.host.send(.voice(.text(after, id: id)))
        }
        clock.advance(4.5)
        #expect(rig.host.composer.voice == .listening(id: id, text: after) && !rig.dictationEnded,
                "\(change): \(rig.host.platformActions)")
        clock.advance(0.5)
        #expect(rig.stops == 1 && rig.cancels == 0, "\(change): the same text told again kept it on: \(rig.host.platformActions)")
        #expect(rig.host.composer.voice == .finishing(id: id, text: after), "\(change): \(rig.host.composer.voice)")
    }
}

extension VoiceSilenceAcceptanceTests {
    @Test(arguments: ["en", "zh"], [false, true])
    func nothingHeardInThirtySecondsCancelsItAndALateResultIsIgnored(_ ui: String, _ withCommand: Bool) throws {
        let rig = VoiceRig(ui: ui), clock = VoiceRig.Clock(rig)
        if withCommand { rig.improveDraft() }
        let draft = rig.host.composer.draft, start = rig.host.outputs.count
        let id = try clock.listenHandsFree()
        clock.advance(29.5)
        #expect(rig.host.composer.voice == .listening(id: id, text: "") && !rig.dictationEnded, "\(rig.host.platformActions)")
        clock.advance(0.5)
        #expect(rig.cancels == 1 && rig.stops == 0, "\(rig.host.platformActions)")
        #expect(rig.host.platformActions.contains(.cancelVoice(id: id)), "\(rig.host.platformActions)")
        #expect(rig.host.composer.voice == .off && !rig.host.composer.listensHandsFree, "\(rig.host.composer.voice)")
        #expect(rig.host.document.isEmpty && rig.host.composer.draft == draft, "\(rig.host.document) \(rig.host.composer.draft)")
        clock.advance(0.5)
        rig.host.send(.voice(.text("hello world", id: id)))
        rig.host.send(.voice(.finished("hello world", id: id)))
        clock.advance(3600)
        #expect(rig.host.document.isEmpty && rig.host.composer.draft == draft, "\(rig.host.document) \(rig.host.composer.draft)")
        #expect(rig.host.composer.voice == .off && rig.starts == 1 && rig.cancels == 1 && rig.stops == 0,
                "\(rig.host.platformActions)")
        #expect(rig.model.requests.isEmpty, "the command ran")
        #expect(rig.noticesAlone(since: start).isEmpty && rig.notices(since: start).isEmpty,
                "\(rig.noticesAlone(since: start))")
        #expect(!rig.said(Self.didNotHear[ui] ?? "", since: start), "it said it didn't catch that")
    }

    @Test(arguments: [false, true])
    func nothingHeardEndsItAsEscDoes(_ withCommand: Bool) throws {
        let silent = VoiceRig(), escaped = VoiceRig()
        let silentClock = VoiceRig.Clock(silent), escapedClock = VoiceRig.Clock(escaped)
        if withCommand { silent.improveDraft(); escaped.improveDraft() }
        let start = silent.host.outputs.count
        let id = try silentClock.listenHandsFree()
        #expect(try escapedClock.listenHandsFree() == id)
        silentClock.advance(30)
        escapedClock.advance(29.5)
        escaped.host.press(FakeHost.escape)
        escapedClock.advance(0.5)
        #expect(silent.host.platformActions == escaped.host.platformActions,
                "silent \(silent.host.platformActions), Esc \(escaped.host.platformActions)")
        #expect(silent.host.composer.voice == escaped.host.composer.voice && silent.host.composer.voice == .off)
        #expect(silent.host.document == escaped.host.document && silent.host.composer.draft == escaped.host.composer.draft,
                "silent \(silent.host.composer.draft), Esc \(escaped.host.composer.draft)")
        #expect(silent.host.comparablePanel == escaped.host.comparablePanel, "the panels differ")
        #expect(silent.noticesAlone(since: start) == escaped.noticesAlone(since: start)
                    && silent.noticesAlone(since: start).isEmpty, "\(silent.noticesAlone(since: start))")
    }
}

extension VoiceSilenceAcceptanceTests {
    @Test(arguments: [false, true])
    func aHoldOfFnNeverEndsByItself(_ heardSomething: Bool) throws {
        let rig = VoiceRig(), clock = VoiceRig.Clock(rig)
        let start = rig.host.outputs.count
        let id = try clock.listen()
        let heard = heardSomething ? "hello world" : ""
        if heardSomething { rig.host.send(.voice(.text(heard, id: id))) }
        for seconds in [29.5, 0.5, 0.5, 30, 60, 600, 3600] as [TimeInterval] {
            clock.advance(seconds)
            #expect(rig.host.composer.voice == .listening(id: id, text: heard), "\(rig.host.composer.voice)")
            #expect(rig.starts == 1 && !rig.dictationEnded, "\(rig.host.platformActions)")
        }
        #expect(!rig.host.composer.listensHandsFree && rig.noticesAlone(since: start).isEmpty)
        rig.releaseFn()
        #expect(rig.stops == 1 && rig.cancels == 0 && rig.host.platformActions.last == .stopVoice(id: id),
                "\(rig.host.platformActions)")
    }

    enum EarlierEnd: String, CaseIterable, Sendable {
        case tappedAgain
        case esc
        case stoppedAndTheNextStartsWhileItIsRecognized
    }

    enum Fired: String, CaseIterable, Sendable {
        case whenDue, lateAfter1s, lateAfter15s, lateAfter29s

        var lateAfter: TimeInterval? {
            switch self {
            case .whenDue: nil
            case .lateAfter1s: 1
            case .lateAfter15s: 15
            case .lateAfter29s: 29
            }
        }
    }

    @Test(arguments: EarlierEnd.allCases, VoiceStart.allCases)
    func anEarlierRecordingsTimersNeverEndALaterOne(_ end: EarlierEnd, _ later: VoiceStart) throws {
        for fired in Fired.allCases { try earlierTimers(end, later, fired) }
    }

    private func earlierTimers(_ end: EarlierEnd, _ later: VoiceStart, _ fired: Fired) throws {
        let rig = VoiceRig(), clock = VoiceRig.Clock(rig)
        let earlier = try clock.listenHandsFree(heard: "hello world")
        clock.advance(10)
        switch end {
        case .tappedAgain:
            clock.tapPair()
            rig.host.send(.voice(.finished("hello world", id: earlier)))
            clock.advance(10)
        case .esc:
            rig.host.press(FakeHost.escape)
            clock.advance(10)
        case .stoppedAndTheNextStartsWhileItIsRecognized:
            clock.tapPair()
            clock.advance(2)
        }
        let earlierNow: Composer.Voice = end == .stoppedAndTheNextStartsWhileItIsRecognized
            ? .finishing(id: earlier, text: "hello world") : .off
        #expect(rig.host.composer.voice == earlierNow, "\(end): \(rig.host.composer.voice)")
        let late = fired.lateAfter == nil ? [] : clock.takePending()
        let next = try later == .pair ? clock.listenHandsFree(heard: "again") : clock.listen()
        if later == .hold { rig.host.send(.voice(.text("again", id: next))) }
        #expect(next != earlier, "\(rig.host.platformActions)")
        let ended = { rig.host.platformActions.filter { $0 == .stopVoice(id: next) || $0 == .cancelVoice(id: next) }.count }
        var elapsed: TimeInterval = 0
        if let after = fired.lateAfter {
            clock.advance(after)
            elapsed = after
            for timer in late { rig.host.send(.timer(timer)) }
            #expect(rig.host.composer.voice == .listening(id: next, text: "again") && ended() == 0,
                    "\(end), \(later), \(fired): \(rig.host.platformActions)")
        }
        clock.advance(29.5 - elapsed)
        #expect(rig.host.composer.voice == .listening(id: next, text: "again") && ended() == 0,
                "\(end), \(later), \(fired): \(rig.host.platformActions)")
        #expect(rig.host.composer.listensHandsFree == (later == .pair))
        switch later {
        case .pair:
            clock.advance(0.5)
            #expect(ended() == 1 && rig.host.platformActions.last == .stopVoice(id: next),
                    "\(end), \(fired): \(rig.host.platformActions)")
        case .hold:
            clock.advance(3600)
            #expect(rig.host.composer.voice == .listening(id: next, text: "again") && ended() == 0,
                    "\(end), \(fired): \(rig.host.platformActions)")
            rig.releaseFn()
            #expect(ended() == 1 && rig.host.platformActions.last == .stopVoice(id: next), "\(rig.host.platformActions)")
        }
    }
}
