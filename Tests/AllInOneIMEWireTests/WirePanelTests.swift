import AllInOneIMECore
@testable import AllInOneIMEWire
import Foundation
import Testing

struct WirePanelTests {
    final class Panel: WirePanel {
        let asked = Locked<[PanelAction]>(initialState: [])
        func document() -> AIConfig.JSONValue { .object(["asked": .number(Double(asked.withLock { $0.count }))]) }
        func perform(_ action: PanelAction) async -> PanelReply {
            asked.withLock { $0.append(action) }
            return action.name == "fail" ? PanelReply(message: "It didn't work") : PanelReply(document: .string(action.name))
        }
    }

    private func connected(capabilities: [String] = [Hello.settings], panel: Panel?) throws -> (TestEngine, ConnectionID) {
        let engine = TestEngine()
        #expect(engine.server.useTestSettings(config: "{}"))
        engine.server.panel = panel
        let id = try #require(engine.server.connect(WirePeer.trustedClient))
        _ = engine.send(ClientFrame(id: 1, .hello(Hello(client: "settings/test", capabilities: capabilities))), on: id)
        return (engine, id)
    }

    @Test func theFramesReadAsTheSpecWritesThem() throws {
        func read(_ text: String) throws -> ClientMessage { try WireJSON.decode(ClientFrame.self, from: Data(text.utf8)).message }
        #expect(try read(#"{"v":1,"id":2,"type":"panelGet"}"#) == .panelGet)
        #expect(try read(#"{"v":1,"id":3,"type":"panelAction","action":"open","item":"a","value":true}"#)
                == .panelAction(PanelAction("open", item: "a", value: .bool(true))))
        #expect(throws: DecodingError.self) { try read(#"{"v":1,"id":3,"type":"panelAction"}"#) }
        for message in [ClientMessage.panelGet, .panelAction(PanelAction("open", item: "a"))] {
            let frame = ClientFrame(id: 4, message)
            #expect(try WireJSON.decode(ClientFrame.self, from: WireJSON.encode(frame)) == frame)
            #expect(message.isRequest)
        }
        for message in [EngineMessage.panel(re: 2, PanelAnswer(document: .object([:]), message: "No")), .panelChanged] {
            let frame = EngineFrame(id: 4, message)
            #expect(try WireJSON.decode(EngineFrame.self, from: WireJSON.encode(frame)) == frame)
        }
    }

    @Test func thePanelIsGivenAndDoesWhatItIsAsked() async throws {
        let panel = Panel()
        let (engine, id) = try connected(panel: panel)
        #expect(engine.send(ClientFrame(id: 2, .panelGet), on: id).map(\.message)
                == [.panel(re: 2, PanelAnswer(document: .object(["asked": .number(0)])))])
        #expect(engine.send(ClientFrame(id: 3, .panelAction(PanelAction("fail"))), on: id).isEmpty)
        let answer = EngineMessage.panel(re: 3, PanelAnswer(document: .object(["asked": .number(1)]), message: "It didn't work"))
        var told: [EngineMessage] = []
        for _ in 0..<500 where !told.contains(answer) {
            try await Task.sleep(nanoseconds: 10_000_000)
            engine.runUntilIdle()
            told += try engine.takePushes(for: id).map { try WireJSON.decode(EngineFrame.self, from: $0).message }
        }
        #expect(told.contains(answer))
        #expect(panel.asked.withLock { $0 } == [PanelAction("fail")])
        let page = await panel.perform(PanelAction("week"))
        #expect(page == PanelReply(document: .string("week")))
    }

    @Test func onlyASettingsClientHasIt() throws {
        let (text, other) = try connected(capabilities: [], panel: Panel())
        #expect(text.send(ClientFrame(id: 2, .panelGet), on: other).map(\.message)
                == [.error(re: 2, code: .unknownType, message: "no panel for this client")])
        let (none, id) = try connected(panel: nil)
        #expect(none.send(ClientFrame(id: 2, .panelGet), on: id).map(\.message)
                == [.error(re: 2, code: .notAllowed, message: "no panel for this client")])
    }
}
