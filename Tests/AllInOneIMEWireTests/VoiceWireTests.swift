@testable import AllInOneIMECore
@testable import AllInOneIMEWire
import Foundation
import Testing

struct VoiceWireTests {
    final class Client {
        let base = ComposerSessionTests.Client()
        var modifiers: Modifiers = []
        let typed = Locked(initialState: false), clicked = Locked(initialState: false), held = Locked(initialState: true)
        let pointer = Locked(initialState: CGPoint.zero)

        var host: TestHost { base.engine.host }
        var session: ComposerSession { host.sessions[1]! }
        var said: [String] { host.performed.compactMap { $0.hasPrefix("sid 1: ") ? String($0.dropFirst(7)) : nil } }
        func count(_ kind: String) -> Int { said.filter { $0 == kind }.count }

        init(voice: Bool = true) {
            host.timers = base.engine.clock
            base.send(.caret(sid: 1, rect: [0, 0, 1, 20], hwnd: nil, exact: true))
            host.heldKeys = HeldKeyProbe(
                voiceKeyIsHeld: { [held] in held.withLock { $0 } },
                typed: { [typed] in typed.withLock { value in defer { value = false }; return value } },
                clicked: { [clicked] in clicked.withLock { value in defer { value = false }; return value } },
                pointer: { [pointer] in pointer.withLock { $0 } })
            session.feed {
                ($0.voiceEnabled, $0.messages) = (voice, .make(language: "en", terms: .windows))
                return []
            }
            base.engine.runUntilIdle()
        }

        func key(_ kind: Key.ModifierKind, down: Bool) {
            base.t += 20
            let (vk, scan, bits): (UInt16, UInt16, Modifiers) =
                kind == .control ? (0xA3, 0x1D, [.control, .rightControl]) : (0x12, 0x38, [.option, .leftOption])
            if down { modifiers.formUnion(bits) } else { modifiers.subtract(bits) }
            var key = WireKey(vk: vk, scan: scan, text: "", textIgnoringModifiers: "", modifiers: modifiers)
            key.extended = kind == .control
            let frame = KeyFrame(sid: 1, t: base.t, key: key)
            base.send(down ? .keyDown(frame) : .keyUp(frame))
        }

        func wait(_ seconds: Double) {
            base.t += UInt64(seconds * 1000)
            base.engine.clock.advance(by: seconds)
            base.engine.runUntilIdle()
        }

        func hear(_ update: VoiceUpdate) {
            session.told(.voice(update))
            base.engine.runUntilIdle()
        }

        func hold() throws -> Int {
            key(.control, down: true)
            wait(0.5)
            return try #require(session.composer.voice.id)
        }

        func tapPair() {
            key(.control, down: true)
            key(.option, down: true)
            key(.option, down: false)
            key(.control, down: false)
        }

        func inserted() -> [String] {
            base.engine.takePushes(for: base.connection).compactMap { try? WireJSON.decode(EngineFrame.self, from: $0) }.flatMap {
                guard case let .apply(_, _, outputs) = $0.message else { return [String]() }
                return outputs.compactMap { if case let .commit(text, _, _, _) = $0 { text } else { nil } }
            }
        }
    }

    @Test func holdingTheRightControlTalksAndLettingGoPutsTheWordsIn() throws {
        let client = Client()
        let id = try client.hold()
        #expect(client.count("startVoice") == 1 && client.session.composer.voice.isListening)
        client.hear(.text("hello", id: id))
        #expect(client.session.composer.voice.text == "hello")
        client.key(.control, down: false)
        #expect(client.count("stopVoice") == 1)
        client.hear(.finished("hello world", id: id))
        #expect(client.session.composer.voice == .off && client.inserted() == ["hello world"])
    }

    @Test func aTapSaysHowAndAnotherKeyAClickOrAMoveWhileHeldDoesNotTalk() {
        let tap = Client()
        tap.key(.control, down: true)
        tap.key(.control, down: false)
        tap.wait(1)
        #expect(tap.count("startVoice") == 0 && tap.said.contains { $0.hasPrefix("notice") && $0.contains("Ctrl") }, "\(tap.said)")
        let shortcut = Client(), click = Client(), move = Client(), released = Client()
        for client in [shortcut, click, move, released] { client.key(.control, down: true) }
        shortcut.typed.withLock { $0 = true }
        click.clicked.withLock { $0 = true }
        move.pointer.withLock { $0 = CGPoint(x: 40, y: 0) }
        released.held.withLock { $0 = false }
        for client in [shortcut, click, move, released] {
            client.wait(0.6)
            #expect(client.count("startVoice") == 0)
        }
        shortcut.key(.control, down: false)
        #expect(!shortcut.said.contains { $0.hasPrefix("notice") })
    }

    @Test func aShortcutWithTheKeyHeldDropsWhatWasHeard() throws {
        let client = Client()
        _ = try client.hold()
        client.typed.withLock { $0 = true }
        client.key(.control, down: false)
        #expect(client.count("cancelVoice") == 1 && client.count("stopVoice") == 0 && client.session.composer.voice == .off)
    }

    @Test func switchedOffTheKeyDoesNothing() {
        let client = Client(voice: false)
        client.key(.control, down: true)
        client.wait(1)
        client.key(.control, down: false)
        client.tapPair()
        #expect(client.count("startVoice") == 0 && !client.said.contains { $0.hasPrefix("notice") })
    }

    @Test func thePairTalksHandsFreeUntilPressedAgain() {
        let client = Client()
        client.tapPair()
        #expect(client.count("startVoice") == 1 && client.session.composer.listensHandsFree)
        client.wait(5)
        client.tapPair()
        #expect(client.count("stopVoice") == 1 && client.count("startVoice") == 1)
    }

    @Test(arguments: [false, true])
    func withAltGrsOwnCtrlThePairIsStillThePair(_ rightControlUpFirst: Bool) {
        let client = Client()
        let right: Modifiers = [.control, .rightControl], left: Modifiers = [.control, .leftControl], alt: Modifiers = [.option, .rightOption]
        func move(_ vk: UInt16, _ scan: UInt16, _ modifiers: Modifiers, extended: Bool, down: Bool) {
            client.base.t += 20
            var key = WireKey(vk: vk, scan: scan, text: "", textIgnoringModifiers: "", modifiers: modifiers)
            key.extended = extended
            let frame = KeyFrame(sid: 1, t: client.base.t, key: key)
            client.base.send(down ? .keyDown(frame) : .keyUp(frame))
        }
        move(0xA3, 0x1D, right, extended: true, down: true)
        move(0xA2, 0x1D, right.union(left), extended: false, down: true)
        move(0xA5, 0x38, right.union(left).union(alt), extended: true, down: true)
        if rightControlUpFirst {
            move(0xA3, 0x1D, left.union(alt), extended: true, down: false)
            move(0xA2, 0x1D, alt, extended: false, down: false)
            move(0xA5, 0x38, [], extended: true, down: false)
        } else {
            move(0xA2, 0x1D, right.union(alt), extended: false, down: false)
            move(0xA5, 0x38, right, extended: true, down: false)
            move(0xA3, 0x1D, [], extended: true, down: false)
        }
        #expect(client.count("startVoice") == 1 && client.session.composer.listensHandsFree, "\(client.said)")
    }

    @Test func thirtyQuietSecondsEndHandsFreeTalkAndWordsPutItOff() throws {
        let client = Client()
        client.tapPair()
        let id = try #require(client.session.composer.voice.id)
        client.wait(20)
        client.hear(.text("one", id: id))
        client.wait(20)
        #expect(client.session.composer.voice.isListening)
        client.wait(11)
        #expect(client.count("stopVoice") == 1 && !client.session.composer.voice.isListening)
    }

    @Test func leavingTheFieldOrThePCDropsIt() throws {
        let client = Client()
        _ = try client.hold()
        client.base.send(.blur(sid: 1))
        #expect(client.count("cancelVoice") == 1 && client.session.composer.voice == .off)
        let away = Client()
        away.tapPair()
        away.session.userAway()
        away.base.engine.runUntilIdle()
        #expect(away.count("cancelVoice") == 1 && away.session.composer.voice == .off)
    }

    @Test func aFieldLeftBeforeTheHoldIsLongEnoughHearsNothing() {
        let client = Client()
        client.key(.control, down: true)
        client.base.send(.blur(sid: 1))
        client.wait(1)
        #expect(client.count("startVoice") == 0)
    }

    @Test func aKeyWhileItFinishesKeepsWhatWasHeard() throws {
        let client = Client()
        let id = try client.hold()
        client.hear(.text("hello", id: id))
        client.key(.control, down: false)
        let answer = client.base.type("x")
        #expect(client.count("cancelVoice") == 1)
        #expect(client.session.composer.voice == .off && "\(answer)".contains("hello"))
    }

    @Test func anAppInASandboxCannotListen() {
        let client = Client()
        client.host.foreground = false
        client.tapPair()
        #expect(client.count("startVoice") == 0 && client.session.composer.voice == .off)
        #expect(client.said.contains("notice " + ComposerSession.backgroundNotice))
    }

    @Test func holdingTheKeyInAnAppInTheBackgroundHearsNothing() {
        let client = Client()
        client.host.foreground = false
        client.key(.control, down: true)
        client.host.foreground = true
        client.wait(1)
        #expect(client.count("startVoice") == 0, "pressed in the background")
        client.key(.control, down: false)

        client.key(.control, down: true)
        client.host.foreground = false
        client.wait(1)
        #expect(client.count("startVoice") == 0 && client.session.composer.voice == .off, "in the background when long enough")
    }

    @Test func anInterruptedHoldDoesNotSpoilTheNextOne() throws {
        for spoil in [{ $0.typed.withLock { $0 = true } }, { $0.clicked.withLock { $0 = true } }] as [(Client) -> Void] {
            let client = Client()
            client.key(.control, down: true)
            spoil(client)
            client.wait(0.6)
            client.key(.control, down: false)
            #expect(client.count("startVoice") == 0)
            client.pointer.withLock { $0 = CGPoint(x: 300, y: 200) }
            _ = try client.hold()
            #expect(client.count("startVoice") == 1)
            client.key(.control, down: false)
            #expect(client.count("stopVoice") == 1 && client.count("cancelVoice") == 0)
        }
    }

    @Test func aHoldLeftWithItsFieldDoesNotSpoilTheNextOne() throws {
        let client = Client()
        client.key(.control, down: true)
        client.typed.withLock { $0 = true }
        client.wait(0.6)
        client.base.send(.blur(sid: 1))
        client.modifiers = []
        client.base.send(.focus(sid: 1, focus: 2, field: nil))
        _ = try client.hold()
        #expect(client.count("startVoice") == 1)
    }
}
