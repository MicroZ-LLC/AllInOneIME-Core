import AllInOneIMECore
@testable import AllInOneIMEWire
import Foundation
import Testing

private final class FollowingHost: WireHost, @unchecked Sendable {
    let keptResults: KeptResultStore? = nil
    var (owns, lines) = (true, true)
    var follows = 0
    var moves: [Int] = []
    var pasted: [String] = []

    func perform(_ effect: Composer.Effect, in session: ComposerSession) {
        if case let .moveCaret(back) = effect { moves.append(back) }
    }
    func panel(shown: Bool, in session: ComposerSession) {}
    func ownsForeground(_ peer: WirePeer) -> Bool { owns }
    func followed(in session: ComposerSession) { follows += 1 }
    func pastesLines(in session: ComposerSession) -> Bool { lines }
    func pasteLines(_ text: String, in session: ComposerSession) { pasted.append(text) }
}

struct FollowedTests {
    private func session(
        _ host: FollowingHost, integrity: WirePeer.Integrity = .medium, container: Bool = false, process: String = "notepad.exe"
    ) -> ComposerSession {
        let composer = Composer(engine: LatinEngine())
        composer.setInputMode(.english)
        let session = ComposerSession(
            sid: 1, field: WireField(app: "win:" + process, process: process, scopes: [0], layout: "00000409"),
            peer: WirePeer(pid: 7, integrity: integrity, appContainer: container), composer: composer, host: host, allowsForeground: false,
            enqueue: { $0() })
        _ = session.focus(serial: 1, field: nil)
        return session
    }

    private func type(_ session: ComposerSession) {
        let key = WireKey(vk: 0x41, scan: 0x1E, text: "a", textIgnoringModifiers: "a")
        _ = session.keyDown(KeyFrame(sid: 1, t: 1, key: key, ctx: WireContext(sel: [0, 0])))
    }

    @Test func whatIsTypedIsFollowedOnlyForATrustedAppInFront() {
        let host = FollowingHost()
        type(session(host))
        #expect(host.follows == 1)
        type(session(host, container: true))
        type(session(host, integrity: .low))
        host.owns = false
        type(session(host))
        #expect(host.follows == 1)
    }

    @Test(arguments: [("Hi , bye", 5, 5), ("a👩‍👩‍👧e\u{301}", 10, 2), ("a\r\nb", 3, 2)])
    func theCaretGoesBackByCharacters(_ text: String, _ back: Int, _ steps: Int) {
        let host = FollowingHost()
        session(host).run(from: .async) { _ in [.commit(text), .moveCaret(back: back)] }
        #expect(host.moves == [steps])
    }

    @Test func theCaretStaysAfterLinesPastedInATerminal() {
        let host = FollowingHost()
        let session = session(host, process: "windowsterminal.exe")
        session.run(from: .async) { _ in [.commit("one\ntwo"), .moveCaret(back: 3)] }
        #expect(host.pasted == ["one\ntwo"] && host.moves.isEmpty)
        session.run(from: .async) { _ in [.commit("one two"), .moveCaret(back: 3)] }
        #expect(host.moves == [3])
    }

    @Test(arguments: [(true, "say \"\"\n", 2, 1), (false, "say \"\"\n", 2, 1), (false, "one\ntwo", 3, 3), (false, "a\nb", 2, 2)])
    func theCaretGoesBackInTheOneLineThatWentIn(_ lines: Bool, _ text: String, _ back: Int, _ steps: Int) {
        let host = FollowingHost()
        host.lines = lines
        session(host, process: "windowsterminal.exe").run(from: .async) { _ in [.commit(text), .moveCaret(back: back)] }
        #expect(host.pasted.isEmpty && host.moves == [steps])
    }
}
