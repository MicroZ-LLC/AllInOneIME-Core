import AllInOneIMETestSupport
@testable import AllInOneIMECore
@testable import AllInOneIMEWire
import Testing

@Suite struct CapsLockWireTests {
    private func client(_ key: SwitchKey, canTurnOff: Bool = true) -> ComposerSessionTests.Client {
        let base = ComposerSessionTests.Client()
        base.engine.host.typingConfig.switchKey = key
        base.engine.host.capsLockCanGoOff = canTurnOff
        base.send(.caret(sid: 1, rect: [0, 0, 1, 20], hwnd: nil, exact: true))
        session(base).composer.engine = FakeEngine()
        session(base).feed {
            $0.inputLanguages = [.english, .chinese]
            $0.setInputMode(.english)
            return []
        }
        base.engine.runUntilIdle()
        return base
    }

    private func session(_ base: ComposerSessionTests.Client) -> ComposerSession { base.engine.host.sessions[1]! }

    private func press(_ base: ComposerSessionTests.Client, _ vk: UInt16, scan: UInt16, on: Modifiers, repeats: Bool = false) {
        base.t += 50
        let down = WireKey(vk: vk, scan: scan, isRepeat: repeats, modifiers: on)
        base.send(.keyDown(KeyFrame(sid: 1, t: base.t, key: down)))
    }

    private func release(_ base: ComposerSessionTests.Client, _ vk: UInt16, scan: UInt16, on: Modifiers) {
        base.t += 50
        base.send(.keyUp(KeyFrame(sid: 1, t: base.t, key: WireKey(vk: vk, scan: scan, modifiers: on))))
    }

    @Test func capsLockSwitchesOnceAndItsLightGoesOff() {
        let base = client(.capsLock), host = base.engine.host
        press(base, 0x14, scan: 0x3A, on: .capsLock)
        press(base, 0x14, scan: 0x3A, on: .capsLock, repeats: true)
        #expect(session(base).composer.input == .language(.chinese))
        #expect(host.capsLockTurnedOff == 0, "while it is held, its repeats would put it on again")
        release(base, 0x14, scan: 0x3A, on: .capsLock)
        #expect(host.capsLockTurnedOff == 1)
        press(base, 0x14, scan: 0x3A, on: [])
        release(base, 0x14, scan: 0x3A, on: [])
        #expect(session(base).composer.input == .language(.chinese) && host.capsLockTurnedOff == 1, "the press that turned it off")
        press(base, 0x14, scan: 0x3A, on: .capsLock)
        #expect(session(base).composer.input == .language(.english))
    }

    @Test func anAppGoneWhileItIsHeldLeavesItsLightOff() {
        let base = client(.capsLock), host = base.engine.host
        press(base, 0x14, scan: 0x3A, on: .capsLock)
        base.send(.close(sid: 1))
        #expect(host.capsLockTurnedOff == 1)
    }

    @Test func shiftSwitchesNothingThen() {
        for (key, switched) in [(SwitchKey.capsLock, Language.english), (.shift, .chinese)] {
            let base = client(key)
            press(base, 0x10, scan: 0x2A, on: [.shift, .leftShift])
            release(base, 0x10, scan: 0x2A, on: [])
            #expect(session(base).composer.input == .language(switched), "\(key)")
        }
    }

    @Test func itIsCapsLockWhereItsLightCannotBeTurnedOffAndByDefault() {
        for base in [client(.capsLock, canTurnOff: false), client(.shift)] {
            press(base, 0x14, scan: 0x3A, on: .capsLock)
            release(base, 0x14, scan: 0x3A, on: .capsLock)
            #expect(session(base).composer.input == .language(.english) && base.engine.host.capsLockTurnedOff == 0)
        }
    }
}
