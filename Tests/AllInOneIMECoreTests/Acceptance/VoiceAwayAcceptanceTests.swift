import Foundation
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

@Suite("Voice input: away from the Mac")
struct VoiceAwayAcceptanceTests {
    @Test(arguments: VoiceStart.allCases, [false, true])
    func awayARecordingIsCancelledAndNothingHeardGoesInEvenLater(_ start: VoiceStart, _ withCommand: Bool) throws {
        let rig = VoiceRig()
        if withCommand { rig.improveDraft() }
        let draft = rig.host.composer.draft
        let id = try start == .hold ? rig.listen() : rig.listenHandsFree()
        rig.host.send(.voice(.text("hello world", id: id)))
        rig.host.userAway()
        #expect(rig.cancels == 1 && rig.stops == 0, "\(start): \(rig.host.platformActions)")
        #expect(rig.host.platformActions.contains(.cancelVoice(id: id)), "\(start): \(rig.host.platformActions)")
        #expect(rig.host.composer.voice == .off && !rig.host.composer.listensHandsFree, "\(start): \(rig.host.composer.voice)")
        #expect(rig.host.document.isEmpty && rig.host.composer.draft == draft, "\(start): \(rig.host.document) \(rig.host.composer.draft)")
        rig.wait(5)
        if start == .hold { rig.releaseFn() }
        #expect(rig.stops == 0 && rig.cancels == 1, "\(start): fn's release stopped something: \(rig.host.platformActions)")
        rig.host.send(.voice(.finished("hello world", id: id)))
        rig.wait(1)
        #expect(rig.host.document.isEmpty, "\(start): \(rig.host.document)")
        #expect(rig.host.composer.draft == draft && !rig.host.composer.draft.contains("hello world"), "\(rig.host.composer.draft)")
        #expect(rig.host.composer.voice == .off && rig.starts == 1, "\(start): \(rig.host.platformActions)")
        #expect(rig.model.requests.isEmpty, "\(start): the command ran")
    }

    enum NothingRecords: String, CaseIterable, Sendable {
        case idle, pinyinTyped, commandDraft
        case handsFreeStopped, holdReleased
    }

    @Test(arguments: NothingRecords.allCases)
    func awayWithNothingRecordingDoesNothing(_ state: NothingRecords) throws {
        let rig = VoiceRig()
        var id: Int?
        switch state {
        case .idle: break
        case .pinyinTyped: rig.host.type("ni")
        case .commandDraft: rig.improveDraft()
        case .handsFreeStopped: id = try rig.record(.handsFreeStopped)
        case .holdReleased: id = try rig.record(.holdReleased)
        }
        let (outputs, voice) = (rig.host.outputs.count, rig.host.composer.voice)
        let (draft, preedit, panel) = (rig.host.composer.draft, rig.host.preedit, rig.host.comparablePanel)
        rig.host.userAway()
        #expect(rig.host.outputs.count == outputs, "\(state): \(rig.host.outputs.dropFirst(outputs))")
        #expect(rig.host.composer.voice == voice && rig.host.composer.draft == draft && rig.host.preedit == preedit,
                "\(state): \(rig.host.composer.voice), \(rig.host.composer.draft), \(rig.host.preedit)")
        #expect(rig.host.comparablePanel == panel, "\(state): the panel changed")
        if let id {
            rig.host.send(.voice(.finished("hello world", id: id)))
            #expect(rig.host.document == "hello world" && rig.host.composer.voice == .off, "\(state): \(rig.host.document)")
            #expect(rig.cancels == 0, "\(state): \(rig.host.platformActions)")
        }
    }

    @Test(arguments: [false, true])
    func noTimeOrSilenceEndsAHeldRecording(_ heardSomething: Bool) throws {
        let rig = VoiceRig()
        let id = try rig.listen()
        let heard = heardSomething ? "hello world" : ""
        if heardSomething { rig.host.send(.voice(.text(heard, id: id))) }
        for seconds in [0.45, 1, 2, 5, 10, 30, 60, 300, 600, 3600] as [TimeInterval] {
            rig.wait(seconds)
            rig.host.fireTimers()
        }
        #expect(rig.host.composer.voice == .listening(id: id, text: heard), "\(rig.host.composer.voice)")
        #expect(rig.starts == 1 && !rig.dictationEnded, "\(rig.host.platformActions)")
        #expect(!rig.host.composer.listensHandsFree)
    }

    @Test(arguments: [false, true])
    func aHandsFreeRecordingThatKeepsHearingNewWordsGoesOnUntilItsLimit(_ heardFromTheStart: Bool) throws {
        let rig = VoiceRig(), clock = VoiceRig.Clock(rig)
        let id = try clock.listenHandsFree(heard: heardFromTheStart ? "hello world" : "")
        var heard = heardFromTheStart ? "hello world" : ""
        for step in 1..<30 {
            clock.advance(20)
            heard = "hello world \(step)"
            rig.host.send(.voice(.text(heard, id: id)))
        }
        clock.advance(19.5)
        #expect(rig.host.composer.voice == .listening(id: id, text: heard), "9:59.5: \(rig.host.composer.voice)")
        #expect(rig.starts == 1 && !rig.dictationEnded, "9:59.5: \(rig.host.platformActions)")
        #expect(rig.host.composer.listensHandsFree)
        clock.advance(0.5)
        #expect(rig.stops == 1 && rig.cancels == 0 && rig.host.platformActions.last == .stopVoice(id: id),
                "10:00: \(rig.host.platformActions)")
        #expect(rig.host.composer.voice == .finishing(id: id, text: heard), "\(rig.host.composer.voice)")
    }
}
