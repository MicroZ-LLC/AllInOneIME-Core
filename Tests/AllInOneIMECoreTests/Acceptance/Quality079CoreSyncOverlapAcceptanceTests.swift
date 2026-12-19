import AllInOneIMETestSupport
import Foundation
import Testing
@testable import AllInOneIMECore

// Acceptance tests, the 0.7.9 core-sync fix round (reproductions), from the independent review of
// MicroZ-LLC/AllInOneIME-Core#11 at 02fc213, findings "Two uploads can still overwrite each other after the final read"
// and "Retrying a dropped merge can make an older command edit win". Written by an independent test author; the
// implementer may not edit them.
//
// The rig is round 1's (`SyncedPair`, `SyncedListKey`) and round 5's (`ProbeMac.sync(at:meanwhile:)`). Nothing here
// touches iCloud, the user's config or the network.

@Suite(.serialized)
struct Quality079CoreSyncOverlapAcceptanceTests {
    static func settingsText(_ p: SyncedPair) -> String {
        (try? String(contentsOf: p.drive.appendingPathComponent("AllInOneIME/settings.json"), encoding: .utf8)) ?? "<none>"
    }

    static func prompt(_ name: String, _ mac: ProbeMac) -> String? {
        mac.config.customCommands.first { $0.name == name }?.prompt
    }

    // MARK: - 1. Two uploads that both read settings.json before either wrote it

    /// A adds the command delta and B epsilon to the same list, each only syncing after. The overlap the review
    /// describes (both runs finish their final read of settings.json, `settingsNow`, before either writes) is emulated
    /// with no new seam: the iCloud folder is copied first; A's run goes whole (it reads the folder, reads it again at
    /// its end, writes delta); the copy is put back, which is the folder as B's run reads it, both at its start and at its
    /// final read, if B read before A's write landed; B's whole run then goes and its write, the last, replaces A's
    /// (`settingsNow` finds the file as B read it, so it drops nothing). That is the state after the race: settings.json
    /// holds B's list without delta, A's record says its own upload (delta) is synced, B's says its own. Then the Macs
    /// run normally (A, B, A, B). Expected: both commands on both Macs and in settings.json. Today neither Mac has a local
    /// change against its record, the planner takes B's (the newer) whole list, and delta is gone from iCloud and from B,
    /// and from A too.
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
        try fm.copyItem(at: copy, to: folder)  // the folder as B's run read it, before A's write landed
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

    // MARK: - 2. A dropped merge, retried

    /// A sets the prompt of alpha at 10 (config.json saved then). B adds epsilon at 9 and syncs, so that A's run at 11
    /// merges it into A's list (it writes config.json: the window, `writeConfig`). In that window B uploads its own edit
    /// of alpha made at 10.5. A's final read finds settings.json changed: A's upload is dropped (`settingsNow`), and
    /// config.json, dated with the run's own write, is dated with the dropped merge's stamp, 11 (`dateDropped`), the
    /// time of the run's merge, not of A's edit. A's next run rebuilds A's edit of alpha with that time, and A's older
    /// edit wins over B's newer one. Expected: B's 10.5 edit on both Macs, epsilon (the unrelated change) kept.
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
