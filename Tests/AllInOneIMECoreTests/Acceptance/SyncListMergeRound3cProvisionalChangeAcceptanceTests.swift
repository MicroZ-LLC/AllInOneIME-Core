import AllInOneIMETestSupport
import Foundation
import Testing
@testable import AllInOneIMECore

@Suite(.serialized)
struct SyncListMergeRound3cProvisionalChangeAcceptanceTests {
    enum Order: String, CaseIterable, Sendable, CustomTestStringConvertible {
        case joiningMacFirst, otherMacFirst

        var testDescription: String { rawValue }
    }

    static let lists = SyncedListKey.all.filter(\.mergedOnJoin)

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

    static func nothingElseLost(_ p: SyncedPair, _ macs: [ProbeMac], but gone: String? = nil) -> Bool {
        p.all(macs, have: p.list.own) && p.list.start.filter { $0 != gone }.allSatisfy { p.all(macs, have: $0) }
    }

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
