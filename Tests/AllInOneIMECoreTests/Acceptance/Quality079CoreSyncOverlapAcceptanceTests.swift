import AllInOneIMETestSupport
import Foundation
import Testing
@testable import AllInOneIMECore

@Suite(.serialized)
struct Quality079CoreSyncOverlapAcceptanceTests {
    static func settingsText(_ p: SyncedPair) -> String {
        (try? String(contentsOf: p.drive.appendingPathComponent("AllInOneIME/settings.json"), encoding: .utf8)) ?? "<none>"
    }

    static func prompt(_ name: String, _ mac: ProbeMac) -> String? {
        mac.config.customCommands.first { $0.name == name }?.prompt
    }

    @Test func twoUploadsOfDifferentAdditionsThatBothReadBeforeEitherWroteAreBothKept() throws {
        let p = SyncedPair(.commands, "q079-overlap-uploads")
        try #require(p.ready, "setup: \(p.report)")
        let fm = FileManager.default
        let folder = p.drive.appendingPathComponent("AllInOneIME")
        let copy = p.world.root.appendingPathComponent("folder-before")
        try fm.copyItem(at: folder, to: copy)
        p.a.edit(at: pt(10)) { $0.customCommands.append(probeCommand("delta")) }
        p.b.edit(at: pt(10.5)) { $0.customCommands.append(probeCommand("epsilon")) }
        let aRun = p.a.sync(at: pt(11))
        try #require(aRun.uploaded.contains(ICloudSync.commandsKey), "setup: A's run put its list up (\(aRun.uploaded))")
        try fm.removeItem(at: folder)
        try fm.copyItem(at: copy, to: folder)
        let bRun = p.b.sync(at: pt(11.5))
        try #require(bRun.uploaded.contains(ICloudSync.commandsKey), "setup: B's run put its list up (\(bRun.uploaded))")
        try #require(Self.settingsText(p).contains("epsilon") && !Self.settingsText(p).contains("delta"),
                     "setup: the later write replaced A's, as in the race")
        p.a.sync(at: pt(12)); p.b.sync(at: pt(13)); p.a.sync(at: pt(14)); p.b.sync(at: pt(15))
        expectProbe(p.both("delta"), "A's delta on both Macs after more runs (\(p.report))")
        expectProbe(p.both("epsilon"), "B's epsilon on both Macs after more runs (\(p.report))")
        expectProbe(Self.settingsText(p).contains("delta") && Self.settingsText(p).contains("epsilon"),
                    "settings.json holds both commands (delta: \(Self.settingsText(p).contains("delta")), epsilon: \(Self.settingsText(p).contains("epsilon")))")
        expectProbe(list(p.a) == list(p.b), "the same commands on both Macs (\(p.report))")
    }

    private func list(_ mac: ProbeMac) -> [String] { mac.commands }

    @Test func aDroppedMergesRetryKeepsTheNewerEditOfTheOtherMac() throws {
        let p = SyncedPair(.commands, "q079-dropped-merge")
        try #require(p.ready, "setup: \(p.report)")
        p.b.edit(at: pt(9)) { $0.customCommands.append(probeCommand("epsilon")) }
        p.b.sync(at: pt(9))
        p.a.edit(at: pt(10), SyncListMergeItemAcceptanceTests.edit("alpha", "edited on A at 10"))
        p.b.edit(at: pt(10.5), SyncListMergeItemAcceptanceTests.edit("alpha", "edited on B at 10.5"))
        var bsRun: ICloudSyncEngine.Report?
        let went = p.a.sync(at: pt(11)) { bsRun = p.b.sync(at: pt(11)) }
        try #require(went, "setup: A's run merged epsilon in and wrote config.json, B's run went in the window")
        try #require(bsRun?.uploaded.contains(ICloudSync.commandsKey) == true, "setup: B's run put its edit up (\(bsRun?.uploaded ?? []))")
        try #require(p.has("epsilon", on: p.a), "setup: A's run merged epsilon in (\(p.report))")
        p.settle(from: 12)
        let a = Self.prompt("alpha", p.a) ?? "-", b = Self.prompt("alpha", p.b) ?? "-"
        expectProbe(a == "edited on B at 10.5" && b == "edited on B at 10.5", "B's edit at 10.5, the newer, on both Macs (A: \(a), B: \(b))")
        expectProbe(p.both("epsilon"), "the unrelated epsilon kept on both Macs (\(p.report))")
        expectProbe(["alpha", "beta", "gamma"].allSatisfy(p.both), "nothing else lost (\(p.report))")
    }
}
