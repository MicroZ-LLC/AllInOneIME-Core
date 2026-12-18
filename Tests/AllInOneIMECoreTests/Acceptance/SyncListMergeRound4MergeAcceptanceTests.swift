import AllInOneIMETestSupport
import Foundation
import Testing
@testable import AllInOneIMECore

// Acceptance tests, round 4 of plan row 7 (a synced list keeps what each Mac added or removed), from the independent
// review of MicroZ-LLC/AllInOneIME-Core#11 at 83c8689, findings 3, 4 and 5: the merge of a list two Macs changed
// (`ICloudSync.listMerge`). Written by an independent test author; the implementer may not edit them.
//
// Finding 3, "an older iCloud snapshot can resurrect a previously synced deletion" (`listMerge`). B deleted `beta` and
// synced: B's record is its list without `beta`. iCloud then falls back to an older copy of settings.json (two Macs'
// files met, and iCloud kept the one written from a view that lagged: `probeCollide`), whose custom commands still hold
// `beta`, stamped before B's record. B changes the list again (adds `delta`): `listMerge` takes iCloud's older list for a
// change made since B's record, `beta` for its addition, and puts `beta` back up, on every Mac. Before this PR B's list,
// the newer, went up whole.
// Decided (the review's words): an iCloud entry older than this Mac's record is no change made there since: no
// three-way merge with it (this Mac's list, the newer, goes up as before).
//
// Finding 4, "restoring an earlier command value can lose to an older edit" (`listMerged`'s shortcuts, `ListChange`).
// From a prompt both Macs have, A changes it and syncs, B edits it offline, A puts the first prompt back and syncs. When B
// syncs, A's list equals the common copy (B's record), so the merge keeps B's edit (`newItems == oldItems`: the file's
// list whole; with another change in A's list, an item `new` holds as `old` had it keeps the file's version), though
// iCloud's entry says A changed it last (A's item time, 12, after B's edit, 11).
// Decided (the review's words): the item's recorded time decides an edit that puts back an earlier value, before any
// shortcut on equal values.
//
// Finding 5, "an unrelated save can make an older command edit win" (`ICloudSync.localEntry`). A edits an item while its
// runs can't reach iCloud (iCloud Drive off, or settings.json not downloaded), B edits the same item later and syncs,
// then A saves an unrelated setting before its run reaches iCloud. A's change is stamped with config.json's date, the
// unrelated save's, so A's older edit is taken for the newer one and replaces B's on both Macs.
// Decided (the review's words): the time of each pending item change is captured when it is written and kept across
// unrelated saves of config.json. Here a run follows each change (as the app runs one a few seconds after each), but
// can't reach iCloud: the edit's time is config.json's date when that run finds it.
//
// The rig is round 1's (`SyncedPair`, `SyncedListKey`), round 2's (`EditableItem`, `SyncedPair.waitingRun`) and round 3's
// (`SyncListMergeRound3ItemTimesAcceptanceTests.edits(of:)`); the sign-off review's probes for iCloud's files meeting
// (`probeCopyDrive`, `probeCollide`). The scenarios' times are the runs' `now` and config.json's dates (`probeTouch`).

/// How A's runs go while it can't reach iCloud.
enum OfflineRun: String, CaseIterable, Sendable, CustomTestStringConvertible {
    /// iCloud Drive isn't there (turned off, signed out): the run says `.unavailable`.
    case iCloudDriveUnavailable
    /// settings.json isn't downloaded (a placeholder): the run says `.waiting`.
    case settingsNotDownloaded

    var testDescription: String { rawValue }
}

extension SyncedPair {
    /// `mac`'s run at `at` while it can't reach iCloud (`how`); the run must say so (the setup held).
    func offlineRun(_ mac: ProbeMac, at: Date, _ how: OfflineRun) throws {
        switch how {
        case .settingsNotDownloaded:
            try waitingRun(mac, at: at)
        case .iCloudDriveUnavailable:
            mac.use(drive: world.path("\(mac.name)-no-drive"))
            let report = mac.sync(at: at)
            mac.use(drive: drive)
            try #require(report.outcome == .unavailable, "setup: the run without iCloud Drive says \(report.outcome)")
        }
    }

    /// iCloud's settings.json.
    var remote: ICloudSync.RemoteSettings? {
        (try? Data(contentsOf: drive.appendingPathComponent("\(ICloudSync.folderName)/\(ICloudSync.settingsFile)")))
            .flatMap { try? ICloudSync.RemoteSettings.parse($0) }
    }

    /// B deletes `name` and syncs at 10; A, its view of iCloud Drive lagging (a copy from before that), changes a setting
    /// of its own and syncs into that view at 11; then the two settings.json meet and iCloud keeps A's under the name (B's
    /// becomes "settings 2.json"): iCloud's custom commands are again the older list, with `name`. A sees the shared
    /// drive again.
    func iCloudFallsBackToAnOlderCopy(afterBDeletes name: String) throws {
        let lagging = world.path("\(drive.lastPathComponent)-A-lagging"), met = world.path("\(drive.lastPathComponent)-met")
        probeCopyDrive(drive, lagging)
        b.edit(at: pt(10)) { $0.customCommands.removeAll { $0.name == name } }
        b.sync(at: pt(10))
        a.use(drive: lagging)
        a.edit(at: pt(11)) { $0.maxTokens = 3000 }
        a.sync(at: pt(11))
        probeCollide(server: lagging, other: drive, into: met)
        probeCopyDrive(met, drive)
        a.use(drive: drive)
        let theirs = try #require(remote?.entries[ICloudSync.commandsKey], "setup: iCloud has the custom commands")
        let record = try #require(b.state.entries[ICloudSync.commandsKey], "setup: B has a record of them")
        let names = theirs.value.flatMap { ICloudSync.decodes([CustomCommand].self, $0) }?.map(\.name) ?? []
        try #require(names.contains(name) && theirs.stamp < record.stamp,
                     "setup: iCloud's commands (\(names), \(theirs.stamp)) are older than B's record (\(record.stamp))")
    }
}

@Suite(.serialized)
struct SyncListMergeRound4MergeAcceptanceTests {
    typealias Times = SyncListMergeRound3ItemTimesAcceptanceTests

    // MARK: - Finding 3: an iCloud entry older than this Mac's record

    /// The review's case: B deleted `beta` and synced; iCloud falls back to an older copy that still holds it; B adds
    /// `delta` and syncs. Today B's merge takes `beta` for an addition made in iCloud, and it is back on both Macs.
    @Test func aDeletionThisMacSyncedStaysDeletedWhenICloudFallsBackToAnOlderCopy() throws {
        let p = SyncedPair(.commands, "r4-older")
        try #require(p.ready, "setup: \(p.report)")
        try p.iCloudFallsBackToAnOlderCopy(afterBDeletes: "beta")
        p.b.edit(at: pt(12)) { $0.customCommands.append(probeCommand("delta")) }
        p.b.sync(at: pt(13))
        expectProbe(!p.has("beta", on: p.b), "after B's run: beta, deleted on B and synced, isn't back on B (\(p.report))")
        p.settle(from: 14)
        expectProbe(p.neither("beta"), "after more runs: beta stays deleted on both Macs (\(p.report))")
        expectProbe(p.both("delta"), "after more runs: B's delta on both Macs (\(p.report))")
        expectProbe(p.both("alpha") && p.both("gamma"), "nothing else lost (\(p.report))")
    }

    /// Must not change (passes today): the same fall-back with no change on B since: B's list, the newer, goes back up.
    @Test func withNoChangeSinceAnOlderCopyOfICloudsListGetsThisMacsBack() throws {
        let p = SyncedPair(.commands, "r4-olderAlone")
        try #require(p.ready, "setup: \(p.report)")
        try p.iCloudFallsBackToAnOlderCopy(afterBDeletes: "beta")
        p.b.sync(at: pt(13))
        p.settle(from: 14)
        expectProbe(p.neither("beta"), "beta stays deleted on both Macs (\(p.report))")
    }

    // MARK: - Finding 4: an item put back to the version both Macs had

    /// A's two versions of the item: its first edit, then B's (offline) edit.
    static func twoEdits(of item: EditableItem) -> (a: String, b: String) {
        item.list.key == ICloudSync.commandsKey ? ("first edit on A", "edited on B") : (item.theirs, item.saved)
    }

    /// The review's case (`alone`), and with an addition in the same change of A's: A edits the item at 10 and syncs; B
    /// edits it at 11, not synced; A puts the version both had back at 12 and syncs; B syncs at 13. Today B's edit (11)
    /// wins over A's (12) on both Macs.
    @Test(arguments: EditableItem.all, [true, false])
    func anItemPutBackToItsEarlierVersionLastWinsOverAnOlderEdit(_ item: EditableItem, _ alone: Bool) throws {
        let p = SyncedPair(item.list, "r4-putBack-\(alone)")
        let common = try #require(item.read(p.a.config, item.name), "setup: \(p.report)")
        try #require(p.ready && item.read(p.b.config, item.name) == common, "setup: \(p.report)")
        let edits = Self.twoEdits(of: item)
        p.a.edit(at: pt(10)) { item.set(&$0, item.name, edits.a) }
        p.a.sync(at: pt(10))
        p.b.edit(at: pt(11)) { item.set(&$0, item.name, edits.b) }
        p.a.edit(at: pt(12)) { config in
            item.set(&config, item.name, common)
            if !alone { item.list.add(&config, item.list.x) }
        }
        p.a.sync(at: pt(12))
        p.b.sync(at: pt(13))
        p.settle(from: 14)
        let who = "\(item.list.key), \(alone ? "put back alone" : "put back with \(item.list.x) added")"
        expectProbe(item.read(p.a.config, item.name) == common && item.read(p.b.config, item.name) == common,
                    "\(who): A's version at 12 (\(common)) over B's edit at 11 on both Macs (\(Times.versions(of: item, p.a, p.b)))")
        if !alone { expectProbe(p.both(item.list.x), "\(who): A's \(item.list.x) kept (\(p.report))") }
    }

    /// Must not change (passes today): put back before the other Mac's edit, the item takes that edit, the newer.
    @Test(arguments: EditableItem.all)
    func anItemPutBackBeforeANewerEditTakesTheNewerEdit(_ item: EditableItem) throws {
        let p = SyncedPair(item.list, "r4-putBackOlder")
        let common = try #require(item.read(p.a.config, item.name), "setup: \(p.report)")
        let edits = Self.twoEdits(of: item)
        p.a.edit(at: pt(10)) { item.set(&$0, item.name, edits.a) }
        p.a.sync(at: pt(10))
        p.a.edit(at: pt(11)) { item.set(&$0, item.name, common) }
        p.a.sync(at: pt(11))
        p.b.edit(at: pt(12)) { item.set(&$0, item.name, edits.b) }
        p.b.sync(at: pt(13))
        p.settle(from: 14)
        expectProbe(item.read(p.a.config, item.name) == edits.b && item.read(p.b.config, item.name) == edits.b,
                    "\(item.list.key): B's edit at 12 on both Macs (\(Times.versions(of: item, p.a, p.b)))")
    }

    // MARK: - Finding 5: an unrelated save after an edit that waited

    /// The review's case: A edits the item at 10 while its runs can't reach iCloud; B edits it at 11 and syncs; A saves
    /// an unrelated setting at 12 (still offline); A's run reaches iCloud at 13. Today A's edit counts as made at 12 and
    /// replaces B's newer one on both Macs.
    @Test(arguments: EditableItem.all, OfflineRun.allCases)
    func anEditMadeOfflineStaysOlderThanANewerOneAfterAnUnrelatedSave(_ item: EditableItem, _ offline: OfflineRun) throws {
        let p = SyncedPair(item.list, "r4-unrelated-\(offline)")
        try #require(p.ready && item.read(p.a.config, item.name) != nil, "setup: \(p.report)")
        let (older, newer) = Times.edits(of: item)
        p.a.edit(at: pt(10)) { item.set(&$0, item.name, older) }
        try p.offlineRun(p.a, at: pt(10.5), offline)
        p.b.edit(at: pt(11)) { item.set(&$0, item.name, newer) }
        p.b.sync(at: pt(11))
        p.a.edit(at: pt(12)) { $0.maxTokens = 3000 }
        try p.offlineRun(p.a, at: pt(12.5), offline)
        p.a.sync(at: pt(13))
        p.settle(from: 14)
        let who = "\(item.list.key), A's runs \(offline)"
        expectProbe(item.read(p.a.config, item.name) == newer && item.read(p.b.config, item.name) == newer,
                    "\(who): B's edit at 11 over A's at 10 on both Macs (\(Times.versions(of: item, p.a, p.b)))")
        expectProbe(p.a.config.maxTokens == 3000 && p.b.config.maxTokens == 3000,
                    "\(who): A's unrelated setting on both Macs (A \(p.a.config.maxTokens), B \(p.b.config.maxTokens))")
    }

    /// Must not change (passes today): A's offline edit made after B's (at 11.5), then the unrelated save: A's edit wins.
    @Test(arguments: EditableItem.all, OfflineRun.allCases)
    func anEditMadeOfflineAfterTheOtherMacsStillWins(_ item: EditableItem, _ offline: OfflineRun) throws {
        let p = SyncedPair(item.list, "r4-unrelatedNewer-\(offline)")
        try #require(p.ready && item.read(p.a.config, item.name) != nil, "setup: \(p.report)")
        let (older, newer) = Times.edits(of: item)
        p.b.edit(at: pt(11)) { item.set(&$0, item.name, older) }
        p.b.sync(at: pt(11))
        p.a.edit(at: pt(11.5)) { item.set(&$0, item.name, newer) }
        try p.offlineRun(p.a, at: pt(11.75), offline)
        p.a.edit(at: pt(12)) { $0.maxTokens = 3000 }
        p.a.sync(at: pt(13))
        p.settle(from: 14)
        expectProbe(item.read(p.a.config, item.name) == newer && item.read(p.b.config, item.name) == newer,
                    "\(item.list.key), \(offline): A's edit at 11.5 over B's at 11 (\(Times.versions(of: item, p.a, p.b)))")
    }
}
