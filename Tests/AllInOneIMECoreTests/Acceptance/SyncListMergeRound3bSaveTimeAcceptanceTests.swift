import AllInOneIMETestSupport
import Foundation
import Testing
@testable import AllInOneIMECore

extension ProbeMac {
    @discardableResult
    func syncDatingItsWrite(at: Date, saving save: @escaping () throws -> Void, _ moment: SaveMoment) throws
        -> (report: ICloudSyncEngine.Report, saved: Bool) {
        let plain = engine.writeConfig
        defer { engine.writeConfig = plain }
        engine.writeConfig = { config, old, keys, url in
            let written = try plain(config, old, keys, url)
            probeTouch(url, at)
            return written
        }
        return try sync(at: at, saving: save, moment)
    }
}

@Suite(.serialized)
struct SyncListMergeRound3bSaveTimeAcceptanceTests {
    typealias Times = SyncListMergeRound3ItemTimesAcceptanceTests

    @Test(arguments: EditableItem.all, SaveMoment.duringTheRun)
    func aSaveDuringARunLosesToANewerEditMadeElsewhereBeforeTheNextRun(_ item: EditableItem, _ moment: SaveMoment) throws {
        let p = SyncedPair(item.list, "r3b-saveTime-\(moment)")
        try #require(p.ready && item.read(p.a.config, item.name) != nil, "setup: \(p.report)")
        let (older, newer) = Times.edits(of: item)
        p.a.edit(at: pt(10)) { item.list.add(&$0, item.list.x) }
        p.a.sync(at: pt(10))
        let saved = try p.b.syncDatingItsWrite(at: pt(11), saving: { try p.b.saveInSettings { item.set(&$0, item.name, older) } }, moment).saved
        try #require(saved && p.has(item.list.x, on: p.b) && item.read(p.b.config, item.name) == older,
                     "setup: B's run brought \(item.list.x), Settings saved \(older): \(p.report)")
        p.a.edit(at: pt(12)) { item.set(&$0, item.name, newer) }
        p.a.sync(at: pt(12))
        p.b.sync(at: pt(13))
        p.settle(from: 14)
        let who = "\(item.list.key), Settings' save \(moment)"
        expectProbe(item.read(p.a.config, item.name) == newer && item.read(p.b.config, item.name) == newer,
                    "\(who): A's edit at 12 over B's save at 11 on both Macs (\(Times.versions(of: item, p.a, p.b)))")
        expectProbe(p.both(item.list.x), "\(who): \(item.list.x) kept (\(p.report))")
    }

    @Test(arguments: EditableItem.all, SaveMoment.duringTheRun)
    func anEditMergedInByARunThatMetASaveLosesToANewerEditMadeElsewhere(_ item: EditableItem, _ moment: SaveMoment) throws {
        let p = SyncedPair(item.list, "r3b-saveMerged-\(moment)")
        try #require(p.ready && item.read(p.a.config, item.name) != nil, "setup: \(p.report)")
        let (older, newer) = Times.edits(of: item)
        p.b.edit(at: pt(9)) { item.set(&$0, item.name, older) }
        p.a.edit(at: pt(10)) { item.list.add(&$0, item.list.x) }
        p.a.sync(at: pt(10))
        let saved = try p.b.syncDatingItsWrite(at: pt(11), saving: { try p.b.saveInSettings { item.list.add(&$0, item.list.y) } }, moment).saved
        try #require(saved && p.has(item.list.x, on: p.b) && p.has(item.list.y, on: p.b) && item.read(p.b.config, item.name) == older,
                     "setup: B's run merged \(item.list.x) with B's edit, Settings saved \(item.list.y): \(p.report)")
        p.a.edit(at: pt(12)) { item.set(&$0, item.name, newer) }
        p.a.sync(at: pt(12))
        p.b.sync(at: pt(13))
        p.settle(from: 14)
        let who = "\(item.list.key), Settings' save \(moment)"
        expectProbe(item.read(p.a.config, item.name) == newer && item.read(p.b.config, item.name) == newer,
                    "\(who): A's edit at 12 over B's at 9 on both Macs (\(Times.versions(of: item, p.a, p.b)))")
        expectProbe(p.both(item.list.x) && p.both(item.list.y), "\(who): \(item.list.x) and \(item.list.y) kept (\(p.report))")
    }

    @Test(arguments: EditableItem.all, SaveMoment.outsideTheRun)
    func aSaveBeforeOrAfterTheRunLosesToANewerEditMadeElsewhere(_ item: EditableItem, _ moment: SaveMoment) throws {
        let p = SyncedPair(item.list, "r3b-saveOut-\(moment)")
        try #require(p.ready && item.read(p.a.config, item.name) != nil, "setup: \(p.report)")
        let (older, newer) = Times.edits(of: item)
        p.a.edit(at: pt(10)) { item.list.add(&$0, item.list.x) }
        p.a.sync(at: pt(10))
        let saved = try p.b.syncDatingItsWrite(at: pt(11), saving: { try p.b.saveInSettings { item.set(&$0, item.name, older) } }, moment).saved
        try #require(saved && p.has(item.list.x, on: p.b) && item.read(p.b.config, item.name) == older, "setup: \(p.report)")
        p.a.edit(at: pt(12)) { item.set(&$0, item.name, newer) }
        p.a.sync(at: pt(12))
        p.b.sync(at: pt(13))
        p.settle(from: 14)
        expectProbe(item.read(p.a.config, item.name) == newer && item.read(p.b.config, item.name) == newer,
                    "\(item.list.key), \(moment): A's newer edit on both Macs (\(Times.versions(of: item, p.a, p.b)))")
        expectProbe(p.both(item.list.x), "\(item.list.key), \(moment): \(item.list.x) kept (\(p.report))")
    }

    @Test(arguments: EditableItem.all, SaveMoment.duringTheRun)
    func aSaveDuringARunStillWinsOverAnOlderEditMadeElsewhere(_ item: EditableItem, _ moment: SaveMoment) throws {
        let p = SyncedPair(item.list, "r3b-saveNewer-\(moment)")
        try #require(p.ready && item.read(p.a.config, item.name) != nil, "setup: \(p.report)")
        let (older, newer) = Times.edits(of: item)
        p.a.edit(at: pt(10)) { item.list.add(&$0, item.list.x) }
        p.a.sync(at: pt(10))
        p.a.edit(at: pt(10.5)) { item.set(&$0, item.name, older) }
        let saved = try p.b.syncDatingItsWrite(at: pt(11), saving: { try p.b.saveInSettings { item.set(&$0, item.name, newer) } }, moment).saved
        try #require(saved && p.has(item.list.x, on: p.b) && item.read(p.b.config, item.name) == newer, "setup: \(p.report)")
        p.a.sync(at: pt(12))
        p.b.sync(at: pt(13))
        p.settle(from: 14)
        expectProbe(item.read(p.a.config, item.name) == newer && item.read(p.b.config, item.name) == newer,
                    "\(item.list.key), \(moment): B's save at 11 over A's edit at 10.5 on both Macs (\(Times.versions(of: item, p.a, p.b)))")
        expectProbe(p.both(item.list.x), "\(item.list.key), \(moment): \(item.list.x) kept (\(p.report))")
    }
}
