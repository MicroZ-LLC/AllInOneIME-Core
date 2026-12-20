import AllInOneIMETestSupport
import Foundation
import Testing
@testable import AllInOneIMECore

@Suite(.serialized)
struct SyncListMergeRound2RejoinAcceptanceTests {
    static func sync(_ on: Bool, _ mac: ProbeMac, at: Date) {
        mac.edit(at: at) { $0.iCloudSync.enabled = on }
        mac.sync(at: at)
    }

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
