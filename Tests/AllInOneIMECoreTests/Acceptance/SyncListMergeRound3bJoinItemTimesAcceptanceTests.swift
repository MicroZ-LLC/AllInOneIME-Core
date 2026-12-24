import AllInOneIMETestSupport
import Foundation
import Testing
@testable import AllInOneIMECore

@Suite(.serialized)
struct SyncListMergeRound3bJoinItemTimesAcceptanceTests {
    typealias Times = SyncListMergeRound3ItemTimesAcceptanceTests

    static func joiner(_ p: SyncedPair, _ name: String, _ item: EditableItem) -> ProbeMac {
        p.third(name) { item.list.add(&$0, item.list.own) }
    }

    static func versions(of item: EditableItem, _ macs: [ProbeMac]) -> String {
        macs.map { "\($0.name): \(item.read($0.config, item.name) ?? "-")" }.joined(separator: ", ")
    }

    static func join(_ c: ProbeMac, at minute: Double, _ item: EditableItem) throws {
        let category = try #require(ICloudSync.category(of: item.list.key))
        let report = c.sync(at: pt(minute))
        try #require(report.joining.contains(category) && report.uploaded.contains(item.list.key),
                     "setup: C's join didn't merge and go up: \(report)")
    }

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
