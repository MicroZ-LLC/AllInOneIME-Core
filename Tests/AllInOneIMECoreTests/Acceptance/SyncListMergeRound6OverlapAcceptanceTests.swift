import AllInOneIMETestSupport
import Foundation
import Testing
@testable import AllInOneIMECore

@Suite(.serialized)
struct SyncListMergeRound6OverlapAcceptanceTests {
    typealias Round4 = SyncListMergeRound4MergeAcceptanceTests

    static func overlapping(_ list: SyncedListKey, _ name: String, key: String, aAt: Double, _ aChange: (inout Config) -> Void,
                            bAt: Double, _ bChange: (inout Config) -> Void) throws -> SyncedPair {
        let p = SyncedPair(list, name)
        try #require(p.ready, "setup: \(p.report)")
        p.b.edit(at: pt(9)) { $0.maxTokens = 3000 }
        p.b.sync(at: pt(9))
        p.a.edit(at: pt(aAt), aChange)
        p.b.edit(at: pt(bAt), bChange)
        var bsRun: ICloudSyncEngine.Report?
        let went = p.a.sync(at: pt(11)) { bsRun = p.b.sync(at: pt(11)) }
        try #require(went, "setup: B's run went between A's read of settings.json and A's write (A took maxTokens)")
        try #require(bsRun?.uploaded.contains(key) == true, "setup: B's run put \(key) up (\(bsRun?.uploaded ?? []))")
        try #require(p.a.config.maxTokens == 3000, "setup: A's run took B's maxTokens")
        return p
    }

    static func temperatureOnBothMacs(_ aIsNewer: Bool) throws -> (a: Double?, b: Double?) {
        let p = try overlapping(.commands, "r6-overlap-setting-\(aIsNewer)", key: "temperature",
                                aAt: aIsNewer ? 10.5 : 10, { $0.temperature = 0.5 }, bAt: aIsNewer ? 10 : 10.5, { $0.temperature = 0.7 })
        p.settle(from: 12)
        return (p.a.config.temperature, p.b.config.temperature)
    }

    static func itemEditedOnBothMacs(_ item: EditableItem, _ aIsNewer: Bool) throws -> (p: SyncedPair, a: String, b: String) {
        let edits = Round4.twoEdits(of: item)
        let p = try overlapping(item.list, "r6-overlap-item-\(aIsNewer)", key: item.list.key,
                                aAt: aIsNewer ? 10.5 : 10, { item.set(&$0, item.name, edits.a) },
                                bAt: aIsNewer ? 10 : 10.5, { item.set(&$0, item.name, edits.b) })
        p.settle(from: 12)
        return (p, edits.a, edits.b)
    }

    static func versions(of item: EditableItem, _ p: SyncedPair) -> String {
        [p.a, p.b].map { "\($0.name): \(item.read($0.config, item.name) ?? "-")" }.joined(separator: ", ")
    }

    @Test func aSettingChangedOnBothMacsTakesTheNewerEditWhenTheOtherMacsRunGoesInTheWindow() throws {
        let (a, b) = try Self.temperatureOnBothMacs(false)
        expectProbe(a == 0.7 && b == 0.7, "B's 0.7 at 10.5, the newer edit, on both Macs (A \(a ?? -1), B \(b ?? -1))")
    }

    @Test(arguments: EditableItem.all)
    func anItemEditedOnBothMacsTakesTheNewerEditWhenTheOtherMacsRunGoesInTheWindow(_ item: EditableItem) throws {
        let (p, _, newer) = try Self.itemEditedOnBothMacs(item, false)
        expectProbe(item.read(p.a.config, item.name) == newer && item.read(p.b.config, item.name) == newer,
                    "\(item.list.key): B's edit at 10.5 (\(newer)), the newer, on both Macs (\(Self.versions(of: item, p)))")
        expectProbe(item.list.start.allSatisfy { start in [p.a, p.b].allSatisfy { mac in
            p.items(mac).contains { $0.lowercased() == start.lowercased() } } }, "\(item.list.key): nothing else lost (\(p.report))")
    }

    @Test(arguments: SyncedListKey.all)
    func anItemTheRunBroughtStaysDeletedWhenTheOtherMacDeletesItInTheWindow(_ list: SyncedListKey) throws {
        let p = SyncedPair(list, "r6-overlap-deleted")
        try #require(p.ready, "setup: \(p.report)")
        p.b.edit(at: pt(9)) { list.add(&$0, list.y) }
        p.b.sync(at: pt(9))
        try #require(p.has(list.y, on: p.b), "setup: B has \(list.y) (\(p.report))")
        p.a.edit(at: pt(10)) { list.add(&$0, list.x) }
        p.b.edit(at: pt(10.5)) { list.remove(&$0, list.y) }
        var bsRun: ICloudSyncEngine.Report?
        let went = p.a.sync(at: pt(11)) { bsRun = p.b.sync(at: pt(11)) }
        try #require(went, "setup: A's run wrote config.json (\(list.y) merged in), B's run went between A's read and A's write")
        try #require(bsRun?.uploaded.contains(list.key) == true, "setup: B's run put its deletion up (\(bsRun?.uploaded ?? []))")
        try #require(p.has(list.y, on: p.a) && p.has(list.x, on: p.a), "setup: A's run merged \(list.y) in with A's \(list.x) (\(p.report))")
        p.settle(from: 12)
        let who = "\(list.key), B's run in A's window"
        expectProbe(p.neither(list.y), "\(who): \(list.y), deleted on B at 10.5, stays deleted on both Macs (\(p.report))")
        expectProbe(p.both(list.x), "\(who): A's \(list.x) on both Macs (\(p.report))")
        expectProbe(list.start.allSatisfy(p.both), "\(who): nothing else lost (\(p.report))")
        expectProbe(p.items(p.a) == p.items(p.b), "\(who): the same list on both Macs (\(p.report))")
    }

    @Test func aSettingChangedOnBothMacsTakesThisMacsNewerEditWhenTheOtherMacsRunGoesInTheWindow() throws {
        let (a, b) = try Self.temperatureOnBothMacs(true)
        expectProbe(a == 0.5 && b == 0.5, "A's 0.5 at 10.5, the newer edit, on both Macs (A \(a ?? -1), B \(b ?? -1))")
    }

    @Test(arguments: EditableItem.all)
    func anItemEditedOnBothMacsTakesThisMacsNewerEditWhenTheOtherMacsRunGoesInTheWindow(_ item: EditableItem) throws {
        let (p, newer, _) = try Self.itemEditedOnBothMacs(item, true)
        expectProbe(item.read(p.a.config, item.name) == newer && item.read(p.b.config, item.name) == newer,
                    "\(item.list.key): A's edit at 10.5 (\(newer)), the newer, on both Macs (\(Self.versions(of: item, p)))")
    }

    @Test(arguments: SyncedListKey.all)
    func anItemTheRunBroughtStaysDeletedWhenTheOtherMacDeletesItAfterTheRun(_ list: SyncedListKey) throws {
        let p = SyncedPair(list, "r6-overlap-deletedAfter")
        try #require(p.ready, "setup: \(p.report)")
        p.b.edit(at: pt(9)) { list.add(&$0, list.y) }
        p.b.sync(at: pt(9))
        p.a.edit(at: pt(10)) { list.add(&$0, list.x) }
        p.b.edit(at: pt(10.5)) { list.remove(&$0, list.y) }
        p.a.sync(at: pt(11))
        try #require(p.has(list.y, on: p.a), "setup: A's run merged \(list.y) in (\(p.report))")
        p.b.sync(at: pt(11.5))
        p.settle(from: 12)
        expectProbe(p.neither(list.y), "\(list.key): \(list.y), deleted on B at 10.5, stays deleted on both Macs (\(p.report))")
        expectProbe(p.both(list.x), "\(list.key): A's \(list.x) on both Macs (\(p.report))")
    }
}
