import AllInOneIMETestSupport
import Foundation
import Testing
@testable import AllInOneIMECore

// Acceptance tests, the 0.7.9 core-sync2 fix round (reproductions), from the independent review of
// MicroZ-LLC/AllInOneIME-Core#28 at 098a9d9, findings "Overwrite check is one-shot: a run that still sees its own upload
// settles the marker, and a later overwrite then loses the item" and "Overwrite marker is discarded while the list's
// category is switched off on its own". Written by an independent test author; the implementer may not edit them.
//
// The rig is `Quality079CoreSyncOverlapAcceptanceTests`' (`SyncedPair`, a copy of the iCloud folder put back to emulate
// per-Mac views of the one shared folder, iCloud Drive's late delivery). Nothing here touches iCloud, the user's config
// or the network.

/// Two Macs that synced alpha, beta, gamma, and then the race with a late delivery: A adds delta (10), B adds epsilon
/// (10.5), both having read the folder before either wrote. A's run uploads delta (`copyA`); B's run, on the folder as it
/// was before (`copy0`), writes over it (`copyB`). The folder is then put back as A sees it: its own upload, while B's
/// overwrite is still on its way (`inTheWindow`). `finish` delivers B's overwrite and runs A, B, A, B.
struct OverlapRace {
    let p: SyncedPair
    private let folder: URL
    private let copyB: URL

    /// `bRunAt`: the minute B's overwriting run happens at; A's first upload run is at 11. `bEditAt`: when B's epsilon was
    /// added, which is B's stamp for the list (A's first upload is stamped 10).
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

    /// A's run in the window: iCloud still shows A's own upload.
    @discardableResult
    func inTheWindow(at minute: Double, edit: ((inout Config) -> Void)? = nil) -> ICloudSyncEngine.Report {
        if let edit { p.a.edit(at: pt(minute - 0.1), edit) }
        return p.a.sync(at: pt(minute))
    }

    /// B's overwrite reaches A; then A, B, A, B, and one more A and B that must have nothing to upload.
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
    // MARK: - 1. An A run between the upload and the overwrite reaching A

    /// A uploads delta (11); B's epsilon overwrites it (11.5) but iCloud has not delivered that to A yet. A runs again at
    /// 12 with no change of its own: iCloud shows A's own upload, nothing is overwritten as far as A can tell. Then B's
    /// overwrite arrives; A, B, A, B. Expected: delta and epsilon on both Macs and in settings.json, the same list.
    /// Today A's run at 12 settles (drops) the `#before` marker because the entry is its own upload; the overwrite is
    /// then found with no marker, A has no change against its record, A takes B's whole list and delta is lost.
    @Test func anARunWhileIcloudStillShowsItsOwnUploadKeepsTheOverwriteCheck() throws {
        let race = try OverlapRace("q079-sync2-window")
        race.inTheWindow(at: 12)
        try race.finish(["delta", "epsilon"])
    }

    // MARK: - 2 and 3. A second upload on top of the unconfirmed first

    /// In the window A adds zeta (11.1) and its run at 11.2 uploads it on top of its unconfirmed first upload; B's
    /// overwriting run is at 11.5, after A's. B's stamp is its edit time (10.5): newer than A's first upload (10), older than
    /// the second (11.1). Then B's overwrite arrives; A, B, A, B. Expected: delta, epsilon and zeta on both Macs and in
    /// settings.json. Before the fix the new marker's `before` was A's first upload (with delta), so `listMerge` took delta
    /// for removed by B (the common copy has it, B's list lacks it): delta was lost.
    @Test func aSecondUploadOnTopOfTheUnconfirmedFirstKeepsBothWhenBWroteLater() throws {
        let race = try OverlapRace("q079-sync2-zeta-newer", bRunAt: 11.5)
        let run = race.inTheWindow(at: 11.2) { $0.customCommands.append(probeCommand("zeta")) }
        try #require(run.uploaded.contains(ICloudSync.commandsKey), "setup: A's run put zeta up (\(run.uploaded))")
        try race.finish(["delta", "epsilon", "zeta"])
    }

    /// The same with A's zeta added later (11.8, run at 12), still after B's overwriting run (11.5). B's stamp is still its
    /// edit time (10.5): newer than A's first upload (10), older than the second (11.8), as in the test above; the
    /// `listMerge` guard (B's stamp older than A's first upload) is not exercised here (see the variant below). Expected:
    /// delta, epsilon and zeta kept. Before the fix delta was lost, as in the test above.
    @Test func aSecondUploadOnTopOfTheUnconfirmedFirstKeepsBothWhenBWroteEarlier() throws {
        let race = try OverlapRace("q079-sync2-zeta-older", bRunAt: 11.5)
        let run = race.inTheWindow(at: 12) { $0.customCommands.append(probeCommand("zeta")) }
        try #require(run.uploaded.contains(ICloudSync.commandsKey), "setup: A's run put zeta up (\(run.uploaded))")
        try race.finish(["delta", "epsilon", "zeta"])
    }

    /// The `listMerge` guard path: B added epsilon at 9.5, before A's first upload (10), and its run is at 11.5 as above;
    /// in the window A adds zeta (11.1) and uploads it at 11.2 on top of the unconfirmed first upload. Then B's overwrite
    /// arrives; A, B, A, B. Expected: delta, epsilon and zeta kept on both Macs and in settings.json. (The reviewer found
    /// that it passes today.)
    @Test func aSecondUploadOnTopKeepsBothWhenBsEditIsOlderThanAsFirstUpload() throws {
        let race = try OverlapRace("q079-sync2-zeta-guard", bRunAt: 11.5, bEditAt: 9.5)
        let run = race.inTheWindow(at: 11.2) { $0.customCommands.append(probeCommand("zeta")) }
        try #require(run.uploaded.contains(ICloudSync.commandsKey), "setup: A's run put zeta up (\(run.uploaded))")
        try race.finish(["delta", "epsilon", "zeta"])
    }
}
