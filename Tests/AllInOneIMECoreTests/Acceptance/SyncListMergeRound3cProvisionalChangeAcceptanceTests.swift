import AllInOneIMETestSupport
import Foundation
import Testing
@testable import AllInOneIMECore

// Acceptance tests, round 3c of plan row 7 (a synced list keeps what each Mac added or removed): the second review loop
// of the round-3 fixes (at edb58ed), scenario S5. Written by an independent test author; the implementer may not edit
// them.
//
// S5, "a change on top of a join's merge, made while another Mac changes the merge too, takes the newer whole list".
// C joins with a list of its own (`ICloudSync.mergedOnJoin`): its merge goes up stamped with the run's time, and C
// records it provisionally (`Entry.provisional(on:)`: C's joining stamp, `base` the stamp it went up with), until C's next
// run. A runs, takes C's merge (its record is C's entry) and changes the list on top of it: A's entry is based on C's
// merge (`ICloudSync.changeBase`, `base` = the stamp C's merge went up with). C changes the list too, before its next run.
// At that run (`ICloudSync.plan`, normal mode):
// - the join's merge again is skipped, rightly: A's entry is based on C's merge (`theirs.base == record.base`), A saw it;
// - `ICloudSync.listMerge` returns nil: C's record is provisional (`!record.isProvisional(on: mac)`);
// - so the newer whole list wins: C's change the earlier, C takes A's list and C's addition is gone on every Mac; C's
//   change the later, C's whole list goes up and the item A deleted is back on every Mac.
// It needs C's own change between its join run and its next one (one sync interval): after that run C's record is its
// merge as iCloud carries it, no longer provisional, and the 3-way merge applies as for any Mac.
//
// Decided (the review's words): when the provisional record's base equals the iCloud entry's base, the list both changes
// were made on is that merge (the value C put up, which C recorded), and the two changes merge item by item
// (`listMerge`): C's addition and A's deletion both hold, in either order, on every Mac. When the bases differ (A never
// saw C's merge) the join's union stays (`SyncListMergeRound2JoinAcceptanceTests.aMacStillJoiningIsMergedAgainAsAJoin`).
//
// The rig is round 1's (`SyncedPair`, `SyncedListKey`), round 2's (`SyncedPair.third`, `SyncedListKey.own`: an item only
// the joining Mac has, so that its join merges and goes up). The lists are the five a join merges item by item: the
// custom commands, the hidden words, the English words (offered and added) and the candidates removed.

@Suite(.serialized)
struct SyncListMergeRound3cProvisionalChangeAcceptanceTests {
    /// Which of the two changes made on top of C's join is the earlier: C's (at 11.8, A's at 12) or A's (at 12, C's at
    /// 12.5). Either way A's goes up first, and C's at C's next run.
    enum Order: String, CaseIterable, Sendable, CustomTestStringConvertible {
        case joiningMacFirst, otherMacFirst

        var testDescription: String { rawValue }
    }

    /// The lists a join merges item by item (`ICloudSync.mergedOnJoin`, the jargon list aside: it is a file).
    static let lists = SyncedListKey.all.filter(\.mergedOnJoin)

    /// A and B synced; C joins at 11, with an item of its own (`own`: its join merges with iCloud's list and goes up) or
    /// none (its join takes iCloud's list as it is); A runs at 11.5 and so has what C's join put up.
    static func joined(_ list: SyncedListKey, _ name: String, own: Bool = true) throws -> (SyncedPair, ProbeMac) {
        let p = SyncedPair(list, name)
        try #require(p.ready && !list.start.contains(list.own), "setup: \(p.report)")
        let c = p.third("\(name)-C") { if own { list.add(&$0, list.own) } }
        let category = try #require(ICloudSync.category(of: list.key))
        let report = c.sync(at: pt(11))
        try #require(report.joining.contains(category) && report.uploaded.contains(list.key) == own,
                     "setup: C's join \(own ? "didn't merge and go up" : "put its list up"): \(report)")
        p.a.sync(at: pt(11.5))
        try #require(list.start.allSatisfy { p.has($0, on: c) } && (!own || p.all([p.a, c], have: list.own)),
                     "setup: A doesn't have C's merge: \(p.report([p.a, c]))")
        return (p, c)
    }

    /// C's change and A's (A's at 12, then A syncs at 12), in `order` (C's at 11.8 or 12.5); C syncs at 13; then every
    /// Mac runs a few rounds. The three Macs.
    static func change(_ p: SyncedPair, _ c: ProbeMac, _ order: Order,
                       onC: (inout Config) -> Void, onA: (inout Config) -> Void) -> [ProbeMac] {
        if order == .joiningMacFirst { c.edit(at: pt(11.8), onC) }
        p.a.edit(at: pt(12), onA)
        p.a.sync(at: pt(12))
        if order == .otherMacFirst { c.edit(at: pt(12.5), onC) }
        c.sync(at: pt(13))
        let macs = [p.a, p.b, c]
        p.settle(macs, from: 14)
        return macs
    }

    /// `start` but `gone`, and C's `own`, on every Mac.
    static func nothingElseLost(_ p: SyncedPair, _ macs: [ProbeMac], but gone: String? = nil) -> Bool {
        p.all(macs, have: p.list.own) && p.list.start.filter { $0 != gone }.allSatisfy { p.all(macs, have: $0) }
    }

    // MARK: - S5: both changes made on top of C's join

    /// The review's case: C joins (its merge goes up, provisional on C); A takes the merge and deletes an item of it; C
    /// adds Y; C syncs. Today the newer whole list wins: C's change the earlier, Y is lost; the later, the item A deleted
    /// is back. Both hold, in either order, on every Mac.
    @Test(arguments: lists, Order.allCases)
    func anAdditionOnTheJoiningMacAndADeletionOnAMacThatSawItsMergeBothHold(_ list: SyncedListKey, _ order: Order) throws {
        let (p, c) = try Self.joined(list, "r3c-add-\(order)")
        let macs = Self.change(p, c, order, onC: { list.add(&$0, list.y) }, onA: { list.remove(&$0, list.gone) })
        let who = "\(list.key), \(order)"
        expectProbe(p.all(macs, have: list.y), "\(who): C's \(list.y), added on top of its join, on every Mac (\(p.report(macs)))")
        expectProbe(p.none(macs, have: list.gone),
                    "\(who): \(list.gone), deleted on A after it took C's merge, stays deleted (\(p.report(macs)))")
        expectProbe(Self.nothingElseLost(p, macs, but: list.gone), "\(who): nothing else lost (\(p.report(macs)))")
    }

    /// The same the other way round: C deletes an item of its merge, A (having taken the merge) adds X. Today C's change
    /// the earlier, the item C deleted is back; the later, X is lost. Both hold, in either order, on every Mac.
    @Test(arguments: lists, Order.allCases)
    func aDeletionOnTheJoiningMacAndAnAdditionOnAMacThatSawItsMergeBothHold(_ list: SyncedListKey, _ order: Order) throws {
        let (p, c) = try Self.joined(list, "r3c-rm-\(order)")
        let macs = Self.change(p, c, order, onC: { list.remove(&$0, list.gone) }, onA: { list.add(&$0, list.x) })
        let who = "\(list.key), \(order)"
        expectProbe(p.none(macs, have: list.gone),
                    "\(who): \(list.gone), deleted on C on top of its join, stays deleted (\(p.report(macs)))")
        expectProbe(p.all(macs, have: list.x), "\(who): A's \(list.x), added after it took C's merge, on every Mac (\(p.report(macs)))")
        expectProbe(Self.nothingElseLost(p, macs, but: list.gone), "\(who): nothing else lost (\(p.report(macs)))")
    }

    // MARK: - Must not change (pass today)

    /// Only A changes on top of C's merge (adds X, deletes an item); C changes nothing before it syncs: A's list, whole,
    /// on every Mac.
    @Test(arguments: lists)
    func aChangeOnAMacThatSawTheMergeHoldsWhenTheJoiningMacChangedNothing(_ list: SyncedListKey) throws {
        let (p, c) = try Self.joined(list, "r3c-onlyA")
        p.a.edit(at: pt(12)) { list.add(&$0, list.x); list.remove(&$0, list.gone) }
        p.a.sync(at: pt(12))
        c.sync(at: pt(13))
        let macs = [p.a, p.b, c]
        p.settle(macs, from: 14)
        expectProbe(p.all(macs, have: list.x) && p.none(macs, have: list.gone), "\(list.key): A's change on every Mac (\(p.report(macs)))")
        expectProbe(Self.nothingElseLost(p, macs, but: list.gone), "\(list.key): nothing else lost (\(p.report(macs)))")
    }

    /// Only C changes on top of its join (adds Y, deletes an item), A having taken the merge and changed nothing: C's
    /// list, whole, on every Mac.
    @Test(arguments: lists)
    func aChangeOnTheJoiningMacGoesUpWhenNoOtherMacChanged(_ list: SyncedListKey) throws {
        let (p, c) = try Self.joined(list, "r3c-onlyC")
        c.edit(at: pt(11.8)) { list.add(&$0, list.y); list.remove(&$0, list.gone) }
        c.sync(at: pt(13))
        let macs = [p.a, p.b, c]
        p.settle(macs, from: 14)
        expectProbe(p.all(macs, have: list.y) && p.none(macs, have: list.gone), "\(list.key): C's change on every Mac (\(p.report(macs)))")
        expectProbe(Self.nothingElseLost(p, macs, but: list.gone), "\(list.key): nothing else lost (\(p.report(macs)))")
    }

    /// The review's sequence with a join that had nothing to merge (C has no item of its own, so its record is iCloud's
    /// list, not provisional): the 3-way merge applies already, and both changes hold, in either order.
    @Test(arguments: lists, Order.allCases)
    func bothChangesHoldWhenTheJoinHadNothingToMerge(_ list: SyncedListKey, _ order: Order) throws {
        let (p, c) = try Self.joined(list, "r3c-noMerge-\(order)", own: false)
        let macs = Self.change(p, c, order, onC: { list.add(&$0, list.y) }, onA: { list.remove(&$0, list.gone) })
        let who = "\(list.key), \(order)"
        expectProbe(p.all(macs, have: list.y), "\(who): C's \(list.y) on every Mac (\(p.report(macs)))")
        expectProbe(p.none(macs, have: list.gone), "\(who): \(list.gone) deleted on A stays deleted (\(p.report(macs)))")
        expectProbe(list.start.filter { $0 != list.gone }.allSatisfy { p.all(macs, have: $0) }, "\(who): nothing else lost (\(p.report(macs)))")
    }
}
