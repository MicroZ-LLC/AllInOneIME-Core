import AllInOneIMETestSupport
import Foundation
import Testing
@testable import AllInOneIMECore

// Acceptance tests, round 5 of plan row 7 (a synced list keeps what each Mac added or removed), from the independent
// review of MicroZ-LLC/AllInOneIME-Core#11 at c0e2a1d, finding "backdating a Settings save can make an older edit win".
// Written by an independent test author; the implementer may not edit them.
//
// A run takes its time (`now`) before it reads config.json. When its write met a save in Settings (`dateSavedFile`),
// config.json is dated `now`, the run's start, so that the next run stamps what was saved as made then (round 3b: never
// later than the run it met). But the save was made later than that: when another Mac edits the same item after the run
// started, and Settings here saves a newer edit of it before the run ends, the save is taken for the older of the two,
// and the other Mac's edit wins on both Macs.
//
// Decided (the review's words): the save's own time, captured under the config lock, is the time of what it changed,
// kept apart from the time of the run's write. Round 3b's cases (a save during the run as old as the run when it is made
// at the run's time; an edit made elsewhere after it wins) keep holding.
//
// The times: B's run at 11; A edits the item at 11.3 (after B's run started); Settings on B saves its edit of the item
// at 11.6, before the run's write (then dated 11.7) or after it (dated 11.5). The rig is round 1's (`SyncedPair`), round
// 2's (`EditableItem`) and round 3's (`SaveMoment`, `saveInSettings`, `SyncListMergeRound3ItemTimesAcceptanceTests`'s
// `edits(of:)`). Nothing here touches iCloud, the user's config or the network.

extension ProbeMac {
    /// A run at `at` during which Settings' `save` is made at `savedAt` (config.json dated then), before or after the run's
    /// own write (`moment`), which is dated `writtenAt`, as the app's clock dates each. Whether the save was made (only a
    /// run that writes config.json has the moment).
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

    /// A adds X and syncs at 10; A edits the item at `aEditsAt`, not synced yet; B's run at 11 brings X while Settings on
    /// B saves `saved` of the item at 11.6 (`moment`); A syncs at 12; B at 13; then both a few times. The pair.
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

    /// The review's case: A's edit at 11.3, B's save at 11.6. Today B's save is dated 11, the run's start, and A's older
    /// edit wins on both Macs.
    @Test(arguments: EditableItem.all, SaveMoment.duringTheRun)
    func aSaveDuringARunWinsOverAnOlderEditMadeElsewhereAfterTheRunStarted(_ item: EditableItem, _ moment: SaveMoment) throws {
        let (older, newer) = Times.edits(of: item)
        let p = try Self.saveDuringARun(item, moment, aEditsAt: 11.3, aSets: older, saved: newer, "r5-saveTime-\(moment)")
        let who = "\(item.list.key), B's run at 11, A's edit at 11.3, Settings' save on B at 11.6 \(moment)"
        expectProbe(item.read(p.a.config, item.name) == newer && item.read(p.b.config, item.name) == newer,
                    "\(who): B's save (\(newer)) on both Macs (\(Times.versions(of: item, p.a, p.b)))")
        expectProbe(p.both(item.list.x), "\(who): \(item.list.x) kept (\(p.report))")
    }

    // MARK: - Must not change (passes today)

    /// A's edit the newer: made at 11.8, after B's save at 11.6. A's edit wins on both Macs.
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
