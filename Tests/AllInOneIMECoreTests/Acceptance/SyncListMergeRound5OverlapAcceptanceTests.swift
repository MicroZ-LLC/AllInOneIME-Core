import AllInOneIMETestSupport
import Foundation
import Testing
@testable import AllInOneIMECore

// Acceptance tests, round 5 of plan row 7 (a synced list keeps what each Mac added or removed), from the independent
// review of MicroZ-LLC/AllInOneIME-Core#11 at c0e2a1d, finding "overlapping uploads still lose one Mac's list change".
// Written by an independent test author; the implementer may not edit them.
//
// A run reads settings.json at its start and, at its end, writes iCloud's file as it read it with its own entries
// patched in (`ICloudSyncEngine.run`: `remote.patched(with: plan.outgoing)`), then records what it put up as synced.
// When both Macs read the same settings.json before either writes, the last write puts back the entry the first one
// wrote: that Mac's list change is gone from iCloud, while its record (`State.entries`) says it went up. On its next run
// its list equals its record, so it is no change of its own (`localEntry`, `listMerge` skips it): the other Mac's list
// is taken whole (it is the newer), or this Mac's is put up again whole (it is the newer) and taken by the other Mac.
// Either way one Mac's change is lost on both Macs, for good.
//
// Decided (the review's words): concurrent writes are preserved (a version-checked commit that replans on a conflict,
// or changes that merge per Mac); both runs read before either writes.
//
// The overlap: A's run writes config.json (a setting B changed earlier comes in), and B's whole run goes at that
// moment, after A read settings.json and before A writes it (`ICloudSyncEngine.writeConfig`, the seam). The rig is round
// 1's (`SyncedPair`, `SyncedListKey`). Nothing here touches iCloud, the user's config or the network.

extension ProbeMac {
    /// A run at `at` during which `meanwhile` (another Mac's run) goes, once: after this run read settings.json, before it
    /// writes it, as this run writes config.json (`ICloudSyncEngine.writeConfig`). Whether it went (only a run that writes
    /// config.json has the moment).
    @discardableResult
    func sync(at: Date, meanwhile: @escaping () -> Void) -> Bool {
        var e = engine
        e.now = { at }
        var went = false
        let write = e.writeConfig
        e.writeConfig = { config, old, keys, url in
            if !went {
                went = true
                meanwhile()
            }
            return try write(config, old, keys, url)
        }
        _ = e.run()
        return went
    }
}

@Suite(.serialized)
struct SyncListMergeRound5OverlapAcceptanceTests {
    /// B sets `maxTokens` and syncs at 9 (so that A's run writes config.json); B adds `y` and A adds `x` to the list, one
    /// at 10 and the other at 10.5 (`aIsNewer`: A's addition the later); A's run at 11, during which B's whole run at 11
    /// goes, both having read the same settings.json. The pair after A's run.
    static func overlappingRuns(_ list: SyncedListKey, aIsNewer: Bool) throws -> SyncedPair {
        let p = SyncedPair(list, "r5-overlap-\(aIsNewer)")
        try #require(p.ready, "setup: \(p.report)")
        p.b.edit(at: pt(9)) { $0.maxTokens = 3000 }
        p.b.sync(at: pt(9))
        p.a.edit(at: pt(aIsNewer ? 10.5 : 10)) { list.add(&$0, list.x) }
        p.b.edit(at: pt(aIsNewer ? 10 : 10.5)) { list.add(&$0, list.y) }
        var bsRun: ICloudSyncEngine.Report?
        let went = p.a.sync(at: pt(11)) {
            var e = p.b.engine
            e.now = { pt(11) }
            bsRun = e.run()
        }
        try #require(went, "setup: B's run went between A's read of settings.json and A's write (A took maxTokens)")
        try #require(bsRun?.uploaded.contains(list.key) == true, "setup: B's run put its list up (\(bsRun?.uploaded ?? []))")
        try #require(p.a.config.maxTokens == 3000, "setup: A's run took B's maxTokens")
        return p
    }

    /// The review's case: both runs read the same settings.json, B's list goes up first and A's write puts iCloud's old
    /// entry back with A's list. Today, once both Macs ran again, only the change of one of them is on both Macs.
    @Test(arguments: SyncedListKey.all, [true, false])
    func bothMacsChangesHoldWhenTheirRunsReadTheSameSettingsBeforeEitherWrites(_ list: SyncedListKey, _ aIsNewer: Bool) throws {
        let p = try Self.overlappingRuns(list, aIsNewer: aIsNewer)
        p.settle(from: 12)
        let who = "\(list.key), \(aIsNewer ? "A's" : "B's") addition the later, the runs overlapping"
        expectProbe(p.both(list.x), "\(who): A's \(list.x) on both Macs (\(p.report))")
        expectProbe(p.both(list.y), "\(who): B's \(list.y) on both Macs (\(p.report))")
        expectProbe(list.start.allSatisfy(p.both), "\(who): nothing else lost (\(p.report))")
        expectProbe(p.items(p.a) == p.items(p.b), "\(who): the same list on both Macs (\(p.report))")
    }

    // MARK: - Must not change (passes today)

    /// Different settings changed on each Mac, the runs overlapping the same way: both hold (A's write puts B's old entry
    /// back up, and B's next run puts its own, the newer, up again).
    @Test func differentSettingsChangedOnEachMacInOverlappingRunsBothHold() throws {
        let p = SyncedPair(.commands, "r5-overlap-scalars")
        try #require(p.ready, "setup: \(p.report)")
        p.b.edit(at: pt(9)) { $0.maxTokens = 3000 }
        p.b.sync(at: pt(9))
        p.a.edit(at: pt(10)) { $0.temperature = 0.7 }
        p.b.edit(at: pt(10.5)) { $0.typeOut = true }
        let went = p.a.sync(at: pt(11)) { p.b.sync(at: pt(11)) }
        try #require(went, "setup: B's run went between A's read and A's write")
        p.settle(from: 12)
        let (a, b) = (p.a.config, p.b.config)
        expectProbe(a.temperature == 0.7 && b.temperature == 0.7, "A's temperature on both Macs (A \(a.temperature ?? -1), B \(b.temperature ?? -1))")
        expectProbe(a.typeOut && b.typeOut, "B's typeOut on both Macs (A \(a.typeOut), B \(b.typeOut))")
        expectProbe(a.maxTokens == 3000 && b.maxTokens == 3000, "B's maxTokens on both Macs (A \(a.maxTokens), B \(b.maxTokens))")
    }
}
