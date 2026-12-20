import Foundation
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

struct ShapeCodeTapTests {
    private func composing(voice: Bool) -> (Composer, FakeEngine) {
        let engine = FakeEngine()
        let c = Composer(engine: engine, voiceEnabled: voice, actionKey: .optionSpace)
        c.shapeCode = .moqi
        for letter in "ni" { _ = c.handleKeyDown(k(String(letter))) }
        return (c, engine)
    }

    private func tapRightOption(_ c: Composer, at time: Double = 1) -> [Composer.Effect] {
        _ = c.handleFlagsChanged(keyCode: VirtualKey.rightOption, modifiers: [.option, .rightOption], timestamp: time)
        return c.handleFlagsChanged(keyCode: VirtualKey.rightOption, modifiers: [], timestamp: time + 0.1)
    }

    private func graves(_ engine: FakeEngine) -> Int { engine.keys.filter { $0.keycode == 0x60 }.count }

    @Test func aTapWithVoiceOnIsTheGraveAndLeavesDictationUnarmed() {
        let (c, engine) = composing(voice: true)
        let tap = tapRightOption(c)
        #expect(graves(engine) == 1)
        #expect(!tap.contains(.notice(c.messages.holdToTalk)))
        #expect(c.voiceHoldElapsed().isEmpty)
        #expect(c.voice == .off)
    }

    @Test func zhuyinKeepsTheTapAsBefore() {
        let (c, engine) = composing(voice: false)
        c.pinyinScheme = .zhuyin
        #expect(tapRightOption(c).isEmpty)
        #expect(graves(engine) == 0)
        #expect(engine.input == "ni")
    }

    @Test func wubiKeepsTheTapAsBefore() {
        let (c, engine) = composing(voice: false)
        c.pinyinScheme = .wubi
        #expect(tapRightOption(c).isEmpty)
        #expect(graves(engine) == 0)
        #expect(engine.input == "ni")
    }
}
