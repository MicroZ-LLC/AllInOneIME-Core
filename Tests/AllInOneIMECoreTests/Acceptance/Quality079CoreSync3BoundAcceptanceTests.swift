import AllInOneIMETestSupport
import Foundation
import Testing
@testable import AllInOneIMECore

// Acceptance tests, the 0.7.9 core-sync3 fix round, controls for the bounded history of this Mac's unsettled uploads that
// the fix for MicroZ-LLC/AllInOneIME-Core#30's finding keeps (local state.json only). They don't hard-code the bound: they
// ask that what a Mac keeps per list stays small however many uploads go by, that nothing it added is lost, and that the
// runs end. Written by an independent test author; the implementer may not edit them.
//
// The rig is `Sync3Rig`'s. Nothing here touches iCloud, the user's config or the network.

@Suite(.serialized)
struct Quality079CoreSync3BoundAcceptanceTests {
    private func stateSize(_ mac: ProbeMac) -> Int { (try? Data(contentsOf: mac.engine.stateURL).count) ?? 0 }

    /// The 13 names of the replacement chain: itema, itemb, ... (a command's name is letters only), all of one length.
    private func item(_ i: Int) -> String { "item" + String(UnicodeScalar(UInt8(97 + i))) }

    // MARK: - 4. Beyond the bound

    /// A adds delta (#1), B takes it, the folder is copied; A then makes 6 more uploads, each adding one item (moda to modf);
    /// the copy is put back; B removes delta and writes. Settle. Expected: none of moda to modf is lost on either Mac, one more
    /// A and B run upload nothing, and A's record keeps at most 8 `#...` keys for the list at any time (it does not grow
    /// with the number of uploads). Whether delta comes back is not asserted: with more uploads than the history holds,
    /// falling back to the oldest `before` may bring it back once, an accepted conservative limit. The test prints which it
    /// was (the line "sync3 beyond the bound: ...").
    @Test func uploadsBeyondTheKeptHistoryLoseNothingAndKeepTheStateBounded() throws {
        var r = try Sync3Rig("q079-sync3-beyond")
        try r.deltaTakenByB()
        r.snapshot("one")
        let items = ["moda", "modb", "modc", "modd", "mode", "modf"]
        var kept: [Int] = []
        for (i, item) in items.enumerated() {
            try r.aAdds(item, edit: 14 + Double(2 * i), sync: 15 + Double(2 * i))
            kept.append(r.bookkeeping(r.p.a).count)
        }
        expectProbe(kept.allSatisfy { $0 <= 8 }, "A keeps at most 8 #... keys for the list after each upload (\(kept): \(r.bookkeeping(r.p.a)))")
        try r.restore("one")
        try r.bRemoves("delta", edit: 27, sync: 28)
        r.abab(from: 29)
        r.abab(from: 33)
        r.expectBoth(items + ["alpha", "beta", "gamma"], "(A's six uploads, B's write replaced them)")
        expectProbe(r.p.a.commands == r.p.b.commands, "the same list on both Macs (\(r.p.report))")
        expectProbe(r.bookkeeping(r.p.a).count <= 8, "A keeps at most 8 #... keys at the end (\(r.bookkeeping(r.p.a)))")
        print("sync3 beyond the bound: delta is \(r.p.neither("delta") ? "gone on both Macs" : "back (\(r.p.report))")")
        r.expectQuiet(from: 37)
    }

    // MARK: - 5. One Mac writes, the other only reads

    /// A control (it may pass today). A adds itema and B takes it; then A makes 12 uploads, each replacing one item with
    /// another of the same length (itema to itemb, itemb to itemc, ...), B only reading (it runs after each upload). Expected: A's
    /// state.json is no bigger after upload 12 than after upload 6 plus 64 bytes of slack, A keeps at most 8 `#...` keys for
    /// the list throughout, a run with no change uploads nothing, B holds exactly the last item, and one more A and B run
    /// upload nothing. Where `aSingleMacsListEditsTerminateAndKeepOneBoundedMarker` has B edit now and then, B never writes
    /// here, so no marker is ever settled by the other Mac: whatever A keeps must be bounded by itself.
    @Test func aMacWhoseUploadsTheOtherOnlyReadsKeepsABoundedState() throws {
        let r = try Sync3Rig("q079-sync3-reading-b")
        try r.aAdds("itema", edit: 10, sync: 11)
        r.p.b.sync(at: pt(12))
        var sizes: [Int] = [], kept: [Int] = [], idle: [[String]] = []
        for i in 1...12 {
            let m = 12 + Double(4 * i)
            let old = item(i - 1), new = item(i)
            r.p.a.edit(at: pt(m)) { c in
                c.customCommands.removeAll { $0.name == old }
                c.customCommands.append(probeCommand(new))
            }
            let up = r.p.a.sync(at: pt(m + 1))
            try #require(up.uploaded.contains(ICloudSync.commandsKey), "setup: upload \(i) went up (\(up.uploaded))")
            r.p.b.sync(at: pt(m + 2))
            idle.append(r.p.a.sync(at: pt(m + 3)).uploaded)
            sizes.append(stateSize(r.p.a)); kept.append(r.bookkeeping(r.p.a).count)
        }
        expectProbe(idle.allSatisfy(\.isEmpty), "a run with no change uploads nothing (\(idle.filter { !$0.isEmpty }))")
        expectProbe(sizes[11] <= sizes[5] + 64, "A's state.json: \(sizes[5]) bytes after upload 6, \(sizes[11]) after upload 12 (slack 64)")
        expectProbe(kept.allSatisfy { $0 <= 8 }, "A keeps at most 8 #... keys for the list (\(kept))")
        r.abab(from: 80)
        expectProbe(r.p.a.commands == r.p.b.commands && r.p.b.commands.contains(item(12)) && !r.p.b.commands.contains(item(11)),
                    "B holds A's last list (\(r.p.report))")
        expectProbe(["alpha", "beta", "gamma"].allSatisfy(r.p.both), "the start items kept (\(r.p.report))")
        r.expectQuiet(from: 85)
    }
}
