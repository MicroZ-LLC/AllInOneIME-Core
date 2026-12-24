import AllInOneIMETestSupport
import Foundation
import Testing
@testable import AllInOneIMECore

extension ProbeMac {
    func sync(at: Date, saving save: @escaping () throws -> Void, savedAt: Date, writtenAt: Date, _ moment: SaveMoment) throws -> Bool {
        var e = engine
        e.now = { at }
        var saves = 0
        let write = e.writeConfig
        e.writeConfig = { config, old, keys, url in
            if moment == .beforeTheRunsWrite {
                try save()
                probeTouch(url, savedAt)
                saves += 1
            }
            let written = try write(config, old, keys, url)
            if !written.isEmpty { probeTouch(url, writtenAt) }
            if moment == .afterTheRunsWrite {
                try save()
                probeTouch(url, savedAt)
                saves += 1
            }
            return written
        }
        _ = e.run()
        return saves == 1
    }
}

@Suite(.serialized)
struct SyncListMergeRound5SaveTimeAcceptanceTests {
    typealias Times = SyncListMergeRound3ItemTimesAcceptanceTests

    static func saveDuringARun(_ item: EditableItem, _ moment: SaveMoment, aEditsAt: Double, aSets edit: String, saved: String,
                               _ name: String) throws -> SyncedPair {
        let p = SyncedPair(item.list, name)
        try #require(p.ready && item.read(p.a.config, item.name) != nil, "setup: \(p.report)")
        p.a.edit(at: pt(10)) { item.list.add(&$0, item.list.x) }
        p.a.sync(at: pt(10))
        p.a.edit(at: pt(aEditsAt)) { item.set(&$0, item.name, edit) }
        let written = pt(moment == .beforeTheRunsWrite ? 11.7 : 11.5)
        let made = try p.b.sync(at: pt(11), saving: { try p.b.saveInSettings { item.set(&$0, item.name, saved) } }, savedAt: pt(11.6),
                                writtenAt: written, moment)
        try #require(made && p.has(item.list.x, on: p.b) && item.read(p.b.config, item.name) == saved,
                     "setup: B's run brought \(item.list.x), Settings saved \(saved) during it: \(p.report)")
        p.a.sync(at: pt(12))
        p.b.sync(at: pt(13))
        p.settle(from: 14)
        return p
    }

    @Test(arguments: EditableItem.all, SaveMoment.duringTheRun)
    func aSaveDuringARunWinsOverAnOlderEditMadeElsewhereAfterTheRunStarted(_ item: EditableItem, _ moment: SaveMoment) throws {
        let (older, newer) = Times.edits(of: item)
        let p = try Self.saveDuringARun(item, moment, aEditsAt: 11.3, aSets: older, saved: newer, "r5-saveTime-\(moment)")
        let who = "\(item.list.key), B's run at 11, A's edit at 11.3, Settings' save on B at 11.6 \(moment)"
        expectProbe(item.read(p.a.config, item.name) == newer && item.read(p.b.config, item.name) == newer,
                    "\(who): B's save (\(newer)) on both Macs (\(Times.versions(of: item, p.a, p.b)))")
        expectProbe(p.both(item.list.x), "\(who): \(item.list.x) kept (\(p.report))")
    }

    @Test(arguments: EditableItem.all, SaveMoment.duringTheRun)
    func aSaveDuringARunLosesToANewerEditMadeElsewhereAfterIt(_ item: EditableItem, _ moment: SaveMoment) throws {
        let (older, newer) = Times.edits(of: item)
        let p = try Self.saveDuringARun(item, moment, aEditsAt: 11.8, aSets: newer, saved: older, "r5-saveTimeOlder-\(moment)")
        let who = "\(item.list.key), B's run at 11, Settings' save on B at 11.6 \(moment), A's edit at 11.8"
        expectProbe(item.read(p.a.config, item.name) == newer && item.read(p.b.config, item.name) == newer,
                    "\(who): A's edit (\(newer)) on both Macs (\(Times.versions(of: item, p.a, p.b)))")
        expectProbe(p.both(item.list.x), "\(who): \(item.list.x) kept (\(p.report))")
    }
}
