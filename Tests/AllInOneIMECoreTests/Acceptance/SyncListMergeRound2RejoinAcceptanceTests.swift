import AllInOneIMETestSupport
import Foundation
import Testing
@testable import AllInOneIMECore

// Acceptance tests, round 2 of plan row 7: a fifth hole of the family the review of MicroZ-LLC/AllInOneIME-Core#11
// found (the merge's base is known but the 3-way merge is skipped). Written by an independent test author; the
// implementer may not edit them.
//
// A Mac turned sync off (or the category's switch) keeps its record of each list as it last synced it (`State.entries`:
// "Not synced now: the record stays as it was"). Turned on again, the category rejoins (`ICloudSync.Mode.rejoining`):
// a list changed both here and in iCloud meanwhile is either merged as on a join (`mergedOnJoin`: the union, so an item
// the other Mac removed meanwhile comes back) or, for the lists not merged on a join (output and input languages, fuzzy
// pinyin), iCloud's is taken whole (the item added here while off is lost). The record is the common copy of both
// changes, exactly as in a normal run, so the same item-by-item merge applies: what each Mac added stays, what each
// removed stays removed.

@Suite(.serialized)
struct SyncListMergeRound2RejoinAcceptanceTests {
    /// `mac` turns sync off and runs (its categories paused), or turns it on again.
    static func sync(_ on: Bool, _ mac: ProbeMac, at: Date) {
        mac.edit(at: at) { $0.iCloudSync.enabled = on }
        mac.sync(at: at)
    }

    /// One Mac turns sync off, adds X; meanwhile the other Mac removes an item and adds Y, and syncs; then the first
    /// turns sync on again (it rejoins). Either Mac the one that was off. Today the removed item comes back (the lists
    /// merged on a join), or X is lost (the languages, fuzzy pinyin).
    @Test(arguments: SyncedListKey.all)
    func aListChangedOnBothMacsWhileOneWasOffKeepsBothChangesWhenItRejoins(_ list: SyncedListKey) throws {
        for offIsA in [true, false] {
            let p = SyncedPair(list, "rejoin-\(offIsA)")
            try #require(p.ready, "setup: \(p.report)")
            let (off, other) = p.roles(offIsA)
            Self.sync(false, off, at: pt(9))
            try #require(off.state.paused.contains(ICloudSync.category(of: list.key)!), "setup: not paused: \(off.state.paused)")
            off.edit(at: pt(10)) { list.add(&$0, list.x) }
            other.edit(at: pt(11)) { list.remove(&$0, list.gone); list.add(&$0, list.y) }
            other.sync(at: pt(11))
            Self.sync(true, off, at: pt(12))
            p.settle(other, off, from: 13)
            let who = "\(list.key), \(off.name) was off"
            expectProbe(p.both(list.x), "\(who): \(list.x), added while off, kept on both (\(p.report))")
            expectProbe(p.both(list.y), "\(who): the other Mac's \(list.y) kept on both (\(p.report))")
            expectProbe(p.neither(list.gone), "\(who): \(list.gone), removed on the other Mac, stays removed (\(p.report))")
        }
    }

    // MARK: - Must not change (pass today)

    /// Only iCloud changed while the Mac was off: iCloud's list is taken on rejoining.
    @Test(arguments: SyncedListKey.all)
    func aRejoiningMacTakesWhatOnlyICloudChanged(_ list: SyncedListKey) throws {
        let p = SyncedPair(list, "rejoin-theirs")
        try #require(p.ready, "setup: \(p.report)")
        Self.sync(false, p.a, at: pt(9))
        p.b.edit(at: pt(11)) { list.remove(&$0, list.gone); list.add(&$0, list.y) }
        p.b.sync(at: pt(11))
        Self.sync(true, p.a, at: pt(12))
        p.settle(from: 13)
        expectProbe(p.both(list.y) && p.neither(list.gone) && p.items(p.a) == p.items(p.b), "\(list.key): \(p.report)")
    }

    /// Only the rejoining Mac changed its list while off, by a removal: the removal goes up and stays. Today the lists
    /// merged on a join (`mergedOnJoin`) are merged as a join (the union with iCloud's, which still has the item): the
    /// removed item comes back on both Macs. (The languages and fuzzy pinyin pass today: their change goes up whole.)
    @Test(arguments: SyncedListKey.all)
    func aRemovalMadeWhileOffStaysRemovedWhenItRejoins(_ list: SyncedListKey) throws {
        let p = SyncedPair(list, "rejoin-rm")
        try #require(p.ready, "setup: \(p.report)")
        Self.sync(false, p.a, at: pt(9))
        p.a.edit(at: pt(10)) { list.remove(&$0, list.gone); list.add(&$0, list.x) }
        Self.sync(true, p.a, at: pt(12))
        p.settle(from: 13)
        expectProbe(p.neither(list.gone), "\(list.key): \(list.gone), removed while off, stays removed (\(p.report))")
        expectProbe(p.both(list.x) && p.items(p.a) == p.items(p.b), "\(list.key): \(p.report)")
    }

    /// Only the rejoining Mac added to its list while off: its addition goes up. (Passes today.)
    @Test(arguments: SyncedListKey.all)
    func aRejoiningMacPutsUpWhatOnlyItAdded(_ list: SyncedListKey) throws {
        let p = SyncedPair(list, "rejoin-mine")
        try #require(p.ready, "setup: \(p.report)")
        Self.sync(false, p.a, at: pt(9))
        p.a.edit(at: pt(10)) { list.add(&$0, list.x) }
        Self.sync(true, p.a, at: pt(12))
        p.settle(from: 13)
        expectProbe(p.both(list.x) && list.start.allSatisfy(p.both) && p.items(p.a) == p.items(p.b), "\(list.key): \(p.report)")
    }
}
