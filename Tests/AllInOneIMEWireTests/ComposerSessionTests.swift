import AllInOneIMECore
@testable import AllInOneIMEWire
import Foundation
import Testing

struct ComposerSessionTests {
    final class Client {
        let engine = TestEngine()
        let connection: ConnectionID
        private(set) var nextID: UInt32 = 1
        var t: UInt64 = 1000

        init() {
            connection = engine.server.connect(WirePeer.trustedClient)!
            send(.hello(Hello(client: "test", capabilities: ["allowForeground"])))
            send(.open(sid: 1, field: GoldenWriter.notepad))
            send(.focus(sid: 1, focus: 1, field: nil))
        }

        @discardableResult
        func send(_ message: ClientMessage) -> [EngineMessage] {
            let id = nextID
            nextID += 1
            return engine.send(ClientFrame(id: id, message), on: connection).map(\.message)
        }

        @discardableResult
        func press(vk: UInt16, scan: UInt16, text: String, shift: Bool = false) -> [Output] {
            t += 100
            let key = WireKey(vk: vk, scan: scan, text: text, textIgnoringModifiers: text,
                              modifiers: shift ? [.shift, .leftShift] : [])
            guard case let .result(_, _, outputs) = send(.keyDown(KeyFrame(sid: 1, t: t, key: key))).first else { return [] }
            return outputs
        }

        @discardableResult
        func type(_ text: String) -> [Output] {
            var last: [Output] = []
            for c in text {
                let key = GoldenWriter.usKey(c)!
                last = press(vk: key.vk, scan: key.scan, text: String(c), shift: key.shift)
            }
            return last
        }
    }

    @Test func whatIsTypedIsOnlyInThePanel() throws {
        let client = Client()
        #expect(client.type("@") == [.panel(shown: true)])
        #expect(client.type("i") == [])
        #expect(client.type("mprove h") == [])
        let session = try #require(client.engine.host.sessions[1])
        #expect(SessionText.panelInput(session.composer)?.text == "improve › h")
    }

    @Test func aTimeoutLeavesTheDocumentAlone() {
        let client = Client()
        client.type("@im")
        client.type("p")
        let id = client.nextID
        #expect(client.send(.endComposition(sid: 1, reason: "timeout")) == [.result(re: id, outputs: [.panel(shown: false)])])
        #expect(client.type(" x ") == [])
        client.press(vk: 0x0D, scan: 0x1C, text: "\r")
        #expect(client.type("@") == [.panel(shown: true)])
    }

    @Test func aTimeoutAtLevelTwoStopsTheRequest() throws {
        let client = Client()
        let fixture = ScriptedProvider.Fixture(steps: [.init(after: 100, versions: ["Hello."], final: true)])
        client.engine.host.provider = ScriptedProvider(fixture: fixture, clock: client.engine.clock)
        client.type("@improve helo")
        client.press(vk: 0x0D, scan: 0x1C, text: "\r")
        #expect(client.engine.host.provider?.requests.count == 1)
        let id = client.nextID
        #expect(client.send(.endComposition(sid: 1, reason: "timeout")) == [.result(re: id, outputs: [.panel(shown: false)])])
        client.engine.clock.advance(by: 1)
        client.engine.runUntilIdle()
        #expect(client.engine.takePushes(for: client.connection).isEmpty)
        #expect(client.type("x") == [])
    }

    @Test func theCaretIsForgottenWhenThePanelHides() throws {
        let client = Client()
        client.type("@")
        client.send(.caret(sid: 1, rect: [812, 440, 9, 20], hwnd: 1, exact: true))
        let session = try #require(client.engine.host.sessions[1])
        #expect(session.caret?.rect == [812, 440, 9, 20])
        #expect(client.press(vk: 0x1B, scan: 0x01, text: "\u{1B}") == [.panel(shown: false)])
        #expect(session.caret == nil)
        client.type("@")
        #expect(session.caret == nil)
        client.send(.caret(sid: 1, rect: [900, 440, 9, 20], hwnd: 1, exact: true))
        #expect(session.caret?.rect == [900, 440, 9, 20])
    }

    @Test func whatWasDoneLastIsKeptForAReportWithoutWhatWasTyped() throws {
        let client = Client(), trace = client.engine.host.reportTrace
        client.type("hi")
        client.press(vk: 0x0D, scan: 0x1C, text: "\r")
        client.type("@im")
        client.press(vk: 0x1B, scan: 0x01, text: "\u{1B}")
        let lines = trace.trace.lines(at: .infinity).map { $0.split(separator: " ", maxSplits: 1).last.map(String.init) ?? "" }
        #expect(lines.contains("letter ×2"), "\(lines)")
        for name in ["trigger typed", "draft opened", "panel shown", "Esc", "panel hidden"] { #expect(lines.contains(name), "\(name): \(lines)") }
        #expect(!lines.contains { $0.contains("im") && $0 != "trigger typed" }, "\(lines)")
    }

    @Test(arguments: [true, false])
    func nothingIsKeptOfAPrivateField(_ isPassword: Bool) {
        let client = Client(), trace = client.engine.host.reportTrace
        var field = GoldenWriter.notepad
        if isPassword { field.secure = true } else { field.scopes = [WireField.privateScope] }
        client.send(.focus(sid: 1, focus: 2, field: field))
        client.type("hunter2")
        #expect(!trace.trace.lines(at: .infinity).contains { $0.contains("letter") || $0.contains("digit") })
    }

    @Test func textReadBeforeTheFieldTurnedPrivateIsNotKept() throws {
        for secure in [false, true] {
            let client = Client()
            client.type("@i")
            client.press(vk: 0x1B, scan: 0x01, text: "\u{1B}")
            let session = try #require(client.engine.host.sessions[1])
            _ = session.askField()
            let push = try #require(client.engine.takePushes(for: client.connection).last)
            var field = GoldenWriter.notepad
            (field.scopes, field.secure) = ([secure ? 31 : WireField.privateScope], secure)
            client.send(.focus(sid: 1, focus: session.focusSerial, field: field))
            let context = WireContext(sel: [0, 6], before: "", selText: "secret")
            client.send(.applied(re: try WireJSON.decode(EngineFrame.self, from: push).id, ok: true, reason: nil, ctx: context))
            #expect(session.context == nil)
            session.context = context
            #expect((session.context == nil) == secure)
        }
    }

    @Test func refocusingKeepsTheDraftAndTheSerial() throws {
        let client = Client()
        client.type("@imp")
        var layout = GoldenWriter.notepad
        layout.layout = "00000804"
        #expect(client.send(.focus(sid: 1, focus: 1, field: layout)) == [])
        let session = try #require(client.engine.host.sessions[1])
        #expect(session.focusSerial == 1)
        #expect(session.field.layout == "00000804")
        #expect(client.type("r") == [])
        #expect(SessionText.panelInput(session.composer)?.text == "impr")
    }
}

struct SelectionCharacterBeforeCaretTests {
    final class IdleChineseEngine: PinyinEngine {
        func processKey(_ keycode: Int32, mask: Int32) -> Bool { false }
        func takeCommit() -> String? { nil }
        func snapshot() -> EngineSnapshot { EngineSnapshot(isAsciiMode: false) }
        func selectCandidate(onPage index: Int) -> Bool { false }
        func commitComposition() -> String? { nil }
        var rawInput: String { "" }
        func clearComposition() {}
        func setAsciiMode(_ on: Bool) {}
    }

    func press(_ trigger: String, in context: WireContext) -> Composer {
        let composer = Composer(engine: IdleChineseEngine())
        composer.setInputMode(.chinese)
        composer.commandTrigger = trigger
        let session = ComposerSession(sid: 1, field: GoldenWriter.notepad, peer: WirePeer.trustedClient, composer: composer,
                                      host: TestHost(), allowsForeground: true, enqueue: { _ in })
        let key = WireKey(vk: 0x31, scan: 0x02, text: trigger, textIgnoringModifiers: trigger, modifiers: [.shift, .leftShift])
        withExtendedLifetime(session) {
            _ = session.keyDown(KeyFrame(sid: 1, t: 1100, key: key, ctx: context))
        }
        return composer
    }

    @Test(arguments: ["!", "$", "^"])
    func aMagicKeyAfterChineseOpensTheCommandOnTheSelection(_ trigger: String) {
        let selected = press(trigger, in: WireContext(sel: [2, 8], before: "你好", selText: "secret"))
        #expect(selected.draft == trigger && selected.selection?.text == "secret" && !selected.paletteMatches.isEmpty,
                "\(trigger): \(selected.draft)")
        let typed = press(trigger, in: WireContext(sel: [2, 2], before: "你好"))
        #expect(typed.draft.isEmpty && typed.selection == nil, "\(trigger): \(typed.draft)")
    }

    @Test(arguments: [31, 63, 64, 65, 66, WireField.privateScope, 0])
    func aPasswordScopeAloneMakesAFieldSecure(_ scope: Int) throws {
        let field = try WireJSON.decode(WireField.self, from: Data("{\"app\":\"win:a.exe\",\"scopes\":[0,\(scope)]}".utf8))
        #expect(field.secure == WireField.passwordScopes.contains(scope))
    }
}
