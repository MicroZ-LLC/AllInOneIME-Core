import AllInOneIMECore
@testable import AllInOneIMEWire
import Foundation
import Testing

struct InputModeWireTests {
    private final class Client {
        let engine = TestEngine()
        let connection: ConnectionID
        private var nextID: UInt32 = 1
        private var told: [String] = []

        init(_ capabilities: [String], field: WireField = GoldenWriter.notepad) {
            connection = engine.server.connect(WirePeer.trustedClient)!
            send(.hello(Hello(client: "test", capabilities: capabilities)))
            send(.open(sid: 1, field: field))
            send(.focus(sid: 1, focus: 1, field: nil))
            send(.caret(sid: 1, rect: [0, 0, 1, 20], hwnd: nil, exact: true))
        }

        func send(_ message: ClientMessage) {
            defer { nextID += 1 }
            for frame in engine.send(ClientFrame(id: nextID, message), on: connection) {
                switch frame.message {
                case let .result(_, _, outputs), let .apply(_, _, outputs):
                    told += outputs.compactMap { if case let .inputMode(input) = $0 { input } else { nil } }
                default: break
                }
            }
        }

        func modes() -> [String] {
            defer { told = [] }
            return told
        }

        func use(_ language: Language) {
            engine.host.sessions[1]?.feed {
                $0.inputLanguages = [.english, .french]
                $0.setInputMode(language)
                return []
            }
            engine.runUntilIdle()
            send(.keyUp(KeyFrame(sid: 1, t: 1000, key: WireKey(vk: 0x10, scan: 0x2A))))
        }
    }

    @Test func theInputIsToldAsAFieldTakesTheFocusAndAsItChanges() {
        let client = Client([Hello.inputMode])
        #expect(client.modes() == ["en"])
        client.use(.french)
        #expect(client.modes() == ["fr"])
        client.use(.french)
        #expect(client.modes().isEmpty)
        client.use(.english)
        #expect(client.modes() == ["en"])
    }

    @Test func aClientThatDoesNotAskForItIsNotTold() {
        let client = Client([Hello.allowForeground])
        client.use(.french)
        #expect(client.modes().isEmpty)
    }

    @Test func aPasswordFieldSaysNothing() {
        var field = GoldenWriter.notepad
        field.secure = true
        #expect(Client([Hello.inputMode], field: field).modes().isEmpty)
    }

    @Test func itsWireForm() throws {
        let data = Data(#"{"op":"inputMode","input":"zh"}"#.utf8)
        #expect(try JSONDecoder().decode(Output.self, from: data) == .inputMode("zh"))
    }
}
