import AllInOneIMECore
@testable import AllInOneIMEWire
import Foundation
import Testing

private final class KeptHost: WireHost, @unchecked Sendable {
    let keptResults = KeptResultStore(schedule: { _, _ in })
    var requests = 0
    var late: [() -> Void]?

    func services(for session: ComposerSession) -> SessionServices {
        var services = SessionServices()
        services.keptResults = keptResults
        return services
    }

    func takes(_ effect: Composer.Effect, in session: ComposerSession) -> Bool {
        switch effect {
        case let .startConversion(_, id), let .startCommand(_, _, id):
            requests += 1
            let answer = { session.feed { $0.receive(ConversionResult(versions: [CandidateLine("Better.")]), isFinal: true, id: id) } }
            if late == nil { answer() } else { late?.append(answer) }
            return true
        default: return false
        }
    }

    func perform(_ output: SessionOutput, in session: ComposerSession) {}
    func panel(shown: Bool, in session: ComposerSession) {}
    func passwordFieldFocused() { keptResults.clear() }
}

struct KeptResultWireTests {
    private func session(_ host: KeptHost, app: String, sid: UInt32 = 1) -> ComposerSession {
        let composer = Composer(engine: LatinEngine())
        composer.setInputMode(.english)
        let process = String(app.dropFirst(4))
        let session = ComposerSession(
            sid: sid, field: WireField(app: app, process: process, scopes: [0], layout: "00000409"),
            peer: WirePeer(pid: 7, integrity: .medium), composer: composer, host: host, allowsForeground: false, enqueue: { $0() })
        _ = session.focus(serial: 1, field: nil)
        return session
    }

    private func type(_ text: String, _ session: ComposerSession) {
        for character in text {
            let key = GoldenWriter.usKey(character)!
            _ = session.keyDown(KeyFrame(sid: session.sid, t: 1, key: WireKey(
                vk: key.vk, scan: key.scan, text: String(character), textIgnoringModifiers: String(character),
                modifiers: key.shift ? [.shift, .leftShift] : []), ctx: WireContext(sel: [0, 0])))
        }
    }

    private func press(_ vk: UInt16, _ scan: UInt16, _ text: String, _ session: ComposerSession) {
        _ = session.keyDown(KeyFrame(sid: session.sid, t: 1, key: WireKey(vk: vk, scan: scan, text: text, textIgnoringModifiers: text),
                                     ctx: WireContext(sel: [0, 0])))
    }

    private func improve(_ session: ComposerSession) {
        type("@improve good text", session)
        press(0x0D, 0x1C, "\r", session)
        #expect(session.composer.isLevelTwo)
        press(0x1B, 0x01, "\u{1B}", session)
        press(0x1B, 0x01, "\u{1B}", session)
        press(0x1B, 0x01, "\u{1B}", session)
        #expect(!session.composer.isComposing)
    }

    private func offersLast(_ session: ComposerSession) -> Int? {
        type("@", session)
        return session.composer.oneAtRows.firstIndex { if case .lastResult = $0 { true } else { false } }
    }

    @Test func theLastResultIsOfferedInItsFieldAndOpensAsItWas() throws {
        let host = KeptHost(), notepad = session(host, app: "win:notepad.exe")
        improve(notepad)
        let row = try #require(offersLast(notepad))
        notepad.choose(row: row)
        #expect(notepad.composer.isLevelTwo && notepad.composer.showsReopenedResult)
        #expect(host.requests == 1)
    }

    @Test func notInAnotherFieldNorWhereChatsCantBeToldApart() {
        let host = KeptHost(), notepad = session(host, app: "win:notepad.exe")
        improve(notepad)
        #expect(offersLast(session(host, app: "win:notepad.exe", sid: 2)) == nil)
        for app in ["win:chrome.exe", "win:weixin.exe"] {
            let other = session(KeptHost(), app: app)
            improve(other)
            #expect(offersLast(other) == nil, "\(app)")
        }
    }

    @Test func anAnswerThatComesOnceTheFieldIsPrivateIsNotKept() {
        let host = KeptHost(), notepad = session(host, app: "win:notepad.exe")
        host.late = []
        type("@improve good text", notepad)
        press(0x0D, 0x1C, "\r", notepad)
        #expect(host.late?.count == 1)
        _ = notepad.focus(serial: 1, field: WireField(
            app: "win:notepad.exe", process: "notepad.exe", scopes: [WireField.privateScope], layout: "00000409"))
        host.late?.forEach { $0() }
        #expect(host.keptResults.isEmpty)
        for _ in 0..<3 { press(0x1B, 0x01, "\u{1B}", notepad) }
        #expect(host.keptResults.isEmpty)
    }

    @Test func aPasswordFieldDropsIt() {
        let host = KeptHost(), notepad = session(host, app: "win:notepad.exe")
        improve(notepad)
        #expect(host.keptResults.isEmpty == false)
        let server = WireServer(environment: WireEnvironment(host: host, makeQueue: { _ in ManualQueue() },
                                                             makeComposer: { _, _ in Composer(engine: LatinEngine()) }))
        let id = server.connect(WirePeer(pid: 7, integrity: .medium))!
        for (index, message) in [ClientMessage.hello(Hello(client: "tip/test")), .secureField].enumerated() {
            let answers = (try? WireJSON.encode(ClientFrame(id: UInt32(index + 1), message))).map { server.receive($0, on: id) }
            #expect(answers?.count == (index == 0 ? 1 : 0))
        }
        #expect(host.keptResults.isEmpty == true)
    }
}
