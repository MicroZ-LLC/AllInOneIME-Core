import AllInOneIMETestSupport
import Foundation
import Testing
@testable import AllInOneIMECore

extension SyncedListKey {
    var notOnAFreshMac: String {
        let fresh = items(config(with: []))
        return start.first { !fresh.contains($0) } ?? gone
    }
}

@Suite(.serialized)
struct SyncListMergeRound3bJoinSaveAcceptanceTests {
    static func join(_ p: SyncedPair, _ c: ProbeMac, saving moment: SaveMoment?) throws -> Bool {
        let list = p.list
        guard let moment else {
            c.sync(at: pt(11))
            return true
        }
        return try c.sync(at: pt(11), saving: { try c.saveInSettings { list.add(&$0, list.y) } }, moment).saved
    }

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
