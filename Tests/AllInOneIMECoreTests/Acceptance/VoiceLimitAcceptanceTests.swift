import Foundation
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

@Suite("Voice input hands-free: a recording stops at its length limit")
struct VoiceLimitAcceptanceTests {
    static func rig(minutes: Int?, ui: String = "en") -> VoiceRig {
        var config = Config.default
        if let minutes { config.voiceLimitMinutes = minutes }
        return VoiceRig(settings: config, ui: ui)
    }

    @discardableResult
    static func talk(_ clock: VoiceRig.Clock, _ id: Int, for seconds: TimeInterval, heard: String = "") -> String {
        var said = heard, elapsed: TimeInterval = 0
        while elapsed + 20 < seconds {
            clock.advance(20)
            elapsed += 20
            said = "words at \(Int(clock.rig.world.now * 16))"
            clock.rig.host.send(.voice(.text(said, id: id)))
        }
        clock.advance(seconds - elapsed)
        return said
    }
}

extension VoiceLimitAcceptanceTests {
    @Test(arguments: ["en", "zh"])
    func atTheDefaultTenMinutesItStopsOnceAndTheFinalTextGoesIn(_ ui: String) throws {
        let rig = Self.rig(minutes: nil, ui: ui), clock = VoiceRig.Clock(rig)
        let start = rig.host.outputs.count
        let id = try clock.listenHandsFree(heard: "hello")
        let heard = Self.talk(clock, id, for: 600 - 0.5, heard: "hello")
        #expect(rig.host.composer.voice == .listening(id: id, text: heard), "9:59.5: \(rig.host.composer.voice)")
        #expect(rig.host.composer.listensHandsFree && rig.starts == 1 && !rig.dictationEnded,
                "9:59.5: \(rig.host.platformActions)")
        clock.advance(0.5)
        #expect(rig.stops == 1 && rig.cancels == 0, "10:00: \(rig.host.platformActions)")
        #expect(rig.host.platformActions.last == .stopVoice(id: id), "\(rig.host.platformActions)")
        #expect(rig.host.composer.voice == .finishing(id: id, text: heard), "\(rig.host.composer.voice)")
        #expect(!rig.host.composer.actsAfterVoice, "set to send once recognized")
        clock.advance(0.5)
        rig.host.send(.voice(.finished("Final words, all of them.", id: id)))
        #expect(rig.host.document == "Final words, all of them." && rig.host.composer.voice == .off,
                "\(rig.host.document)")
        clock.advance(3600)
        #expect(rig.starts == 1 && rig.stops == 1 && rig.cancels == 0, "\(rig.host.platformActions)")
        #expect(rig.host.document == "Final words, all of them.", "\(rig.host.document)")
        #expect(rig.model.requests.isEmpty, "something was sent to the AI")
        #expect(rig.noticesAlone(since: start).isEmpty && rig.notices(since: start).isEmpty,
                "\(rig.noticesAlone(since: start))")
        #expect(!rig.said(VoiceSilenceAcceptanceTests.didNotHear[ui] ?? "", since: start))
    }

    @Test(arguments: [1, 10], [false, true])
    func theStopAtTheLimitIsThePairsTapAgain(_ minutes: Int, _ withCommand: Bool) throws {
        let limit = TimeInterval(minutes * 60)
        let ended = Self.rig(minutes: minutes), tapped = Self.rig(minutes: minutes)
        let endedClock = VoiceRig.Clock(ended), tappedClock = VoiceRig.Clock(tapped)
        if withCommand { ended.improveDraft(); tapped.improveDraft() }
        let start = ended.host.outputs.count, tappedStart = tapped.host.outputs.count
        let id = try endedClock.listenHandsFree(heard: "hello")
        #expect(try tappedClock.listenHandsFree(heard: "hello") == id)
        let heard = Self.talk(endedClock, id, for: limit, heard: "hello")
        #expect(Self.talk(tappedClock, id, for: limit - 0.5, heard: "hello") == heard)
        tappedClock.tapPair()
        tappedClock.advance(0.5 - 3 / 16)
        #expect(ended.world.now == tapped.world.now)
        #expect(ended.stops == 1 && ended.cancels == 0, "\(minutes) min: \(ended.host.platformActions)")
        #expect(ended.host.platformActions == tapped.host.platformActions,
                "limit \(ended.host.platformActions), tapped \(tapped.host.platformActions)")
        #expect(ended.host.composer.voice == tapped.host.composer.voice
                    && ended.host.composer.voice == .finishing(id: id, text: heard), "\(ended.host.composer.voice)")
        #expect(ended.host.composer.actsAfterVoice == tapped.host.composer.actsAfterVoice
                    && !ended.host.composer.actsAfterVoice, "set to send once recognized")
        #expect(ended.host.comparablePanel == tapped.host.comparablePanel, "the panels differ")
        for (rig, clock) in [(ended, endedClock), (tapped, tappedClock)] {
            clock.advance(1)
            rig.host.send(.voice(.finished(heard, id: id)))
            clock.advance(60)
        }
        #expect(ended.host.document == tapped.host.document && ended.host.composer.draft == tapped.host.composer.draft,
                "limit \(ended.host.document) \(ended.host.composer.draft), tapped \(tapped.host.document)")
        if withCommand {
            #expect(ended.host.composer.draftCommand != nil && ended.host.composer.draft.contains(heard),
                    "\(ended.host.composer.draft)")
            #expect(ended.host.document.isEmpty, "\(ended.host.document)")
            ended.host.settle(timeout: 0.3) { !ended.model.requests.isEmpty }
            #expect(ended.model.requests.isEmpty, "the command ran on the stop at the limit")
        } else {
            #expect(ended.host.document == heard, "\(ended.host.document)")
            #expect(ended.model.requests.isEmpty, "something was sent to the AI")
        }
        #expect(ended.host.composer.voice == .off && ended.host.platformActions == tapped.host.platformActions,
                "\(ended.host.platformActions)")
        #expect(ended.noticesAlone(since: start).isEmpty, "\(ended.noticesAlone(since: start))")
        #expect(ended.noticesAlone(since: start) == tapped.noticesAlone(since: tappedStart))
    }
}

extension VoiceLimitAcceptanceTests {
    enum FileValue: String, CaseIterable, Sendable {
        case noKey, one, five, thirty, sixty, zero, minusThree, sixtyOne, thousand, word, twoAndAHalf, null

        var json: String? {
            switch self {
            case .noKey: nil
            case .one: "1"
            case .five: "5"
            case .thirty: "30"
            case .sixty: "60"
            case .zero: "0"
            case .minusThree: "-3"
            case .sixtyOne: "61"
            case .thousand: "1000"
            case .word: #""ten""#
            case .twoAndAHalf: "2.5"
            case .null: "null"
            }
        }

        var minutes: Int {
            switch self {
            case .noKey, .word, .twoAndAHalf, .null: 10
            case .one, .zero, .minusThree: 1
            case .five: 5
            case .thirty: 30
            case .sixty, .sixtyOne, .thousand: 60
            }
        }
    }

    static func config(_ value: FileValue) throws -> Config {
        let folder = FileManager.default.temporaryDirectory
            .appendingPathComponent("voice-limit-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let url = folder.appendingPathComponent("config.json")
        let limit = value.json.map { #", "voiceLimitMinutes": \#($0)"# } ?? ""
        try Data(#"{"voiceInputOn": true, "maxTokens": 2500\#(limit)}"#.utf8).write(to: url)
        return try Config.load(from: url)
    }

    @Test(arguments: FileValue.allCases)
    func theLimitIsTheConfigsMinutes(_ value: FileValue) throws {
        let config = try Self.config(value)
        #expect(config.maxTokens == 2500, "\(value): the rest of the file wasn't read")
        let rig = VoiceRig(settings: config), clock = VoiceRig.Clock(rig)
        let limit = TimeInterval(value.minutes * 60)
        let id = try clock.listenHandsFree(heard: "hello")
        let heard = Self.talk(clock, id, for: limit - 0.5, heard: "hello")
        #expect(rig.host.composer.voice == .listening(id: id, text: heard) && !rig.dictationEnded,
                "\(value): 0.5 s before \(value.minutes) min: \(rig.host.platformActions)")
        clock.advance(0.5)
        #expect(rig.stops == 1 && rig.cancels == 0 && rig.host.platformActions.last == .stopVoice(id: id),
                "\(value): at \(value.minutes) min: \(rig.host.platformActions)")
        #expect(rig.host.composer.voice == .finishing(id: id, text: heard), "\(value): \(rig.host.composer.voice)")
    }
}

extension VoiceLimitAcceptanceTests {
    enum Blank: String, CaseIterable, Sendable {
        case empty, spaces

        var text: String { self == .empty ? "" : "   " }
    }

    @Test(arguments: Blank.allCases, [false, true])
    func atTheLimitWithNothingHeardItIsCancelled(_ blank: Blank, _ withCommand: Bool) throws {
        for ui in ["en", "zh"] {
            let rig = Self.rig(minutes: 1, ui: ui), clock = VoiceRig.Clock(rig)
            if withCommand { rig.improveDraft() }
            let draft = rig.host.composer.draft, start = rig.host.outputs.count
            let id = try clock.listenHandsFree(), started = rig.world.now
            for (at, text) in [(10.0, "um"), (35, "um er"), (50, blank.text)] {
                clock.advance(started + at - rig.world.now)
                rig.host.send(.voice(.text(text, id: id)))
            }
            clock.advance(9.5)
            #expect(rig.host.composer.voice == .listening(id: id, text: blank.text) && !rig.dictationEnded,
                    "\(blank), \(ui): 59.5 s: \(rig.host.platformActions)")
            clock.advance(0.5)
            #expect(rig.cancels == 1 && rig.stops == 0, "\(blank), \(ui): \(rig.host.platformActions)")
            #expect(rig.host.platformActions.contains(.cancelVoice(id: id)), "\(rig.host.platformActions)")
            #expect(rig.host.composer.voice == .off && !rig.host.composer.listensHandsFree, "\(rig.host.composer.voice)")
            #expect(rig.host.document.isEmpty && rig.host.composer.draft == draft,
                    "\(blank), \(ui): \(rig.host.document) \(rig.host.composer.draft)")
            clock.advance(0.5)
            rig.host.send(.voice(.text("hello world", id: id)))
            rig.host.send(.voice(.finished("hello world", id: id)))
            clock.advance(3600)
            #expect(rig.host.document.isEmpty && rig.host.composer.draft == draft,
                    "\(blank), \(ui): \(rig.host.document) \(rig.host.composer.draft)")
            #expect(rig.host.composer.voice == .off && rig.starts == 1 && rig.cancels == 1 && rig.stops == 0,
                    "\(rig.host.platformActions)")
            #expect(rig.model.requests.isEmpty, "the command ran")
            #expect(rig.noticesAlone(since: start).isEmpty && rig.notices(since: start).isEmpty,
                    "\(blank), \(ui): \(rig.noticesAlone(since: start))")
            #expect(!rig.said(VoiceSilenceAcceptanceTests.didNotHear[ui] ?? "", since: start),
                    "\(blank), \(ui): it said it didn't catch that")
        }
    }
}

extension VoiceLimitAcceptanceTests {
    @Test(arguments: [1, 10, 60], [false, true])
    func aHoldOfFnHasNoLimit(_ minutes: Int, _ heardSomething: Bool) throws {
        let rig = Self.rig(minutes: minutes), clock = VoiceRig.Clock(rig)
        let start = rig.host.outputs.count
        let id = try clock.listen()
        var heard = ""
        for seconds in [TimeInterval(minutes * 60) + 0.5, 3600] {
            if heardSomething {
                heard = Self.talk(clock, id, for: seconds, heard: heard)
            } else {
                clock.advance(seconds)
            }
            #expect(rig.host.composer.voice == .listening(id: id, text: heard), "\(minutes) min: \(rig.host.composer.voice)")
            #expect(rig.starts == 1 && !rig.dictationEnded, "\(minutes) min: \(rig.host.platformActions)")
        }
        #expect(rig.world.now - 100 > 3600, "\(rig.world.now)")
        #expect(!rig.host.composer.listensHandsFree && rig.noticesAlone(since: start).isEmpty)
        rig.releaseFn()
        #expect(rig.stops == 1 && rig.cancels == 0 && rig.host.platformActions.last == .stopVoice(id: id),
                "\(rig.host.platformActions)")
        if heardSomething {
            rig.host.send(.voice(.finished(heard, id: id)))
            #expect(rig.host.document == heard, "\(rig.host.document)")
        }
    }
}
