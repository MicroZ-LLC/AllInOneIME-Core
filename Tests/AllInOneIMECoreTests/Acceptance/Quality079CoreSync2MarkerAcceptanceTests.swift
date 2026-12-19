import AllInOneIMETestSupport
import Foundation
import Testing
@testable import AllInOneIMECore

// Acceptance tests, the 0.7.9 core-sync2 fix round (reproductions), from the independent review of
// MicroZ-LLC/AllInOneIME-Core#28 at 098a9d9, finding "Overwrite marker is discarded while the list's category is
// switched off on its own", and a control for the decided "must terminate" requirement of the other finding. Written by
// an independent test author; the implementer may not edit them.
//
// The rig is `OverwrittenUpload`'s (Quality079CoreSyncReviewAcceptanceTests) and `SyncedPair`'s. Nothing here touches
// iCloud, the user's config or the network.

@Suite(.serialized)
struct Quality079CoreSync2MarkerAcceptanceTests {
    // MARK: - 5. The list's category switched off alone

    /// A's delta is overwritten (B's epsilon replaced it, as in the race). A switches the jargon and custom commands
    /// category off at 12 while sync stays on, and runs again at 14 (no change); it switches the category on at 20.
    /// Then A, B, A, B. Expected: delta and epsilon on both Macs and in settings.json. Today a run with the category off
    /// drops the marker (`settleUploads`: `known[marker] = nil` when the key isn't synced), so the rejoin finds A's list
    /// equal to its record, takes B's whole list, and delta is lost.
    @Test func anOverwrittenUploadComesBackAfterTheCategoryWasSwitchedOffAlone() throws {
        let r = try OverwrittenUpload("q079-sync2-category")
        RejoinRig.edit(r.p.a, at: 12) { $0.iCloudSync.jargon = false }
        try #require(r.p.a.state.paused.contains(.jargon), "setup: A's commands are paused: \(r.p.a.state.paused)")
        r.p.a.sync(at: pt(14))
        RejoinRig.edit(r.p.a, at: 20) { $0.iCloudSync.jargon = true }
        r.p.settle(from: 22)
        r.expectAllKept(["delta", "epsilon"], after: "the category was switched off and on")
        expectProbe(["alpha", "beta", "gamma"].allSatisfy(r.p.both), "nothing else lost (\(r.report))")
        let (a, b) = (r.p.a.sync(at: pt(40)), r.p.b.sync(at: pt(41)))
        expectProbe(a.uploaded.isEmpty && b.uploaded.isEmpty, "terminated: one more A and B run upload nothing (A: \(a.uploaded), B: \(b.uploaded))")
    }

    // MARK: - 6. Single-Mac control

    /// The markers (`#before`) in a Mac's record.
    private func markers(_ mac: ProbeMac) -> [String] { mac.state.entries.keys.filter { $0.hasSuffix("#before") }.sorted() }

    private func stateSize(_ mac: ProbeMac) -> Int { (try? Data(contentsOf: mac.engine.stateURL).count) ?? 0 }

    private func prompt(_ name: String, _ mac: ProbeMac) -> String? { mac.config.customCommands.first { $0.name == name }?.prompt }

    /// A control (it may pass today). No other Mac ever writes the list (B only reads). A adds kilo and lima, edits kilo,
    /// removes lima, adds mike, removes beta, syncing after each; then over 20 cycles edits alpha (one change per cycle) and
    /// runs twice, the second with no change. Expected: (a) a run with no change uploads nothing; (b) A's record holds at
    /// most one `#before` marker per synced list and its size does not keep growing (the key set is the same from the
    /// 8th cycle on, the file stays within 10% of its size then); (c) the list is exactly as A made it on A, B and in
    /// settings.json; (d) B edits gamma on top of A's latest upload and syncs, A syncs: B's edit is on A, beta stays
    /// removed, A's marker for the list is gone (another Mac's entry made on top settled it); and one more A and B run
    /// upload nothing.
    @Test func aSingleMacsListEditsTerminateAndKeepOneBoundedMarker() throws {
        let p = SyncedPair(.commands, "q079-sync2-single")
        try #require(p.ready, "setup: \(p.report)")
        var minute = 10.0
        func step(_ change: @escaping (inout Config) -> Void) {
            p.a.edit(at: pt(minute), change)
            p.a.sync(at: pt(minute + 0.5))
            p.b.sync(at: pt(minute + 0.9))
            minute += 2
        }
        step { $0.customCommands.append(probeCommand("kilo")) }
        step { $0.customCommands.append(probeCommand("lima")) }
        step { c in if let i = c.customCommands.firstIndex(where: { $0.name == "kilo" }) { c.customCommands[i].prompt = "kilo edited" } }
        step { $0.customCommands.removeAll { $0.name == "lima" } }
        step { $0.customCommands.append(probeCommand("mike")) }
        step { $0.customCommands.removeAll { $0.name == "beta" } }
        var noChange: [[String]] = [], counts: [Int] = [], keys: [[String]] = [], sizes: [Int] = []
        for i in 0..<20 {
            step { c in if let j = c.customCommands.firstIndex(where: { $0.name == "alpha" }) { c.customCommands[j].prompt = String(format: "v%02d", i) } }
            let idle = p.a.sync(at: pt(minute + 0.5)); minute += 2
            noChange.append(idle.uploaded)
            counts.append(markers(p.a).count)
            keys.append(p.a.state.entries.keys.sorted())
            sizes.append(stateSize(p.a))
        }
        expectProbe(noChange.allSatisfy(\.isEmpty), "(a) a run with no change uploads nothing (\(noChange.filter { !$0.isEmpty }))")
        expectProbe(counts.allSatisfy { $0 <= 1 }, "(b) at most one #before marker in A's record (\(counts))")
        expectProbe(keys[7...].allSatisfy { $0 == keys[7] }, "(b) A's record has no other growth: same keys from the 8th cycle (\(keys.last ?? []))")
        expectProbe(Double(sizes[19]) <= Double(sizes[7]) * 1.1, "(b) A's record does not keep growing: \(sizes[7]) bytes at cycle 8, \(sizes[19]) at cycle 20")
        let expected = ["alpha", "gamma", "kilo", "mike"]
        let text = Quality079CoreSyncOverlapAcceptanceTests.settingsText(p)
        expectProbe(p.a.commands == expected && p.b.commands == expected, "(c) the list is as A made it on both Macs (\(p.report))")
        expectProbe(expected.allSatisfy(text.contains), "(c) settings.json holds A's list")
        expectProbe(prompt("kilo", p.a) == "kilo edited" && prompt("kilo", p.b) == "kilo edited", "(c) A's edit of kilo kept on both Macs")
        // (d) B edits gamma on top of A's latest upload.
        p.b.edit(at: pt(minute)) { c in if let j = c.customCommands.firstIndex(where: { $0.name == "gamma" }) { c.customCommands[j].prompt = "gamma by B" } }
        p.b.sync(at: pt(minute + 0.5))
        p.a.sync(at: pt(minute + 1))
        expectProbe(prompt("gamma", p.a) == "gamma by B", "(d) B's edit is on A (\(prompt("gamma", p.a) ?? "-"))")
        expectProbe(p.neither("beta"), "(d) A's removal of beta does not come back (\(p.report))")
        expectProbe(markers(p.a).isEmpty, "(d) A's marker is gone, settled by B's entry made on top (\(markers(p.a)))")
        let (a, b) = (p.a.sync(at: pt(minute + 2)), p.b.sync(at: pt(minute + 3)))
        expectProbe(a.uploaded.isEmpty && b.uploaded.isEmpty, "terminated: one more A and B run upload nothing (A: \(a.uploaded), B: \(b.uploaded))")
    }
}
