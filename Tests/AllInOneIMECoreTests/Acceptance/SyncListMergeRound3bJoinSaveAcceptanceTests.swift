import AllInOneIMETestSupport
import Foundation
import Testing
@testable import AllInOneIMECore

// Acceptance tests, round 3b of plan row 7 (a synced list keeps what each Mac added or removed): the first review loop of
// the round-3 fixes (at 3598f54), scenario S4. Written by an independent test author; the implementer may not edit them.
//
// S4, "a save in Settings during a Mac's first sync brings back what another Mac deleted". Round 3 (finding 2) records,
// for a synced list Settings saved during a run, the list of iCloud's the run took into the file (`snapshot`), so that
// what the run brought is never taken for this Mac's own change next run. But only for a list that has a record
// (`ICloudSyncEngine.savedRecord`): in a Mac's first sync (a join) there is none, and the record falls back to this Mac's
// list from before the run, under its joining stamp:
// - a list not merged on a join (the languages, fuzzy pinyin): the join took iCloud's list, yet the record is this Mac's
//   own from before (`Plan.kept`), so next run every item iCloud brought counts as this Mac's addition, and one another
//   Mac deleted meanwhile goes back up (`ICloudSync.listMerge` from that record);
// - a list merged on a join (`ICloudSync.mergedOnJoin`): the join's merge never went up (the save keeps the run from
//   writing it), and the record is this Mac's list from before under its joining stamp, so the next run merges the file
//   with iCloud's again as a join (the union): an item another Mac deleted meanwhile comes back.
//
// Decided (the review's words): the record holds the iCloud snapshot the write incorporated here too: what else the file
// holds (Settings' save; the joining Mac's own items, for a list merged on a join) goes up next run as this Mac's change,
// merged item by item with whatever iCloud holds by then.
//
// The rig is round 1's (`SyncedPair`, `SyncedListKey`), round 2's (`SyncedPair.third`, `SyncedListKey.own`) and round
// 3's (`SaveMoment`, `ProbeMac.sync(at:saving:_:)`, `saveInSettings`).

extension SyncedListKey {
    /// An item of `start` a Mac that never set the list lacks (`Config.default`'s list): one only iCloud brings it.
    var notOnAFreshMac: String {
        let fresh = items(config(with: []))
        return start.first { !fresh.contains($0) } ?? gone
    }
}

@Suite(.serialized)
struct SyncListMergeRound3bJoinSaveAcceptanceTests {
    /// C, which never synced, joins A and B at 11 (with `own`, its own item, when it has one); Settings on C saves Y at
    /// `moment` (none: no save). Whether the save was made, as the scenario needs it.
    static func join(_ p: SyncedPair, _ c: ProbeMac, saving moment: SaveMoment?) throws -> Bool {
        let list = p.list
        guard let moment else {
            c.sync(at: pt(11))
            return true
        }
        return try c.sync(at: pt(11), saving: { try c.saveInSettings { list.add(&$0, list.y) } }, moment).saved
    }

    // MARK: - S4 (a): a list a join takes from iCloud

    /// The review's case: C joins, taking iCloud's list, while Settings on C adds Y; A deletes an item only iCloud gave C,
    /// and syncs; C syncs. Today C's record is its list from before the join, so the item counts as C's addition and goes
    /// back up: it is back on every Mac.
    @Test(arguments: SyncedListKey.all.filter { !$0.mergedOnJoin }, SaveMoment.duringTheRun)
    func anItemDeletedAfterAJoinTookItStaysDeletedWhenSettingsSavedDuringTheJoin(_ list: SyncedListKey, _ moment: SaveMoment) throws {
        let p = SyncedPair(list, "r3b-joinSaveTaken-\(moment)")
        try #require(p.ready, "setup: \(p.report)")
        let c = p.third("r3b-joinSaveTaken-\(moment)-C")
        let gone = list.notOnAFreshMac
        let saved = try Self.join(p, c, saving: moment)
        try #require(saved && list.start.allSatisfy { p.has($0, on: c) } && p.has(list.y, on: c),
                     "setup: C's join took iCloud's \(list.start), Settings saved \(list.y): \(p.report([c]))")
        p.a.edit(at: pt(12)) { list.remove(&$0, gone) }
        p.a.sync(at: pt(12))
        c.sync(at: pt(13))
        let macs = [p.a, p.b, c]
        p.settle(macs, from: 14)
        let who = "\(list.key), Settings' save \(moment)"
        expectProbe(p.none(macs, have: gone), "\(who): \(gone), deleted on A after C joined, stays deleted (\(p.report(macs)))")
        expectProbe(p.all(macs, have: list.y), "\(who): Settings' \(list.y) goes up (\(p.report(macs)))")
        expectProbe(list.start.filter { $0 != gone }.allSatisfy { p.all(macs, have: $0) }, "\(who): nothing else lost (\(p.report(macs)))")
    }

    // MARK: - S4 (b): a list a join merges with iCloud's

    /// C joins with an item of its own (its join merges) while Settings on C adds Y; A deletes an item of iCloud's and
    /// syncs; C syncs. Today C's merge never went up and its record is its list from before the join, under its joining
    /// stamp: the next run merges again as a join, and the deleted item is back on every Mac.
    @Test(arguments: SyncedListKey.all.filter(\.mergedOnJoin), SaveMoment.duringTheRun)
    func anItemDeletedAfterAJoinMergedItStaysDeletedWhenSettingsSavedDuringTheJoin(_ list: SyncedListKey, _ moment: SaveMoment) throws {
        let p = SyncedPair(list, "r3b-joinSaveMerged-\(moment)")
        try #require(p.ready, "setup: \(p.report)")
        let c = p.third("r3b-joinSaveMerged-\(moment)-C") { list.add(&$0, list.own) }
        let saved = try Self.join(p, c, saving: moment)
        try #require(saved && list.start.allSatisfy { p.has($0, on: c) } && p.has(list.own, on: c) && p.has(list.y, on: c),
                     "setup: C's join merged, Settings saved \(list.y): \(p.report([c]))")
        p.a.sync(at: pt(11.5))
        p.a.edit(at: pt(12)) { list.remove(&$0, list.gone) }
        p.a.sync(at: pt(12))
        c.sync(at: pt(13))
        let macs = [p.a, p.b, c]
        p.settle(macs, from: 14)
        let who = "\(list.key), Settings' save \(moment)"
        expectProbe(p.none(macs, have: list.gone), "\(who): \(list.gone), deleted on A after C joined, stays deleted (\(p.report(macs)))")
        expectProbe(p.all(macs, have: list.own), "\(who): C's own \(list.own) goes up (\(p.report(macs)))")
        expectProbe(p.all(macs, have: list.y), "\(who): Settings' \(list.y) goes up (\(p.report(macs)))")
    }

    // MARK: - Must not change (pass today)

    /// No save during C's join (or Settings' save just after it): A's deletion of an item the join took holds, and the
    /// save goes up.
    @Test(arguments: SyncedListKey.all.filter { !$0.mergedOnJoin }, [nil, SaveMoment.afterTheRun])
    func withNoSaveDuringTheJoinAnItemDeletedAfterItStaysDeleted(_ list: SyncedListKey, _ moment: SaveMoment?) throws {
        let p = SyncedPair(list, "r3b-joinNoSaveTaken-\(moment?.rawValue ?? "none")")
        try #require(p.ready, "setup: \(p.report)")
        let c = p.third("r3b-joinNoSaveTaken-\(moment?.rawValue ?? "none")-C")
        let gone = list.notOnAFreshMac
        let saved = try Self.join(p, c, saving: moment)
        try #require(saved && list.start.allSatisfy { p.has($0, on: c) }, "setup: \(p.report([c]))")
        p.a.edit(at: pt(12)) { list.remove(&$0, gone) }
        p.a.sync(at: pt(12))
        c.sync(at: pt(13))
        let macs = [p.a, p.b, c]
        p.settle(macs, from: 14)
        let who = "\(list.key), \(moment?.rawValue ?? "no save")"
        expectProbe(p.none(macs, have: gone), "\(who): \(gone) stays deleted (\(p.report(macs)))")
        if moment != nil { expectProbe(p.all(macs, have: list.y), "\(who): Settings' \(list.y) goes up (\(p.report(macs)))") }
    }

    /// No save during C's join, which merges and goes up: A, having seen the merge, deletes an item of iCloud's; it stays
    /// deleted, and C's own item is on every Mac.
    @Test(arguments: SyncedListKey.all.filter(\.mergedOnJoin))
    func withNoSaveDuringTheJoinAnItemDeletedAfterTheMergeStaysDeleted(_ list: SyncedListKey) throws {
        let p = SyncedPair(list, "r3b-joinNoSaveMerged")
        try #require(p.ready, "setup: \(p.report)")
        let c = p.third("r3b-joinNoSaveMerged-C") { list.add(&$0, list.own) }
        _ = try Self.join(p, c, saving: nil)
        try #require(list.start.allSatisfy { p.has($0, on: c) } && p.has(list.own, on: c), "setup: \(p.report([c]))")
        p.a.sync(at: pt(11.5))
        p.a.edit(at: pt(12)) { list.remove(&$0, list.gone) }
        p.a.sync(at: pt(12))
        c.sync(at: pt(13))
        let macs = [p.a, p.b, c]
        p.settle(macs, from: 14)
        expectProbe(p.none(macs, have: list.gone), "\(list.key): \(list.gone) stays deleted (\(p.report(macs)))")
        expectProbe(p.all(macs, have: list.own), "\(list.key): C's own \(list.own) on every Mac (\(p.report(macs)))")
    }
}
