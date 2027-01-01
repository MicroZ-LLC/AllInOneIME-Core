import AllInOneIMECore
import Foundation
import Testing

@testable import AllInOneIMEWire

private final class CountingHost: WireHost, @unchecked Sendable {
    var used: [String] = []
    var letters: [String] = []

    func perform(_ effect: Composer.Effect, in session: ComposerSession) {}
    func panel(shown: Bool, in session: ComposerSession) {}
    func commandUsed(_ name: String, among effects: [Composer.Effect], in session: ComposerSession) {
        used.append(name + (effects.contains(.openSettings) ? "+settings" : ""))
    }
    func typed(_ text: String, in session: ComposerSession) { letters.append(text) }
}

struct CountedTests {
    private func session(_ host: CountingHost, scope: Int = 0) -> ComposerSession {
        let composer = Composer(engine: LatinEngine())
        composer.setInputMode(.english)
        let session = ComposerSession(
            sid: 1, field: WireField(app: "win:notepad.exe", process: "notepad.exe", scopes: [scope], layout: "00000409"),
            peer: WirePeer(pid: 7, integrity: .medium), composer: composer, host: host, allowsForeground: false,
            enqueue: { $0() })
        _ = session.focus(serial: 1, field: nil)
        return session
    }

    @Test func aLetterTheAppTypesIsTold() {
        let host = CountingHost()
        let key = WireKey(vk: 0x41, scan: 0x1E, text: "a", textIgnoringModifiers: "a")
        _ = session(host).keyDown(KeyFrame(sid: 1, t: 1, key: key, ctx: WireContext(sel: [0, 0])))
        #expect(host.letters == ["a"])
    }

    @Test func aLetterInAPrivateFieldIsNotTold() {
        let host = CountingHost()
        let key = WireKey(vk: 0x41, scan: 0x1E, text: "a", textIgnoringModifiers: "a")
        _ = session(host, scope: WireField.privateScope).keyDown(KeyFrame(sid: 1, t: 1, key: key, ctx: WireContext(sel: [0, 0])))
        #expect(host.letters.isEmpty)
    }

    @Test func aCommandRunIsToldWithWhatItStarted() {
        let host = CountingHost()
        session(host).run(from: .async) { _ in [.openSettings, .commandUsed("settings")] }
        #expect(host.used == ["settings+settings"])
    }

    @Test func runsWaitForTheirAnswer() {
        var runs = WeekStatsRuns()
        let run = WeekStatsRuns.Run(id: "ask", source: .builtIn, app: nil, ai: true, era: 0)
        #expect(runs.start(run, among: [.openSettings]) == run)
        #expect(runs.start(run, among: [.startRun(.question, input: "", id: 3)]) == nil)
        #expect(runs.start(run, among: [.startRun(.question, input: "", id: 4)]) == nil)
        runs.failed(3)
        #expect(runs.answered(3).isEmpty)
        #expect(runs.answered(4) == [run])
        #expect(runs.answered(4).isEmpty)
        #expect(WeekStatsRuns.characters(in: "a 你\n") == 2)
    }
}
