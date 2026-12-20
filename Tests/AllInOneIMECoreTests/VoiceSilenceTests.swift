import Foundation
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

@Suite(.serialized)
struct VoiceSilenceTests {
    typealias Rig = VoicePairTests.Rig

    func voiceOn<T>(_ body: () throws -> T) async rethrows -> T {
        try await Features.$voiceInputInTests.withValue(true) { try await withInterfaceLanguage("en") { try body() } }
    }

    @Test func handsFreeStopsAfterThirtySecondsOfSilenceNotBefore() async throws {
        try await voiceOn {
            let rig = Rig(), clock = SessionClock(rig)
            let id = try rig.handsFree()
            clock.advance(29.5)
            #expect(rig.host.composer.voice == .listening(id: id, text: "hello world"), "\(rig.host.composer.voice)")
            #expect(rig.stops.isEmpty && rig.cancels.isEmpty, "stopped before 30 s: \(rig.host.platformActions)")
            clock.advance(0.5)
            #expect(rig.stops == [id] && rig.cancels.isEmpty, "\(rig.host.platformActions)")
            #expect(rig.host.composer.voice == .finishing(id: id, text: "hello world"), "\(rig.host.composer.voice)")
            #expect(!rig.host.composer.actsAfterVoice)
            rig.host.send(.voice(.finished("hello world again", id: id)))
            #expect(rig.host.document == "hello world again" && rig.host.composer.voice == .off, "\(rig.host.document)")
            #expect(rig.notices.isEmpty, "\(rig.notices)")
            clock.advance(3600)
            #expect(rig.starts == [id] && rig.stops == [id] && rig.cancels.isEmpty, "\(rig.host.platformActions)")
        }
    }

    @Test func newWordsStartTheSilenceOver() async throws {
        try await voiceOn {
            let rig = Rig(), clock = SessionClock(rig)
            let id = try rig.handsFree()
            clock.advance(20)
            rig.host.send(.voice(.text("hello world and more", id: id)))
            clock.advance(25)
            #expect(rig.host.composer.listensHandsFree && rig.stops.isEmpty && rig.cancels.isEmpty,
                    "stopped 25 s after the last words: \(rig.host.platformActions)")
            rig.host.send(.voice(.text("hello world and more", id: id)))
            clock.advance(4.5)
            #expect(rig.host.composer.listensHandsFree && rig.stops.isEmpty, "\(rig.host.platformActions)")
            clock.advance(0.5)
            #expect(rig.stops == [id] && rig.cancels.isEmpty, "\(rig.host.platformActions)")
            #expect(rig.host.composer.voice == .finishing(id: id, text: "hello world and more"))
        }
    }

    @Test func nothingHeardAtAllEndsLikeACancel() async throws {
        try await voiceOn {
            let rig = Rig(), clock = SessionClock(rig)
            rig.tapPair()
            let id = try #require(rig.starts.last, "no dictation: \(rig.host.platformActions)")
            rig.host.send(.voice(.text("", id: id)))
            clock.advance(29.5)
            #expect(rig.host.composer.listensHandsFree && rig.cancels.isEmpty, "\(rig.host.platformActions)")
            clock.advance(0.5)
            #expect(rig.cancels == [id] && rig.stops.isEmpty, "\(rig.host.platformActions)")
            #expect(rig.host.composer.voice == .off && !rig.host.composer.listensHandsFree)
            rig.host.send(.voice(.finished("", id: id)))
            #expect(rig.host.document.isEmpty && rig.notices.isEmpty, "\(rig.host.document) \(rig.notices)")
        }
    }

    @Test func holdingFnNeverStopsOnItsOwn() async throws {
        try await voiceOn {
            let rig = Rig(), clock = SessionClock(rig)
            rig.fn(true)
            rig.wait(1)
            let id = try #require(rig.starts.last, "no hold: \(rig.host.platformActions)")
            rig.host.send(.voice(.text("hello world", id: id)))
            clock.advance(3600)
            #expect(rig.host.composer.voice == .listening(id: id, text: "hello world"), "\(rig.host.composer.voice)")
            #expect(rig.stops.isEmpty && rig.cancels.isEmpty, "\(rig.host.platformActions)")
            rig.fn(false)
            #expect(rig.stops == [id])
            rig.host.send(.voice(.finished("hello world", id: id)))
            #expect(rig.host.document == "hello world", "\(rig.host.document)")
        }
    }

    @Test func theWordsGoIntoACommandsDraftAndNothingRuns() async throws {
        try await voiceOn {
            let rig = Rig(), clock = SessionClock(rig)
            rig.host.type("@i")
            rig.host.press(FakeHost.tab)
            #expect(rig.host.composer.draftCommand != nil, "no command draft: \(rig.host.composer.draft)")
            let id = try rig.handsFree()
            clock.advance(30)
            #expect(rig.stops == [id] && !rig.host.composer.actsAfterVoice, "\(rig.host.platformActions)")
            rig.host.send(.voice(.finished("hello world", id: id)))
            #expect(rig.host.composer.draft.hasSuffix("hello world") && !rig.host.composer.isLevelTwo,
                    "\(rig.host.composer.draft) \(rig.host.composer.phase)")
            #expect(rig.host.document.isEmpty, "\(rig.host.document)")
        }
    }

    @Test func theSilenceOfAnEarlierRecordingEndsNothing() async throws {
        try await voiceOn {
            let rig = Rig(), clock = SessionClock(rig)
            let first = try rig.handsFree()
            clock.advance(10)
            rig.tapPair()
            rig.host.send(.voice(.finished("hello world", id: first)))
            clock.advance(10)
            let second = try rig.handsFree()
            #expect(second != first)
            clock.advance(25)
            #expect(rig.host.composer.voice == .listening(id: second, text: "hello world"), "\(rig.host.composer.voice)")
            #expect(rig.stops == [first] && rig.cancels.isEmpty, "\(rig.host.platformActions)")
            clock.advance(5)
            #expect(rig.stops == [first, second], "\(rig.host.platformActions)")
        }
    }
}

final class SessionClock {
    let rig: VoicePairTests.Rig
    private var looked = 0
    private var due: [(at: TimeInterval, id: TimerID)] = []

    init(_ rig: VoicePairTests.Rig) {
        self.rig = rig
        look()
    }

    private func look() {
        let outputs = rig.host.outputs
        for case let .startTimer(id, seconds) in outputs.dropFirst(looked) { due.append((rig.now + seconds, id)) }
        looked = outputs.count
    }

    func advance(_ seconds: TimeInterval) {
        look()
        let end = rig.now + seconds
        while let next = due.indices.filter({ due[$0].at <= end + 1e-6 }).min(by: { due[$0].at < due[$1].at }) {
            let timer = due.remove(at: next)
            rig.world.now = max(rig.now, timer.at)
            rig.host.fireTimers { $0 == timer.id }
            look()
        }
        rig.world.now = end
    }
}
