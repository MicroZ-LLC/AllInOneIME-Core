import AllInOneIMETestSupport
import Foundation
import Testing
@testable import AllInOneIMECore

// Acceptance tests, the 0.7.9 core-sync3 fix round (reproductions), from the independent review of
// MicroZ-LLC/AllInOneIME-Core#30 at 8d3d866, finding "Old `before` carried forward with no time limit: the other Mac's
// removal comes back after a race the base branch handled correctly". Written by an independent test author; the
// implementer may not edit them.
//
// The rig is `Sync3Rig`'s. The lists are the commands list's only: the scenarios need three or more items added in turn,
// which the other list kinds' fixtures (`SyncedListKey`: one x, one y) don't offer.

@Suite(.serialized)
struct Quality079CoreSync3OldViewAcceptanceTests {
    // MARK: - 1. The reviewer's repro

    /// A adds delta and syncs at 11 (upload #1); B syncs at 12 and takes delta; A syncs at 13 (the marker stands). The
    /// folder is copied. A adds kilo and syncs at 15 (upload #2). The copy is put back, so B's view predates #2. B removes
    /// delta at 15.5 and syncs at 16 (its write replaces #2). Then A, B, A, B. Expected: delta gone on both Macs and in
    /// settings.json, kilo on both, alpha, beta, gamma kept, and one more A and B run upload nothing. Today `before` is
    /// still the list without delta, so `overwritten` puts the record back to it and delta reads as A's own addition:
    /// delta is back on both Macs. On release-0.7.9 the marker of #2 is #1 (with delta) and B's removal wins.
    @Test func anOverwriteMadeOnAViewOneUploadBehindKeepsTheOtherMacsRemoval() throws {
        var r = try Sync3Rig("q079-sync3-reviewer")
        try r.deltaTakenByB()
        r.snapshot("one")
        try r.aAdds("kilo", edit: 14, sync: 15)
        try r.restore("one")
        try r.bRemoves("delta", edit: 15.5, sync: 16)
        try #require(!r.settingsText.contains("kilo"), "setup: B's write replaced A's upload #2, as in the race")
        r.abab(from: 17)
        expectProbe(r.p.neither("delta"), "delta is on neither Mac after A, B, A, B (\(r.p.report))")
        expectProbe(!r.settingsText.contains("delta"), "delta is not in settings.json")
        r.expectBoth(["kilo", "alpha", "beta", "gamma"], "(kilo was A's upload #2, B's write replaced it)")
        expectProbe(r.p.a.commands == r.p.b.commands, "the same list on both Macs (\(r.p.report))")
        r.expectQuiet(from: 21)
    }

    // MARK: - 2. A's own removal

    /// A adds delta and syncs at 11 (#1); B syncs at 12 and takes it; A syncs at 13. The folder is copied. A removes delta
    /// and syncs at 15 (#2). The copy is put back. B adds echo at 15.5 and syncs at 16 (B's entry still has delta, its
    /// `seen[A]` is #1: made on #1, without #2). Then A, B, A, B. Expected: delta gone on both Macs (A's removal stands),
    /// echo on both, the start items kept, and one more A and B run upload nothing. Today the record goes back to the old
    /// `before` (without delta) and A's removal reads as nothing: B's list, with delta, wins and delta comes back.
    @Test func anOverwriteMadeOnAViewOneUploadBehindKeepsThisMacsOwnRemoval() throws {
        var r = try Sync3Rig("q079-sync3-own-removal")
        try r.deltaTakenByB()
        r.snapshot("one")
        r.p.a.edit(at: pt(14)) { $0.customCommands.removeAll { $0.name == "delta" } }
        let up = r.p.a.sync(at: pt(15))
        try #require(up.uploaded.contains(ICloudSync.commandsKey), "setup: A's run put its removal up (\(up.uploaded))")
        try r.restore("one")
        r.p.b.edit(at: pt(15.5)) { $0.customCommands.append(probeCommand("echo")) }
        let bRun = r.p.b.sync(at: pt(16))
        try #require(bRun.uploaded.contains(ICloudSync.commandsKey), "setup: B's run put echo up (\(bRun.uploaded))")
        try #require(r.settingsText.contains("delta") && r.settingsText.contains("echo"), "setup: B's write holds delta and echo")
        r.abab(from: 17)
        expectProbe(r.p.neither("delta"), "delta (A's removal) is on neither Mac after A, B, A, B (\(r.p.report))")
        r.expectBoth(["echo", "alpha", "beta", "gamma"], "(B's addition and the start items)")
        expectProbe(!r.settingsText.contains("delta"), "delta is not in settings.json")
        r.expectQuiet(from: 21)
    }

    // MARK: - 3. Deeper history

    /// A adds delta (#1), B takes it, the folder is copied; A adds kilo (#2) and lima (#3) in two runs while B does not run;
    /// the copy is put back; B removes delta at 17.5 and syncs at 18. Then A, B, A, B and more. Expected: delta gone on
    /// both Macs, kilo and lima on both, the start items kept, one more A and B run upload nothing. Today the record goes
    /// back to the oldest `before` (no delta): delta comes back. Release-0.7.9 keeps only #2 as the common copy (so B's
    /// removal wins), but then kilo is lost: it was in #2 and not in #1's list B saw (the prediction, recorded by the run).
    @Test func anOverwriteMadeTwoUploadsBehindKeepsTheRemovalAndBothLaterAdditions() throws {
        var r = try Sync3Rig("q079-sync3-deeper")
        try r.deltaTakenByB()
        r.snapshot("one")
        try r.aAdds("kilo", edit: 14, sync: 15)
        try r.aAdds("lima", edit: 16, sync: 17)
        try r.restore("one")
        try r.bRemoves("delta", edit: 17.5, sync: 18)
        r.abab(from: 19)
        r.abab(from: 23)
        expectProbe(r.p.neither("delta"), "delta is on neither Mac (\(r.p.report))")
        r.expectBoth(["kilo", "lima", "alpha", "beta", "gamma"], "(A's uploads #2 and #3, B never saw them)")
        expectProbe(r.p.a.commands == r.p.b.commands, "the same list on both Macs (\(r.p.report))")
        r.expectQuiet(from: 27)
    }
}
