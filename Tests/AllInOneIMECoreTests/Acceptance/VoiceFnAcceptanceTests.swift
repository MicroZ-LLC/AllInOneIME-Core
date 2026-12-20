import Foundation
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

@Suite("Voice input on fn")
struct VoiceFnAcceptanceTests {

    @Test func fnIsTheModifierChangeOfKeyCode0x3F() {
        #expect(VirtualKey.function == 0x3F)
        #expect(MacKeyCodes.key(0x3F) == .function)
        #expect(Key.function.modifierKind == nil, "fn has no side: it is no modifier kind's left or right key")
    }

    @Test func holdingFnAloneStartsDictationAndLettingGoEndsIt() {
        let rig = VoiceRig()
        rig.pressFn()
        rig.wait(1)
        #expect(rig.dictationStarted, "\(rig.host.platformActions)")
        #expect(rig.host.composer.voice != .off, "listening")
        rig.releaseFn()
        #expect(rig.dictationStopped, "\(rig.host.platformActions)")
    }

    @Test(arguments: [0.1, 0.25, 0.35])
    func fnHeldForLessThanAboutHalfASecondStartsNothing(_ seconds: TimeInterval) {
        let rig = VoiceRig()
        rig.pressFn()
        rig.wait(seconds)
        #expect(!rig.dictationStarted, "after \(seconds) s: \(rig.host.platformActions)")
        rig.releaseFn()
        rig.wait(1)
        #expect(!rig.dictationStarted && rig.host.composer.voice == .off)
    }

    @Test(arguments: [0.5, 0.6, 2.0])
    func fnHeldForAboutHalfASecondOrLongerStartsDictation(_ seconds: TimeInterval) {
        let rig = VoiceRig()
        rig.pressFn()
        rig.wait(seconds)
        #expect(rig.dictationStarted, "after \(seconds) s: \(rig.host.platformActions)")
    }

    @Test(arguments: ["zh", "en"], VoiceRig.FnFact.allCases)
    func aQuickTapOfFnRecordsNothingAndSaysHoldFnToTalkOnlyWhereMacOSDoesNothingOnFn(_ ui: String,
                                                                                    _ fact: VoiceRig.FnFact) throws {
        let rig = VoiceRig(ui: ui)
        rig.world.fnKeyAction = fact.value
        let start = rig.host.outputs.count
        rig.pressFn()
        rig.wait(0.1)
        rig.releaseFn()
        rig.wait(1)
        #expect(!rig.dictationStarted, "\(fact): \(rig.host.platformActions)")
        #expect(rig.host.composer.voice == .off && rig.host.document.isEmpty)
        let said = try #require(VoiceRig.holdToTalk[ui])
        if fact == .nothing {
            #expect(rig.notices(since: start).contains(said), "\(rig.notices(since: start))")
        } else {
            #expect(rig.notices(since: start).isEmpty, "\(fact): \(rig.notices(since: start))")
        }
    }

    @Test func withNothingJoiningTheWordsGoInAtTheRelease() throws {
        let rig = VoiceRig()
        let id = try rig.listen()
        rig.host.send(.voice(.text("hello world", id: id)))
        rig.wait(0.5)
        rig.releaseFn()
        #expect(rig.dictationStopped, "\(rig.host.platformActions)")
        rig.host.send(.voice(.finished("hello world", id: id)))
        #expect(rig.host.document == "hello world", "\(rig.host.document)")
    }

    enum Before: String, CaseIterable, Sendable {
        case keyTheInputMethodSees
        case keyOnlySystemSees
        case shiftJoins, optionJoins, rightCommandJoins
        case fnWithCommandAlreadyHeld
        case clickElsewhere, clickInTheField
        case pointerMoves
    }

    @Test(arguments: Before.allCases, [0.3, 1.5])
    func anythingJoiningFnBeforeTheStartMeansNoRecordingAndNoNotice(_ joined: Before, _ heldFor: TimeInterval) {
        let rig = VoiceRig()
        if joined == .fnWithCommandAlreadyHeld {
            rig.press(.left, .command)
            rig.wait(0.05)
        }
        let start = rig.host.outputs.count
        rig.pressFn()
        rig.wait(0.05)
        switch joined {
        case .keyTheInputMethodSees: rig.host.press(KeyEvent(keyCode: VirtualKey.home, characters: "\u{F729}"))
        case .keyOnlySystemSees: rig.world.keyPressedMeanwhile = true
        case .shiftJoins: rig.press(.left, .shift)
        case .optionJoins: rig.press(.left, .option)
        case .rightCommandJoins: rig.press(.right, .command)
        case .fnWithCommandAlreadyHeld: break
        case .clickElsewhere: rig.world.clickedMeanwhile = true
        case .clickInTheField:
            rig.world.clickedMeanwhile = true
            rig.host.send(.pointerDown)
        case .pointerMoves: rig.world.pointerMovedMeanwhile = true
        }
        rig.wait(heldFor - 0.05)
        #expect(!rig.dictationStarted, "held \(heldFor) s: \(rig.host.platformActions)")
        rig.releaseFn()
        for kind in Key.ModifierKind.allCases {
            for side in [Key.Side.left, .right] where rig.world.held.contains(Modifiers.side(side, of: kind)) {
                rig.release(side, kind)
            }
        }
        rig.wait(1)
        #expect(!rig.dictationStarted && rig.host.composer.voice == .off, "\(rig.host.platformActions)")
        #expect(rig.notices(since: start).isEmpty, "held \(heldFor) s: \(rig.notices(since: start))")
    }

    @Test(arguments: [Key.Side.left, .right], [0.3, 1.5])
    func controlJoiningFnBeforeTheStartIsThePairsTapNotAHold(_ side: Key.Side, _ heldFor: TimeInterval) {
        let rig = VoiceRig()
        let start = rig.host.outputs.count
        rig.pressFn()
        rig.wait(0.05)
        rig.press(side, .control)
        rig.wait(heldFor - 0.05)
        #expect(!rig.dictationStarted, "a hold recorded, held \(heldFor) s: \(rig.host.platformActions)")
        rig.releaseFn()
        #expect(rig.starts == 1 && rig.host.composer.listensHandsFree, "\(rig.host.platformActions)")
        rig.release(side, .control)
        rig.wait(1)
        #expect(rig.starts == 1 && !rig.dictationEnded, "\(rig.host.platformActions)")
        #expect(rig.notices(since: start).isEmpty && rig.noticesAlone(since: start).isEmpty, "\(rig.notices(since: start))")
    }

    enum Joined: String, CaseIterable, Sendable {
        case keyTheAppTook, keyHandedToTheInputMethod, click
    }

    @Test(arguments: Joined.allCases)
    func aKeyOrAClickBetweenTheStartAndTheReleaseDropsTheRecording(_ joined: Joined) throws {
        let rig = VoiceRig()
        let id = try rig.listen()
        rig.host.send(.voice(.text("hello world", id: id)))
        switch joined {
        case .keyTheAppTook: rig.world.keyPressedMeanwhile = true
        case .keyHandedToTheInputMethod: rig.host.press(KeyEvent(keyCode: VirtualKey.home, characters: "\u{F729}"))
        case .click: rig.world.clickedMeanwhile = true
        }
        rig.wait(0.5)
        rig.releaseFn()
        #expect(rig.dictationEnded, "the recognizer still listens: \(rig.host.platformActions)")
        rig.host.send(.voice(.finished("hello world", id: id)))
        rig.wait(1)
        #expect(rig.host.document.isEmpty, "\(rig.host.document)")
        #expect(rig.host.composer.voice == .off && !rig.host.composer.isComposing)
        #expect(rig.host.composer.draft.isEmpty, "\(rig.host.composer.draft)")
    }

    @Test func escWhileFnIsHeldCancels() throws {
        let rig = VoiceRig()
        let id = try rig.listen()
        rig.host.send(.voice(.text("hello world", id: id)))
        rig.host.press(FakeHost.escape)
        #expect(rig.host.composer.voice == .off, "\(rig.host.composer.voice)")
        #expect(rig.dictationCancelled, "\(rig.host.platformActions)")
        rig.wait(0.5)
        rig.releaseFn()
        rig.host.send(.voice(.finished("hello world", id: id)))
        rig.wait(1)
        #expect(rig.host.document.isEmpty && rig.host.composer.draft.isEmpty, "\(rig.host.document)")
        #expect(rig.host.composer.voice == .off)
    }

    enum Enter: String, CaseIterable, Sendable {
        case returnKey, keypadEnter

        var event: KeyEvent {
            self == .returnKey ? KeyEvent(keyCode: VirtualKey.returnKey, characters: "\r")
                : KeyEvent(keyCode: VirtualKey.keypadEnter, characters: "\u{3}")
        }
    }

    @Test(arguments: Enter.allCases)
    func returnWhileFnIsHeldStopsAndSendsOnceRecognized(_ enter: Enter) throws {
        let rig = VoiceRig()
        rig.improveDraft()
        let id = try rig.listen()
        rig.host.send(.voice(.text("hello world", id: id)))
        rig.host.press(enter.event)
        #expect(rig.stops == 1, "not stopped: \(rig.host.platformActions)")
        #expect(rig.host.composer.actsAfterVoice, "not set to run once recognized")
        rig.wait(0.2)
        rig.releaseFn()
        #expect(rig.stops == 1, "stopped again at the release: \(rig.host.platformActions)")
        #expect(rig.model.requests.isEmpty, "sent before the words were recognized")
        rig.host.send(.voice(.finished("hello world", id: id)))
        rig.host.settle(timeout: 15) { !rig.model.requests.isEmpty }
        let asked = rig.model.requests.map(PasswordFieldRig.requestText)
        #expect(asked.contains { $0.contains("hello world") }, "\(asked)")
    }
}

extension VoiceFnAcceptanceTests {

    @Test(arguments: [Key.Side.left, .right], [0.1, 3.0])
    func eitherCommandHeldAloneStartsNothingAndLettingGoSaysNothing(_ side: Key.Side, _ seconds: TimeInterval) {
        let rig = VoiceRig()
        let start = rig.host.outputs.count
        rig.press(side, .command)
        rig.wait(seconds)
        #expect(!rig.dictationStarted, "\(rig.host.platformActions)")
        #expect(rig.host.composer.voice == .off)
        rig.release(side, .command)
        rig.wait(1)
        #expect(!rig.dictationStarted && rig.host.composer.voice == .off)
        #expect(rig.notices(since: start).isEmpty, "\(rig.notices(since: start))")
    }

    @Test(arguments: [Key.Side.left, .right], [true, false])
    func aCommandShortcutStartsNothing(_ side: Key.Side, _ keySeenByTheInputMethod: Bool) {
        let rig = VoiceRig()
        rig.press(side, .command)
        rig.wait(0.05)
        if keySeenByTheInputMethod {
            rig.host.press(KeyEvent(keyCode: 0x08, characters: "c", charactersIgnoringModifiers: "c",
                                    modifiers: .command))
        } else {
            rig.world.keyPressedMeanwhile = true
        }
        rig.wait(1)
        #expect(!rig.dictationStarted, "\(rig.host.platformActions)")
        #expect(rig.host.composer.voice == .off)
        rig.release(side, .command)
        #expect(!rig.dictationStarted)
    }

    @Test func holdingOrTappingTheRightOptionStartsNoDictation() {
        let rig = VoiceRig()
        rig.press(.right, .option)
        rig.wait(1)
        rig.wait(2)
        #expect(!rig.dictationStarted, "held: \(rig.host.platformActions)")
        rig.release(.right, .option)
        rig.press(.right, .option)
        rig.wait(0.05)
        rig.release(.right, .option)
        rig.wait(1)
        #expect(!rig.dictationStarted, "tapped: \(rig.host.platformActions)")
        #expect(rig.host.composer.voice == .off)
    }

    @Test func aTapOfTheRightOptionWhilePinyinIsTypedWithShapeCodesStillTypesTheMarker() {
        let rig = VoiceRig(shapeCode: "moqi")
        rig.host.type("yu")
        #expect(rig.engine.rawInput == "yu")
        rig.press(.right, .option)
        rig.wait(0.05)
        rig.release(.right, .option)
        rig.wait(1)
        #expect(rig.engine.rawInput == "yu`", "the shape-code marker")
        #expect(!rig.dictationStarted)
    }

    @Test(arguments: [0.1, 3.0])
    func withVoiceOffInSettingsFnDoesNothing(_ seconds: TimeInterval) {
        let rig = VoiceRig(voiceInput: false)
        let start = rig.host.outputs.count
        rig.pressFn()
        rig.wait(seconds)
        rig.releaseFn()
        rig.wait(1)
        #expect(!rig.dictationStarted, "\(rig.host.platformActions)")
        #expect(rig.host.composer.voice == .off && !rig.host.composer.isComposing)
        let notices = rig.host.outputs.dropFirst(start).filter { if case .notice = $0 { true } else { false } }
        #expect(notices.isEmpty && rig.notices(since: start).isEmpty, "\(notices)")
    }

    @Test(arguments: ["{}", #"{"voiceInput":true}"#])
    func voiceInputIsOffUnlessTurnedOnInThisVersion(_ file: String) throws {
        let settings = try JSONDecoder().decode(Config.self, from: Data(file.utf8))
        #expect(!settings.voiceInput)
        let rig = VoiceRig(voiceInput: nil, settings: settings)
        rig.pressFn()
        rig.wait(1)
        rig.wait(2)
        #expect(!rig.dictationStarted, "\(rig.host.platformActions)")
        rig.releaseFn()
        #expect(rig.host.composer.voice == .off && !rig.dictationStarted)
    }

    @Test func voiceInputTurnedOnIsKeptAsVoiceInputOnAndTheOlderKeyIsNoLongerWritten() throws {
        let old = try JSONDecoder().decode(Config.self, from: Data(#"{"voiceInput":true}"#.utf8))
        let written = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(old)) as? [String: Any])
        #expect(written["voiceInput"] == nil, "the older key is written again")
        #expect(written["voiceInputOn"] as? Bool == false)
        var on = old
        on.voiceInput = true
        let kept = try JSONDecoder().decode(Config.self, from: JSONEncoder().encode(on))
        #expect(kept.voiceInput)
        let stored = try JSONDecoder().decode(Config.self, from: Data(#"{"voiceInputOn":true}"#.utf8))
        let rig = VoiceRig(voiceInput: nil, settings: stored)
        rig.pressFn()
        rig.wait(1)
        #expect(rig.dictationStarted, "\(rig.host.platformActions)")
    }
}
