import AllInOneIMETestSupport
import Foundation
import Testing
@testable import AllInOneIMECore

extension SyncedPair {
    func third(_ name: String, _ change: (inout Config) -> Void = { _ in }) -> ProbeMac {
        ProbeMac(name, in: world, drive: drive) { c in list.prepare(&c); change(&c) }
    }

    func settle(_ macs: [ProbeMac], from minute: Double) {
        var at = minute
        for _ in 0..<3 {
            for mac in macs {
                mac.sync(at: pt(at))
                at += 1
            }
        }
    }

    func all(_ macs: [ProbeMac], have item: String) -> Bool { macs.allSatisfy { has(item, on: $0) } }
    func none(_ macs: [ProbeMac], have item: String) -> Bool { macs.allSatisfy { !has(item, on: $0) } }
    func report(_ macs: [ProbeMac]) -> String { macs.map { "\($0.name): \(items($0))" }.joined(separator: ", ") }
}

extension SyncedListKey {
    var mergedOnJoin: Bool { ICloudSync.mergedOnJoin.contains(key) }

    var own: String {
        switch key {
        case ICloudSync.commandsKey: "zeta"
        case ICloudSync.hiddenWordsKey: "Flint"
        case ICloudSync.removedCandidatesKey: "好久不见"
        default: "Brunox"
        }
    }
}

@Suite(.serialized)
struct SyncListMergeRound2JoinAcceptanceTests {
    static func joinedOnly(_ list: SyncedListKey, _ name: String) throws -> SyncedPair {
        let p = SyncedPair(list, name, stampedEdit: false)
        try #require(p.ready, "setup: \(p.report)")
        let stamps = [p.a, p.b].map { $0.state.entries[list.key]?.stamp }
        try #require(stamps.allSatisfy { $0 == ICloudSync.Stamp.joining(p.a.state.macID) }, "setup: the records aren't A's joining snapshot: \(stamps)")
        return p
    }

    @Test(arguments: SyncedListKey.all, [true, false])
    func bothMacsAddingRightAfterTheJoinKeepBothItems(_ list: SyncedListKey, _ secondIsNewer: Bool) throws {
        for aFirst in [true, false] {
            let p = try Self.joinedOnly(list, "joinAdd-\(aFirst)")
            let (first, second) = aFirst ? (p.a, p.b) : (p.b, p.a)
            let (one, two) = aFirst ? (list.x, list.y) : (list.y, list.x)
            second.edit(at: pt(secondIsNewer ? 11 : 9)) { list.add(&$0, two) }
            first.edit(at: pt(10)) { list.add(&$0, one) }
            first.sync(at: pt(10))
            second.sync(at: pt(11))
            p.settle(from: 12)
            let who = "\(list.key), \(first.name) first, the second's edit the \(secondIsNewer ? "newer" : "older")"
            expectProbe(p.both(list.x), "\(who): A's \(list.x) kept on both (\(p.report))")
            expectProbe(p.both(list.y), "\(who): B's \(list.y) kept on both (\(p.report))")
            expectProbe(list.start.allSatisfy(p.both), "\(who): nothing else lost (\(p.report))")
        }
    }

    @Test(arguments: SyncedListKey.all, [true, false])
    func aRemovalAndAnAdditionRightAfterTheJoinBothHold(_ list: SyncedListKey, _ removalIsNewer: Bool) throws {
        for aRemoves in [true, false] {
            let p = try Self.joinedOnly(list, "joinRm-\(aRemoves)")
            let (remover, adder) = aRemoves ? (p.a, p.b) : (p.b, p.a)
            remover.edit(at: pt(removalIsNewer ? 11 : 10)) { list.remove(&$0, list.gone) }
            adder.edit(at: pt(removalIsNewer ? 10 : 11)) { list.add(&$0, list.y) }
            remover.sync(at: pt(12))
            adder.sync(at: pt(13))
            p.settle(from: 14)
            let who = "\(list.key), \(remover.name) removes, the removal the \(removalIsNewer ? "newer" : "older")"
            expectProbe(p.neither(list.gone), "\(who): \(list.gone) stays removed (\(p.report))")
            expectProbe(p.both(list.y), "\(who): \(list.y) kept on both (\(p.report))")
        }
    }

    @Test(arguments: SyncedListKey.all)
    func threeMacsEditingRightAfterTheJoinKeepEveryChange(_ list: SyncedListKey) throws {
        let p = try Self.joinedOnly(list, "join3")
        let c = p.third("join3-C")
        c.sync(at: pt(4)); p.a.sync(at: pt(5)); p.b.sync(at: pt(6))
        let macs = [p.a, p.b, c]
        try #require(c.state.entries[list.key]?.stamp == ICloudSync.Stamp.joining(p.a.state.macID), "setup: C's record \(String(describing: c.state.entries[list.key]))")
        try #require(p.all(macs, have: list.start.last!), "setup: \(p.report(macs))")
        p.a.edit(at: pt(10)) { list.add(&$0, list.x) }
        p.a.sync(at: pt(10))
        p.b.edit(at: pt(9)) { list.add(&$0, list.y) }
        p.b.sync(at: pt(11))
        c.edit(at: pt(12)) { list.remove(&$0, list.gone) }
        c.sync(at: pt(12))
        p.settle(macs, from: 13)
        expectProbe(p.all(macs, have: list.x), "\(list.key): A's \(list.x) on every Mac (\(p.report(macs)))")
        expectProbe(p.all(macs, have: list.y), "\(list.key): B's \(list.y) on every Mac (\(p.report(macs)))")
        expectProbe(p.none(macs, have: list.gone), "\(list.key): \(list.gone) removed on C stays removed (\(p.report(macs)))")
    }

    @Test(arguments: SyncedListKey.all)
    func aMacJoiningWhileTheOthersEditLosesNothing(_ list: SyncedListKey) throws {
        let p = try Self.joinedOnly(list, "joinMid")
        let c = p.third("joinMid-C") { c in if list.mergedOnJoin { list.add(&c, list.own) } }
        p.a.edit(at: pt(10)) { list.add(&$0, list.x) }
        p.a.sync(at: pt(10))
        c.sync(at: pt(11))
        p.b.edit(at: pt(12)) { list.add(&$0, list.y) }
        p.b.sync(at: pt(12))
        let macs = [p.a, p.b, c]
        p.settle(macs, from: 13)
        expectProbe(p.all(macs, have: list.x), "\(list.key): A's \(list.x) on every Mac (\(p.report(macs)))")
        expectProbe(p.all(macs, have: list.y), "\(list.key): B's \(list.y) on every Mac (\(p.report(macs)))")
        if list.mergedOnJoin {
            expectProbe(p.all(macs, have: list.own), "\(list.key): C's own \(list.own) on every Mac (\(p.report(macs)))")
        }
    }

    @Test(arguments: SyncedListKey.all.filter(\.mergedOnJoin))
    func aJoiningMacKeepsItsOwnItemsAndGetsICloudsOnes(_ list: SyncedListKey) throws {
        let p = SyncedPair(list, "joinUnion")
        try #require(p.ready, "setup: \(p.report)")
        let c = p.third("joinUnion-C") { list.add(&$0, list.own) }
        c.sync(at: pt(10))
        let macs = [p.a, p.b, c]
        p.settle(macs, from: 11)
        expectProbe(p.all(macs, have: list.own) && list.start.allSatisfy { p.all(macs, have: $0) }, "\(list.key): \(p.report(macs))")
    }

    @Test(arguments: SyncedListKey.all.filter(\.mergedOnJoin))
    func aMacStillJoiningIsMergedAgainAsAJoin(_ list: SyncedListKey) throws {
        let p = SyncedPair(list, "joinOffline")
        try #require(p.ready, "setup: \(p.report)")
        let offline = p.world.path("joinOffline-copy")
        probeCopyDrive(p.drive, offline)
        let c = ProbeMac("joinOffline-C", in: p.world, drive: offline) { c in list.prepare(&c); list.add(&c, list.own) }
        c.sync(at: pt(10))
        let record = c.state.entries[list.key]
        try #require(record?.stamp == ICloudSync.Stamp.joining(c.state.macID) && record?.base.map { !$0.isJoining } == true,
                     "setup: C's join isn't provisional: \(String(describing: record))")
        p.a.edit(at: pt(11)) { list.add(&$0, list.x) }
        p.a.sync(at: pt(11))
        c.use(drive: p.drive)
        let macs = [c, p.a, p.b]
        p.settle(macs, from: 12)
        expectProbe(p.all(macs, have: list.own), "\(list.key): C's own \(list.own) on every Mac (\(p.report(macs)))")
        expectProbe(p.all(macs, have: list.x), "\(list.key): A's \(list.x) on every Mac (\(p.report(macs)))")
    }

    @Test(arguments: SyncedListKey.all)
    func oneMacEditingAfterTheJoinIsTakenWhole(_ list: SyncedListKey) throws {
        let p = try Self.joinedOnly(list, "joinOne")
        p.b.edit(at: pt(10)) { list.add(&$0, list.y); list.remove(&$0, list.gone) }
        p.b.sync(at: pt(10))
        p.settle(from: 11)
        expectProbe(p.both(list.y) && p.neither(list.gone) && p.items(p.a) == p.items(p.b), "\(list.key): \(p.report)")
    }
}
