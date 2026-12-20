import Foundation
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

@Suite("Voice input: a click or the focus leaving drops the recording")
struct VoiceDroppedRecordingAcceptanceTests {
    enum Away: String, CaseIterable, Sendable {
        case click, focusLeaves

        var event: SessionEvent { self == .click ? .pointerDown : .blur }
    }

    enum Later: String, CaseIterable, Sendable {
        case releaseThenTranscript, transcriptThenRelease, transcriptOnly
    }

    static let cases: [(Away, Later)] = Away.allCases.flatMap { away in Later.allCases.map { (away, $0) } }

    private func listening(_ rig: VoiceRig) throws -> Int {
        let id = try rig.listen()
        rig.host.send(.voice(.text("hello world", id: id)))
        #expect(rig.host.composer.voice != .off, "listening")
        return id
    }

    private func nothingWentIn(_ rig: VoiceRig, _ when: String) {
        #expect(rig.host.document.isEmpty, "\(when): \(rig.host.document)")
        #expect(rig.host.composer.draft.isEmpty, "\(when): \(rig.host.composer.draft)")
    }

    @Test(arguments: cases)
    func whileFnIsHeldAClickOrTheFocusLeavingDropsTheRecording(_ away: Away, _ later: Later) throws {
        let rig = VoiceRig()
        let id = try listening(rig)
        rig.wait(0.5)
        rig.host.send(away.event)
        nothingWentIn(rig, "at the \(away)")
        #expect(rig.host.composer.voice == .off, "still recording after the \(away)")
        #expect(rig.dictationEnded, "the recognizer still listens: \(rig.host.platformActions)")
        rig.wait(0.5)
        switch later {
        case .releaseThenTranscript:
            rig.releaseFn()
            nothingWentIn(rig, "at the release")
            rig.host.send(.voice(.finished("hello world", id: id)))
        case .transcriptThenRelease:
            rig.host.send(.voice(.text("hello world again", id: id)))
            rig.host.send(.voice(.finished("hello world again", id: id)))
            nothingWentIn(rig, "at the transcript")
            rig.releaseFn()
        case .transcriptOnly:
            rig.world.held = []
            rig.host.send(.voice(.finished("hello world", id: id)))
        }
        rig.wait(1)
        nothingWentIn(rig, "later")
        #expect(rig.host.composer.voice == .off && !rig.host.composer.isComposing)
    }

    @Test func backInTheFieldALateTranscriptOfTheDroppedRecordingStillPutsNothingIn() throws {
        let rig = VoiceRig()
        let id = try listening(rig)
        rig.host.send(.blur)
        rig.world.held = []
        rig.wait(1)
        rig.host.focus()
        rig.host.send(.voice(.finished("hello world", id: id)))
        rig.wait(1)
        nothingWentIn(rig, "back in the field")
        #expect(rig.host.composer.voice == .off && !rig.host.composer.isComposing)
    }

    @Test func afterFnWasLetGoAClickBeforeTheTranscriptArrivesDoesNotLoseIt() throws {
        let rig = VoiceRig()
        let id = try listening(rig)
        rig.wait(0.5)
        rig.releaseFn()
        #expect(rig.dictationStopped, "\(rig.host.platformActions)")
        rig.wait(0.1)
        rig.host.send(.pointerDown)
        rig.host.send(.voice(.finished("hello world", id: id)))
        rig.wait(1)
        #expect(rig.host.document == "hello world", "\(rig.host.document)")
    }
}
