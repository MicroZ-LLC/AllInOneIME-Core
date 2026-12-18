import AllInOneIMETestSupport
import Foundation
import Testing
@testable import AllInOneIMECore

// Acceptance tests, round 3b of plan row 7 (a synced list keeps what each Mac added or removed): the first review loop of
// the round-3 fixes (at 3598f54), scenario S1. Written by an independent test author; the implementer may not edit them.
//
// S1, "a join merge drops the items' times, so an older edit beats a newer one". Since round 3 an item both Macs changed
// goes to the change made last, by the items' own times (`Entry.itemTimes`, `Entry.time(of:)`; an item an entry doesn't
// name is as old as its list's stamp). A Mac that joins with a list of its own merges it with iCloud's
// (`ICloudSync.mergedOnJoin`), and `ICloudSyncEngine.run` puts that merge up as `Entry(value:stamp: now)`, with no
// item's time, and records it as `Entry(value:stamp: .joining(mac), base:)`, with none either. So:
// - every item iCloud carried counts, after the join, as changed when the joining Mac merged: another Mac's older edit
//   of an item, carried through the join, beats a newer edit of it made elsewhere before the join;
// - a change the joining Mac makes on top of its join (`ICloudSync.change` on the provisional record) names every item it
//   kept as changed at the joining stamp's time, 1970-01-01: any edit of such an item made elsewhere and not synced yet,
//   however old, then wins over the newer one iCloud carried.
// The same line puts up a rejoin's merge with no record and a merge made again after a simultaneous join.
//
// Decided: a join's merge keeps the times of the items it took as they are (an item another Mac changed at 10 is still
// changed at 10 after a third Mac joined at 20), up and in the record, and a change made on top of it too.
//
// The rig is round 1's (`SyncedPair`), round 2's (`EditableItem`, `SyncedPair.third`, `SyncedListKey.own`: an item only
// the joining Mac has) and round 3's (`SyncListMergeRound3ItemTimesAcceptanceTests.edits(of:)`: an item's older and
// newer versions).

@Suite(.serialized)
struct SyncListMergeRound3bJoinItemTimesAcceptanceTests {
    typealias Times = SyncListMergeRound3ItemTimesAcceptanceTests

    /// A third Mac that joins with an item of its own (`SyncedListKey.own`), so that its join merges and goes up.
    static func joiner(_ p: SyncedPair, _ name: String, _ item: EditableItem) -> ProbeMac {
        p.third(name) { item.list.add(&$0, item.list.own) }
    }

    static func versions(of item: EditableItem, _ macs: [ProbeMac]) -> String {
        macs.map { "\($0.name): \(item.read($0.config, item.name) ?? "-")" }.joined(separator: ", ")
    }

    /// C joins and its join's merge goes up (the scenario's precondition).
    static func join(_ c: ProbeMac, at minute: Double, _ item: EditableItem) throws {
        let category = try #require(ICloudSync.category(of: item.list.key))
        let report = c.sync(at: pt(minute))
        try #require(report.joining.contains(category) && report.uploaded.contains(item.list.key),
                     "setup: C's join didn't merge and go up: \(report)")
    }

    // MARK: - S1: the items' times through a join

    /// The review's case: B edits the item at 10 and syncs; A edits it at 15 (the newer edit), not synced; C joins at 20
    /// with an item of its own; A syncs at 25. Today iCloud's list, as C's join put it up, names no item's time: B's
    /// edit counts as made at 20 and beats A's at 15, on every Mac.
    @Test(arguments: EditableItem.all)
    func aNewerEditWinsOverAnOlderOneCarriedThroughAThirdMacsJoin(_ item: EditableItem) throws {
        let p = SyncedPair(item.list, "r3b-joinTimes")
        try #require(p.ready && item.read(p.a.config, item.name) != nil, "setup: \(p.report)")
        let (older, newer) = Times.edits(of: item)
        p.b.edit(at: pt(10)) { item.set(&$0, item.name, older) }
        p.b.sync(at: pt(10))
        p.a.edit(at: pt(15)) { item.set(&$0, item.name, newer) }
        let c = Self.joiner(p, "r3b-joinTimes-C", item)
        try Self.join(c, at: 20, item)
        p.a.sync(at: pt(25))
        let macs = [p.a, p.b, c]
        p.settle(macs, from: 26)
        expectProbe(macs.allSatisfy { item.read($0.config, item.name) == newer },
                    "\(item.list.key): A's edit at 15 (\(newer)) over B's at 10 on every Mac (\(Self.versions(of: item, macs)))")
        expectProbe(p.all(macs, have: item.list.own), "\(item.list.key): C's \(item.list.own) on every Mac (\(p.report(macs)))")
    }

    /// After the join: A edits the item at 8, not synced; B edits it at 10 (the newer edit) and syncs; C joins at 20, adds
    /// an item at 22 on top of its join and syncs; A syncs at 25. Today C's change names every item it kept from its join
    /// as changed at its joining stamp (1970-01-01): A's edit at 8 beats B's at 10, on every Mac.
    @Test(arguments: EditableItem.all)
    func aChangeMadeOnTopOfAJoinKeepsTheTimesOfTheItemsItTook(_ item: EditableItem) throws {
        let p = SyncedPair(item.list, "r3b-joinChange")
        try #require(p.ready && item.read(p.a.config, item.name) != nil, "setup: \(p.report)")
        let (older, newer) = Times.edits(of: item)
        p.a.edit(at: pt(8)) { item.set(&$0, item.name, older) }
        p.b.edit(at: pt(10)) { item.set(&$0, item.name, newer) }
        p.b.sync(at: pt(10))
        let c = Self.joiner(p, "r3b-joinChange-C", item)
        try Self.join(c, at: 20, item)
        c.edit(at: pt(22)) { item.list.add(&$0, item.list.x) }
        c.sync(at: pt(22))
        p.a.sync(at: pt(25))
        let macs = [p.a, p.b, c]
        p.settle(macs, from: 26)
        expectProbe(macs.allSatisfy { item.read($0.config, item.name) == newer },
                    "\(item.list.key): B's edit at 10 (\(newer)) over A's at 8 on every Mac (\(Self.versions(of: item, macs)))")
        expectProbe(p.all(macs, have: item.list.x) && p.all(macs, have: item.list.own),
                    "\(item.list.key): C's \(item.list.own) and \(item.list.x) on every Mac (\(p.report(macs)))")
    }

    // MARK: - Must not change (pass today)

    /// A join with no competing edit: B edits the item at 10 and syncs, C joins at 20 with an item of its own, A (which
    /// didn't touch it) syncs at 25. B's edit and C's item on every Mac.
    @Test(arguments: EditableItem.all)
    func aJoinWithoutCompetingEditsKeepsTheEditAndTheJoiningMacsItem(_ item: EditableItem) throws {
        let p = SyncedPair(item.list, "r3b-joinNone")
        try #require(p.ready && item.read(p.a.config, item.name) != nil, "setup: \(p.report)")
        let (_, newer) = Times.edits(of: item)
        p.b.edit(at: pt(10)) { item.set(&$0, item.name, newer) }
        p.b.sync(at: pt(10))
        let c = Self.joiner(p, "r3b-joinNone-C", item)
        try Self.join(c, at: 20, item)
        p.a.sync(at: pt(25))
        let macs = [p.a, p.b, c]
        p.settle(macs, from: 26)
        expectProbe(macs.allSatisfy { item.read($0.config, item.name) == newer },
                    "\(item.list.key): B's edit on every Mac (\(Self.versions(of: item, macs)))")
        expectProbe(p.all(macs, have: item.list.own) && item.list.start.allSatisfy { p.all(macs, have: $0) || $0 == item.name },
                    "\(item.list.key): nothing lost (\(p.report(macs)))")
    }

    /// The newer edit carried through the join still wins: A edits the item at 8, not synced; B edits it at 10 and syncs;
    /// C joins at 20; A syncs at 25. B's edit on every Mac.
    @Test(arguments: EditableItem.all)
    func aNewerEditCarriedThroughAJoinStillWinsOverAnOlderOne(_ item: EditableItem) throws {
        let p = SyncedPair(item.list, "r3b-joinNewer")
        try #require(p.ready && item.read(p.a.config, item.name) != nil, "setup: \(p.report)")
        let (older, newer) = Times.edits(of: item)
        p.a.edit(at: pt(8)) { item.set(&$0, item.name, older) }
        p.b.edit(at: pt(10)) { item.set(&$0, item.name, newer) }
        p.b.sync(at: pt(10))
        let c = Self.joiner(p, "r3b-joinNewer-C", item)
        try Self.join(c, at: 20, item)
        p.a.sync(at: pt(25))
        let macs = [p.a, p.b, c]
        p.settle(macs, from: 26)
        expectProbe(macs.allSatisfy { item.read($0.config, item.name) == newer },
                    "\(item.list.key): B's edit at 10 over A's at 8 on every Mac (\(Self.versions(of: item, macs)))")
        expectProbe(p.all(macs, have: item.list.own), "\(item.list.key): C's \(item.list.own) on every Mac (\(p.report(macs)))")
    }
}
