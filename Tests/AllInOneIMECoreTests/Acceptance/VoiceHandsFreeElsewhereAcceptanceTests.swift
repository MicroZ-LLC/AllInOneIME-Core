import Foundation
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

@Suite("Voice input hands-free: voice off, Windows, the settings")
struct VoiceHandsFreeElsewhereAcceptanceTests {

    enum Unavailable: String, CaseIterable, Sendable {
        case settingOff, notSupported

        var rig: VoiceRig { self == .settingOff ? VoiceRig(voiceInput: false) : VoiceRig(voiceSupported: false) }
    }

    @Test(arguments: Unavailable.allCases, VoiceRig.Pair.all)
    func withVoiceOffOrUnsupportedTheGestureDoesNothing(_ unavailable: Unavailable, _ pair: VoiceRig.Pair) {
        let rig = unavailable.rig
        let start = rig.host.outputs.count
        rig.tapPair(pair)
        rig.wait(1)
        rig.tapPair(pair, holding: 2)
        rig.wait(1)
        #expect(!rig.dictationStarted && !rig.dictationEnded, "\(unavailable), \(pair): \(rig.host.platformActions)")
        #expect(rig.host.composer.voice == .off && !rig.host.composer.listensHandsFree)
        #expect(rig.noticesAlone(since: start).isEmpty, "\(unavailable): \(rig.noticesAlone(since: start))")
        #expect(rig.panels(since: start).isEmpty && rig.host.panel == nil, "\(unavailable): \(rig.panels(since: start))")
    }

    struct CtrlAlt: Sendable, CustomStringConvertible {
        var ctrl: Key.Side
        var alt: Key.Side
        var altFirst: Bool
        var altUpFirst: Bool

        static func all(ctrl: Key.Side) -> [CtrlAlt] {
            [Key.Side.left, .right].flatMap { alt in
                [false, true].flatMap { altFirst in
                    [false, true].map { CtrlAlt(ctrl: ctrl, alt: alt, altFirst: altFirst, altUpFirst: $0) }
                }
            }
        }

        var description: String {
            let (ctrlName, altName) = ("\(ctrl) Ctrl", "\(alt) Alt")
            let down = altFirst ? "\(altName) then \(ctrlName)" : "\(ctrlName) then \(altName)"
            return down + ", " + (altUpFirst ? "Alt up first" : "Ctrl up first")
        }

        func tap(_ composer: Composer, at start: TimeInterval) -> [Composer.Effect] {
            let (ctrlKey, altKey) = (ModifierKey(.control, ctrl), ModifierKey(.option, alt))
            let downs = altFirst ? [altKey, ctrlKey] : [ctrlKey, altKey]
            let ups = altUpFirst ? [altKey, ctrlKey] : [ctrlKey, altKey]
            var held: Modifiers = []
            var effects: [Composer.Effect] = []
            for (key, time) in zip(downs + ups, [0, 0.03, 0.15, 0.18]) {
                let bits = Modifiers.kind(key.kind).union(Modifiers.side(key.side, of: key.kind))
                if time < 0.1 { held.formUnion(bits) } else { held.subtract(bits) }
                let modifiers = WindowsKeyCodes.markingAltGraph(held, rightAltDown: held.contains(.rightOption))
                effects += composer.handleFlagsChanged(key: key.key, modifiers: modifiers, timestamp: start + time)
            }
            return effects
        }
    }

    private func onWindows(voice: Bool = true) -> Composer {
        let composer = Composer(engine: FakeEngine(), voiceEnabled: voice, actionKey: .enter)
        (composer.modifierRoles, composer.messages) = (.windows, .make(language: "en", terms: .windows))
        return composer
    }

    private func started(_ effects: [Composer.Effect]) -> [Int] {
        effects.compactMap { if case let .startVoice(id, _) = $0 { id } else { nil } }
    }

    @Test func thePairIsRightCtrlAndAltOnWindowsAndFnAndControlOnTheMac() {
        #expect(ModifierRoles.windows.voiceHold == .modifier(.control, .right) && ModifierRoles.windows.voiceToggle == .option)
        #expect(ModifierRoles.mac.voiceHold == .function && ModifierRoles.mac.voiceToggle == .control)
    }

    @Test(arguments: CtrlAlt.all(ctrl: .right))
    func onWindowsRightCtrlAndAltTappedTogetherTalkHandsFreeUntilTappedAgain(_ pair: CtrlAlt) throws {
        let composer = onWindows()
        let first = pair.tap(composer, at: 1)
        #expect(started(first).count == 1, "\(pair): \(first)")
        let id = try #require(started(first).first, "\(pair): \(first)")
        #expect(composer.voice == .listening(id: id, text: "") && composer.listensHandsFree, "\(pair): \(composer.voice)")
        _ = composer.voiceText("hello", id: id)
        let second = pair.tap(composer, at: 5)
        #expect(second.filter { $0 == .stopVoice(id: id) }.count == 1, "\(pair): \(second)")
        #expect(started(second).isEmpty && !second.contains(.cancelVoice(id: id)), "\(pair): \(second)")
        #expect(composer.voice == .finishing(id: id, text: "hello") && !composer.listensHandsFree, "\(pair): \(composer.voice)")
        let finished = composer.voiceFinished("hello world", id: id)
        #expect(finished.contains(.commit("hello world")) && composer.voice == .off, "\(pair): \(finished)")
    }

    @Test(arguments: CtrlAlt.all(ctrl: .left))
    func onWindowsAltGrOrTheLeftCtrlWithAltNeverStartsIt(_ pair: CtrlAlt) {
        let composer = onWindows()
        let effects = pair.tap(composer, at: 1) + pair.tap(composer, at: 2)
        #expect(started(effects).isEmpty, "\(pair): \(effects)")
        #expect(composer.voice == .off && !composer.listensHandsFree, "\(pair): \(composer.voice)")
    }

    @Test(arguments: CtrlAlt.all(ctrl: .right))
    func onWindowsWithVoiceOffThePairDoesNothing(_ pair: CtrlAlt) {
        let composer = onWindows(voice: false)
        let effects = pair.tap(composer, at: 1) + pair.tap(composer, at: 2)
        #expect(effects.isEmpty, "\(pair): \(effects)")
        #expect(composer.voice == .off && !composer.listensHandsFree, "\(pair): \(composer.voice)")
    }

    @Test func onWindowsTheRightCtrlHeldStillDictatesAsBefore() {
        let composer = Composer(engine: FakeEngine(), voiceEnabled: true, actionKey: .enter)
        (composer.modifierRoles, composer.messages) = (.windows, .make(language: "en", terms: .windows))
        let ctrl = Key.modifier(.control, .right)
        let down = composer.handleFlagsChanged(key: ctrl, modifiers: [.control, .rightControl], timestamp: 1)
        #expect(down.contains(.armVoice(delay: Composer.voiceArmDelay)), "\(down)")
        let started = composer.voiceHoldElapsed()
        #expect(started.contains { if case .startVoice = $0 { true } else { false } }, "\(started)")
        #expect(composer.voice != .off && !composer.listensHandsFree, "\(composer.voice)")
        let up = composer.handleFlagsChanged(key: ctrl, modifiers: [], timestamp: 2)
        #expect(up.contains { if case .stopVoice = $0 { true } else { false } }, "\(up)")
        #expect(!up.contains { if case .cancelVoice = $0 { true } else { false } }, "\(up)")
    }

    @Test func onWindowsBothCtrlsTappedTogetherStartNothing() {
        let composer = Composer(engine: FakeEngine(), voiceEnabled: true, actionKey: .enter)
        (composer.modifierRoles, composer.messages) = (.windows, .make(language: "en", terms: .windows))
        var effects: [Composer.Effect] = []
        effects += composer.handleFlagsChanged(key: .modifier(.control, .right), modifiers: [.control, .rightControl], timestamp: 1)
        effects += composer.handleFlagsChanged(key: .modifier(.control, .left), modifiers: [.control, .rightControl, .leftControl],
                                               timestamp: 1.05)
        effects += composer.handleFlagsChanged(key: .modifier(.control, .right), modifiers: [.control, .leftControl], timestamp: 1.2)
        effects += composer.handleFlagsChanged(key: .modifier(.control, .left), modifiers: [], timestamp: 1.25)
        #expect(!effects.contains { if case .startVoice = $0 { true } else { false } }, "\(effects)")
        #expect(composer.voice == .off && !composer.listensHandsFree)
    }

    @Test(arguments: ["zh-Hans", "en"])
    func theVoiceSettingTellsBothGesturesAndThatAnotherAppMayListenForFn(_ language: String) {
        let (label, help) = UIText.$scopedLanguage.withValue(language) { (UIText.voiceInputLabel, UIText.voiceInputHelp) }
        let lines = (label + "\n" + help).components(separatedBy: "\n")
        let zh = language != "en"
        #expect(lines.contains { $0.contains(zh ? "按住 fn" : "Hold fn") }, "\(lines)")
        #expect(lines.contains { $0.contains("fn") && $0.contains("⌃") }, "\(lines)")
        #expect(lines.contains { line in
            line.contains("fn") && line.contains(zh ? "微信" : "WeChat") && line.lowercased().contains(zh ? "app" : "other app")
        }, "\(lines)")
    }
}
