import AllInOneIMETestSupport
import Foundation
import Testing
@testable import AllInOneIMECore

struct OverlapRace {
    let p: SyncedPair
    private let folder: URL
    private let copyB: URL

    init(_ name: String, bRunAt: Double = 11.5, bEditAt: Double = 10.5) throws {
        p = SyncedPair(.commands, name)
        try #require(p.ready, "setup: \(p.report)")
        let fm = FileManager.default
        folder = p.drive.appendingPathComponent("AllInOneIME")
        let copy0 = p.world.root.appendingPathComponent("folder-0"), copyA = p.world.root.appendingPathComponent("folder-A")
        copyB = p.world.root.appendingPathComponent("folder-B")
        try fm.copyItem(at: folder, to: copy0)
        p.a.edit(at: pt(10)) { $0.customCommands.append(probeCommand("delta")) }
        p.b.edit(at: pt(bEditAt)) { $0.customCommands.append(probeCommand("epsilon")) }
        let aRun = p.a.sync(at: pt(11))
        try #require(aRun.uploaded.contains(ICloudSync.commandsKey), "setup: A's run put its list up (\(aRun.uploaded))")
        try fm.copyItem(at: folder, to: copyA)
        try Self.put(copy0, at: folder)
        let bRun = p.b.sync(at: pt(bRunAt))
        try #require(bRun.uploaded.contains(ICloudSync.commandsKey), "setup: B's run put its list up (\(bRun.uploaded))")
        let text = Quality079CoreSyncOverlapAcceptanceTests.settingsText(p)
        try #require(text.contains("epsilon") && !text.contains("delta"), "setup: B's write replaced A's, as in the race")
        try fm.copyItem(at: folder, to: copyB)
        try Self.put(copyA, at: folder)
    }

    private static func put(_ copy: URL, at folder: URL) throws {
        try FileManager.default.removeItem(at: folder)
        try FileManager.default.copyItem(at: copy, to: folder)
    }

    @discardableResult
    func inTheWindow(at minute: Double, edit: ((inout Config) -> Void)? = nil) -> ICloudSyncEngine.Report {
        if let edit { p.a.edit(at: pt(minute - 0.1), edit) }
        return p.a.sync(at: pt(minute))
    }

    func finish(_ names: [String]) throws {
        try Self.put(copyB, at: folder)
        p.a.sync(at: pt(20)); p.b.sync(at: pt(21)); p.a.sync(at: pt(22)); p.b.sync(at: pt(23))
        let text = Quality079CoreSyncOverlapAcceptanceTests.settingsText(p)
        for name in names {
            expectProbe(p.both(name), "\(name) on both Macs after A, B, A, B (\(p.report))")
            expectProbe(text.contains(name), "\(name) in settings.json (\(name): \(text.contains(name)))")
        }
        expectProbe(p.a.commands == p.b.commands, "the same commands on both Macs (\(p.report))")
        expectProbe(["alpha", "beta", "gamma"].allSatisfy(p.both), "nothing else lost (\(p.report))")
        let (a, b) = (p.a.sync(at: pt(24)), p.b.sync(at: pt(25)))
        expectProbe(a.uploaded.isEmpty && b.uploaded.isEmpty, "terminated: one more A and B run upload nothing (A: \(a.uploaded), B: \(b.uploaded))")
    }
}

@Suite(.serialized)
struct Quality079CoreSync2OverlapAcceptanceTests {

    @Test func anARunWhileIcloudStillShowsItsOwnUploadKeepsTheOverwriteCheck() throws {
        let race = try OverlapRace("q079-sync2-window")
        race.inTheWindow(at: 12)
        try race.finish(["delta", "epsilon"])
    }

    @Test func aSecondUploadOnTopOfTheUnconfirmedFirstKeepsBothWhenBWroteLater() throws {
        let race = try OverlapRace("q079-sync2-zeta-newer", bRunAt: 11.5)
        let run = race.inTheWindow(at: 11.2) { $0.customCommands.append(probeCommand("zeta")) }
        try #require(run.uploaded.contains(ICloudSync.commandsKey), "setup: A's run put zeta up (\(run.uploaded))")
        try race.finish(["delta", "epsilon", "zeta"])
    }

    @Test func aSecondUploadOnTopOfTheUnconfirmedFirstKeepsBothWhenBWroteEarlier() throws {
        let race = try OverlapRace("q079-sync2-zeta-older", bRunAt: 11.5)
        let run = race.inTheWindow(at: 12) { $0.customCommands.append(probeCommand("zeta")) }
        try #require(run.uploaded.contains(ICloudSync.commandsKey), "setup: A's run put zeta up (\(run.uploaded))")
        try race.finish(["delta", "epsilon", "zeta"])
    }

    @Test func aSecondUploadOnTopKeepsBothWhenBsEditIsOlderThanAsFirstUpload() throws {
        let race = try OverlapRace("q079-sync2-zeta-guard", bRunAt: 11.5, bEditAt: 9.5)
        let run = race.inTheWindow(at: 11.2) { $0.customCommands.append(probeCommand("zeta")) }
        try #require(run.uploaded.contains(ICloudSync.commandsKey), "setup: A's run put zeta up (\(run.uploaded))")
        try race.finish(["delta", "epsilon", "zeta"])
    }
}
