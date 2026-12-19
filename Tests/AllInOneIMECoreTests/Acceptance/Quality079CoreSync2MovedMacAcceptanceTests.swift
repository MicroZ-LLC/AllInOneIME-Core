import AllInOneIMETestSupport
import Foundation
import Testing
@testable import AllInOneIMECore

// Acceptance tests, the 0.7.9 core-sync2 fix round, loop 2 (reproductions), from the round's independent review of the fix
// ae893ddc, finding "A Mac moved to new hardware looks up the other Mac's `seen` under its new id, so an entry made on top
// of its upload counts as an overwrite". Written by an independent test author; the implementer may not edit them.
//
// The rig is `SyncedPair`'s (alpha, beta, gamma on both Macs). A move to new hardware (Migration Assistant) is the same
// files with another `machineID`: the next run of the Mac gives it a new Mac id (`Report.newMachine`), as in
// `ICloudSyncReviewFixTests`. Nothing here touches iCloud, the user's config or the network.

@Suite(.serialized)
struct Quality079CoreSync2MovedMacAcceptanceTests {
    private func text(_ p: SyncedPair) -> String { Quality079CoreSyncOverlapAcceptanceTests.settingsText(p) }

    private func prompt(_ name: String, _ mac: ProbeMac) -> String? { mac.config.customCommands.first { $0.name == name }?.prompt }

    private func markers(_ mac: ProbeMac) -> [String] { mac.state.entries.keys.filter { $0.hasSuffix("#before") }.sorted() }

    /// A adds delta and syncs (10, 11: uploads), B takes it (12), A runs again (13: iCloud shows A's own entry, the marker
    /// stands). A's files then move to new hardware: from now on A's runs find a new machine id.
    private func movedAfterUpload(_ name: String) throws -> SyncedPair {
        let p = SyncedPair(.commands, name)
        try #require(p.ready, "setup: \(p.report)")
        p.a.edit(at: pt(10)) { $0.customCommands.append(probeCommand("delta")) }
        let up = p.a.sync(at: pt(11))
        try #require(up.uploaded.contains(ICloudSync.commandsKey), "setup: A's run put delta up (\(up.uploaded))")
        p.b.sync(at: pt(12))
        try #require(p.b.commands.contains("delta"), "setup: B took delta (\(p.report))")
        p.a.sync(at: pt(13))
        try #require(!markers(p.a).isEmpty, "setup: A's marker still stands (\(markers(p.a)))")
        let oldID = p.a.state.macID
        p.a.engine.machineID = { "another-machine" }
        let move = p.a.sync(at: pt(13.5))
        try #require(move.newMachine && p.a.state.macID != oldID, "setup: A got a new Mac id (\(move.newMachine))")
        return p
    }

    /// The moved Mac's run at 13.5 may itself have changed nothing; one more run of each leaves a quiet baseline.
    private func quiet(_ p: SyncedPair) { p.b.sync(at: pt(13.8)) }

    // MARK: - 1. The other Mac removes the item

    /// After the move, B removes delta (14) and syncs (15); then A, B, A, B (16 to 19). Expected: delta on neither Mac and
    /// not in settings.json, alpha, beta, gamma intact; one more A and B run upload nothing. Today B's entry has
    /// `seen[old A id] >= sent`, but A looks `seen` up under its new id, finds nothing, takes the entry for an overwrite,
    /// goes back to the old `before` (with delta) and merges: delta comes back on both Macs.
    @Test func aMovedMacKeepsTheOtherMacsRemovalOfWhatItUploaded() throws {
        let p = try movedAfterUpload("q079-sync2-moved-remove")
        quiet(p)
        p.b.edit(at: pt(14)) { $0.customCommands.removeAll { $0.name == "delta" } }
        let bRun = p.b.sync(at: pt(15))
        try #require(bRun.uploaded.contains(ICloudSync.commandsKey), "setup: B's run put its removal up (\(bRun.uploaded))")
        p.a.sync(at: pt(16)); p.b.sync(at: pt(17)); p.a.sync(at: pt(18)); p.b.sync(at: pt(19))
        expectProbe(p.neither("delta"), "delta is on neither Mac after A, B, A, B (\(p.report))")
        expectProbe(!text(p).contains("delta"), "delta is not in settings.json")
        expectProbe(["alpha", "beta", "gamma"].allSatisfy(p.both), "the rest of the list is intact (\(p.report))")
        let (a, b) = (p.a.sync(at: pt(20)), p.b.sync(at: pt(21)))
        expectProbe(a.uploaded.isEmpty && b.uploaded.isEmpty, "terminated: one more A and B run upload nothing (A: \(a.uploaded), B: \(b.uploaded))")
    }

    // MARK: - 2. The other Mac edits on top

    /// After the move, B edits alpha's prompt (14) and syncs (15); A syncs (16); then B, A (17, 18). Expected: B's edit on
    /// both Macs, delta kept on both (not lost, not duplicated), A's marker for the list settled, nothing more uploaded.
    /// Today it passes (a control): the wrong lookup makes A treat B's entry as an overwrite, but the re-merge of the old
    /// `before` with B's list still keeps both sides here.
    @Test func aMovedMacTakesTheOtherMacsEditMadeOnTopOfItsUpload() throws {
        let p = try movedAfterUpload("q079-sync2-moved-edit")
        quiet(p)
        p.b.edit(at: pt(14)) { c in if let i = c.customCommands.firstIndex(where: { $0.name == "alpha" }) { c.customCommands[i].prompt = "alpha by B" } }
        p.b.sync(at: pt(15))
        p.a.sync(at: pt(16)); p.b.sync(at: pt(17)); p.a.sync(at: pt(18))
        expectProbe(prompt("alpha", p.a) == "alpha by B" && prompt("alpha", p.b) == "alpha by B",
                    "B's edit on both Macs (A: \(prompt("alpha", p.a) ?? "-"), B: \(prompt("alpha", p.b) ?? "-"))")
        expectProbe(p.both("delta"), "delta stays on both Macs (\(p.report))")
        expectProbe(p.a.config.customCommands.filter { $0.name == "delta" }.count == 1 && p.b.config.customCommands.filter { $0.name == "delta" }.count == 1,
                    "delta is not duplicated (\(p.report))")
        expectProbe(p.a.commands == p.b.commands && ["alpha", "beta", "gamma"].allSatisfy(p.both), "the same list, nothing else lost (\(p.report))")
        expectProbe(markers(p.a).isEmpty, "A's marker is settled by B's entry made on top (\(markers(p.a)))")
        let (a, b) = (p.a.sync(at: pt(20)), p.b.sync(at: pt(21)))
        expectProbe(a.uploaded.isEmpty && b.uploaded.isEmpty, "terminated: one more A and B run upload nothing (A: \(a.uploaded), B: \(b.uploaded))")
    }

    // MARK: - 3. A real overwrite is still caught under the new id

    /// After the move, the race: A (new id) adds kilo (20) and uploads (21); B, which read the folder before A's write, has
    /// added lima (20.5) and its run (21.5) writes over A's upload. Then A, B, A, B. Expected: kilo and lima on both Macs
    /// and in settings.json, the rest intact, the same list, and one more A and B run upload nothing. Passes today if the
    /// check works under the new id (the earlier overwrite tests prove it under an unmoved one).
    @Test func aMovedMacStillGetsItsOverwrittenUploadBack() throws {
        let p = try movedAfterUpload("q079-sync2-moved-race")
        quiet(p)
        let fm = FileManager.default
        let folder = p.drive.appendingPathComponent("AllInOneIME"), before = p.world.root.appendingPathComponent("folder-before")
        try fm.copyItem(at: folder, to: before)
        p.a.edit(at: pt(20)) { $0.customCommands.append(probeCommand("kilo")) }
        p.b.edit(at: pt(20.5)) { $0.customCommands.append(probeCommand("lima")) }
        let aRun = p.a.sync(at: pt(21))
        try #require(aRun.uploaded.contains(ICloudSync.commandsKey), "setup: A's run put kilo up (\(aRun.uploaded))")
        try fm.removeItem(at: folder)
        try fm.copyItem(at: before, to: folder)
        let bRun = p.b.sync(at: pt(21.5))
        try #require(bRun.uploaded.contains(ICloudSync.commandsKey), "setup: B's run put its list up (\(bRun.uploaded))")
        try #require(text(p).contains("lima") && !text(p).contains("kilo"), "setup: B's write replaced A's, as in the race")
        p.a.sync(at: pt(22)); p.b.sync(at: pt(23)); p.a.sync(at: pt(24)); p.b.sync(at: pt(25))
        for name in ["kilo", "lima", "delta"] {
            expectProbe(p.both(name), "\(name) on both Macs after A, B, A, B (\(p.report))")
            expectProbe(text(p).contains(name), "\(name) in settings.json")
        }
        expectProbe(p.a.commands == p.b.commands && ["alpha", "beta", "gamma"].allSatisfy(p.both), "the same list, nothing else lost (\(p.report))")
        let (a, b) = (p.a.sync(at: pt(26)), p.b.sync(at: pt(27)))
        expectProbe(a.uploaded.isEmpty && b.uploaded.isEmpty, "terminated: one more A and B run upload nothing (A: \(a.uploaded), B: \(b.uploaded))")
    }
}
