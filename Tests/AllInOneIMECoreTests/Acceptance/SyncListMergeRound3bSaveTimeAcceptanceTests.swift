import AllInOneIMETestSupport
import Foundation
import Testing
@testable import AllInOneIMECore

// Acceptance tests, round 3b of plan row 7 (a synced list keeps what each Mac added or removed): the first review loop of
// the round-3 fixes (at 3598f54), scenario S3. Written by an independent test author; the implementer may not edit them.
//
// S3, "a save in Settings during a run is stamped by the next run". A change made here is as old as the config file's
// date (`ICloudSync.localEntry`, `changedAt`), unless that date is the run's own write (`State.ownConfigWrite`), when it
// is stamped with the next run's `now`. A run whose write met a save in Settings (the read-back finds a synced list not
// as the run wrote it: `skipped`, `savedRecord`) still records the file's date after its write as its own: the save made
// before the run's write is under the run's write's date; one made after it is the file's date itself. Either way the
// next run takes the file for the run's own write, and stamps the save, and with round 3's snapshot record also an edit
// made here before the run that the run merged in, with its own `now`: a newer edit of the same item made on another
// Mac between the two runs loses to it, on every Mac.
//
// Decided: a change saved in Settings during a run, or made here before it, is never later than the run it met; the
// newer edit of an item wins (round 3), whichever Mac made it.
//
// The rig is round 3's (`SaveMoment`, `ProbeMac.sync(at:saving:_:)`, `saveInSettings`), with the run's own write dated
// at the run's time (`syncDatingItsWrite`), as it is in the app: there a run writes config.json at its time, and a save
// during it is made then too, so the file's date can't tell the two apart (the rig leaves the clock's date on the run's
// write otherwise, which is earlier than every time the scenarios use).

extension ProbeMac {
    /// `sync(at:saving:_:)` with the run's own write of config.json dated `at`, the run's time.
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

    /// The review's case: A adds X and syncs at 10; B's run at 11 brings X while Settings on B saves an edit of the item;
    /// A edits the item at 12 and syncs; B syncs at 13. Today B's save counts as made at 13 and beats A's edit at 12, on
    /// both Macs.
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

    /// An edit made here before the run, merged in by a run that met a save: B edits the item at 9, not synced; A adds X
    /// and syncs at 10; B's run at 11 merges both while Settings on B adds Y; A edits the item at 12 and syncs; B syncs
    /// at 13. Today B's edit (made at 9) counts as made at 13 and beats A's at 12, on both Macs.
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

    // MARK: - Must not change (pass today)

    /// Settings' save just before B's run, or just after it: A's edit at 12, the newer, wins on both Macs.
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

    /// The save during the run is the newer edit: A adds X and syncs at 10, then edits the item at 10.5, not synced; B's
    /// run at 11 brings X while Settings on B saves its edit of the item; A syncs at 12; B at 13. B's save wins on both.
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
