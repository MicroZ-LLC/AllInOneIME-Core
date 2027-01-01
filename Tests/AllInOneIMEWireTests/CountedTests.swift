import AllInOneIMECore
import Foundation
import Testing

@testable import AllInOneIMEWire

private final class CountingHost: WireHost, @unchecked Sendable {
    let stats = WeekStats()

    func services(for session: ComposerSession) -> SessionServices {
        var services = SessionServices()
        services.levelOne = { .engine(LatinEngine()) }
        services.weekStats = stats
        return services
    }

    func perform(_ output: SessionOutput, in session: ComposerSession) {}
    func panel(shown: Bool, in session: ComposerSession) {}
}

struct CountedTests {
    private func session(_ host: CountingHost, scopes: [Int] = [0]) -> ComposerSession {
        let session = ComposerSession(
            sid: 1, field: WireField(app: "win:notepad.exe", process: "notepad.exe", scopes: scopes, layout: "00000409"),
            peer: WirePeer(pid: 7, integrity: .medium), composer: Composer(), keepsComposer: false, host: host, allowsForeground: false,
            enqueue: { $0() })
        _ = session.focus(serial: 1, field: nil)
        return session
    }

    @Test func aLetterTheAppTypesIsCounted() {
        let host = CountingHost()
        let key = WireKey(vk: 0x41, scan: 0x1E, text: "a", textIgnoringModifiers: "a")
        _ = session(host).keyDown(KeyFrame(sid: 1, t: 1, key: key, ctx: WireContext(sel: [0, 0])))
        #expect(host.stats.snapshot(for: .current).charactersTyped == 1)
    }

    @Test func aLetterInAPrivateFieldIsNotCounted() {
        let host = CountingHost()
        let key = WireKey(vk: 0x41, scan: 0x1E, text: "a", textIgnoringModifiers: "a")
        _ = session(host, scopes: [WireField.privateScope]).keyDown(KeyFrame(sid: 1, t: 1, key: key, ctx: WireContext(sel: [0, 0])))
        #expect(host.stats.snapshot(for: .current).charactersTyped == 0)
    }

    @Test func aCommandRunIsCounted() {
        let host = CountingHost()
        session(host).run(from: .async) { _ in [.openSettings, .commandUsed("settings")] }
        #expect(host.stats.snapshot(for: .current).topCommands.map(\.id) == ["settings"])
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
