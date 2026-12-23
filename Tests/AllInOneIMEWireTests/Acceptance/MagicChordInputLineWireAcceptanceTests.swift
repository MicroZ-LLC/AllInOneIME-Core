@testable import AllInOneIMECore
@testable import AllInOneIMEWire
import Foundation
import Testing

struct MagicChordInputLineWireAcceptanceTests {
    static let chord = KeyShortcut(usage: 0x2C, modifiers: .option, name: "Alt+Space")

    static func opened() throws -> (client: ComposerSessionTests.Client, session: ComposerSession, outputs: [Output]) {
        let client = ComposerSessionTests.Client()
        client.type("@")
        client.press(vk: 0x1B, scan: 0x01, text: "\u{1B}")
        let session = try #require(client.engine.host.sessions[1])
        #expect(SessionText.panelInput(session.composer) == nil, "the premise: nothing is open")
        (session.composer.magicChord, session.composer.commandTriggerOn) = (chord, false)
        return (client, session, press(client))
    }

    static func press(_ client: ComposerSessionTests.Client) -> [Output] {
        client.t += 100
        let key = WireKey(vk: 0x20, scan: 0x39, text: " ", textIgnoringModifiers: " ", modifiers: [.option, .leftOption])
        guard case let .result(_, handled, outputs) = client.send(.keyDown(KeyFrame(sid: 1, t: client.t, key: key))).first else { return [] }
        #expect(handled == true, "the combination is the input method's")
        return outputs
    }

    @Test func theLineIsEmptyWithItsCaretAndTheSessionComposes() throws {
        let (_, session, outputs) = try Self.opened()
        #expect(outputs == [.panel(shown: true)], "\(outputs)")
        #expect(SessionText.panelInput(session.composer) == PanelModel.Input(text: "", caret: 0),
                "\(String(describing: SessionText.panelInput(session.composer)))")
        #expect(session.composer.isComposing && session.composer.draft == "@")
        #expect(session.map([.hidePanel], from: .key).isEmpty, "a line with the caret alone keeps the panel")
    }

    @Test func theNextKeysGoToTheSession() throws {
        let (client, session, _) = try Self.opened()
        #expect(client.type("i") == [], "nothing is put into the field")
        #expect(SessionText.panelInput(session.composer) == PanelModel.Input(text: "i", caret: 1))
        #expect(client.type("mprove h") == [])
        #expect(SessionText.panelInput(session.composer)?.text == "improve › h")
    }

    @Test func escapeHidesThePanelAndTheNextKeyIsTheApps() throws {
        let (client, session, _) = try Self.opened()
        #expect(client.press(vk: 0x1B, scan: 0x01, text: "\u{1B}") == [.panel(shown: false)])
        #expect(SessionText.panelInput(session.composer) == nil && !session.composer.isComposing)
        #expect(client.type("x") == [])
        #expect(!session.composer.isComposing)
    }
}
