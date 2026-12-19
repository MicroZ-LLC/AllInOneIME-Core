import AllInOneIMETestSupport
import Foundation
import Testing
@testable import AllInOneIMECore

// Acceptance tests, the 0.7.9 core-sync3 fix round, from the independent review of MicroZ-LLC/AllInOneIME-Core#30 at
// 8d3d866, the second finding (it predates the PR, it is in release-0.7.9 too): a third Mac C takes A's upload, edits the
// list itself, and then merges B's entry, which was made without A's upload; C reads delta as removed by B, and its entry
// (with `seen[A]` at the upload) settles A's marker, so the removal stands on every Mac. Nobody removed delta on purpose.
// Written by an independent test author; the implementer may not edit them.
//
// The rig is `Sync3Rig`'s plus a third Mac made as `SyncedPair`'s B is. Nothing here touches iCloud, the user's config or the
// network.

@Suite(.serialized)
struct Quality079CoreSync3ThirdMacAcceptanceTests {
    /// A, B and a third Mac C, all holding the start list. The folder is copied (snapshot "zero") before any of the
    /// scenario's uploads.
    private func rig(_ name: String) throws -> (r: Sync3Rig, c: ProbeMac) {
        var r = try Sync3Rig(name)
        let c = ProbeMac("\(name)-C", in: r.p.world, drive: r.p.drive) { r.p.list.prepare(&$0) }
        c.sync(at: pt(7)); r.p.a.sync(at: pt(7.5)); r.p.b.sync(at: pt(8)); c.sync(at: pt(8.5))
        try #require(r.p.list.start.allSatisfy { c.commands.contains($0) }, "setup: C holds the start list (\(c.commands))")
        r.snapshot("zero")
        return (r, c)
    }

    /// A adds delta and syncs at 11 (#1); C syncs at 12 and takes it; the folder goes back to "zero", so B never sees #1;
    /// B adds echo at 12.5 and syncs at 13 (its entry has no delta and its `seen[A]` is older than #1).
    private func scenario(_ name: String) throws -> (r: Sync3Rig, c: ProbeMac) {
        let (r, c) = try rig(name)
        try r.aAdds("delta", edit: 10, sync: 11)
        c.sync(at: pt(12))
        try #require(c.commands.contains("delta"), "setup: C took delta (\(c.commands))")
        try r.restore("zero")
        r.p.b.edit(at: pt(12.5)) { $0.customCommands.append(probeCommand("echo")) }
        let run = r.p.b.sync(at: pt(13))
        try #require(run.uploaded.contains(ICloudSync.commandsKey), "setup: B's run put echo up (\(run.uploaded))")
        return (r, c)
    }

    /// Rounds of A, B, C (three of them), then one more of each at the end uploads nothing.
    private func rounds(_ r: Sync3Rig, _ c: ProbeMac, from minute: Double) {
        for i in 0..<3 {
            let m = minute + Double(3 * i)
            r.p.a.sync(at: pt(m)); r.p.b.sync(at: pt(m + 1)); c.sync(at: pt(m + 2))
        }
    }

    private func expectAll(_ r: Sync3Rig, _ c: ProbeMac, _ items: [String]) {
        let report = "A: \(r.p.a.commands), B: \(r.p.b.commands), C: \(c.commands)"
        for item in items {
            expectProbe(r.p.a.commands.contains(item) && r.p.b.commands.contains(item) && c.commands.contains(item), "\(item) on all three Macs (\(report))")
        }
        expectProbe(r.p.a.commands == r.p.b.commands && r.p.b.commands == c.commands, "the same list on all three Macs (\(report))")
        let (a, b, cc) = (r.p.a.sync(at: pt(60)), r.p.b.sync(at: pt(61)), c.sync(at: pt(62)))
        expectProbe(a.uploaded.isEmpty && b.uploaded.isEmpty && cc.uploaded.isEmpty,
                    "terminated: one more run of each uploads nothing (A: \(a.uploaded), B: \(b.uploaded), C: \(cc.uploaded))")
    }

    /// The scenario (above); C adds foxtrot at 14 and syncs (its merge reads B's entry: no delta, made without #1); A syncs
    /// at 15; then rounds of A, B, C from 16. Expected: delta, echo and foxtrot on all three Macs and the same list, and one
    /// more run of each uploads nothing. Today C has no common copy with B (its record is its own upload from A's), reads
    /// delta as removed by B, and A's marker is settled by C's entry: delta is lost everywhere. A known limit left for a
    /// later round (the fix for the old-view finding keeps only a Mac's own uploads, which C hasn't), so the expectations
    /// are wrapped in `withKnownIssue`: the test flags once someone fixes it.
    @Test func aThirdMacsEditAfterTakingAnUploadDoesNotLoseItBecauseOfAnEntryMadeWithoutIt() throws {
        let (r, c) = try scenario("q079-sync3-third-edit")
        c.edit(at: pt(14)) { $0.customCommands.append(probeCommand("foxtrot")) }
        c.sync(at: pt(14.5))
        r.p.a.sync(at: pt(15))
        rounds(r, c, from: 16)
        withKnownIssue("a third Mac that took A's upload and edited the list reads B's older entry as a removal of it", isIntermittent: false) {
            expectAll(r, c, ["delta", "echo", "foxtrot", "alpha", "beta", "gamma"])
        }
    }

    /// The control: the same scenario, but C only reads (no foxtrot). Expected: delta and echo on all three Macs, the same
    /// list. Passes today: C's list equals its record, so it takes B's entry whole and merges nothing.
    @Test func aThirdMacThatOnlyReadsKeepsTheUploadToo() throws {
        let (r, c) = try scenario("q079-sync3-third-reads")
        c.sync(at: pt(14.5))
        r.p.a.sync(at: pt(15))
        rounds(r, c, from: 16)
        expectAll(r, c, ["delta", "echo", "alpha", "beta", "gamma"])
    }
}
